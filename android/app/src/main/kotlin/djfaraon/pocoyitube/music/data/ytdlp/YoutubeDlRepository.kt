package djfaraon.pocoyitube.music.data.ytdlp

import android.content.ContentValues
import android.content.Context
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import djfaraon.pocoyitube.music.LiquidDropApp
import djfaraon.pocoyitube.music.data.DownloadFolder
import djfaraon.pocoyitube.music.data.LosslessAddons
import djfaraon.pocoyitube.music.data.YouTubeSession
import djfaraon.pocoyitube.music.data.local.UserPreferencesRepository
import djfaraon.pocoyitube.music.model.ArtistRef
import djfaraon.pocoyitube.music.model.AudioFormatOption
import djfaraon.pocoyitube.music.model.DownloadConfig
import djfaraon.pocoyitube.music.model.DownloadMode
import djfaraon.pocoyitube.music.model.MediaItem
import djfaraon.pocoyitube.music.model.QualityOption
import djfaraon.pocoyitube.music.model.defaultAudioQualities
import djfaraon.pocoyitube.music.model.defaultVideoQualities
import djfaraon.pocoyitube.music.model.formatBytes
import djfaraon.pocoyitube.music.util.AppLog
import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.cipher.PlayerConfigRepository
import com.metrolist.innertubex.cipher.RemotePlayerConfigStore
import com.metrolist.innertubex.cipher.YouTubeCipherService
import com.metrolist.innertubex.extraction.AudioQuality
import com.metrolist.innertubex.extraction.ContentHints
import com.metrolist.innertubex.extraction.InnerTubeExtractor
import com.metrolist.innertubex.extraction.StreamResolveException
import com.metrolist.innertubex.extraction.YtConfigParserImpl
import com.metrolist.innertubex.models.YouTubeClient
import com.metrolist.innertubex.transcriptCues
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.ktor.client.HttpClient
import io.ktor.client.engine.okhttp.OkHttp
import io.ktor.client.plugins.contentnegotiation.ContentNegotiation
import io.ktor.serialization.kotlinx.json.json
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileInputStream
import java.io.RandomAccessFile
import java.io.StringReader
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.Normalizer
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import javax.xml.XMLConstants
import javax.xml.parsers.DocumentBuilderFactory
import org.w3c.dom.Element
import org.w3c.dom.Node
import org.xml.sax.InputSource

// Headers del cliente VISIONOS (el que crea las URLs de stream): el
// User-Agent y el Origin/Referer con los que googlevideo espera que se
// pidan los bytes. BitChord documenta que googlevideo mete el cliente
// en la URL y COMPARA los headers de quien descarga con los de quien
// creó la URL: si no coinciden, estrangula la descarga hasta hacerla
// lentísima o la rechaza con 403. Por eso el reproductor (PlayerManager)
// y el probe usan estos mismos headers. El resolve VISIONOS crea la URL
// con este User-Agent.
const val VISIONOS_USER_AGENT =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 " +
        "(KHTML, like Gecko) Version/26.0 Safari/605.1.15"
const val VISIONOS_ORIGIN = "https://www.youtube.com"
const val VISIONOS_REFERER = "https://www.youtube.com/"

// User-Agents de los otros clientes que pueden crear una URL de stream
// (BitChord PlayerClient): se usan solo para vestir la petición de bytes
// de una URL creada por ESE cliente, nunca para crear URLs nuevas.
private const val ANDROID_USER_AGENT =
    "com.google.android.youtube/21.26.364 (Linux; U; Android 15; en_US; " +
        "Pixel 9 Pro; Build/AP4A.250205.002; Cronet/132.0.6834.79) gzip"
private const val IOS_USER_AGENT =
    "com.google.ios.youtube/21.26.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"
private const val TV_USER_AGENT =
    "Mozilla/5.0(SMART-TV; Linux; Tizen 4.0.0.2) AppleWebkit/605.1.15 " +
        "(KHTML, like Gecko) SamsungBrowser/9.2 TV Safari/605.1.15"
private const val WEB_USER_AGENT =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
        "(KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36"

// ANDROID_VR (v1.8): segundo cliente de la rotación. Medido en vivo
// desde la VM: URLs directas de audio en 0.39 s (Rick Astley: itags
// 139/140/249/251). ANDROID_MUSIC pide login; TVHTML5_SIMPLY y
// WEB_EMBEDDED están muertos, así que no entran en la rotación.
const val ANDROID_VR_USER_AGENT =
    "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; " +
        "eureka-user Build/SQ3A.220605.009.A1) gzip"

// Cliente InnerTube para resolver streams por HTTP plano (sin Python):
// el contexto y los headers con los que se pide el player endpoint.
// VISIONOS y ANDROID_VR son los dos clientes que hoy devuelven URLs
// directas de audio sin login.
private data class InnerTubeClient(
    val tag: String,
    val clientName: String,
    val clientVersion: String,
    val deviceMake: String,
    val deviceModel: String,
    val osName: String,
    val osVersion: String,
    val androidSdkVersion: Int?,
    val userAgent: String,
    // X-YouTube-Client-Name/Version: solo ANDROID_VR los necesita
    // (VISIONOS hoy resuelve solo con el User-Agent; no tocarlo).
    val xClientName: String?,
    val xClientVersion: String?
)

private sealed interface PlayerOutcome {
    data class Url(val url: String) : PlayerOutcome
    data class NotPlayable(val reason: String) : PlayerOutcome
    data object NoUrl : PlayerOutcome
}

// Solo los motivos que PRUEBAN que la canción no se puede reproducir
// (borrada, privada, con edad, bloqueada por región) son permanentes:
// esos sí se memorizan 10 min. LOGIN_REQUIRED o UNPLAYABLE con
// "recargar la página" son del cliente/IP, no de la canción: devuelven
// NoUrl para que la rotación pruebe el siguiente cliente.
private fun isPermanentNotPlayable(reason: String): Boolean {
    val text = reason.lowercase()
    if (text.contains("age") || text.contains("edad")) return true
    if (text.contains("unavailable") || text.contains("no disponible")) return true
    if (text.contains("private") || text.contains("privad")) return true
    if (text.contains("removed") || text.contains("eliminad")) return true
    if (text.contains("copyright") || text.contains("derechos")) return true
    if (text.contains("country") || text.contains("país") || text.contains("pais")) return true
    if (text.contains("region") || text.contains("región")) return true
    return false
}

/**
 * Los headers con los que hay que pedir los bytes de una URL de stream:
 * los del cliente que LA CREÓ, no siempre los de VISIONOS. googlevideo
 * mete el cliente en la URL como `c=` (BitChord PlayerClient.forStreamUrl)
 * y compara los headers de quien descarga con los de quien creó la URL:
 * si no coinciden, estrangula la descarga o la rechaza con 403. Si la
 * URL no dice quién la creó, VISIONOS (el del resolve rápido). Lo usan
 * el probe (antes de darle la URL al reproductor) y el DataSource del
 * reproductor (PlayerManager), para cada URL de YouTube.
 */
fun streamClientHeaders(url: String): Map<String, String> {
    val client = Regex("[?&]c=([^&]+)").find(url)?.groupValues?.getOrNull(1)
        ?.uppercase() ?: return visionOsHeaders()
    return when {
        client.startsWith("VISIONOS") -> visionOsHeaders()
        client == "ANDROID_VR" -> mapOf(
            "User-Agent" to ANDROID_VR_USER_AGENT,
            "X-YouTube-Client-Name" to "28",
            "X-YouTube-Client-Version" to "1.65.10"
        )
        client.startsWith("ANDROID") -> mapOf("User-Agent" to ANDROID_USER_AGENT)
        client.startsWith("IOS") -> mapOf("User-Agent" to IOS_USER_AGENT)
        client.startsWith("TVHTML5") -> mapOf(
            "User-Agent" to TV_USER_AGENT,
            "Origin" to VISIONOS_ORIGIN,
            "Referer" to VISIONOS_REFERER
        )
        client.startsWith("WEB") || client == "MWEB" -> mapOf(
            "User-Agent" to WEB_USER_AGENT,
            "Origin" to VISIONOS_ORIGIN,
            "Referer" to VISIONOS_REFERER
        )
        else -> visionOsHeaders()
    }
}

private fun visionOsHeaders(): Map<String, String> = mapOf(
    "User-Agent" to VISIONOS_USER_AGENT,
    "Origin" to VISIONOS_ORIGIN,
    "Referer" to VISIONOS_REFERER
)

@Serializable
private data class YtDlpDumpDto(
    val id: String? = null,
    val title: String? = null,
    val uploader: String? = null,
    val channel: String? = null,
    val duration: Double? = null,
    val thumbnail: String? = null,
    @SerialName("webpage_url") val webpageUrl: String? = null,
    val url: String? = null,
    @SerialName("view_count") val viewCount: Long? = null,
    val formats: List<YtDlpFormatDto>? = null,
    val entries: List<YtDlpEntryDto>? = null
)

@Serializable
private data class YtDlpEntryDto(
    val id: String? = null,
    val title: String? = null,
    val uploader: String? = null,
    val channel: String? = null,
    val duration: Double? = null,
    val thumbnail: String? = null,
    val thumbnails: List<YtDlpThumbnailDto>? = null,
    @SerialName("webpage_url") val webpageUrl: String? = null,
    val url: String? = null,
    @SerialName("view_count") val viewCount: Long? = null
)

@Serializable
private data class YtDlpThumbnailDto(
    val url: String? = null,
    val width: Int? = null,
    val height: Int? = null
)

@Serializable
private data class YtDlpFormatDto(
    @SerialName("format_id") val formatId: String? = null,
    val ext: String? = null,
    val height: Int? = null,
    val width: Int? = null,
    val fps: Double? = null,
    val vcodec: String? = null,
    val acodec: String? = null,
    val abr: Double? = null,
    val filesize: Long? = null,
    @SerialName("filesize_approx") val filesizeApprox: Long? = null
)

data class DownloadedFileResult(
    val uri: Uri?,
    val absolutePath: String?,
    val fileSizeBytes: Long,
    val fileName: String,
    // Aviso visible si la carpeta elegida no estaba disponible y se
    // guardó en la predeterminada (5.4). Null = guardado normal.
    val warning: String? = null
)

class YoutubeDlRepository(
    private val context: Context,
    private val preferencesRepository: UserPreferencesRepository
) {

    private val json = Json {
        ignoreUnknownKeys = true
        isLenient = true
        coerceInputValues = true
    }

    private val youtubeUrlRegex = Regex(
        """https?://(?:www\.|m\.|music\.)?(?:youtube\.com/(?:watch\?[^\s]*v=[\w-]+[^\s]*|shorts/[\w-]+[^\s]*|live/[\w-]+[^\s]*|playlist\?[^\s]*)|youtu\.be/[\w-]+[^\s]*)""",
        RegexOption.IGNORE_CASE
    )

    // Caché de detalles del video (LRU, 10 entradas): re-compartir el mismo
    // enlace no vuelve a llamar a yt-dlp.
    private val detailsCache = object : LinkedHashMap<String, MediaItem>(10, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, MediaItem>): Boolean =
            size > 10
    }

    // Una sección del inicio: título + canciones reales de esa búsqueda.
    // Si la búsqueda falla o viene vacía, la sección simplemente no se muestra.
    // source es la página de donde salió (FEmusic_home / FEmusic_charts):
    // el pull-to-refresh reemplaza solo las de esa página, sin duplicar.
    // isList es true cuando el servidor la mandó como estantería de
    // LISTA (musicShelfRenderer: "Listen again", "Quick picks") o es la
    // primera estantería y se llama "Recents" — en Home de BitChord
    // esas van como lista de filas compactas en pager, no como tarjetas.
    data class HomeSection(
        val title: String,
        val items: List<MediaItem>,
        val source: String = "",
        val isList: Boolean = false
    )

    // Caché corta de URLs de stream (TTL 10 min, LRU 32): las URLs de
    // googlevideo caducan, pero resolver una tarda varios segundos.
    // 32 porque el prefetch de la cola resuelve hasta 15 canciones + la
    // actual: con 10 las primeras se expulsaban antes de usarse.
    private data class CachedStream(val url: String, val resolvedAtMs: Long)

    private val streamCache = object : LinkedHashMap<String, CachedStream>(32, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, CachedStream>): Boolean =
            size > 32
    }

    private val streamCacheTtlMs = 10L * 60L * 1000L

    // Resolve COALESCIDO (BitChord StreamResolver.coalescedResolve): una
    // sola resolución en vuelo por videoId, aunque varios lo pidan a la
    // vez (el prefetch y el tap del usuario, o dos taps seguidos). El
    // segundo que llega espera al primero en vez de arrancar otro walk.
    // El Deferred cuelga de resolveScope (no del llamador): si quien
    // llamó cancela su espera, el walk sigue para el otro que espera.
    private val resolveScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val inFlightResolves = ConcurrentHashMap<String, Deferred<Result<String>>>()

    // 5.3 (descargas rápidas): registro del camino nativo para poder
    // cancelar de verdad. La descarga HTTP directa y el proceso
    // ffmpeg no pasan por YoutubeDL.destroyProcessById, así que
    // cancelDownload desconecta las conexiones vivas, mata el ffmpeg
    // y marca el id: los bucles de lectura revisan la marca y cortan
    // con InterruptedException (DownloadManager lo pinta CANCELLED).
    private val cancelledDownloads: MutableSet<String> =
        ConcurrentHashMap.newKeySet()
    private val activeNativeConnections =
        ConcurrentHashMap<String, MutableSet<HttpURLConnection>>()
    private val activeFfmpegProcesses = ConcurrentHashMap<String, Process>()

    // Binario ffmpeg ya localizado (ver findFfmpegBinary): buscarlo
    // recorre el árbol de youtubedl-android, no se repite por canción.
    @Volatile
    private var cachedFfmpegBinary: File? = null

    // Memoria de "no reproducible" (BitChord StreamResolver.unplayable):
    // un video que ya falló no se vuelve a pedir en 10 min — ni por el
    // tap, ni por el prefetch, ni por el reintento del reproductor. Sin
    // esto, una canción con age gate o borrada se queda en "Cargando…"
    // pidiendo youtubei una y otra vez. 10 min es el mismo presupuesto
    // que el TTL de la caché de streams: si el usuario arregla la causa,
    // no tiene que reiniciar la app.
    private data class UnplayableVerdict(val reason: String, val atMs: Long)

    private val unplayable = ConcurrentHashMap<String, UnplayableVerdict>()
    private val unplayableTtlMs = 10L * 60L * 1000L

    private fun unplayableReason(cacheKey: String): String? {
        val verdict = unplayable[cacheKey] ?: return null
        if (System.currentTimeMillis() - verdict.atMs < unplayableTtlMs) return verdict.reason
        unplayable.remove(cacheKey)
        return null
    }

    private fun rememberUnplayable(cacheKey: String, reason: String) {
        if (unplayable.size > 32) unplayable.clear()
        unplayable[cacheKey] = UnplayableVerdict(reason, System.currentTimeMillis())
    }

    fun extractYoutubeUrl(rawText: String?): String? {
        if (rawText.isNullOrBlank()) return null
        val match = youtubeUrlRegex.find(rawText.trim())
        return match?.value?.trimEnd('.', ',', ';', ')', ']')
    }

    fun isYoutubeOrDirectUrl(input: String): Boolean {
        val trimmed = input.trim()
        return trimmed.startsWith("http://", ignoreCase = true) ||
            trimmed.startsWith("https://", ignoreCase = true) ||
            youtubeUrlRegex.containsMatchIn(trimmed)
    }

    suspend fun fetchVideoDetails(rawUrl: String): Result<MediaItem> = withContext(Dispatchers.IO) {
        runCatching {
            LiquidDropApp.awaitEngineReady()
            val cleanUrl = extractYoutubeUrl(rawUrl) ?: rawUrl.trim()
            val videoId = extractVideoId(cleanUrl)
            val cached = videoId?.let { synchronized(detailsCache) { detailsCache[it] } }
            if (cached != null) return@runCatching cached
            val request = YoutubeDLRequest(cleanUrl).apply {
                addOption("--dump-single-json")
                addOption("--no-playlist")
                addOption("--no-warnings")
                addOption("--skip-download")
                // Cliente android (sin bloqueo 403). Sin player_skip: en
                // algunos videos saltarse la página deja sin formatos y la
                // descarga falla con "Requested format is not available".
                addOption(
                    "--extractor-args",
                    "youtube:player_client=android"
                )
            }
            AppLog.logAction(context, "yt-dlp dump-json: $cleanUrl")
            val response = YoutubeDL.getInstance().execute(request)
            val dto = json.decodeFromString<YtDlpDumpDto>(response.out)
            val media = mapDumpToMediaItem(dto, cleanUrl)
            videoId?.let { synchronized(detailsCache) { detailsCache[it] = media } }
            media
        }.onFailure { AppLog.logAction(context, "yt-dlp dump-json FALLO: ${it.message}") }
    }

    private fun extractVideoId(url: String): String? {
        Regex("[?&]v=([\\w-]{6,})").find(url)?.let { return it.groupValues[1] }
        Regex("youtu\\.be/([\\w-]{6,})").find(url)?.let { return it.groupValues[1] }
        Regex("youtube\\.com/shorts/([\\w-]{6,})").find(url)?.let { return it.groupValues[1] }
        return null
    }

    suspend fun searchYouTube(query: String, limit: Int = 12): Result<List<MediaItem>> =
        withContext(Dispatchers.IO) {
            runCatching {
                LiquidDropApp.awaitEngineReady()
                val trimmed = query.trim()
                require(trimmed.isNotEmpty()) { "La búsqueda está vacía" }
                val searchTarget = "ytsearch$limit:$trimmed"
                val request = YoutubeDLRequest(searchTarget).apply {
                    addOption("--dump-single-json")
                    addOption("--flat-playlist")
                    addOption("--no-warnings")
                    addOption("--skip-download")
                }
                AppLog.logAction(context, "yt-dlp buscar: $trimmed (limit $limit)")
                val response = YoutubeDL.getInstance().execute(request)
                val dump = json.decodeFromString<YtDlpDumpDto>(response.out)
                parseEntries(dump)
            }.onFailure { AppLog.logAction(context, "yt-dlp buscar FALLO: ${it.message}") }
        }

    // Búsqueda en YouTube Music con TIPOS (v1.10): el endpoint
    // youtubei "search" (WEB_REMIX) devuelve los resultados como
    // musicResponsiveListItemRenderer sueltos, uno por
    // itemSectionRenderer, SIN estantes con título. El tipo viene en
    // el subtítulo: "Canción • Artista", "Video • Artista", "Álbum •
    // Artista • año", "Single • ...", "Artista • ...". Verificado
    // 2026-12-07 contra music.youtube.com en vivo (query "payaso de
    // rodeo": 28 secciones, subtítulos con el tipo). Con eso las
    // canciones van en tarjetas cuadradas, los videos en su propia
    // sección 16:9 y los álbumes/artistas abren su lista. Si falla,
    // el ViewModel cae a searchYouTube (yt-dlp, todo como canción).
    // 5.5: búsqueda por categorías con filtros reales de YouTube
    // Music. Los artistas salen SOLO del filtro de artistas y se
    // exige MUSIC_PAGE_TYPE_ARTIST: un canal/perfil cualquiera
    // (MUSIC_PAGE_TYPE_USER_CHANNEL) nunca entra como artista.
    // Canciones pide continuación hasta pasar de 25 (Dart pide 40).
    data class YtmSearchResult(
        val songs: List<MediaItem>,
        val videos: List<MediaItem>,
        val albums: List<MediaItem> = emptyList(),
        val playlists: List<MediaItem> = emptyList(),
        val artists: List<MediaItem> = emptyList()
    ) {
        val lists: List<MediaItem> get() = albums + playlists + artists
        val isEmpty: Boolean
            get() = songs.isEmpty() && videos.isEmpty() && albums.isEmpty() &&
                playlists.isEmpty() && artists.isEmpty()
    }

    suspend fun searchYtmusic(
        query: String,
        limit: Int = 40,
        params: String? = null
    ): Result<YtmSearchResult> =
        withContext(Dispatchers.IO) {
            runCatching {
                if (params != null) {
                    val forcedKind = when (params) {
                        YTMUSIC_SONGS_SEARCH_PARAMS -> "song"
                        YTMUSIC_VIDEOS_SEARCH_PARAMS -> "video"
                        YTMUSIC_ALBUMS_SEARCH_PARAMS -> "album"
                        YTMUSIC_PLAYLISTS_SEARCH_PARAMS -> "playlist"
                        YTMUSIC_ARTIST_SEARCH_PARAMS -> "artist"
                        else -> null
                    }
                    val items = fetchSearchCategory(
                        query, params, forcedKind, maxOf(limit, 20)
                    )
                    return@runCatching when (forcedKind) {
                        "video" -> YtmSearchResult(emptyList(), items)
                        "album" -> YtmSearchResult(
                            emptyList(), emptyList(), albums = items
                        )
                        "playlist" -> YtmSearchResult(
                            emptyList(), emptyList(), playlists = items
                        )
                        "artist" -> YtmSearchResult(
                            emptyList(), emptyList(), artists = items
                        )
                        else -> YtmSearchResult(items, emptyList())
                    }
                }

                val songLimit = limit.coerceIn(1, 60)
                val result = coroutineScope {
                    val songs = async {
                        runCatching {
                            fetchSearchCategory(
                                query,
                                YTMUSIC_SONGS_SEARCH_PARAMS,
                                "song",
                                songLimit
                            )
                        }.getOrDefault(emptyList())
                    }
                    val videos = async {
                        runCatching {
                            fetchSearchCategory(
                                query,
                                YTMUSIC_VIDEOS_SEARCH_PARAMS,
                                "video",
                                20
                            )
                        }.getOrDefault(emptyList())
                    }
                    val albums = async {
                        runCatching {
                            fetchSearchCategory(
                                query,
                                YTMUSIC_ALBUMS_SEARCH_PARAMS,
                                "album",
                                20
                            )
                        }.getOrDefault(emptyList())
                    }
                    val playlists = async {
                        runCatching {
                            fetchSearchCategory(
                                query,
                                YTMUSIC_PLAYLISTS_SEARCH_PARAMS,
                                "playlist",
                                20
                            )
                        }.getOrDefault(emptyList())
                    }
                    val artists = async {
                        runCatching {
                            fetchSearchCategory(
                                query,
                                YTMUSIC_ARTIST_SEARCH_PARAMS,
                                "artist",
                                20
                            )
                        }.getOrDefault(emptyList())
                    }
                    YtmSearchResult(
                        songs = songs.await(),
                        videos = videos.await(),
                        albums = albums.await(),
                        playlists = playlists.await(),
                        artists = artists.await()
                    )
                }
                if (result.isEmpty) error("sin resultados de YouTube Music")
                AppLog.logAction(
                    context,
                    "ytmusic buscar: $query -> ${result.songs.size} canciones, " +
                        "${result.videos.size} videos, ${result.albums.size} álbumes, " +
                        "${result.playlists.size} playlists, " +
                        "${result.artists.size} artistas"
                )
                result
            }.onFailure {
                AppLog.logAction(context, "ytmusic buscar FALLO: ${it.message}")
            }
        }

    // Una categoría filtrada, siguiendo la continuación hasta el
    // límite. La primera página de canciones trae ~20: sin
    // continuación no se pasa de 25, como pide la 5.5.
    private fun fetchSearchCategory(
        query: String,
        params: String,
        forcedKind: String?,
        limit: Int
    ): List<MediaItem> {
        val out = mutableListOf<MediaItem>()
        val seen = HashSet<String>()
        var continuation: String? = null
        var pages = 0
        while (out.size < limit && pages < 5) {
            val root = ytmusicSearchJson(query, params, continuation)
            val wrappers = mutableListOf<JSONObject>()
            collectSearchWrappers(root, wrappers)
            for (wrapper in wrappers) {
                val item = parseYtmusicItem(wrapper, forcedKind) ?: continue
                val accepted = when (forcedKind) {
                    "song" -> item.browseId == null && item.kind == "song"
                    "video" -> item.browseId == null && item.kind == "video"
                    "album" -> item.kind in setOf("album", "single", "ep")
                    "playlist" -> item.kind == "playlist"
                    // Solo artista registrado: pageType exacto.
                    "artist" -> item.kind == "artist" &&
                        item.pageType == "MUSIC_PAGE_TYPE_ARTIST"
                    else -> true
                }
                if (!accepted) continue
                val key = item.kind + ":" + (item.browseId ?: item.id)
                if (seen.add(key)) out += item
                if (out.size >= limit) break
            }
            pages++
            val next = findContinuationToken(root)
            if (next.isNullOrBlank() || next == continuation) break
            continuation = next
        }
        return out.take(limit)
    }

    private fun collectSearchWrappers(node: Any?, out: MutableList<JSONObject>) {
        when (node) {
            is JSONObject -> {
                if (node.optJSONObject("musicResponsiveListItemRenderer") != null) {
                    out += node
                    return
                }
                val keys = node.keys()
                while (keys.hasNext()) {
                    collectSearchWrappers(node.opt(keys.next()), out)
                }
            }
            is JSONArray -> {
                for (i in 0 until node.length()) {
                    collectSearchWrappers(node.opt(i), out)
                }
            }
        }
    }

    private fun findContinuationToken(node: Any?): String? {
        when (node) {
            is JSONObject -> {
                node.optJSONObject("continuationCommand")
                    ?.optString("token")?.takeIf { it.isNotBlank() }
                    ?.let { return it }
                node.optJSONObject("nextContinuationData")
                    ?.optString("continuation")?.takeIf { it.isNotBlank() }
                    ?.let { return it }
                val keys = node.keys()
                while (keys.hasNext()) {
                    findContinuationToken(node.opt(keys.next()))?.let { return it }
                }
            }
            is JSONArray -> {
                for (i in 0 until node.length()) {
                    findContinuationToken(node.opt(i))?.let { return it }
                }
            }
        }
        return null
    }

    // Sugerencias en vivo mientras se escribe en Buscar
    // (music/get_search_suggestions, WEB_REMIX, verificado
    // 2026-12-15): devuelve las consultas sugeridas reales.
    // Con cuenta salen personalizadas; si la sesión muere,
    // reintenta anónimo. Vacío si no contesta: nunca bloquea.
    suspend fun fetchSearchSuggestions(query: String): List<String> =
        withContext(Dispatchers.IO) {
            runCatching {
                if (query.isBlank()) return@runCatching emptyList()
                val root = searchSuggestionsJson(query, useAuth = true)
                val out = mutableListOf<String>()
                collectSuggestions(root, out)
                out.distinct().take(8)
            }.getOrDefault(emptyList())
        }

    private fun collectSuggestions(node: Any?, out: MutableList<String>) {
        when (node) {
            is JSONObject -> {
                node.optJSONObject("searchSuggestionRenderer")
                    ?.optJSONObject("navigationEndpoint")
                    ?.optJSONObject("searchEndpoint")
                    ?.optString("query")
                    ?.takeIf { it.isNotBlank() }
                    ?.let { out += it }
                val keys = node.keys()
                while (keys.hasNext()) {
                    collectSuggestions(node.opt(keys.next()), out)
                }
            }
            is JSONArray -> {
                for (i in 0 until node.length()) {
                    collectSuggestions(node.opt(i), out)
                }
            }
        }
    }

    private fun searchSuggestionsJson(
        query: String,
        useAuth: Boolean
    ): JSONObject {
        val url = URL(
            "https://music.youtube.com/youtubei/v1/music/get_search_suggestions" +
                "?key=AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
        )
        val bodyObj = JSONObject().apply {
            put("context", JSONObject().apply {
                put("client", JSONObject().apply {
                    put("clientName", "WEB_REMIX")
                    put("clientVersion", "1.20240122.01.00")
                    put("hl", "es")
                    put("gl", "MX")
                })
            })
            put("input", query)
        }
        val connection = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 8000
            readTimeout = 8000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty(
                "User-Agent",
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                    "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"
            )
            setRequestProperty("Origin", "https://music.youtube.com")
            setRequestProperty("Referer", "https://music.youtube.com/")
            if (useAuth) YouTubeSession.applyAuth(context, this)
        }
        try {
            connection.outputStream.use {
                it.write(bodyObj.toString().toByteArray(Charsets.UTF_8))
            }
            if (connection.responseCode != HttpURLConnection.HTTP_OK) {
                if (useAuth && YouTubeSession.isConnected(context)) {
                    return searchSuggestionsJson(query, useAuth = false)
                }
                error("HTTP ${connection.responseCode}")
            }
            val text = connection.inputStream.bufferedReader(Charsets.UTF_8)
                .use { it.readText() }
            return JSONObject(text)
        } finally {
            connection.disconnect()
        }
    }

    private fun ytmusicSearchJson(
        query: String,
        params: String?,
        continuation: String?,
        useAuth: Boolean = true
    ): JSONObject {
        val url = URL(
            "https://music.youtube.com/youtubei/v1/search" +
                "?key=AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
        )
        val bodyObj = JSONObject().apply {
            put("context", JSONObject().apply {
                put("client", JSONObject().apply {
                    put("clientName", "WEB_REMIX")
                    put("clientVersion", "1.20240122.01.00")
                    put("hl", "es")
                    put("gl", "MX")
                })
            })
            if (continuation.isNullOrBlank()) {
                put("query", query)
                if (params != null) put("params", params)
            } else {
                put("continuation", continuation)
            }
        }
        val connection = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 15000
            readTimeout = 15000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty(
                "User-Agent",
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                    "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"
            )
            setRequestProperty("Origin", "https://music.youtube.com")
            setRequestProperty("Referer", "https://music.youtube.com/")
            // Conexiones: con cuenta, Inicio/buscar/recomendaciones
            // salen personalizados; sin cuenta, anónimo como antes.
            // Si la sesión está muerta, el llamador reintenta anónimo
            // (useAuth=false): la cuenta nunca tumba la música.
            if (useAuth) YouTubeSession.applyAuth(context, this)
        }
        try {
            connection.outputStream.use {
                it.write(bodyObj.toString().toByteArray(Charsets.UTF_8))
            }
            if (connection.responseCode != HttpURLConnection.HTTP_OK) {
                if (useAuth && YouTubeSession.isConnected(context)) {
                    return ytmusicSearchJson(query, params, continuation, useAuth = false)
                }
                error("HTTP ${connection.responseCode}")
            }
            val text = connection.inputStream.bufferedReader(Charsets.UTF_8)
                .use { it.readText() }
            return JSONObject(text)
        } finally {
            connection.disconnect()
        }
    }

    // Una página de secciones del inicio de music.youtube.com con la
    // API interna de YouTube Music (youtubei, cliente WEB_REMIX): home
    // (FEmusic_home) o charts (FEmusic_charts). Sin login, sin yt-dlp
    // (que no puede con esa página: el home da "Unsupported URL"). El
    // ViewModel pide las dos páginas en paralelo y muestra cada una en
    // cuanto llega; la que falle simplemente no aporta nada.
    suspend fun fetchYtmusicPage(browseId: String): Result<List<HomeSection>> =
        withContext(Dispatchers.IO) {
            runCatching {
                val root = ytmusicBrowseJson(browseId, null)
                    ?: error("Sin respuesta de YouTube Music ($browseId)")
                val parsed = parseYtmusicSections(root)
                    .map { it.copy(source = browseId) }
                AppLog.logAction(
                    context,
                    "ytmusic home: $browseId -> ${parsed.size} secciones, " +
                        "${parsed.sumOf { it.items.size }} items"
                )
                parsed
            }.onFailure {
                AppLog.logAction(context, "ytmusic home FALLO ($browseId): ${it.message}")
                throw it
            }
        }

    // 1.0.9+99 Radio como BitChord (mecanismo verificado en su
    // repo público, código propio): los mixes salen de la página
    // firmada "Mixed for you" de YouTube Music
    // (browse FEmusic_mixed_for_you con la sesión de la cuenta),
    // parseando en profundidad las tarjetas musicTwoRowItemRenderer.
    // La página se lee dos veces: en español para mostrar y en
    // inglés para clasificar (el tipo de mix solo lo dice el
    // título y YouTube lo traduce), emparejando por browseId.
    // Sin sesión (o si la página firmada viene vacía), mixes
    // recomendados reales de FEmusic_home/charts: colecciones
    // cuyo título/ID es de mix. Nada inventado.
    data class RadioMix(val item: MediaItem, val englishTitle: String)

    suspend fun fetchRadioMixes(): Result<List<RadioMix>> =
        withContext(Dispatchers.IO) {
            // 1.0.9+101: timeout duro. Sin él, es+en en serie y el
            // respaldo home+charts podían dejar Radio (y el arranque
            // restaurado en Radio) en spinner casi infinito.
            runCatching { withTimeout(18_000L) { fetchRadioMixesInner() } }
                .onFailure {
                    AppLog.logAction(context, "radio mixes FALLO: ${it.message}")
                    throw it
                }
        }

    private suspend fun fetchRadioMixesInner(): List<RadioMix> {
        // El resultado del bloque es el retorno de la función: sin
        // `return` Kotlin marca Missing return statement (CI #290).
        return run {
                if (YouTubeSession.isConnected(context)) {
                    // Español e inglés EN PARALELO (antes en serie:
                    // dos browse seguidos al abrir Radio/arrancar).
                    val (shown, english) = coroutineScope {
                        val shownDeferred = async {
                            ytmusicBrowseJson("FEmusic_mixed_for_you", null)
                                ?.let { collectTwoRowCollections(it) }.orEmpty()
                        }
                        val englishDeferred = async {
                            runCatching {
                                ytmusicBrowseJson(
                                    "FEmusic_mixed_for_you", null, language = "en"
                                )?.let { collectTwoRowCollections(it) }.orEmpty()
                            }.getOrDefault(emptyList())
                        }
                        shownDeferred.await() to englishDeferred.await()
                    }
                    if (shown.isNotEmpty()) {
                        val englishTitles = english.associate {
                            (it.browseId ?: it.title) to it.title
                        }
                        AppLog.logAction(
                            context,
                            "radio mixes: cuenta -> ${shown.size} mixes"
                        )
                        return shown.map { item ->
                            RadioMix(
                                item,
                                englishTitles[item.browseId ?: item.title]
                                    ?: item.title
                            )
                        }
                    }
                    AppLog.logAction(
                        context,
                        "radio mixes: página de cuenta vacía, recomendados"
                    )
                }
                // Sin sesión: mixes recomendados reales del home/charts.
                val sections = coroutineScope {
                    listOf("FEmusic_home", "FEmusic_charts")
                        .map { async { fetchYtmusicPage(it).getOrNull().orEmpty() } }
                        .awaitAll().flatten()
                }
                val seen = HashSet<String>()
                val mixes = mutableListOf<RadioMix>()
                for (section in sections) {
                    for (item in section.items) {
                        val browseId = item.browseId ?: continue
                        val text = "${section.title} ${item.title} " +
                            "${item.channel} ${item.subtitle.orEmpty()}"
                            .lowercase()
                        val isMix = "mix" in text || "radio" in text ||
                            browseId.startsWith("VL") &&
                            ("RD" in browseId || "mix" in text)
                        if (!isMix || !seen.add(browseId)) continue
                        mixes += RadioMix(item, item.title)
                    }
                }
                AppLog.logAction(
                    context, "radio mixes: recomendados -> ${mixes.size}"
                )
                if (mixes.isEmpty()) {
                    error("YouTube Music no devolvió mixes de radio")
                }
                mixes
            }
    }

    // 1.0.9+101: canciones de UN mix, UNA sola página (máx. 50),
    // sin continuaciones. Antes tocar un mix lo abría con
    // fetchCollectionPage: hasta 12 continuaciones / 1000 pistas
    // en serie, y un mix es una cola sin fin, así que la app se
    // lagueaba y el mix nunca abría. La cola sigue con el relleno
    // infinito de la +98 al acabarse estas 50.
    suspend fun fetchRadioMixTracks(seed: MediaItem): Result<List<MediaItem>> =
        withContext(Dispatchers.IO) {
            runCatching {
                withTimeout(12_000L) {
                    val browseId = seed.browseId?.takeIf { it.isNotBlank() }
                        ?: error("El mix no trae browseId")
                    val started = System.currentTimeMillis()
                    val root = ytmusicBrowseJson(browseId, seed.browseParams)
                        ?: error("Sin respuesta de YouTube Music")
                    var tracks = collectionTracksFrom(root).first
                    if (tracks.isEmpty()) {
                        val collected = mutableListOf<MediaItem>()
                        collectYtmusicSongs(root, collected, HashSet())
                        tracks = collected
                    }
                    val out = fillCollectionTracks(tracks.take(50), seed)
                    AppLog.logAction(
                        context,
                        "radio mix: $browseId -> ${out.size} canciones " +
                            "(${System.currentTimeMillis() - started}ms)"
                    )
                    if (out.isEmpty()) {
                        error("YouTube Music no devolvió canciones del mix")
                    }
                    out
                }
            }.onFailure {
                AppLog.logAction(context, "radio mix FALLO: ${it.message}")
                throw it
            }
        }

    // 1.0.9+102: página del mix como BitChord. Tocar el mix abre
    // su página tipo lista (portada, artistas, conteo/duración
    // reales y canciones), no reproduce a ciegas. UNA sola página
    // del servidor (encabezado + primera estantería, máx. 100),
    // sin continuaciones: carga rápida y la cola sigue con el
    // relleno infinito al reproducir.
    suspend fun fetchRadioMixPage(seed: MediaItem): Result<CollectionPage> =
        withContext(Dispatchers.IO) {
            runCatching {
                withTimeout(12_000L) {
                    val browseId = seed.browseId?.takeIf { it.isNotBlank() }
                        ?: error("El mix no trae browseId")
                    val started = System.currentTimeMillis()
                    val root = ytmusicBrowseJson(browseId, seed.browseParams)
                        ?: error("Sin respuesta de YouTube Music")
                    val header = browseHeaderRenderer(
                        root,
                        listOf(
                            "musicResponsiveHeaderRenderer",
                            "musicDetailHeaderRenderer",
                            "musicImmersiveHeaderRenderer",
                            "musicVisualHeaderRenderer"
                        )
                    )
                    val item = collectionItemFromHeader(seed, browseId, header)
                    var tracks = collectionTracksFrom(root).first
                    if (tracks.isEmpty()) {
                        val collected = mutableListOf<MediaItem>()
                        collectYtmusicSongs(root, collected, HashSet())
                        tracks = collected
                    }
                    val out = fillCollectionTracks(tracks.take(100), item)
                    if (out.isEmpty()) {
                        error("YouTube Music no devolvió canciones del mix")
                    }
                    // Conteo/duración reales del encabezado: el
                    // segundo subtítulo («500 canciones • 26 horas,
                    // 9 minutos») o la parte del subtítulo que los
                    // trae. Sin inventar: si no viene, null y Dart
                    // calcula desde lo cargado.
                    val second = runsText(
                        header?.optJSONObject("secondSubtitle")
                    ).trim()
                    val subtitle = runsText(
                        header?.optJSONObject("subtitle")
                    ).trim()
                    val meta = listOf(second, subtitle).firstOrNull {
                        it.contains("cancion", true) ||
                            it.contains("song", true) ||
                            it.contains("pista", true) ||
                            it.contains("track", true)
                    }?.takeIf { it.isNotBlank() }
                    AppLog.logAction(
                        context,
                        "radio mix pagina: $browseId -> ${out.size} " +
                            "canciones (${System.currentTimeMillis() - started}ms)"
                    )
                    CollectionPage(
                        item = item,
                        tracks = out,
                        description = headerDescription(header)
                            .ifBlank { null },
                        metaText = meta
                    )
                }
            }.onFailure {
                AppLog.logAction(
                    context, "radio mix pagina FALLO: ${it.message}"
                )
                throw it
            }
        }

    // Tarjetas de colección (musicTwoRowItemRenderer con browseId)
    // en cualquier profundidad del JSON, sin duplicados: la página
    // Mixed for you es una lista plana de esas tarjetas.
    private fun collectTwoRowCollections(root: JSONObject): List<MediaItem> {
        val out = mutableListOf<MediaItem>()
        val seen = HashSet<String>()
        fun walk(node: Any?) {
            when (node) {
                is JSONObject -> {
                    if (node.has("musicTwoRowItemRenderer")) {
                        parseYtmusicItem(node)?.let { item ->
                            val key = item.browseId
                            if (key != null && seen.add(key)) out += item
                        }
                    }
                    val keys = node.keys()
                    while (keys.hasNext()) walk(node.opt(keys.next()))
                }
                is JSONArray -> for (i in 0 until node.length()) {
                    walk(node.opt(i))
                }
            }
        }
        walk(root)
        return out
    }

    // Recomendaciones ("A continuación") de YouTube Music para un video:
    // el endpoint youtubei "next" con la radio automática RDAMVM<videoId>
    // devuelve la cola que YouTube pondría después. Verificado 2026-12-06:
    // music.youtube.com + WEB_REMIX + playlistId RDAMVM<id> da ~50 canciones
    // (sin playlistId da 0). Es lo que hace que "siguiente" funcione
    // cuando la canción se tocó sola, sin lista ni playlist detrás: sin
    // esto la cola tiene una sola canción y el botón no hace nada. Las canciones
    // vienen con título, artista, miniatura y duración; la URL de stream
    // se resuelve después, con el mismo prefetch de siempre.
    suspend fun fetchRecommendations(videoId: String, limit: Int = 10): List<MediaItem> =
        withContext(Dispatchers.IO) {
            runCatching {
                val url = URL(
                    "https://music.youtube.com/youtubei/v1/next" +
                        "?key=AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
                )
                val body = "{\"context\":{\"client\":{\"clientName\":\"WEB_REMIX\"," +
                    "\"clientVersion\":\"1.20240122.01.00\",\"hl\":\"es\",\"gl\":\"MX\"}}," +
                    "\"videoId\":\"$videoId\",\"playlistId\":\"RDAMVM$videoId\"}"
                val connection = (url.openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 15000
                    readTimeout = 15000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json")
                    setRequestProperty(
                        "User-Agent",
                        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                            "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"
                    )
                    setRequestProperty("Origin", "https://music.youtube.com")
                    setRequestProperty("Referer", "https://music.youtube.com/")
                }
                // (v1.11.0) El body SÍ hay que escribirlo: sin esto el
                // POST sale vacío y el servidor contesta HTTP 411, así
                // que el radio venía devolviendo vacío siempre (el
                // respaldo de la cola caía directo al contexto).
                connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
                try {
                    if (connection.responseCode != HttpURLConnection.HTTP_OK) {
                        AppLog.logAction(
                            context,
                            "ytmusic recomendaciones FALLO: HTTP ${connection.responseCode}"
                        )
                        return@runCatching emptyList<MediaItem>()
                    }
                    val text = connection.inputStream.bufferedReader(Charsets.UTF_8)
                        .use { it.readText() }
                    val root = JSONObject(text)
                    val panel = root.optJSONObject("contents")
                        ?.optJSONObject("singleColumnMusicWatchNextResultsRenderer")
                        ?.optJSONObject("tabbedRenderer")
                        ?.optJSONObject("watchNextTabbedResultsRenderer")
                        ?.optJSONArray("tabs")?.optJSONObject(0)
                        ?.optJSONObject("tabRenderer")
                        ?.optJSONObject("content")
                        ?.optJSONObject("musicQueueRenderer")
                        ?.optJSONObject("content")
                        ?.optJSONObject("playlistPanelRenderer")
                        ?.optJSONArray("contents") ?: return@runCatching emptyList<MediaItem>()
                    val out = mutableListOf<MediaItem>()
                    val seen = HashSet<String>()
                    for (i in 0 until panel.length()) {
                        if (out.size >= limit) break
                        val r = panel.optJSONObject(i)
                            ?.optJSONObject("playlistPanelVideoRenderer") ?: continue
                        val id = r.optString("videoId").takeIf { it.isNotBlank() }
                            ?: r.optJSONObject("navigationEndpoint")
                                ?.optJSONObject("watchEndpoint")
                                ?.optString("videoId")
                        if (id.isNullOrBlank() || id == videoId || !seen.add(id)) continue
                        val title = runsText(r.optJSONObject("title"))
                        if (title.isBlank()) continue
                        // El artista es el primer run de longBylineText
                        // ("Rick Astley • 1 M de visualizaciones • ...").
                        val artist = r.optJSONObject("longBylineText")
                            ?.optJSONArray("runs")?.optJSONObject(0)
                            ?.optString("text", "").orEmpty()
                            .ifBlank { r.optJSONObject("shortBylineText")?.let { runsText(it) }.orEmpty() }
                        val thumbs = r.optJSONObject("thumbnail")?.optJSONArray("thumbnails")
                        out += MediaItem(
                            id = id,
                            title = title,
                            channel = artist.ifBlank { "YouTube" },
                            durationSeconds = parseLengthText(
                                runsText(r.optJSONObject("lengthText"))
                            ),
                            thumbnailUrl = largestThumbnail(thumbs)
                                .ifBlank { "https://i.ytimg.com/vi/$id/hqdefault.jpg" },
                            webpageUrl = "https://music.youtube.com/watch?v=$id"
                        )
                    }
                    AppLog.logAction(
                        context,
                        "ytmusic recomendaciones: $videoId -> ${out.size} canciones"
                    )
                    out
                } finally {
                    connection.disconnect()
                }
            }.onFailure {
                AppLog.logAction(context, "ytmusic recomendaciones FALLO: ${it.message}")
            }.getOrDefault(emptyList())
        }

    // Autoplay REAL de YouTube Music ("A continuación") para un video,
    // en DOS pasos contra youtubei/v1/next (WEB_REMIX), verificado
    // 2026-12-07 contra la respuesta real (Alan Walker - Faded,
    // 60ItHLz5WEA):
    // 1) next SIN playlistId: la pestaña "A continuación" trae solo la
    //    canción actual + un automixPreviewVideoRenderer, cuyo
    //    watchPlaylistEndpoint trae el playlistId del mix automático
    //    (RDAMVM<videoId>) y sus params. Si el panel ya trajera canciones
    //    directas (variante con contexto), esas son la cola real.
    // 2) next con ese playlistId (+ params): el panel trae la cola
    //    real del autoplay (~50 canciones, isInfinite=true, con
    //    continuación de radio) como playlistPanelVideoRenderer.
    // Si el paso 1 falla o no trae automix, cae en
    // fetchRecommendations (RDAMVM a ciegas, v1.10). El orden es el
    // del servidor (NO se baraja): es la cola "Up next" real de
    // YouTube. La tanda no se sigue por continuación: cuando se
    // acaba, el ViewModel pide el autoplay de la nueva canción actual.
    suspend fun fetchAutoplay(videoId: String, limit: Int = 15): List<MediaItem> =
        withContext(Dispatchers.IO) {
            runCatching {
                // Fase 3.2: timeout global 20 s al fetch. Sin él, 2
                // POSTs de 15 s + el fallback de recomendaciones
                // podían tardar hasta ~60 s antes de que empezara
                // siquiera a resolverse la siguiente canción; el tail
                // tiene respaldo (contexto de lista), así que un
                // fetch lento se corta y se devuelve vacío.
                withTimeout(20_000L) { fetchAutoplayInner(videoId, limit) }
            }.onFailure {
                if (it is TimeoutCancellationException) {
                    AppLog.logAction(
                        context, "ytmusic autoplay: timeout 20 s ($videoId)"
                    )
                } else {
                    AppLog.logAction(context, "ytmusic autoplay FALLO: ${it.message}")
                }
            }.getOrDefault(emptyList())
        }

    private suspend fun fetchAutoplayInner(videoId: String, limit: Int): List<MediaItem> {
        val started = System.currentTimeMillis()
        // Fase 3.2 (logs): una sola línea por fetch con su tiempo y
        // por qué camino salió (directo/automix/recomendaciones).
        // Antes solo el camino automix logueaba el tiempo.
        fun finish(items: List<MediaItem>, via: String): List<MediaItem> {
            val elapsed = System.currentTimeMillis() - started
            AppLog.logAction(
                context,
                "ytmusic autoplay: $videoId -> ${items.size} canciones " +
                    "(${elapsed}ms, $via)"
            )
            return items
        }
        val first = postYtmusicNext(videoId, playlistId = null, params = null)
            ?: return finish(fetchRecommendations(videoId, limit), "recomendaciones")
        val panel = upNextPanel(first) ?: return finish(
            fetchRecommendations(videoId, limit), "recomendaciones"
        )
        val direct = parsePlaylistPanelItems(panel, videoId, limit)
        if (direct.isNotEmpty()) return finish(direct, "directo")
        val automix = findAutomixEndpoint(panel)
            ?: return finish(fetchRecommendations(videoId, limit), "recomendaciones")
        val second = postYtmusicNext(videoId, automix.first, automix.second)
            ?: return finish(fetchRecommendations(videoId, limit), "recomendaciones")
        val autoplayPanel = upNextPanel(second)
            ?: return finish(fetchRecommendations(videoId, limit), "recomendaciones")
        val items = parsePlaylistPanelItems(autoplayPanel, videoId, limit)
        if (items.isNotEmpty()) {
            return finish(items, "automix")
        }
        return finish(fetchRecommendations(videoId, limit), "recomendaciones")
    }

    // POST youtubei/v1/next como WEB_REMIX. Sin playlistId trae la
    // pestaña "A continuación" del video (canción + preview del
    // automix); con playlistId (RDAMVM...) trae la cola del mix
    // automático. El body se escribe en el outputStream (sin eso el
    // POST sale vacío y el servidor contesta HTTP 411).
    private fun postYtmusicNext(
        videoId: String,
        playlistId: String?,
        params: String?,
        useAuth: Boolean = true
    ): JSONObject? {
        val url = URL(
            "https://music.youtube.com/youtubei/v1/next" +
                "?key=AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
        )
        val body = buildString {
            append("{\"context\":{\"client\":{\"clientName\":\"WEB_REMIX\",")
            append("\"clientVersion\":\"1.20240122.01.00\",\"hl\":\"es\",\"gl\":\"MX\"}},")
            append("\"videoId\":\"$videoId\"")
            if (!playlistId.isNullOrBlank()) append(",\"playlistId\":\"$playlistId\"")
            if (!params.isNullOrBlank()) append(",\"params\":\"$params\"")
            append("}")
        }
        val connection = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 15000
            readTimeout = 15000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty(
                "User-Agent",
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                    "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"
            )
            setRequestProperty("Origin", "https://music.youtube.com")
            setRequestProperty("Referer", "https://music.youtube.com/")
            // Conexiones: con cuenta, Inicio/buscar/recomendaciones
            // salen personalizados; sin cuenta, anónimo como antes.
            // Si la sesión está muerta, el llamador reintenta anónimo
            // (useAuth=false): la cuenta nunca tumba la música.
            if (useAuth) YouTubeSession.applyAuth(context, this)
        }
        try {
            connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            if (connection.responseCode != HttpURLConnection.HTTP_OK) {
                if (useAuth && YouTubeSession.isConnected(context)) {
                    return postYtmusicNext(videoId, playlistId, params, useAuth = false)
                }
                return null
            }
            val text = connection.inputStream.bufferedReader(Charsets.UTF_8)
                .use { it.readText() }
            return JSONObject(text)
        } finally {
            connection.disconnect()
        }
    }

    // Pestaña "A continuación" ("Up next" en inglés) de un next:
    // contents.singleColumnMusicWatchNextResultsRenderer.tabbedRenderer
    // .watchNextTabbedResultsRenderer.tabs[].tabRenderer.content
    // .musicQueueRenderer.content.playlistPanelRenderer.contents.
    // Se busca por título; si no hay título, la primera pestaña
    // con panel.
    private fun upNextPanel(root: JSONObject): JSONArray? {
        val tabs = root.optJSONObject("contents")
            ?.optJSONObject("singleColumnMusicWatchNextResultsRenderer")
            ?.optJSONObject("tabbedRenderer")
            ?.optJSONObject("watchNextTabbedResultsRenderer")
            ?.optJSONArray("tabs") ?: return null
        var first: JSONArray? = null
        for (i in 0 until tabs.length()) {
            val tab = tabs.optJSONObject(i)?.optJSONObject("tabRenderer") ?: continue
            val panel = tab.optJSONObject("content")
                ?.optJSONObject("musicQueueRenderer")
                ?.optJSONObject("content")
                ?.optJSONObject("playlistPanelRenderer")
                ?.optJSONArray("contents") ?: continue
            if (first == null) first = panel
            val title = tab.optString("title", "")
            if (title.equals("A continuación", ignoreCase = true) ||
                title.equals("Up next", ignoreCase = true)
            ) return panel
        }
        return first
    }

    // El preview del automix: contents[].automixPreviewVideoRenderer
    // .content.automixPlaylistVideoRenderer.navigationEndpoint
    // .watchPlaylistEndpoint { playlistId, params }. Devuelve el par
    // (playlistId, params) o null si no hay automix para este video.
    private fun findAutomixEndpoint(panel: JSONArray): Pair<String, String?>? {
        for (i in 0 until panel.length()) {
            val endpoint = panel.optJSONObject(i)
                ?.optJSONObject("automixPreviewVideoRenderer")
                ?.optJSONObject("content")
                ?.optJSONObject("automixPlaylistVideoRenderer")
                ?.optJSONObject("navigationEndpoint")
                ?.optJSONObject("watchPlaylistEndpoint") ?: continue
            val playlistId = endpoint.optString("playlistId")
                .takeIf { it.isNotBlank() } ?: continue
            return playlistId to endpoint.optString("params").takeIf { it.isNotBlank() }
        }
        return null
    }

    // Cancións de un playlistPanelRenderer.contents: cada
    // playlistPanelVideoRenderer trae videoId, título (runs),
    // artista (primer run de longBylineText, respaldo
    // shortBylineText), miniatura y duración (lengthText "3:33").
    // Mismo parseo que fetchRecommendations (v1.10).
    private fun parsePlaylistPanelItems(
        panel: JSONArray,
        videoId: String,
        limit: Int
    ): List<MediaItem> {
        val out = mutableListOf<MediaItem>()
        val seen = HashSet<String>()
        for (i in 0 until panel.length()) {
            if (out.size >= limit) break
            val r = panel.optJSONObject(i)
                ?.optJSONObject("playlistPanelVideoRenderer") ?: continue
            val id = r.optString("videoId").takeIf { it.isNotBlank() }
                ?: r.optJSONObject("navigationEndpoint")
                    ?.optJSONObject("watchEndpoint")
                    ?.optString("videoId")
            if (id.isNullOrBlank() || id == videoId || !seen.add(id)) continue
            val title = runsText(r.optJSONObject("title"))
            if (title.isBlank()) continue
            val artist = r.optJSONObject("longBylineText")
                ?.optJSONArray("runs")?.optJSONObject(0)
                ?.optString("text", "").orEmpty()
                .ifBlank { r.optJSONObject("shortBylineText")?.let { runsText(it) }.orEmpty() }
            val thumbs = r.optJSONObject("thumbnail")?.optJSONArray("thumbnails")
            out += MediaItem(
                id = id,
                title = title,
                channel = artist.ifBlank { "YouTube" },
                durationSeconds = parseLengthText(
                    runsText(r.optJSONObject("lengthText"))
                ),
                thumbnailUrl = largestThumbnail(thumbs)
                    .ifBlank { "https://i.ytimg.com/vi/$id/hqdefault.jpg" },
                webpageUrl = "https://music.youtube.com/watch?v=$id"
            )
        }
        return out
    }

    // "3:15" o "1:02:30" a segundos; lo que no se entienda es 0.
    private fun parseLengthText(text: String): Long {
        val parts = text.trim().split(":").mapNotNull { it.toLongOrNull() }
        if (parts.isEmpty()) return 0L
        var total = 0L
        for (part in parts) total = total * 60 + part
        return total
    }

    // Canciones de una playlist/álbum/artista de YouTube Music: segundo
    // POST browse con su browseId (+ params). Se recorre todo el JSON en
    // orden y se juntan las canciones reproducibles (videoId), sin duplicados.
    suspend fun fetchBrowseTracks(browseId: String, params: String?): Result<List<MediaItem>> =
        withContext(Dispatchers.IO) {
            runCatching {
                AppLog.logAction(context, "ytmusic browse lista: $browseId")
                val root = ytmusicBrowseJson(browseId, params)
                    ?: error("Sin respuesta de YouTube Music")
                val tracks = mutableListOf<MediaItem>()
                collectYtmusicSongs(root, tracks, HashSet())
                AppLog.logAction(context, "ytmusic browse lista: ${tracks.size} canciones")
                tracks
            }.onFailure {
                AppLog.logAction(context, "ytmusic browse lista FALLO: ${it.message}")
                throw it
            }
        }

    // ---- Playlists de la cuenta de YouTube (Biblioteca) ----
    // Con la sesión de Conexiones: traer las playlists de la
    // cuenta, crear nuevas EN la cuenta y agregar canciones. Sin
    // cuenta, error con motivo real (nunca lista vacía fingida).

    private fun ytmusicPostAuth(endpoint: String, body: JSONObject): JSONObject {
        if (!YouTubeSession.isConnected(context)) {
            error("Conecta tu cuenta de YouTube en Ajustes > Conexiones")
        }
        val url = URL(
            "https://music.youtube.com/youtubei/v1/$endpoint" +
                "?key=AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8&prettyPrint=false"
        )
        body.put("context", JSONObject().apply {
            put("client", JSONObject().apply {
                put("clientName", "WEB_REMIX")
                put("clientVersion", "1.20240122.01.00")
                put("hl", "es")
                put("gl", "MX")
            })
        })
        val connection = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 15000
            readTimeout = 20000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty(
                "User-Agent",
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                    "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"
            )
            setRequestProperty("Origin", "https://music.youtube.com")
            setRequestProperty("Referer", "https://music.youtube.com/")
            YouTubeSession.applyAuth(context, this)
        }
        try {
            connection.outputStream.use {
                it.write(body.toString().toByteArray(Charsets.UTF_8))
            }
            val code = connection.responseCode
            val stream = if (code == HttpURLConnection.HTTP_OK) {
                connection.inputStream
            } else {
                connection.errorStream
            }
            val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }
                .orEmpty()
            if (code != HttpURLConnection.HTTP_OK) {
                error("YouTube respondió HTTP $code en $endpoint")
            }
            return if (text.isBlank()) JSONObject() else JSONObject(text)
        } finally {
            connection.disconnect()
        }
    }

    private fun collectAccountPlaylists(
        node: Any?,
        out: MutableList<MediaItem>,
        seen: HashSet<String>
    ) {
        when (node) {
            is JSONObject -> {
                parseYtmusicItem(node)?.let { item ->
                    val browse = item.browseId.orEmpty()
                    val playlistId = browse.removePrefix("VL")
                    if ((item.kind == "playlist" ||
                            browse.startsWith("VLPL") ||
                            browse.startsWith("PL")) &&
                        playlistId.isNotBlank() && seen.add(playlistId)
                    ) {
                        out += item.copy(
                            id = playlistId,
                            browseId = "VL$playlistId",
                            kind = "playlist"
                        )
                    }
                }
                val keys = node.keys()
                while (keys.hasNext()) {
                    collectAccountPlaylists(node.opt(keys.next()), out, seen)
                }
            }
            is JSONArray -> {
                for (i in 0 until node.length()) {
                    collectAccountPlaylists(node.opt(i), out, seen)
                }
            }
        }
    }

    suspend fun fetchAccountPlaylists(): Result<List<MediaItem>> =
        withContext(Dispatchers.IO) {
            runCatching {
                if (!YouTubeSession.isConnected(context)) {
                    error("Conecta tu cuenta de YouTube en Ajustes > Conexiones")
                }
                val out = mutableListOf<MediaItem>()
                val seen = HashSet<String>()
                for (browseId in listOf(
                    "FEmusic_liked_playlists",
                    "FEmusic_library_landing"
                )) {
                    val root = ytmusicBrowseJson(browseId, null)
                    if (root != null) collectAccountPlaylists(root, out, seen)
                    if (out.isNotEmpty() && browseId == "FEmusic_liked_playlists") {
                        break
                    }
                }
                AppLog.logAction(
                    context,
                    "playlists cuenta: ${out.size} de YouTube"
                )
                out
            }.onFailure {
                AppLog.logAction(
                    context,
                    "playlists cuenta FALLO: ${it.message}"
                )
                throw it
            }
        }

    private fun findPlaylistId(node: Any?): String? {
        when (node) {
            is JSONObject -> {
                val direct = node.optString("playlistId")
                if (direct.isNotBlank()) return direct
                val keys = node.keys()
                while (keys.hasNext()) {
                    findPlaylistId(node.opt(keys.next()))?.let { return it }
                }
            }
            is JSONArray -> {
                for (i in 0 until node.length()) {
                    findPlaylistId(node.opt(i))?.let { return it }
                }
            }
        }
        return null
    }

    suspend fun createAccountPlaylist(
        title: String,
        videoIds: List<String>
    ): Result<MediaItem> = withContext(Dispatchers.IO) {
        runCatching {
            val body = JSONObject().apply {
                put("title", title)
                put("privacyStatus", "PRIVATE")
                if (videoIds.isNotEmpty()) {
                    put("videoIds", JSONArray(videoIds))
                }
            }
            val root = ytmusicPostAuth("playlist/create", body)
            val playlistId = findPlaylistId(root)
                ?: error("YouTube no devolvió el id de la playlist")
            AppLog.logAction(
                context,
                "playlists cuenta: creada $title ($playlistId) con ${videoIds.size} canciones"
            )
            MediaItem(
                id = playlistId,
                title = title,
                channel = "YouTube",
                durationSeconds = 0L,
                thumbnailUrl = "",
                webpageUrl = "",
                browseId = "VL$playlistId",
                kind = "playlist"
            )
        }.onFailure {
            AppLog.logAction(
                context,
                "playlists cuenta crear FALLO: ${it.message}"
            )
            throw it
        }
    }

    suspend fun addToAccountPlaylist(
        playlistId: String,
        videoIds: List<String>
    ): Result<Unit> = withContext(Dispatchers.IO) {
        runCatching {
            val cleanId = playlistId.removePrefix("VL")
            val actions = JSONArray()
            for (videoId in videoIds) {
                actions.put(JSONObject().apply {
                    put("action", "ACTION_ADD_VIDEO")
                    put("addedVideoId", videoId)
                })
            }
            val body = JSONObject().apply {
                put("playlistId", cleanId)
                put("actions", actions)
            }
            ytmusicPostAuth("browse/edit_playlist", body)
            AppLog.logAction(
                context,
                "playlists cuenta: +${videoIds.size} canciones a $cleanId"
            )
            Unit
        }.onFailure {
            AppLog.logAction(
                context,
                "playlists cuenta agregar FALLO: ${it.message}"
            )
            throw it
        }
    }

    // ---- 5.5: colección (álbum/single/EP/playlist) y artista ----

    // Listas de secciones de un browse, en orden: singleColumn
    // (artista/home), twoColumn (álbum/playlist: las pistas van en
    // secondaryContents) y la continuación de sectionList. Sin esto
    // el álbum abría vacío porque sus pistas no viven donde las del
    // artista.
    private fun browseSectionContents(root: JSONObject): List<JSONArray> {
        val out = mutableListOf<JSONArray>()
        fun addSectionList(node: JSONObject?) {
            node?.optJSONObject("sectionListRenderer")
                ?.optJSONArray("contents")?.let { out += it }
        }
        fun addTabs(tabs: JSONArray?) {
            if (tabs == null) return
            for (i in 0 until tabs.length()) {
                addSectionList(
                    tabs.optJSONObject(i)
                        ?.optJSONObject("tabRenderer")
                        ?.optJSONObject("content")
                )
            }
        }
        val contents = root.optJSONObject("contents")
        addTabs(
            contents?.optJSONObject("singleColumnBrowseResultsRenderer")
                ?.optJSONArray("tabs")
        )
        val twoColumn =
            contents?.optJSONObject("twoColumnBrowseResultsRenderer")
        addSectionList(twoColumn?.optJSONObject("secondaryContents"))
        addTabs(twoColumn?.optJSONArray("tabs"))
        addSectionList(contents)
        root.optJSONObject("continuationContents")
            ?.optJSONObject("sectionListContinuation")
            ?.optJSONArray("contents")?.let { out += it }
        return out
    }

    // Encabezado del browse: en root.header o como primera sección.
    // El orden de claves manda (colección: responsive primero;
    // artista: inmersivo primero).
    private fun browseHeaderRenderer(
        root: JSONObject,
        keys: List<String>
    ): JSONObject? {
        val header = root.optJSONObject("header")
        for (key in keys) header?.optJSONObject(key)?.let { return it }
        for (contents in browseSectionContents(root)) {
            for (i in 0 until contents.length()) {
                val obj = contents.optJSONObject(i) ?: continue
                for (key in keys) obj.optJSONObject(key)?.let { return it }
            }
        }
        return null
    }

    // Portada/foto del encabezado. upgrade=true sube a 1080 (portada
    // cuadrada de colección); false deja el banner del artista tal
    // cual (el sufijo cuadrado lo recortaría).
    private fun headerThumbnail(header: JSONObject?, upgrade: Boolean): String {
        if (header == null) return ""
        val thumbnail = header.optJSONObject("thumbnail")
        val candidates = listOf(
            thumbnail?.optJSONObject("musicThumbnailRenderer")
                ?.optJSONObject("thumbnail")?.optJSONArray("thumbnails"),
            thumbnail?.optJSONObject("croppedSquareThumbnailRenderer")
                ?.optJSONObject("thumbnail")?.optJSONArray("thumbnails"),
            thumbnail?.optJSONArray("thumbnails"),
            header.optJSONObject("foregroundThumbnail")
                ?.optJSONObject("musicThumbnailRenderer")
                ?.optJSONObject("thumbnail")?.optJSONArray("thumbnails")
        )
        for (thumbs in candidates) {
            val url = if (upgrade) {
                largestThumbnail(thumbs)
            } else {
                largestThumbnailRaw(thumbs)
            }
            if (url.isNotBlank()) return url
        }
        return ""
    }

    // Descripción que vive en su propia estantería
    // (musicDescriptionShelfRenderer), típica de playlist/artista.
    private fun descriptionShelfText(root: JSONObject): String {
        for (contents in browseSectionContents(root)) {
            for (i in 0 until contents.length()) {
                val shelf = contents.optJSONObject(i)
                    ?.optJSONObject("musicDescriptionShelfRenderer")
                    ?: continue
                val text = runsText(shelf.optJSONObject("description")).trim()
                if (text.isNotBlank()) return text
            }
        }
        return ""
    }

    private fun headerDescription(header: JSONObject?): String {
        if (header == null) return ""
        val direct = runsText(header.optJSONObject("description")).trim()
        if (direct.isNotBlank()) return direct
        return runsText(
            header.optJSONObject("descriptionShelfRenderer")
                ?.optJSONObject("description")
        ).trim()
    }

    // Título de una estantería: campo "title" directo (las
    // "Canciones más escuchadas" no traen header) o el header del
    // carrusel/lista.
    private fun shelfTitle(shelf: JSONObject): String {
        var title = runsText(shelf.optJSONObject("title"))
        if (title.isBlank()) {
            val header = shelf.optJSONObject("header")
            title = runsText(
                header?.optJSONObject("musicCarouselShelfBasicHeaderRenderer")
                    ?.optJSONObject("title")
            )
            if (title.isBlank()) {
                title = runsText(
                    header?.optJSONObject("musicShelfHeaderRenderer")
                        ?.optJSONObject("title")
                )
            }
        }
        return title.trim()
    }

    // Token de continuación DE ESTA estantería (nunca el de un
    // carrusel de sugerencias de la misma página).
    private fun shelfContinuationToken(shelf: JSONObject): String? {
        val continuations = shelf.optJSONArray("continuations")
        if (continuations != null) {
            for (i in 0 until continuations.length()) {
                continuations.optJSONObject(i)
                    ?.optJSONObject("nextContinuationData")
                    ?.optString("continuation")
                    ?.takeIf { it.isNotBlank() }
                    ?.let { return it }
            }
        }
        val items = shelf.optJSONArray("contents")
        if (items != null) {
            for (i in 0 until items.length()) {
                items.optJSONObject(i)
                    ?.optJSONObject("continuationItemRenderer")
                    ?.optJSONObject("continuationEndpoint")
                    ?.optJSONObject("continuationCommand")
                    ?.optString("token")
                    ?.takeIf { it.isNotBlank() }
                    ?.let { return it }
            }
        }
        return null
    }

    // Colección abierta (5.5): encabezado real + pistas numerables.
    data class CollectionPage(
        val item: MediaItem,
        val tracks: List<MediaItem>,
        val description: String?,
        // 1.0.9+102: conteo/duración del encabezado tal como los
        // manda YouTube Music («500 canciones • 26 horas…»).
        val metaText: String? = null
    )

    // Ítem de la colección desde el encabezado
    // (musicResponsiveHeaderRenderer y fallbacks): título, artista
    // o creador del strapline, año/tipo del subtítulo, portada
    // grande y la E SOLO del subtitleBadge del encabezado.
    private fun collectionItemFromHeader(
        seed: MediaItem,
        browseId: String,
        header: JSONObject?
    ): MediaItem {
        val subtitleRuns = ytmRuns(header?.optJSONObject("subtitle"))
        val subtitleText = subtitleRuns.joinToString("") { it.text }.trim()
        val straplineRuns = ytmRuns(header?.optJSONObject("straplineTextOne"))
        val straplineText = straplineRuns.joinToString("") { it.text }.trim()
        val secondSubtitle = runsText(header?.optJSONObject("secondSubtitle"))
        val title = runsText(header?.optJSONObject("title")).trim()
            .ifBlank { seed.title }
        val subtitleFirst = subtitleText.split(" • ")
            .firstOrNull()?.trim().orEmpty()
        val kind = when {
            seed.kind in setOf("album", "single", "ep", "playlist") ->
                seed.kind
            subtitleFirst == "Single" || subtitleFirst == "Sencillo" ->
                "single"
            subtitleFirst == "EP" -> "ep"
            subtitleFirst.startsWith("Lista") ||
                subtitleFirst == "Playlist" -> "playlist"
            browseId.startsWith("MPRE") -> "album"
            browseId.startsWith("VL") || browseId.startsWith("PL") ->
                "playlist"
            else -> "playlist"
        }
        val isAlbumKind = kind in setOf("album", "single", "ep")
        val year = Regex("""\b(19|20)\d{2}\b""")
            .find("$subtitleText $secondSubtitle")?.value?.toIntOrNull()
            ?: seed.year
        // Artista del strapline; en playlist el strapline es el
        // creador (perfil), y ese NO se marca como artista salvo
        // que YouTube Music lo tipifique como tal.
        val artistRun = straplineRuns.firstOrNull {
            it.pageType == "MUSIC_PAGE_TYPE_ARTIST" && it.browseId != null
        } ?: if (isAlbumKind) {
            straplineRuns.firstOrNull { it.browseId != null }
        } else {
            null
        } ?: subtitleRuns.firstOrNull {
            it.pageType == "MUSIC_PAGE_TYPE_ARTIST" && it.browseId != null
        }
        val typeWords = setOf(
            "Álbum", "Album", "Single", "Sencillo", "EP",
            "Lista de reproducción", "Lista", "Playlist"
        )
        val channel = straplineText
            .ifBlank { artistRun?.text?.trim().orEmpty() }
            .ifBlank {
                subtitleText.split(" • ").map { it.trim() }
                    .firstOrNull { part ->
                        part.isNotEmpty() && part !in typeWords &&
                            !part.matches(Regex("""(19|20)\d{2}"""))
                    }.orEmpty()
            }
            .ifBlank { seed.channel }
        val explicit = hasExplicitBadge(header?.optJSONArray("subtitleBadge")) ||
            hasExplicitBadge(header?.optJSONArray("badges")) ||
            seed.explicit
        val thumbnailUrl = headerThumbnail(header, upgrade = true)
            .ifBlank { seed.thumbnailUrl }
        val typeLabel = when (kind) {
            "album" -> "Álbum"
            "single" -> "Single"
            "ep" -> "EP"
            "playlist" -> "Lista de reproducción"
            else -> subtitleFirst
        }
        val subtitle = listOf(typeLabel, channel, year?.toString())
            .filter { !it.isNullOrBlank() }
            .joinToString(" • ")
        return seed.copy(
            id = browseId,
            title = title,
            channel = channel,
            thumbnailUrl = thumbnailUrl,
            webpageUrl = if (kind == "playlist") {
                "https://music.youtube.com/playlist?list=" +
                    browseId.removePrefix("VL")
            } else {
                "https://music.youtube.com/browse/$browseId"
            },
            browseId = browseId,
            browseParams = seed.browseParams,
            explicit = explicit,
            kind = kind,
            pageType = seed.pageType ?: if (kind == "playlist") {
                "MUSIC_PAGE_TYPE_PLAYLIST"
            } else {
                "MUSIC_PAGE_TYPE_ALBUM"
            },
            artistBrowseId = artistRun?.browseId ?: seed.artistBrowseId,
            artists = (straplineRuns + subtitleRuns).filter {
                it.pageType == "MUSIC_PAGE_TYPE_ARTIST" &&
                    it.browseId != null && it.text.isNotBlank()
            }.distinctBy { it.browseId }.map {
                ArtistRef(it.text.trim(), it.browseId)
            }.ifEmpty { seed.artists },
            albumBrowseId = if (isAlbumKind) browseId else seed.albumBrowseId,
            albumTitle = if (isAlbumKind) title else seed.albumTitle,
            year = year,
            subtitle = subtitle.ifBlank { seed.subtitle },
            isVideo = false
        )
    }

    // Rellena lo que le falte a cada pista desde el encabezado. La
    // E del encabezado NO se copia: cada pista trae la suya o no
    // trae. En playlist el creador no se impone como canal de las
    // pistas (solo si el strapline es un artista registrado).
    private fun fillCollectionTracks(
        tracks: List<MediaItem>,
        item: MediaItem
    ): List<MediaItem> {
        val isAlbumKind = item.kind in setOf("album", "single", "ep")
        val headerArtistApplies = isAlbumKind || item.artistBrowseId != null
        return tracks.map { track ->
            track.copy(
                channel = if (track.channel.isBlank() && headerArtistApplies) {
                    item.channel
                } else {
                    track.channel
                },
                thumbnailUrl = track.thumbnailUrl.ifBlank { item.thumbnailUrl },
                artistBrowseId = track.artistBrowseId
                    ?: if (headerArtistApplies) item.artistBrowseId else null,
                artists = track.artists.ifEmpty {
                    if (headerArtistApplies) item.artists else emptyList()
                },
                albumBrowseId = if (isAlbumKind) {
                    item.browseId
                } else {
                    track.albumBrowseId
                },
                albumTitle = if (isAlbumKind) item.title else track.albumTitle,
                year = track.year ?: if (isAlbumKind) item.year else null
            )
        }
    }

    // Pistas de UNA respuesta de colección: SOLO estanterías de
    // lista de sección (musicShelfRenderer /
    // musicPlaylistShelfRenderer) y su continuación; los carruseles
    // de sugerencias nunca entran. Orden y duplicados se conservan
    // (una playlist puede repetir canción y numerarla dos veces).
    private fun collectionTracksFrom(
        root: JSONObject
    ): Pair<List<MediaItem>, String?> {
        val tracks = mutableListOf<MediaItem>()
        var continuation: String? = null
        fun addItems(items: JSONArray?) {
            if (items == null) return
            for (i in 0 until items.length()) {
                val wrapper = items.optJSONObject(i) ?: continue
                wrapper.optJSONObject("continuationItemRenderer")?.let {
                    if (continuation == null) {
                        continuation = it
                            .optJSONObject("continuationEndpoint")
                            ?.optJSONObject("continuationCommand")
                            ?.optString("token")
                            ?.takeIf { token -> token.isNotBlank() }
                    }
                }
                val item = parseYtmusicItem(wrapper) ?: continue
                if (item.browseId == null && item.id.isNotBlank()) {
                    tracks += item
                }
            }
        }
        // Respuesta de continuación: la estantería continuada trae
        // las pistas directas en continuationContents.
        val continuationContents = root.optJSONObject("continuationContents")
        if (continuationContents != null) {
            for (key in listOf(
                "musicPlaylistShelfContinuation",
                "musicShelfContinuation"
            )) {
                val shelf = continuationContents.optJSONObject(key)
                    ?: continue
                addItems(shelf.optJSONArray("contents"))
                if (continuation == null) {
                    continuation = shelfContinuationToken(shelf)
                }
            }
        }
        for (contents in browseSectionContents(root)) {
            for (i in 0 until contents.length()) {
                val obj = contents.optJSONObject(i) ?: continue
                val shelf = obj.optJSONObject("musicPlaylistShelfRenderer")
                    ?: obj.optJSONObject("musicShelfRenderer")
                    ?: continue
                addItems(shelf.optJSONArray("contents"))
                if (continuation == null) {
                    continuation = shelfContinuationToken(shelf)
                }
            }
        }
        // Continuación estilo appendContinuationItemsAction.
        if (tracks.isEmpty()) {
            val actions = root.optJSONArray("onResponseReceivedActions")
            if (actions != null) {
                for (i in 0 until actions.length()) {
                    addItems(
                        actions.optJSONObject(i)
                            ?.optJSONObject("appendContinuationItemsAction")
                            ?.optJSONArray("continuationItems")
                    )
                }
            }
        }
        return tracks to continuation
    }

    // Abre un álbum/single/EP/playlist por su browseId (+ params):
    // encabezado real, descripción (encabezado o
    // musicDescriptionShelfRenderer) y pistas con continuación
    // acotada (máx. 12 páginas / 1000 pistas, guarda de token
    // repetido). fetchBrowseTracks solo como último recurso.
    suspend fun fetchCollectionPage(seed: MediaItem): Result<CollectionPage> =
        withContext(Dispatchers.IO) {
            runCatching {
                val browseId = seed.browseId?.takeIf { it.isNotBlank() }
                    ?: error("La colección no trae browseId")
                AppLog.logAction(
                    context,
                    "ytmusic colección: $browseId (${seed.kind})"
                )
                val root = ytmusicBrowseJson(browseId, seed.browseParams)
                if (root == null) {
                    AppLog.logAction(
                        context,
                        "ytmusic colección: sin browse, último recurso " +
                            "fetchBrowseTracks ($browseId)"
                    )
                    val item = collectionItemFromHeader(seed, browseId, null)
                    val fallback = fetchBrowseTracks(browseId, seed.browseParams)
                        .getOrThrow()
                    return@runCatching CollectionPage(
                        item = item,
                        tracks = fillCollectionTracks(fallback, item),
                        description = null
                    )
                }
                val header = browseHeaderRenderer(
                    root,
                    listOf(
                        "musicResponsiveHeaderRenderer",
                        "musicDetailHeaderRenderer",
                        "musicImmersiveHeaderRenderer",
                        "musicVisualHeaderRenderer"
                    )
                )
                val item = collectionItemFromHeader(seed, browseId, header)
                val description = headerDescription(header)
                    .ifBlank { descriptionShelfText(root) }
                    .ifBlank { null }
                val tracks = mutableListOf<MediaItem>()
                val (first, firstToken) = collectionTracksFrom(root)
                tracks += first
                var token = firstToken
                val seenTokens = HashSet<String>()
                var pages = 0
                while (!token.isNullOrBlank() && pages < 12 &&
                    tracks.size < 1000
                ) {
                    val current = token ?: break
                    if (!seenTokens.add(current)) {
                        AppLog.logAction(
                            context,
                            "ytmusic colección: token repetido, corto " +
                                "($browseId)"
                        )
                        break
                    }
                    val nextRoot = ytmusicBrowseJson(
                        browseId, seed.browseParams, current
                    ) ?: break
                    val (more, nextToken) = collectionTracksFrom(nextRoot)
                    tracks += more
                    pages++
                    if (more.isEmpty() &&
                        (nextToken.isNullOrBlank() || nextToken == current)
                    ) {
                        break
                    }
                    token = nextToken
                }
                if (tracks.isEmpty()) {
                    AppLog.logAction(
                        context,
                        "ytmusic colección: sin pistas de estantería, " +
                            "último recurso fetchBrowseTracks ($browseId)"
                    )
                    tracks += fetchBrowseTracks(browseId, seed.browseParams)
                        .getOrNull().orEmpty()
                }
                AppLog.logAction(
                    context,
                    "ytmusic colección: $browseId -> ${tracks.size} pistas"
                )
                CollectionPage(
                    item = item,
                    tracks = fillCollectionTracks(tracks.take(1000), item),
                    description = description
                )
            }.onFailure {
                AppLog.logAction(
                    context,
                    "ytmusic colección FALLO: ${it.message}"
                )
            }
        }

    // Página de ARTISTA de YouTube Music: browse con su browseId.
    // El encabezado inmersivo trae nombre, foto ancha,
    // monthlyListenerCount y descripción; las secciones son las
    // REALES que devuelva el servidor (singles/EPs, vídeos,
    // destacado en, puede que también te guste...): no se inventa
    // ninguna. topSongs sale SOLO de la estantería de canciones
    // populares. latestRelease es el primer álbum/single/EP de la
    // sección de discografía.
    data class ArtistPage(
        val name: String,
        val thumbnailUrl: String,
        val monthlyListeners: String,
        val description: String,
        val topSongs: List<MediaItem>,
        val sections: List<HomeSection>,
        val item: MediaItem,
        val latestRelease: MediaItem? = null
    )

    suspend fun fetchArtistPage(
        browseId: String,
        seed: MediaItem? = null
    ): Result<ArtistPage> =
        withContext(Dispatchers.IO) {
            runCatching {
                AppLog.logAction(context, "ytmusic browse artista: $browseId")
                // Los params del seed solo valen si el seed ES
                // este artista (si venía de una canción/álbum, son
                // de otro browse).
                val root = ytmusicBrowseJson(
                    browseId,
                    seed?.takeIf { it.browseId == browseId }?.browseParams
                )
                    ?: error("Sin respuesta de YouTube Music")
                val header = browseHeaderRenderer(
                    root,
                    listOf(
                        "musicImmersiveHeaderRenderer",
                        "musicVisualHeaderRenderer",
                        "musicResponsiveHeaderRenderer",
                        "musicDetailHeaderRenderer"
                    )
                )
                val name = runsText(header?.optJSONObject("title")).trim()
                    .ifBlank { seed?.title.orEmpty() }
                // Foto SIN subir la resolución: es un banner
                // panorámico y el sufijo =w1080-h1080 de
                // upgradeThumbnailUrl lo recortaría a cuadrado.
                val thumbnailUrl = headerThumbnail(header, upgrade = false)
                    .ifBlank { seed?.thumbnailUrl.orEmpty() }
                val subtitleText = runsText(header?.optJSONObject("subtitle"))
                val monthly = runsText(
                    header?.optJSONObject("monthlyListenerCount")
                ).trim().ifBlank {
                    subtitleText.split(" • ").map { it.trim() }
                        .firstOrNull { part ->
                            part.contains("oyentes mensuales", true) ||
                                part.contains("monthly listeners", true)
                        }.orEmpty()
                }
                val description = headerDescription(header)
                    .ifBlank { descriptionShelfText(root) }
                val (topSongs, sections, latestRelease) =
                    parseArtistSections(root, name, browseId)
                val base = seed ?: MediaItem(
                    id = browseId,
                    title = name,
                    channel = monthly,
                    durationSeconds = 0L,
                    thumbnailUrl = thumbnailUrl,
                    webpageUrl = "https://music.youtube.com/browse/$browseId"
                )
                val item = base.copy(
                    id = browseId,
                    title = name.ifBlank { base.title },
                    channel = base.channel.takeIf { it.isNotBlank() }
                        ?: monthly.ifBlank { "Artista" },
                    thumbnailUrl = thumbnailUrl.ifBlank { base.thumbnailUrl },
                    webpageUrl = "https://music.youtube.com/browse/$browseId",
                    browseId = browseId,
                    explicit = base.explicit,
                    kind = "artist",
                    pageType = "MUSIC_PAGE_TYPE_ARTIST",
                    artistBrowseId = browseId,
                    subtitle = base.subtitle ?: monthly.ifBlank { null },
                    isVideo = false
                )
                AppLog.logAction(
                    context,
                    "ytmusic browse artista: $browseId -> ${topSongs.size} top, " +
                        "${sections.size} secciones"
                )
                ArtistPage(
                    name = name,
                    thumbnailUrl = thumbnailUrl,
                    monthlyListeners = monthly,
                    description = description,
                    topSongs = topSongs,
                    sections = sections,
                    item = item,
                    latestRelease = latestRelease
                )
            }.onFailure {
                AppLog.logAction(
                    context,
                    "ytmusic browse artista FALLO: ${it.message}"
                )
            }
        }

    // Secciones de una página de artista. La estantería de
    // canciones populares (lista) se separa como topSongs; el
    // resto va como secciones reales. En secciones de vídeo los
    // watch items se fuerzan a kind=video. El contenido propio
    // (canción/video/álbum/single/EP) se rellena con el artista
    // sin pisar a los artistas relacionados de "puede que también
    // te guste".
    private fun parseArtistSections(
        root: JSONObject,
        artistName: String,
        artistBrowseId: String
    ): Triple<List<MediaItem>, List<HomeSection>, MediaItem?> {
        var topSongs = emptyList<MediaItem>()
        val sections = mutableListOf<HomeSection>()
        fun isPopularTitle(title: String): Boolean =
            title.contains("más escuchadas", ignoreCase = true) ||
                title.contains("mas escuchadas", ignoreCase = true) ||
                title.contains("canciones populares", ignoreCase = true) ||
                title.contains("Top songs", ignoreCase = true) ||
                title.contains("Popular songs", ignoreCase = true)
        fun isRelatedTitle(title: String): Boolean =
            title.contains("también te guste", ignoreCase = true) ||
                title.contains("tambien te guste", ignoreCase = true) ||
                title.contains("also like", ignoreCase = true) ||
                title.contains("fans also", ignoreCase = true) ||
                title.contains("artistas relacionados", ignoreCase = true) ||
                title.contains("similar artists", ignoreCase = true)
        fun isVideoTitle(title: String): Boolean =
            title.contains("video", ignoreCase = true) ||
                title.contains("vídeo", ignoreCase = true) ||
                title.contains("clips", ignoreCase = true)
        fun isDiscographyTitle(title: String): Boolean =
            title.contains("álbum", ignoreCase = true) ||
                title.contains("album", ignoreCase = true) ||
                title.contains("single", ignoreCase = true) ||
                title.contains("sencillo", ignoreCase = true) ||
                title.contains("discograf", ignoreCase = true) ||
                title.contains("lanzamiento", ignoreCase = true) ||
                title.contains("release", ignoreCase = true) ||
                title.trim().equals("EPs", ignoreCase = true) ||
                title.contains("Singles y EPs", ignoreCase = true)
        for (contents in browseSectionContents(root)) {
            for (i in 0 until contents.length()) {
                val sectionObj = contents.optJSONObject(i) ?: continue
                val isListRenderer =
                    sectionObj.optJSONObject("musicShelfRenderer") != null ||
                        sectionObj
                            .optJSONObject("musicPlaylistShelfRenderer") != null
                val shelf = sectionObj
                    .optJSONObject("musicCarouselShelfRenderer")
                    ?: sectionObj.optJSONObject("musicShelfRenderer")
                    ?: sectionObj.optJSONObject("musicPlaylistShelfRenderer")
                    ?: continue
                val title = shelfTitle(shelf)
                if (title.isBlank()) continue
                val itemsArray = shelf.optJSONArray("contents") ?: continue
                val related = isRelatedTitle(title)
                val videoSection = isVideoTitle(title)
                val items = mutableListOf<MediaItem>()
                for (j in 0 until minOf(itemsArray.length(), 20)) {
                    var item = parseYtmusicItem(
                        itemsArray.optJSONObject(j) ?: continue
                    ) ?: continue
                    if (videoSection && item.browseId == null) {
                        item = item.copy(kind = "video", isVideo = true)
                    }
                    if (!related && item.kind in setOf(
                            "song", "video", "album", "single", "ep"
                        )
                    ) {
                        item = item.copy(
                            channel = item.channel.ifBlank { artistName },
                            artistBrowseId = item.artistBrowseId
                                ?: artistBrowseId
                        )
                    }
                    items += item
                }
                if (items.isEmpty()) continue
                if (topSongs.isEmpty() && isListRenderer &&
                    isPopularTitle(title)
                ) {
                    val playable = items.filter { it.browseId == null }
                    if (playable.isNotEmpty()) {
                        topSongs = playable
                        continue
                    }
                }
                sections += HomeSection(title, items, isList = isListRenderer)
            }
        }
        val latestRelease = sections
            .firstOrNull { isDiscographyTitle(it.title) }
            ?.items
            ?.firstOrNull { it.kind in setOf("album", "single", "ep") }
        return Triple(topSongs, sections, latestRelease)
    }

    // Resuelve un artista REGISTRADO por su nombre exacto (5.5):
    // búsqueda filtrada de artistas y solo entra quien traiga
    // MUSIC_PAGE_TYPE_ARTIST y coincida exacto
    // (isExactArtistMatch). Nunca un canal/perfil UC cualquiera.
    // Null = no hay match exacto. Caché acotada por nombre (32).
    private val resolvedArtistCache =
        object : LinkedHashMap<String, MediaItem?>(32, 0.75f, true) {
            override fun removeEldestEntry(
                eldest: MutableMap.MutableEntry<String, MediaItem?>
            ): Boolean = size > 32
        }

    suspend fun resolveArtist(name: String): Result<MediaItem?> {
        val trimmed = name.trim()
        val cacheKey = normalizedArtistName(trimmed)
        if (cacheKey.isEmpty()) return Result.success(null)
        synchronized(resolvedArtistCache) {
            if (resolvedArtistCache.containsKey(cacheKey)) {
                return Result.success(resolvedArtistCache[cacheKey])
            }
        }
        val found = searchYtmusic(
            trimmed,
            limit = 20,
            params = YTMUSIC_ARTIST_SEARCH_PARAMS
        ).map { result ->
            result.artists.firstOrNull { item ->
                item.kind == "artist" &&
                    item.pageType == "MUSIC_PAGE_TYPE_ARTIST" &&
                    !item.browseId.isNullOrBlank() &&
                    isExactArtistMatch(item.title, trimmed)
            }
        }
        found.onSuccess { item ->
            synchronized(resolvedArtistCache) {
                resolvedArtistCache[cacheKey] = item
            }
        }
        return found
    }

    // browseId del artista por nombre exacto: delega en
    // resolveArtist (misma regla estricta, sin fallback a canal).
    suspend fun findArtistPageId(name: String): Result<String?> =
        resolveArtist(name).map { it?.browseId }

    // Un browseId de artista es el del canal (UC...); playlists son
    // VL/PL y álbumes MPRE. Los perfiles de usuario también son UC,
    // así que el llamador debe descartar los de canal "@...".
    fun isArtistBrowseId(browseId: String): Boolean = browseId.startsWith("UC")

    // --- Cliente de la API interna de YouTube Music (youtubei) ---

    private fun ytmusicBrowseJson(
        browseId: String,
        params: String?,
        continuation: String? = null,
        useAuth: Boolean = true,
        language: String = "es"
    ): JSONObject? {
        // La key es la pública del cliente web de YouTube Music.
        val url = URL(
            "https://music.youtube.com/youtubei/v1/browse" +
                "?key=AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
        )
        // Body con JSONObject (nunca concatenado a mano: un
        // browseId/params/token con comillas rompería el JSON).
        // hl = language: "es" para mostrar, "en" para clasificar
        // los mixes de Radio por su título en inglés (1.0.9+100,
        // arreglo del CI +99).
        val bodyObj = JSONObject().apply {
            put("context", JSONObject().apply {
                put("client", JSONObject().apply {
                    put("clientName", "WEB_REMIX")
                    put("clientVersion", "1.20240122.01.00")
                    put("hl", language)
                    put("gl", "MX")
                })
            })
            put("browseId", browseId)
            if (!params.isNullOrBlank()) put("params", params)
            if (!continuation.isNullOrBlank()) {
                put("continuation", continuation)
            }
        }
        AppLog.logAction(
            context,
            "ytmusic browse: $browseId" +
                if (continuation.isNullOrBlank()) "" else " (continuación)"
        )
        val connection = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 15000
            readTimeout = 15000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty(
                "User-Agent",
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                    "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"
            )
            setRequestProperty("Origin", "https://music.youtube.com")
            setRequestProperty("Referer", "https://music.youtube.com/")
            // Conexiones: con cuenta, Inicio/buscar/recomendaciones
            // salen personalizados; sin cuenta, anónimo como antes.
            // Si la sesión está muerta, el llamador reintenta anónimo
            // (useAuth=false): la cuenta nunca tumba la música.
            if (useAuth) YouTubeSession.applyAuth(context, this)
        }
        try {
            connection.outputStream.use {
                it.write(bodyObj.toString().toByteArray(Charsets.UTF_8))
            }
            if (connection.responseCode != HttpURLConnection.HTTP_OK) {
                if (useAuth && YouTubeSession.isConnected(context)) {
                    return ytmusicBrowseJson(
                        browseId, params, continuation, useAuth = false,
                        language = language
                    )
                }
                AppLog.logAction(
                    context,
                    "ytmusic browse FALLO: HTTP ${connection.responseCode} ($browseId)"
                )
                return null
            }
            val text = connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            return JSONObject(text)
        } finally {
            connection.disconnect()
        }
    }

    private fun parseYtmusicSections(root: JSONObject): List<HomeSection> {
        val out = mutableListOf<HomeSection>()
        val contents = root.optJSONObject("contents")
            ?.optJSONObject("singleColumnBrowseResultsRenderer")
            ?.optJSONArray("tabs")?.optJSONObject(0)
            ?.optJSONObject("tabRenderer")
            ?.optJSONObject("content")
            ?.optJSONObject("sectionListRenderer")
            ?.optJSONArray("contents") ?: return out
        for (i in 0 until contents.length()) {
            val sectionObj = contents.optJSONObject(i) ?: continue
            // musicTastebuilderShelfRenderer y otras sin contenido se ignoran solas.
            // musicShelfRenderer = estantería de LISTA (filas); el
            // carrusel es musicCarouselShelfRenderer.
            val isListRenderer = sectionObj.optJSONObject("musicShelfRenderer") != null
            val shelf = sectionObj.optJSONObject("musicCarouselShelfRenderer")
                ?: sectionObj.optJSONObject("musicShelfRenderer")
                ?: continue
            val header = shelf.optJSONObject("header")
            var title = ""
            header?.optJSONObject("musicCarouselShelfBasicHeaderRenderer")?.let {
                title = runsText(it.optJSONObject("title"))
            }
            if (title.isBlank()) {
                header?.optJSONObject("musicShelfHeaderRenderer")?.let {
                    title = runsText(it.optJSONObject("title"))
                }
            }
            if (title.isBlank()) continue
            val itemsArray = shelf.optJSONArray("contents") ?: continue
            val items = mutableListOf<MediaItem>()
            // Máx. 20 por sección: la respuesta de charts pesa 3.5 MB.
            for (j in 0 until minOf(itemsArray.length(), 20)) {
                parseYtmusicItem(itemsArray.optJSONObject(j) ?: continue)?.let { items += it }
            }
            if (items.isNotEmpty()) {
                // (v1.10.5, Home de BitChord): LISTA si el renderer es
                // de lista, si el título es de los de lista ("Listen
                // again", "Quick picks") o si es la primera estantería
                // y se llama "Recents".
                val isList = isListRenderer ||
                    title.equals("Listen again", ignoreCase = true) ||
                    title.equals("Quick picks", ignoreCase = true) ||
                    (out.isEmpty() && title.equals("Recents", ignoreCase = true))
                out += HomeSection(title, items, isList = isList)
            }
        }
        return out
    }

    // Junta en orden todas las canciones con videoId que haya en cualquier
    // parte del JSON (los tracks de una playlist/álbum vienen como
    // musicResponsiveListItemRenderer). Las playlists dentro de la página
    // no se juntan (browseId != null se filtra aquí).
    private fun collectYtmusicSongs(node: Any?, out: MutableList<MediaItem>, seen: HashSet<String>) {
        when (node) {
            is JSONObject -> {
                parseYtmusicItem(node)?.let { item ->
                    if (item.browseId == null && seen.add(item.id)) out += item
                }
                val keys = node.keys()
                while (keys.hasNext()) {
                    collectYtmusicSongs(node.opt(keys.next()), out, seen)
                }
            }
            is JSONArray -> {
                for (i in 0 until node.length()) collectYtmusicSongs(node.opt(i), out, seen)
            }
        }
    }

    // Un item de YouTube Music (5.5): canción/video (watchEndpoint)
    // o álbum/playlist/artista/perfil (browseEndpoint), con la
    // insignia E SOLO si el renderer trae MUSIC_EXPLICIT_BADGE,
    // tipo real por pageType, y enlaces de artista/álbum sacados
    // de los runs del subtítulo. Nunca se inventa la E.
    private data class YtmRun(
        val text: String,
        val browseId: String? = null,
        val browseParams: String? = null,
        val pageType: String? = null,
        val videoId: String? = null
    )

    private fun browseEndpointInfo(endpoint: JSONObject?): YtmRun {
        val browse = endpoint?.optJSONObject("browseEndpoint")
        val pageType = browse
            ?.optJSONObject("browseEndpointContextSupportedConfigs")
            ?.optJSONObject("browseEndpointContextMusicConfig")
            ?.optString("pageType")?.takeIf { it.isNotBlank() }
        return YtmRun(
            text = "",
            browseId = browse?.optString("browseId")?.takeIf { it.isNotBlank() },
            browseParams = browse?.optString("params")?.takeIf { it.isNotBlank() },
            pageType = pageType,
            videoId = endpoint?.optJSONObject("watchEndpoint")
                ?.optString("videoId")?.takeIf { it.isNotBlank() }
        )
    }

    private fun ytmRuns(obj: JSONObject?): List<YtmRun> {
        val runs = obj?.optJSONArray("runs") ?: return emptyList()
        val out = mutableListOf<YtmRun>()
        for (i in 0 until runs.length()) {
            val run = runs.optJSONObject(i) ?: continue
            val info = browseEndpointInfo(run.optJSONObject("navigationEndpoint"))
            out += info.copy(text = run.optString("text", ""))
        }
        return out
    }

    private fun hasExplicitBadge(node: Any?): Boolean {
        when (node) {
            is JSONObject -> {
                if (node.optString("iconType") == "MUSIC_EXPLICIT_BADGE") {
                    return true
                }
                val label = node.optJSONObject("accessibilityData")
                    ?.optString("label").orEmpty()
                if (label.contains("explícito", ignoreCase = true) ||
                    label.contains("explicit", ignoreCase = true)
                ) {
                    return true
                }
                val keys = node.keys()
                while (keys.hasNext()) {
                    if (hasExplicitBadge(node.opt(keys.next()))) return true
                }
            }
            is JSONArray -> {
                for (i in 0 until node.length()) {
                    if (hasExplicitBadge(node.opt(i))) return true
                }
            }
        }
        return false
    }

    private fun parseYtmusicItem(
        wrapper: JSONObject,
        forcedKind: String? = null
    ): MediaItem? {
        wrapper.optJSONObject("musicTwoRowItemRenderer")?.let { r ->
            val nav = browseEndpointInfo(r.optJSONObject("navigationEndpoint"))
            return buildYtmusicItem(
                title = runsText(r.optJSONObject("title")),
                subtitleRuns = ytmRuns(r.optJSONObject("subtitle")),
                videoId = nav.videoId,
                browseId = nav.browseId,
                browseParams = nav.browseParams,
                pageType = nav.pageType,
                thumbnailUrl = thumbnailsOf(r, "thumbnailRenderer"),
                explicit = hasExplicitBadge(r),
                durationSeconds = 0L,
                forcedKind = forcedKind
            )
        }
        wrapper.optJSONObject("musicResponsiveListItemRenderer")?.let { r ->
            val columns = r.optJSONArray("flexColumns")
            val col0 = columns?.optJSONObject(0)
                ?.optJSONObject("musicResponsiveListItemFlexColumnRenderer")
            val col1 = columns?.optJSONObject(1)
                ?.optJSONObject("musicResponsiveListItemFlexColumnRenderer")
            val titleRuns = ytmRuns(col0?.optJSONObject("text"))
            val nav = browseEndpointInfo(r.optJSONObject("navigationEndpoint"))
            var videoId = nav.videoId
                ?: titleRuns.firstOrNull { it.videoId != null }?.videoId
            if (videoId.isNullOrBlank()) {
                videoId = r.optJSONObject("overlay")
                    ?.optJSONObject("musicItemThumbnailOverlayRenderer")
                    ?.optJSONObject("content")
                    ?.optJSONObject("musicPlayButtonRenderer")
                    ?.optJSONObject("playNavigationEndpoint")
                    ?.optJSONObject("watchEndpoint")?.optString("videoId")
                    ?.takeIf { it.isNotBlank() }
            }
            val browseId = nav.browseId
                ?: titleRuns.firstOrNull { it.browseId != null }?.browseId
            val browseParams = nav.browseParams
                ?: titleRuns.firstOrNull { it.browseId != null }?.browseParams
            val pageType = nav.pageType
                ?: titleRuns.firstOrNull { it.browseId != null }?.pageType
            // Duración en columna fija (álbum/playlist) si viene.
            var duration = 0L
            val fixed = r.optJSONArray("fixedColumns")
            if (fixed != null) {
                for (i in 0 until fixed.length()) {
                    val text = runsText(
                        fixed.optJSONObject(i)
                            ?.optJSONObject("musicResponsiveListItemFixedColumnRenderer")
                            ?.optJSONObject("text")
                    )
                    val parsed = parseLengthText(text)
                    if (parsed > 0L && text.contains(":")) {
                        duration = parsed
                        break
                    }
                }
            }
            return buildYtmusicItem(
                title = runsText(col0?.optJSONObject("text")),
                subtitleRuns = ytmRuns(col1?.optJSONObject("text")),
                videoId = videoId,
                browseId = browseId,
                browseParams = browseParams,
                pageType = pageType,
                thumbnailUrl = thumbnailsOf(r, "thumbnail"),
                explicit = hasExplicitBadge(r),
                durationSeconds = duration,
                forcedKind = forcedKind
            )
        }
        return null
    }

    private fun buildYtmusicItem(
        title: String,
        subtitleRuns: List<YtmRun>,
        videoId: String?,
        browseId: String?,
        browseParams: String?,
        pageType: String?,
        thumbnailUrl: String,
        explicit: Boolean,
        durationSeconds: Long,
        forcedKind: String?
    ): MediaItem? {
        if (title.isBlank() && videoId.isNullOrBlank() && browseId.isNullOrBlank()) {
            return null
        }
        val subtitle = subtitleRuns.joinToString("") { it.text }.trim()
        val parts = subtitle.split(" • ").map { it.trim() }
            .filter { it.isNotEmpty() }
        val firstPart = parts.firstOrNull().orEmpty()
        val year = Regex("""\b(19|20)\d{2}\b""").find(subtitle)
            ?.value?.toIntOrNull()
        var duration = durationSeconds
        if (duration <= 0L) {
            val durationPart = parts.lastOrNull {
                it.matches(Regex("""\d{1,2}:\d{2}(:\d{2})?"""))
            }
            if (durationPart != null) duration = parseLengthText(durationPart)
        }

        val kind = when {
            !videoId.isNullOrBlank() -> when {
                forcedKind == "video" || firstPart == "Video" -> "video"
                else -> "song"
            }
            pageType == "MUSIC_PAGE_TYPE_ARTIST" -> "artist"
            pageType == "MUSIC_PAGE_TYPE_USER_CHANNEL" -> "profile"
            pageType == "MUSIC_PAGE_TYPE_ALBUM" -> when (firstPart) {
                "Single", "Sencillo" -> "single"
                "EP" -> "ep"
                else -> "album"
            }
            pageType == "MUSIC_PAGE_TYPE_PLAYLIST" -> "playlist"
            browseId?.startsWith("MPRE") == true -> when (firstPart) {
                "Single", "Sencillo" -> "single"
                "EP" -> "ep"
                else -> "album"
            }
            browseId?.startsWith("VL") == true ||
                browseId?.startsWith("PL") == true -> "playlist"
            firstPart == "Artista" -> "artist"
            firstPart == "Álbum" -> "album"
            firstPart == "Single" || firstPart == "Sencillo" -> "single"
            firstPart == "EP" -> "ep"
            firstPart.startsWith("Lista") -> "playlist"
            browseId?.startsWith("UC") == true -> "profile"
            else -> forcedKind ?: "playlist"
        }

        // 1.0.9+100: TODOS los artistas estructurados, no solo el
        // primero (DJ Kuri y Dani Flow salía solo DJ Kuri).
        val artistRuns = subtitleRuns.filter {
            it.pageType == "MUSIC_PAGE_TYPE_ARTIST" && it.browseId != null &&
                it.text.isNotBlank()
        }.distinctBy { it.browseId }
        val artistRun = artistRuns.firstOrNull()
        val artists = artistRuns.map {
            ArtistRef(it.text.trim(), it.browseId)
        }
        val albumRun = subtitleRuns.firstOrNull {
            it.pageType == "MUSIC_PAGE_TYPE_ALBUM" && it.browseId != null
        }
        val typeWords = setOf(
            "Canción", "Song", "Video", "Álbum", "Album", "Single",
            "Sencillo", "EP", "Lista de reproducción", "Lista",
            "Playlist", "Artista", "Artist", "Perfil", "Profile"
        )
        val meaningfulParts = parts.filter { part ->
            part !in typeWords &&
                !part.matches(Regex("""\d{1,2}:\d{2}(:\d{2})?""")) &&
                !part.matches(Regex("""(19|20)\d{2}""")) &&
                !part.contains("oyentes mensuales", ignoreCase = true) &&
                !part.contains("usuarios mensuales", ignoreCase = true) &&
                !part.contains("monthly listeners", ignoreCase = true) &&
                !part.contains("visualizaciones", ignoreCase = true) &&
                !part.contains("views", ignoreCase = true)
        }
        val channel = when {
            artists.isNotEmpty() -> artists.joinToString(", ") { it.name }
            kind == "artist" || kind == "profile" ->
                parts.drop(1).joinToString(" • ").ifBlank { subtitle }
            else -> meaningfulParts.firstOrNull().orEmpty()
        }
        val albumTitle = when {
            albumRun != null -> albumRun.text.trim()
            (kind == "song" || kind == "video") &&
                meaningfulParts.size >= 2 -> meaningfulParts[1]
            else -> null
        }

        return if (!videoId.isNullOrBlank()) {
            MediaItem(
                id = videoId,
                title = title,
                channel = channel,
                durationSeconds = duration,
                thumbnailUrl = thumbnailUrl,
                webpageUrl = "https://music.youtube.com/watch?v=$videoId",
                explicit = explicit,
                kind = kind,
                pageType = pageType,
                artistBrowseId = artistRun?.browseId,
                albumBrowseId = albumRun?.browseId,
                albumTitle = albumTitle,
                year = year,
                subtitle = subtitle.ifBlank { null },
                isVideo = kind == "video",
                artists = artists
            )
        } else if (!browseId.isNullOrBlank()) {
            val webpageUrl = when (kind) {
                "playlist" -> "https://music.youtube.com/playlist?list=" +
                    browseId.removePrefix("VL")
                else -> "https://music.youtube.com/browse/$browseId"
            }
            MediaItem(
                id = browseId,
                title = title,
                channel = channel,
                durationSeconds = duration,
                thumbnailUrl = thumbnailUrl,
                webpageUrl = webpageUrl,
                browseId = browseId,
                browseParams = browseParams,
                explicit = explicit,
                kind = kind,
                pageType = pageType,
                artistBrowseId = artistRun?.browseId,
                albumBrowseId = if (kind in setOf("album", "single", "ep")) {
                    browseId
                } else {
                    albumRun?.browseId
                },
                albumTitle = if (kind in setOf("album", "single", "ep")) {
                    title
                } else {
                    albumTitle
                },
                year = year,
                subtitle = subtitle.ifBlank { null },
                artists = artists
            )
        } else {
            null
        }
    }

    // Texto de un objeto con "runs": se concatenan tal cual (los
    // separadores ", " o " • " ya vienen en los runs).
    private fun runsText(obj: JSONObject?): String {
        if (obj == null) return ""
        val runs = obj.optJSONArray("runs") ?: return obj.optString("simpleText", "")
        val sb = StringBuilder()
        for (i in 0 until runs.length()) {
            sb.append(runs.optJSONObject(i)?.optString("text", "") ?: "")
        }
        return sb.toString()
    }

    private fun largestThumbnail(thumbnails: JSONArray?): String {
        if (thumbnails == null) return ""
        var bestUrl = ""
        var bestWidth = -1
        for (i in 0 until thumbnails.length()) {
            val t = thumbnails.optJSONObject(i) ?: continue
            val width = t.optInt("width", 0)
            val url = t.optString("url", "")
            if (url.isNotBlank() && width >= bestWidth) {
                bestWidth = width
                bestUrl = url
            }
        }
        // La portada en ALTA resolución (v1.10): YouTube Music sirve la
        // miniatura al tamaño que se pida con el sufijo =wNNN-hNNN
        // (verificado 2026-12-07: =w1080-h1080-l90-rj devuelve una
        // imagen real de 1080x1074, 223 KB, en vez de la de 544).
        // Sin esto la portada de 544 se estira en el reproductor y se
        // ve borrosa ("dlv").
        return upgradeThumbnailUrl(bestUrl)
    }

    // La mayor miniatura SIN subir la resolución (para la foto del
    // artista: es un banner panorámico y el sufijo =w1080-h1080 de
    // upgradeThumbnailUrl lo recortaría a cuadrado).
    private fun largestThumbnailRaw(thumbnails: JSONArray?): String {
        if (thumbnails == null) return ""
        var bestUrl = ""
        var bestWidth = -1
        for (i in 0 until thumbnails.length()) {
            val t = thumbnails.optJSONObject(i) ?: continue
            val width = t.optInt("width", 0)
            val url = t.optString("url", "")
            if (url.isNotBlank() && width >= bestWidth) {
                bestWidth = width
                bestUrl = url
            }
        }
        return bestUrl
    }

    // Sube la resolución de una miniatura conocida: las de
    // googleusercontent (YouTube Music) se piden a 1080 con el sufijo
    // =w1080-h1080-l90-rj; las demás se dejan tal cual (las de yt-dlp
    // ya vienen con su mayor tamaño elegido por ancho).
    private fun upgradeThumbnailUrl(url: String): String {
        if (url.isBlank()) return url
        if (!url.contains("googleusercontent.com/")) return url
        val idx = url.indexOf("=w")
        if (idx < 0) return url
        return url.substring(0, idx) + "=w1080-h1080-l90-rj"
    }

    // La miniatura vive en "thumbnailRenderer" (tarjetas twoRow) o en
    // "thumbnail" (items de lista); ambas con la misma forma adentro.
    private fun thumbnailsOf(renderer: JSONObject, key: String): String {
        val thumbnails = renderer.optJSONObject(key)
            ?.optJSONObject("musicThumbnailRenderer")
            ?.optJSONObject("thumbnail")
            ?.optJSONArray("thumbnails")
        return largestThumbnail(thumbnails)
    }

    /** Lo que devolvió el resolve InnerTube: URL directa, "no reproducible"
     * PERMANENTE (canción borrada, privada, con edad, bloqueada por región:
     * reintentar no lo arregla) o sin URL (fallo del cliente, red o sin
     * formatos con URL: probar el siguiente cliente de la rotación). */
    private sealed interface PlayerOutcome {
        data class Url(val url: String) : PlayerOutcome
        data class NotPlayable(val reason: String) : PlayerOutcome
        data object NoUrl : PlayerOutcome
    }

    // Los dos clientes de la rotación rápida (v1.8). VISIONOS: medido
    // 0.45-0.71 s con 5 audios con URL (251, 250, 140, 139, 249).
    // ANDROID_VR: medido 0.39 s con 4 audios con URL (251, 140, 139, 249).
    private val visionOsClient = InnerTubeClient(
        tag = "visionOS",
        clientName = "VISIONOS",
        clientVersion = "1.02",
        deviceMake = "Apple",
        deviceModel = "RealityDevice17,1",
        osName = "visionOS",
        osVersion = "26.5.23O471",
        androidSdkVersion = null,
        userAgent = VISIONOS_USER_AGENT,
        xClientName = null,
        xClientVersion = null
    )
    private val androidVrClient = InnerTubeClient(
        tag = "androidVR",
        clientName = "ANDROID_VR",
        clientVersion = "1.65.10",
        deviceMake = "Oculus",
        deviceModel = "Quest 3",
        osName = "Android",
        osVersion = "12L",
        androidSdkVersion = 32,
        userAgent = ANDROID_VR_USER_AGENT,
        xClientName = "28",
        xClientVersion = "1.65.10"
    )

    // InnerTubeX v0.14.0 (v1.9, GPL-3.0 — el repo ya es público): el
    // extractor que usa BitChord. Hace en proceso lo que el resolve a
    // mano no puede: elegir el cliente que sí da URL directa, descifrar
    // el player (QuackJS, sin motor JS en la app) y sacar los PO tokens.
    // Singleton perezoso: el extractor guarda la config del player
    // (TTL 3 h) y los programas compilados, así que crearlo por resolve
    // sería pagar la descarga del player en cada canción. Si la creación
    // falla (sin red al primer uso), el stack queda en null y el
    // resolve cae a la rotación de siempre sin romper nada.
    private data class InnerTubeXStack(
        val extractor: InnerTubeExtractor,
        val innerTube: InnerTube
    )

    // Fase 3.1 (H3c): el stack ya NO es `by lazy` con el null cacheado
    // para siempre: si su creación falló una vez (sin red al primer
    // uso), se reintenta en el siguiente resolve tras 60 s. Sin esto,
    // un fallo al primer uso dejaba el camino rápido muerto para todo
    // el proceso y todos los resolves caían a la rotación sin más aviso
    // que un log.
    private var innerTubeXStackCache: InnerTubeXStack? = null
    @Volatile
    private var innerTubeXStackFailedAtMs: Long = 0L
    @Volatile
    private var innerTubeXStackAttempted: Boolean = false

    private val innerTubeXStack: InnerTubeXStack?
        get() {
            innerTubeXStackCache?.let { return it }
            if (innerTubeXStackAttempted) {
                val sinceFailure = System.currentTimeMillis() - innerTubeXStackFailedAtMs
                if (sinceFailure < 60_000L) return null
            }
            synchronized(this) {
                innerTubeXStackCache?.let { return it }
                if (innerTubeXStackAttempted) {
                    val sinceFailure =
                        System.currentTimeMillis() - innerTubeXStackFailedAtMs
                    if (sinceFailure < 60_000L) return null
                }
                innerTubeXStackAttempted = true
                val created = runCatching {
                    // InnerTubeX manda el body del player como JSON (PlayerBody):
                    // sin ContentNegotiation Ktor no puede serializarlo y el
                    // extract falla con NETWORK antes de tocar YouTube. Es el
                    // mismo setup que usan los tests de la librería.
                    val httpClient = HttpClient(OkHttp) {
                        install(ContentNegotiation) {
                            json(Json { ignoreUnknownKeys = true })
                        }
                    }
                    val innerTube = InnerTube(httpClient = httpClient)
                    val configStore = RemotePlayerConfigStore(
                        httpClient = innerTube.httpClient,
                        repository = PlayerConfigRepository.disabled(),
                    )
                    val cipher = YouTubeCipherService(innerTube.httpClient, configStore)
                    val extractor = InnerTubeExtractor(
                        configParser = YtConfigParserImpl(
                            innerTube.httpClient, innerTube, configStore, cipherService = cipher
                        ),
                        cipherService = cipher,
                        innerTube = innerTube,
                    )
                    InnerTubeXStack(extractor, innerTube)
                }.onFailure {
                    AppLog.logAction(context, "innertubeX: no se pudo crear (${it.message})")
                    innerTubeXStackFailedAtMs = System.currentTimeMillis()
                }.getOrNull()
                innerTubeXStackCache = created
                return created
            }
        }

    // LETRAS (v1.10.2, cadena de BitChord, verificada en vivo
    // 2026-12-07: LRCLIB /api/get + /api/search, lrc.red
    // search.json + /s/{ISRC}.ttml y Unison responden; YTM y el
    // transcript de InnerTubeX se conservan como fuentes). pick()
    // de BitChord: gana el primer resultado con tiempos por palabra,
    // si no el primer line-synced, si no el primer plano. Las 5
    // fuentes se piden EN PARALELO (cada una con su timeout de 6 s)
    // para no sumar latencias.
    // Fase 4.0 (barrido por sílaba): `syllables` trae los <span> del
    // TTML de Apple con SU timing (p. ej. "Fuerza regida" 1:12–1:29
    // con 6 sílabas Fu-er-za re-gi-da). Solo cuando el proveedor da
    // el timing por sílaba (≥2 piezas con tiempo propio): si la
    // palabra es una sola pieza, va vacío y el barrido es por palabra;
    // si no hay palabras, por línea. NUNCA se inventan tiempos.
    data class LyricWord(
        val text: String,
        val startMs: Long,
        val endMs: Long,
        val syllables: List<LyricWord> = emptyList()
    )
    // Fase 3.11: `singer` es el agente del TTML de Apple (`ttm:agent`
    // del <p>, p. ej. "v1"/"v2" — un identificador, NO un nombre: el
    // proveedor no trae el nombre del cantante por línea) y
    // `background` el texto de las voces traseras (`ttm:role="x-bg"`,
    // que antes se tiraba). LRC/YTM/LRCLIB no traen cantante por
    // línea: ahí singer es null y el lado se decide por solape (ver
    // la vista de letra en Dart).
    data class LyricLine(
        val text: String,
        val startMs: Long,
        val endMs: Long? = null,
        val words: List<LyricWord> = emptyList(),
        val singer: String? = null,
        val background: String? = null,
        // Tiempos de las voces traseras (x-bg con spans): el
        // subrenglón solo sale cuando el proveedor indica esa
        // parte y lleva su propio barrido.
        val backgroundWords: List<LyricWord> = emptyList()
    )

    // Resultado del fetch de letra (v1.10.3, punto 5): además de las
    // líneas, el nombre para mostrar del proveedor ganador, para
    // enseñarlo en la vista de letra ("Lyrics by LRCLIB").
    data class LyricsResult(val lines: List<LyricLine>, val source: String)

    suspend fun fetchLyrics(
        videoId: String,
        title: String,
        artist: String,
        durationMs: Long
    ): Result<LyricsResult> =
        withContext(Dispatchers.IO) {
            runCatching {
                val results = coroutineScope {
                    listOf(
                        async { runCatching { fetchLyricsLrcRed(title, artist, durationMs) }.getOrNull() },
                        async { runCatching { fetchLyricsLrclib(title, artist, durationMs) }.getOrNull() },
                        async { runCatching { fetchLyricsUnison(title, artist, durationMs) }.getOrNull() },
                        async { runCatching { fetchLyricsYtm(videoId) }.getOrNull() },
                        async { runCatching { fetchLyricsTranscript(videoId) }.getOrNull() }
                    ).awaitAll()
                }
                // pick(): word-synced primero, luego line-synced, luego plano.
                val picked = results.firstOrNull { lines ->
                    !lines.isNullOrEmpty() && lines.any { it.words.isNotEmpty() }
                } ?: results.firstOrNull { lines ->
                    !lines.isNullOrEmpty() && lines.any { it.startMs > 0 }
                } ?: results.firstOrNull { !it.isNullOrEmpty() }
                if (picked.isNullOrEmpty()) error("sin letra para esta canción")
                val source = when {
                    results.getOrNull(0) === picked -> "lrc.red"
                    results.getOrNull(1) === picked -> "LRCLIB"
                    results.getOrNull(2) === picked -> "Unison"
                    results.getOrNull(3) === picked -> "YouTube Music"
                    else -> "InnerTubeX"
                }
                // (v1.10.5, F1): el TTML word-synced del ganador a
                // veces empieza tarde — el de Unison para "OLIVIA LA
                // FLAKA" arranca en 10.32 s y faltan las 4 primeras
                // líneas, que LRCLIB sí trae desde 0.03 s. Si el
                // ganador word-synced empieza después de 3 s y alguna
                // fuente line-synced cubre antes de ese instante, se
                // fusionan sus líneas previas delante del ganador y se
                // re-normaliza. El crédito sigue siendo el del ganador.
                val firstStart = picked.minOfOrNull { it.startMs } ?: 0L
                val merged = if (picked.any { it.words.isNotEmpty() } && firstStart > 3000L) {
                    val lineSynced = results.firstOrNull { lines ->
                        !lines.isNullOrEmpty() && lines.none { it.words.isNotEmpty() } &&
                            lines.any { it.startMs > 0 }
                    }
                    // (v1.11.0): del prefijo se excluye la línea con el
                    // mismo texto que la primera del ganador (p. ej. la
                    // de 10.04 s de LRCLIB duplica la de 10.32 s de
                    // Unison para "OLIVIA LA FLAKA").
                    val firstText = picked.minByOrNull { it.startMs }
                        ?.text?.let(::normalizeText)
                    val prefix = lineSynced
                        ?.filter {
                            it.startMs < firstStart &&
                                normalizeText(it.text) != firstText
                        }.orEmpty()
                    if (prefix.isNotEmpty()) prefix + picked else picked
                } else picked
                // (v1.10.4): normalizar intervalos antes de entregar.
                val normalized = normalizeLyricLines(merged)
                AppLog.logAction(
                    context,
                    "letras $source: $videoId -> ${normalized.size} líneas " +
                        "(wordSync=${normalized.any { it.words.isNotEmpty() }})"
                )
                LyricsResult(normalized, source)
            }.onFailure {
                AppLog.logAction(context, "letras FALLO ($videoId): ${it.message}")
            }
        }

    // Normalización de intervalos (v1.10.4, como BitChord LyricLine.kt
    // y LyricFocus.kt): ordena por startMs; si dos líneas comparten el
    // mismo startMs Y el mismo texto se queda una sola (la que trae
    // tiempos por palabra, si no la más larga). Fase 3.11 (dueto): el
    // endMs del proveedor se respeta TAMBIÉN cuando se pasa del
    // inicio de la siguiente línea — ese solape es real (dos voces a
    // la vez) y antes se recortaba, así que la primera voz se
    // "apuraba" para pasar a la otra. Sin endMs del proveedor se usa
    // el inicio de la siguiente línea como fin (última línea: fin de
    // su última palabra + 2 s). La distancia a la siguiente línea NO
    // es evidencia de fin (BitChord es explícito), así que un endMs
    // del proveedor más corto que el siguiente inicio se respeta tal
    // cual. La activa es cada línea cuyo intervalo [startMs, endMs)
    // contiene la posición; en los huecos, ninguna.
    private fun normalizeLyricLines(lines: List<LyricLine>): List<LyricLine> {
        val sorted = lines.filter { it.text.isNotBlank() }.sortedBy { it.startMs }
        // Fase 3.11: el dedupe es por (inicio, texto normalizado):
        // dos voces que empiezan a la vez con texto DISTINTO son un
        // dueto y se quedan las dos; solo se funde el duplicado real
        // (mismo inicio y mismo texto, p. ej. del prefijo fusionado).
        val deduped = sorted.groupBy { it.startMs to normalizeText(it.text) }.values.map { group ->
            group.maxWithOrNull(
                compareBy<LyricLine> { it.words.isNotEmpty() }.thenBy { it.text.length }
            ) ?: group.first()
        }.sortedBy { it.startMs }
        return deduped.mapIndexed { index, line ->
            val nextStart = deduped.getOrNull(index + 1)?.startMs
            val end = when {
                line.endMs != null && line.endMs > line.startMs -> line.endMs
                nextStart != null && nextStart > line.startMs -> nextStart
                else -> {
                    val lastWordEnd = line.words.maxOfOrNull { it.endMs }
                    if (lastWordEnd != null && lastWordEnd > line.startMs) lastWordEnd
                    else null
                }
            }
            // Fase 3.9 (orden del usuario 2026-12-09: "ponla como la
            // da el proveedor"): las líneas sin tiempos por palabra
            // se quedan SIN palabras — solo los tiempos de línea del
            // proveedor. Sin síntesis: el barrido por palabra solo
            // existe cuando el proveedor trae wordSync=true (como
            // La Matraca de lrc.red) con sus tiempos exactos.
            line.copy(endMs = end)
        }
    }

    // Transcript de InnerTubeX (respaldo de la v1.10): líneas con tiempo.
    private suspend fun fetchLyricsTranscript(videoId: String): List<LyricLine>? {
        val stack = innerTubeXStack ?: return null
        val cues = stack.innerTube.transcriptCues(YouTubeClient.WEB_REMIX, videoId)
        val lines = cues
            .filter { it.text.isNotBlank() }
            .map { LyricLine(text = it.text.trim(), startMs = it.startMs) }
        return lines.takeIf { it.isNotEmpty() }
    }

    // ---- HTTP común de los proveedores de letras (BitChord
    // LyricsHttp.kt: timeout corto, 6 s; una letra que llega tarde no
    // sirve y los respaldos son mejor respuesta). ----
    private fun lyricsGetText(url: String): String? {
        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 6000
            readTimeout = 6000
            setRequestProperty("User-Agent", LYRICS_USER_AGENT)
            setRequestProperty("Accept", "application/json")
        }
        try {
            if (connection.responseCode != HttpURLConnection.HTTP_OK) return null
            return connection.inputStream.bufferedReader(Charsets.UTF_8)
                .use { it.readText() }
        } catch (_: Exception) {
            return null
        } finally {
            connection.disconnect()
        }
    }

    // ---- LRCLIB (https://lrclib.net/docs, verificado en vivo):
    // GET /api/get?track_name&artist_name&duration (segundos, ±2 s)
    // y si falla GET /api/search?track_name&artist_name (gana la de
    // duración más cercana). Respuesta: syncedLyrics en LRC
    // [mm:ss.xx] (a veces enhanced con <mm:ss.xx> por palabra) o
    // plainLyrics. Sin key. ----
    private fun fetchLyricsLrclib(
        title: String,
        artist: String,
        durationMs: Long
    ): List<LyricLine>? {
        val cleanTitle = cleanTrackTitle(title)
        val cleanArtist = artist.trim()
        if (cleanTitle.isBlank() || cleanArtist.isBlank()) return null
        val seconds = (durationMs / 1000).toInt()
        val exactUrl = "https://lrclib.net/api/get" +
            "?track_name=${URLEncoder.encode(cleanTitle, "UTF-8")}" +
            "&artist_name=${URLEncoder.encode(cleanArtist, "UTF-8")}" +
            "&duration=$seconds"
        var synced = lyricsGetText(exactUrl)
            ?.let { runCatching { parseLrclibRecord(JSONObject(it)) }.getOrNull() }
        if (synced.isNullOrEmpty()) {
            val searchUrl = "https://lrclib.net/api/search" +
                "?track_name=${URLEncoder.encode(cleanTitle, "UTF-8")}" +
                "&artist_name=${URLEncoder.encode(cleanArtist, "UTF-8")}"
            val body = lyricsGetText(searchUrl) ?: return null
            val hits = runCatching { JSONArray(body) }.getOrNull() ?: return null
            var best: List<LyricLine>? = null
            var bestDiff = Double.MAX_VALUE
            for (i in 0 until hits.length()) {
                val rec = hits.optJSONObject(i) ?: continue
                val lines = parseLrclibRecord(rec) ?: continue
                // Sin duración conocida no hay con qué desempatar: gana
                // el primer hit (el orden del buscador), no el más corto.
                val diff = if (seconds > 0) {
                    kotlin.math.abs(rec.optDouble("duration", 0.0) - seconds)
                } else 0.0
                if (diff < bestDiff) {
                    bestDiff = diff
                    best = lines
                }
            }
            synced = best
        }
        return synced?.takeIf { it.isNotEmpty() }
    }

    private fun parseLrclibRecord(rec: JSONObject): List<LyricLine>? {
        val synced = rec.optString("syncedLyrics").takeIf { it.isNotBlank() }
        if (synced != null) return parseLrc(synced).takeIf { it.isNotEmpty() }
        val plain = rec.optString("plainLyrics").takeIf { it.isNotBlank() } ?: return null
        return plain.lineSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .map { LyricLine(it, 0L) }
            .toList()
            .takeIf { it.isNotEmpty() }
    }

    // ---- lrc.red (BitChord LrcRed.kt, verificado en vivo):
    // GET /search.json?q={título artista} -> hits con isrc, title,
    // artist, duration (seg). best() estricto: mismo título base,
    // mismas palabras de versión, ≥1 artista compartido, duración
    // ±3 s. Luego GET /s/{ISRC}.ttml (TTML de Apple, por sílaba). ----
    private fun fetchLyricsLrcRed(
        title: String,
        artist: String,
        durationMs: Long
    ): List<LyricLine>? {
        val query = "${cleanTrackTitle(title)} ${artist.trim()}".trim()
        if (query.isBlank()) return null
        val body = lyricsGetText(
            "https://lrc.red/search.json?q=${URLEncoder.encode(query, "UTF-8")}"
        ) ?: return null
        val hits = runCatching { JSONObject(body).optJSONArray("hits") }.getOrNull()
            ?: return null
        val seconds = durationMs / 1000.0
        var best: JSONObject? = null
        var bestDiff = Double.MAX_VALUE
        for (i in 0 until hits.length()) {
            val hit = hits.optJSONObject(i) ?: continue
            val isrc = hit.optString("isrc")
                .takeIf { ISRC_REGEX.matches(it) } ?: continue
            if (!sameRecording(
                    hit.optString("title"), title,
                    hit.optString("artist"), artist
                )
            ) continue
            val hitDuration = hit.optDouble("duration", -1.0)
            val diff = if (durationMs > 0 && hitDuration > 0) {
                kotlin.math.abs(hitDuration - seconds)
            } else 0.0
            if (diff > 3.0) continue
            if (diff < bestDiff) {
                bestDiff = diff
                best = hit
            }
        }
        val isrc = best?.optString("isrc") ?: return null
        val ttml = lyricsGetText("https://lrc.red/s/$isrc.ttml") ?: return null
        return parseTtml(ttml).takeIf { it.isNotEmpty() }
    }

    // ---- Unison (BitChord Unison.kt, verificado en vivo: el endpoint
    // responde; para esta canción devolvió NOT_FOUND, que es un miss
    // válido): GET /lyrics?song&artist&duration (seg) -> JSON
    // {success, data{lyrics, format ttml|lrc, syncType
    // wordsync|linesync|plain}}. ----
    private fun fetchLyricsUnison(
        title: String,
        artist: String,
        durationMs: Long
    ): List<LyricLine>? {
        val seconds = durationMs / 1000
        val url = StringBuilder("https://unison.boidu.dev/lyrics")
            .append("?song=${URLEncoder.encode(cleanTrackTitle(title), "UTF-8")}")
            .append("&artist=${URLEncoder.encode(artist.trim(), "UTF-8")}")
        if (seconds > 0) url.append("&duration=$seconds")
        val body = lyricsGetText(url.toString()) ?: return null
        val root = runCatching { JSONObject(body) }.getOrNull() ?: return null
        if (!root.optBoolean("success", false)) return null
        val data = root.optJSONObject("data") ?: return null
        val lyrics = data.optString("lyrics").takeIf { it.isNotBlank() } ?: return null
        val lines = when {
            data.optString("format").equals("ttml", ignoreCase = true) ->
                parseTtml(lyrics)
            data.optString("syncType").equals("plain", ignoreCase = true) ->
                lyrics.lineSequence()
                    .map { it.trim() }
                    .filter { it.isNotEmpty() }
                    .map { LyricLine(it, 0L) }
                    .toList()
            else -> parseLrc(lyrics)
        }
        return lines.takeIf { it.isNotEmpty() }
    }

    // ---- LRC (BitChord LrcLib.parseLrc, simplificado): [mm:ss.xx]
    // por línea, varios stamps por línea (coro repetido) y stamps de
    // palabra <mm:ss.xx> (enhanced A2) que se agrupan en palabras.
    // El end de cada palabra es el inicio de la siguiente; la última
    // palabra de la línea termina donde empieza la siguiente línea. ----
    private fun parseLrc(lrc: String): List<LyricLine> {
        val raw = mutableListOf<Triple<Long, String, List<LyricWord>>>()
        for (line in lrc.lineSequence()) {
            val stamps = LRC_STAMP.findAll(line).toList()
            if (stamps.isEmpty()) continue
            val body = line.substring(stamps.last().range.last + 1)
            val text = body.replace(LRC_WORD_STAMP, "").trim()
            if (text.isEmpty()) continue
            val words = parseLrcWords(body)
            for (match in stamps) {
                val (minutes, seconds, fraction) = match.destructured
                raw += Triple(lrcMs(minutes, seconds, fraction), text, words)
            }
        }
        val sorted = raw.sortedBy { it.first }
        return sorted.mapIndexed { index, (start, text, words) ->
            val nextStart = sorted.getOrNull(index + 1)?.first
            val fixedWords = words.mapIndexed { wi, word ->
                val end = when {
                    wi + 1 < words.size -> words[wi + 1].startMs
                    nextStart != null -> nextStart
                    else -> word.startMs
                }
                word.copy(endMs = maxOf(end, word.startMs + 100L))
            }
            LyricLine(text, start, endMs = nextStart, words = fixedWords)
        }
    }

    private fun parseLrcWords(body: String): List<LyricWord> {
        val marks = LRC_WORD_STAMP.findAll(body).toList()
        if (marks.isEmpty()) return emptyList()
        val runs = marks.mapIndexed { index, mark ->
            val until = marks.getOrNull(index + 1)?.range?.first ?: body.length
            val (minutes, seconds, fraction) = mark.destructured
            lrcMs(minutes, seconds, fraction) to
                body.substring(mark.range.last + 1, until)
        }
        val words = mutableListOf<LyricWord>()
        val current = StringBuilder()
        var currentStart = 0L
        var started = false
        fun flush(endMs: Long) {
            val text = current.toString().trim()
            current.setLength(0)
            if (text.isNotEmpty() && started) {
                words += LyricWord(text, currentStart, endMs)
            }
            started = false
        }
        for ((index, run) in runs.withIndex()) {
            val (startMs, text) = run
            if (text.isBlank()) continue
            if (text.first().isWhitespace() && started) flush(startMs)
            if (!started) {
                currentStart = startMs
                started = true
            }
            current.append(text.trim())
            if (text.last().isWhitespace()) {
                flush(runs.getOrNull(index + 1)?.first ?: startMs)
            }
        }
        flush(runs.last().first + 1000L)
        return words
    }

    private fun lrcMs(minutes: String, seconds: String, fraction: String): Long {
        val fractionMs = when (fraction.length) {
            2 -> fraction.toLong() * 10
            3 -> fraction.toLong()
            else -> 0L
        }
        return minutes.toLong() * 60_000 + seconds.toLong() * 1_000 + fractionMs
    }

    // ---- TTML de Apple (BitChord TtmlLyrics.kt, simplificado): <p>
    // por línea, <span begin/end> por sílaba; las sílabas pegadas sin
    // espacio son una sola palabra. Se ignoran traducción,
    // romanización y coros (x-bg): el barrido sigue solo la voz
    // principal. Parser DOM con endurecimiento XXE (como BitChord). ----
    private fun parseTtml(ttml: String): List<LyricLine> {
        return runCatching {
            val factory = DocumentBuilderFactory.newInstance().apply {
                isNamespaceAware = false
                runCatching {
                    setFeature(
                        "http://apache.org/xml/features/disallow-doctype-decl",
                        true
                    )
                }
                runCatching {
                    setFeature(
                        "http://xml.org/sax/features/external-general-entities",
                        false
                    )
                }
                runCatching {
                    setFeature(
                        "http://xml.org/sax/features/external-parameter-entities",
                        false
                    )
                }
                runCatching { setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true) }
                runCatching { isExpandEntityReferences = false }
            }
            val document = factory.newDocumentBuilder()
                .parse(InputSource(StringReader(ttml)))
            val paragraphs = document.getElementsByTagName("p")
            val lines = mutableListOf<LyricLine>()
            for (i in 0 until paragraphs.length) {
                val paragraph = paragraphs.item(i) as? Element ?: continue
                ttmlLineFrom(paragraph)?.let { lines += it }
            }
            val sorted = lines.sortedBy { it.startMs }
            // Fase 3.11 (dueto): el `end` del proveedor se respeta
            // tal cual — si se pasa del inicio de la siguiente línea,
            // las dos voces suenan a la vez y la vista las muestra
            // juntas. Solo cuando el proveedor NO trae `end` se usa
            // el inicio de la siguiente como fin (antes se pisaba
            // siempre con el siguiente inicio y el solape se perdía).
            sorted.mapIndexed { index, line ->
                line.copy(
                    endMs = line.endMs
                        ?: sorted.getOrNull(index + 1)?.startMs
                )
            }
        }.getOrDefault(emptyList())
    }

    private fun ttmlLineFrom(paragraph: Element): LyricLine? {
        val pieces = mutableListOf<TtmlPiece>()
        collectTtml(paragraph, pieces)
        // Fase 3.11: cantante y voces traseras del TTML de Apple.
        // `ttm:agent` del <p> (p. ej. "v1"/"v2") es el identificador
        // de la voz — la vista lo usa para poner cada voz de un lado.
        // Las voces traseras (`ttm:role="x-bg"`) antes se tiraban en
        // collectTtml; ahora se recogen como `background` y la vista
        // las pone en subrenglón chiquito y atenuado bajo su línea.
        val agent = paragraph.getAttribute("ttm:agent")
            .takeIf { it.isNotBlank() }
            ?: paragraph.getAttribute("agent").takeIf { it.isNotBlank() }
        val background = collectTtmlBackground(paragraph)
            .takeIf { it.isNotBlank() }
        val backgroundWords = collectTtmlBackgroundWords(paragraph)
        val words = mergeTtmlWords(pieces)
        if (words.isEmpty()) {
            // TTML por línea: <p> con stamp y texto sin spans.
            val text = paragraph.textContent?.trim().orEmpty()
            val begin = ttmlTime(paragraph.getAttribute("begin")) ?: return null
            if (text.isEmpty()) return null
            val end = ttmlTime(paragraph.getAttribute("end"))?.takeIf { it > begin }
            return LyricLine(text, begin, endMs = end, singer = agent, background = background, backgroundWords = backgroundWords)
        }
        val begin = ttmlTime(paragraph.getAttribute("begin")) ?: words.first().startMs
        return LyricLine(
            text = words.joinToString(" ") { it.text },
            startMs = minOf(begin, words.first().startMs),
            endMs = ttmlTime(paragraph.getAttribute("end")),
            words = words,
            singer = agent,
            background = background,
            backgroundWords = backgroundWords
        )
    }

    /// Texto de las voces traseras de un <p> de TTML: el contenido de
    /// los elementos con `ttm:role="x-bg"` (sin entrar en ellos dos
    /// veces si van anidados). Solo el texto, sin tiempos: el
    /// subrenglón de la vista es estático.
    private fun collectTtmlBackground(node: Node): String {
        val parts = mutableListOf<String>()
        fun walk(current: Node) {
            val children = current.childNodes
            for (i in 0 until children.length) {
                val child = children.item(i) ?: continue
                if (child is Element && ttmlRole(child) == "x-bg") {
                    child.textContent?.trim()?.takeIf { it.isNotEmpty() }
                        ?.let { parts += it }
                } else {
                    walk(child)
                }
            }
        }
        walk(node)
        return parts.joinToString(" ")
    }

    /// Palabras con tiempo de las voces traseras (x-bg): las
    /// piezas cronometradas dentro de cada elemento x-bg, con el
    /// mismo merge de sílabas que la voz principal.
    private fun collectTtmlBackgroundWords(node: Node): List<LyricWord> {
        val pieces = mutableListOf<TtmlPiece>()
        fun walk(current: Node) {
            val children = current.childNodes
            for (i in 0 until children.length) {
                val child = children.item(i) ?: continue
                if (child is Element && ttmlRole(child) == "x-bg") {
                    collectTtmlPieces(child, pieces)
                } else {
                    walk(child)
                }
            }
        }
        walk(node)
        return mergeTtmlWords(pieces)
    }

    private fun collectTtmlPieces(node: Node, out: MutableList<TtmlPiece>) {
        val children = node.childNodes
        for (i in 0 until children.length) {
            when (val child = children.item(i)) {
                is Element -> {
                    val role = ttmlRole(child)
                    if (role in setOf("x-translation", "x-roman")) continue
                    val begin = ttmlTime(child.getAttribute("begin"))
                    val end = ttmlTime(child.getAttribute("end"))
                    if (begin != null && end != null && !hasTtmlTimedChild(child)) {
                        out += TtmlPiece.Timed(child.textContent.orEmpty(), begin, end)
                    } else {
                        collectTtmlPieces(child, out)
                    }
                }
                else -> if (child.nodeType == Node.TEXT_NODE) {
                    val text = child.textContent.orEmpty()
                    if (text.isNotEmpty()) out += TtmlPiece.Text(text)
                }
            }
        }
    }

    private fun collectTtml(node: Node, out: MutableList<TtmlPiece>) {
        val children = node.childNodes
        for (i in 0 until children.length) {
            when (val child = children.item(i)) {
                is Element -> {
                    val role = ttmlRole(child)
                    if (role in setOf("x-translation", "x-roman", "x-bg")) continue
                    val begin = ttmlTime(child.getAttribute("begin"))
                    val end = ttmlTime(child.getAttribute("end"))
                    if (begin != null && end != null && !hasTtmlTimedChild(child)) {
                        out += TtmlPiece.Timed(child.textContent.orEmpty(), begin, end)
                    } else {
                        collectTtml(child, out)
                    }
                }
                else -> if (child.nodeType == Node.TEXT_NODE) {
                    val text = child.textContent.orEmpty()
                    if (text.isNotEmpty()) out += TtmlPiece.Text(text)
                }
            }
        }
    }

    private fun hasTtmlTimedChild(element: Element): Boolean {
        val children = element.childNodes
        for (i in 0 until children.length) {
            val child = children.item(i) as? Element ?: continue
            if (child.getAttribute("begin").isNotEmpty() || hasTtmlTimedChild(child)) {
                return true
            }
        }
        return false
    }

    private fun ttmlRole(element: Element): String {
        element.getAttribute("ttm:role").takeIf { it.isNotEmpty() }?.let { return it }
        val attributes = element.attributes ?: return ""
        for (i in 0 until attributes.length) {
            val attribute = attributes.item(i) ?: continue
            if (attribute.nodeName == "ttm:role" || attribute.localName == "role") {
                return attribute.nodeValue.orEmpty()
            }
        }
        return ""
    }

    private fun mergeTtmlWords(pieces: List<TtmlPiece>): List<LyricWord> {
        val words = mutableListOf<LyricWord>()
        val current = StringBuilder()
        // Fase 4.0 (barrido por sílaba): las piezas con tiempo de la
        // palabra en curso. Al cerrar la palabra, si son ≥2 y la
        // palabra no mezcló texto sin tiempo, van como `syllables`
        // con su timing del proveedor; si no, la palabra queda sin
        // sílabas y el barrido es por palabra (nunca se inventa).
        val currentPieces = mutableListOf<LyricWord>()
        var currentHasUntimed = false
        var start = 0L
        var end = 0L
        var timed = false
        fun flush() {
            val text = current.toString().trim()
            current.setLength(0)
            if (text.isNotEmpty() && timed) {
                val syllables =
                    if (currentPieces.size >= 2 && !currentHasUntimed) {
                        currentPieces.toList()
                    } else {
                        emptyList()
                    }
                words += LyricWord(text, start, end, syllables)
            }
            currentPieces.clear()
            currentHasUntimed = false
            timed = false
        }
        for (piece in pieces) {
            when (piece) {
                is TtmlPiece.Text -> when {
                    piece.text.isBlank() -> flush()
                    timed -> {
                        current.append(piece.text)
                        currentHasUntimed = true
                    }
                    else -> Unit
                }
                is TtmlPiece.Timed -> {
                    if (piece.text.isBlank()) continue
                    if (piece.text.first().isWhitespace()) flush()
                    if (current.isEmpty()) start = piece.start
                    current.append(piece.text.trim())
                    currentPieces += LyricWord(piece.text.trim(), piece.start, piece.end)
                    end = piece.end
                    timed = true
                    if (piece.text.last().isWhitespace()) flush()
                }
            }
        }
        flush()
        return words
    }

    // Reloj TTML: 27.395, 1:05.20, 1:02:03.4, o número con s/ms.
    private fun ttmlTime(value: String?): Long? {
        val raw = value?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        if (raw.endsWith("ms")) return raw.dropLast(2).toDoubleOrNull()?.toLong()
        val stripped = raw.removeSuffix("s")
        val parts = stripped.split(':')
        val seconds = when (parts.size) {
            1 -> parts[0].toDoubleOrNull()
            2 -> parts[0].toDoubleOrNull()?.let { m ->
                parts[1].toDoubleOrNull()?.let { m * 60 + it }
            }
            3 -> parts[0].toDoubleOrNull()?.let { h ->
                parts[1].toDoubleOrNull()?.let { m ->
                    parts[2].toDoubleOrNull()?.let { h * 3600 + m * 60 + it }
                }
            }
            else -> null
        } ?: return null
        return (seconds * 1000).toLong()
    }

    private sealed interface TtmlPiece {
        data class Text(val text: String) : TtmlPiece
        data class Timed(val text: String, val start: Long, val end: Long) : TtmlPiece
    }

    // ---- matching de grabación (BitChord LrcRed.best): título base
    // igual, mismas palabras de versión, ≥1 artista compartido. ----
    private fun sameRecording(
        hitTitle: String,
        title: String,
        hitArtist: String,
        artist: String
    ): Boolean {
        if (coreTitle(hitTitle) != coreTitle(title)) return false
        if (versionWordsOf(hitTitle) != versionWordsOf(title)) return false
        val wanted = splitArtists(artist)
        if (wanted.isEmpty()) return true
        return splitArtists(hitArtist).any { it in wanted }
    }

    private fun coreTitle(title: String): String {
        val noBracket = title
            .replace(Regex("""[(\[][^)\]]*[)\]]"""), " ")
            .substringBefore(" - ")
        return normalizeText(noBracket).ifEmpty { normalizeText(title) }
    }

    private fun versionWordsOf(title: String): Set<String> {
        val extras = Regex("""[(\[][^)\]]*[)\]]""")
            .findAll(title).joinToString(" ") { it.value } +
            " " + title.substringAfter(" - ", "")
        return normalizeText(extras).split(' ').filter { it in VERSION_WORDS }.toSet()
    }

    private fun splitArtists(artist: String): Set<String> =
        artist.split(ARTIST_SEPARATORS).map(::normalizeText)
            .filter { it.isNotEmpty() }.toSet()

    private fun normalizeText(value: String): String =
        Normalizer.normalize(value, Normalizer.Form.NFD)
            .replace(Regex("""\p{Mn}+"""), "")
            .lowercase(Locale.ROOT)
            .map { if (it.isLetterOrDigit()) it else ' ' }
            .joinToString("")
            .replace(Regex("""\s+"""), " ")
            .trim()

    // Limpieza de título ruidoso de YouTube (BitChord LrcLib.clean).
    private fun cleanTrackTitle(title: String): String = title
        .replace(TITLE_NOISE, " ")
        .substringBefore(" | ")
        .replace(Regex("""\s+"""), " ")
        .trim()
        .ifBlank { title }

    // Letra por la pestaña de YouTube Music (BitChord
    // YouTubeMusicLyrics.timedLyrics). Null si la canción no tiene
    // pestaña de letra o el browse no trae timedLyricsData.
    private fun fetchLyricsYtm(videoId: String): List<LyricLine>? {
        val nextRoot = ytmusicNextJson(videoId) ?: return null
        val tabs = nextRoot.optJSONObject("contents")
            ?.optJSONObject("singleColumnMusicWatchNextResultsRenderer")
            ?.optJSONObject("tabbedRenderer")
            ?.optJSONObject("watchNextTabbedResultsRenderer")
            ?.optJSONArray("tabs") ?: return null
        var browseId: String? = null
        var params: String? = null
        // La pestaña de letra tiene título "Letra" (es) o "Lyrics" (en)
        // y trae endpoint (no content). Respaldo (BitChord): el primer
        // browseEndpoint que aparezca.
        var fallback: JSONObject? = null
        for (i in 0 until tabs.length()) {
            val tab = tabs.optJSONObject(i)?.optJSONObject("tabRenderer") ?: continue
            val endpoint = tab.optJSONObject("endpoint")
                ?.optJSONObject("browseEndpoint") ?: continue
            if (fallback == null) fallback = endpoint
            val title = tab.optString("title", "")
            if (title.equals("Lyrics", ignoreCase = true) ||
                title.equals("Letra", ignoreCase = true)
            ) {
                browseId = endpoint.optString("browseId").takeIf { it.isNotBlank() }
                params = endpoint.optString("params").takeIf { it.isNotBlank() }
                break
            }
        }
        if (browseId == null) {
            browseId = fallback?.optString("browseId")?.takeIf { it.isNotBlank() }
                ?: return null
            params = fallback?.optString("params")?.takeIf { it.isNotBlank() }
        }
        val page = ytmusicBrowseMobileJson(browseId, params) ?: return null
        val timed = findJsonArray(page, "timedLyricsData") ?: return null
        val lines = mutableListOf<LyricLine>()
        for (i in 0 until timed.length()) {
            val line = timed.optJSONObject(i) ?: continue
            val text = line.optString("lyricLine", "").trim()
            if (text.isEmpty()) continue
            val cue = line.optJSONObject("cueRange")
            val start = cue?.optString("startTimeMilliseconds")?.toLongOrNull() ?: continue
            val end = cue?.optString("endTimeMilliseconds")?.toLongOrNull()
                ?.takeIf { it > start }
            lines += LyricLine(text, start, endMs = end)
        }
        return lines.sortedBy { it.startMs }.takeIf { it.isNotEmpty() }
    }

    // POST next de YouTube Music (radio RDAMVM + solo audio), como en
    // fetchRecommendations. Es el que trae las pestañas (A
    // continuación / Letra / Comentarios / Relacionado).
    private fun ytmusicNextJson(
        videoId: String,
        useAuth: Boolean = true
    ): JSONObject? {
        val url = URL(
            "https://music.youtube.com/youtubei/v1/next" +
                "?key=AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
        )
        val body = "{\"context\":{\"client\":{\"clientName\":\"WEB_REMIX\"," +
            "\"clientVersion\":\"1.20240122.01.00\",\"hl\":\"es\",\"gl\":\"MX\"}}," +
            "\"videoId\":\"$videoId\",\"playlistId\":\"RDAMVM$videoId\"," +
            "\"isAudioOnly\":true}"
        val connection = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 15000
            readTimeout = 15000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty(
                "User-Agent",
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                    "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"
            )
            setRequestProperty("Origin", "https://music.youtube.com")
            setRequestProperty("Referer", "https://music.youtube.com/")
            // Conexiones: con cuenta, Inicio/buscar/recomendaciones
            // salen personalizados; sin cuenta, anónimo como antes.
            // Si la sesión está muerta, el llamador reintenta anónimo
            // (useAuth=false): la cuenta nunca tumba la música.
            if (useAuth) YouTubeSession.applyAuth(context, this)
        }
        try {
            connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            if (connection.responseCode != HttpURLConnection.HTTP_OK) {
                if (useAuth && YouTubeSession.isConnected(context)) {
                    return ytmusicNextJson(videoId, useAuth = false)
                }
                return null
            }
            val text = connection.inputStream.bufferedReader(Charsets.UTF_8)
                .use { it.readText() }
            return JSONObject(text)
        } finally {
            connection.disconnect()
        }
    }

    // POST browse como el cliente de teléfono (BitChord browseMobile):
    // ANDROID_MUSIC 7.21.50, SIN key en la URL, con los headers
    // X-YouTube-Client-Name 21 / X-YouTube-Client-Version 7.21.50.
    // Solo este cliente devuelve timedLyricsData; el web devuelve la
    // letra sin tiempos.
    private fun ytmusicBrowseMobileJson(
        browseId: String,
        params: String?,
        useAuth: Boolean = true
    ): JSONObject? {
        val url = URL("https://music.youtube.com/youtubei/v1/browse")
        val bodyObj = JSONObject().apply {
            put("context", JSONObject().apply {
                put("client", JSONObject().apply {
                    put("clientName", "ANDROID_MUSIC")
                    put("clientVersion", "7.21.50")
                    put("hl", "es")
                    put("gl", "MX")
                })
            })
            put("browseId", browseId)
            if (!params.isNullOrBlank()) put("params", params)
        }
        val connection = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 15000
            readTimeout = 15000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty(
                "User-Agent",
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                    "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"
            )
            setRequestProperty("Origin", "https://music.youtube.com")
            setRequestProperty("Referer", "https://music.youtube.com/")
            // Conexiones: con cuenta, Inicio/buscar/recomendaciones
            // salen personalizados; sin cuenta, anónimo como antes.
            // Si la sesión está muerta, el llamador reintenta anónimo
            // (useAuth=false): la cuenta nunca tumba la música.
            if (useAuth) YouTubeSession.applyAuth(context, this)
            setRequestProperty("X-YouTube-Client-Name", "21")
            setRequestProperty("X-YouTube-Client-Version", "7.21.50")
        }
        try {
            connection.outputStream.use {
                it.write(bodyObj.toString().toByteArray(Charsets.UTF_8))
            }
            if (connection.responseCode != HttpURLConnection.HTTP_OK) {
                if (useAuth && YouTubeSession.isConnected(context)) {
                    return ytmusicBrowseMobileJson(browseId, params, useAuth = false)
                }
                return null
            }
            val text = connection.inputStream.bufferedReader(Charsets.UTF_8)
                .use { it.readText() }
            return JSONObject(text)
        } finally {
            connection.disconnect()
        }
    }

    // Primer arreglo con este nombre en cualquier parte del JSON
    // (para timedLyricsData, que vive anidado en el browse).
    private fun findJsonArray(node: Any?, name: String): JSONArray? {
        return when (node) {
            is JSONObject -> {
                node.optJSONArray(name)?.let { return it }
                val keys = node.keys()
                while (keys.hasNext()) {
                    findJsonArray(node.opt(keys.next()), name)?.let { return it }
                }
                null
            }
            is JSONArray -> {
                for (i in 0 until node.length()) {
                    findJsonArray(node.opt(i), name)?.let { return it }
                }
                null
            }
            else -> null
        }
    }

    // Precalienta InnerTubeX al abrir la app (mientras él navega el
    // inicio): la primera extracción descarga la config del player y
    // compila el descifrador; si eso pasara al primer tap, la canción
    // tardaría segundos de más. Best-effort con timeout de 8 s (fase
    // 3.1, H3a: antes 20 s): si falla o no termina, el primer resolve
    // lo hace igual en caliente.
    suspend fun prewarmInnerTubeX() {
        val stack = innerTubeXStack ?: return
        val ok = runCatching {
            withTimeout(8_000L) { stack.extractor.prewarm() }
            true
        }.getOrDefault(false)
        AppLog.logAction(context, "innertubeX: prewarm ${if (ok) "listo" else "no listo"}")
    }

    // Intento 1 (v1.9): InnerTubeX. Solo audio: para video el extractor
    // devuelve video y audio por separado y el reproductor toca una
    // sola URL (el video quedaría sin sonido); el video sigue por la
    // rotación VISIONOS → ANDROID_VR, que devuelve progresivo con
    // audio. SABR (sabrBootstrap != null) tampoco es URL directa:
    // ExoPlayer no lo reproduce con el DataSource normal, así que cae
    // a la escalera. Los fallos permanentes (borrada, edad, explícito
    // no soportado) son NotPlayable; red, timeout o sin stream son
    // NoUrl y cae al siguiente intento.
    private suspend fun resolveViaInnerTubeX(videoId: String): PlayerOutcome {
        val stack = innerTubeXStack
            ?: return PlayerOutcome.NoUrl.also {
                AppLog.logAction(context, "innertubeX: sin stack, cae a la rotación")
            }
        val started = System.currentTimeMillis()
        val stream = try {
            withTimeout(8_000L) {
                stack.extractor.extract(
                    videoId = videoId,
                    hints = ContentHints(wantVideo = false).withStreamCapabilities(
                        allowHls = false,
                        allowSabr = false,
                        allowBoundedRange = true,
                        allowProgressive = false,
                    ),
                    audioQuality = AudioQuality.HIGH,
                )
            }
        } catch (e: TimeoutCancellationException) {
            AppLog.logAction(context, "innertubeX: timeout 8 s")
            return PlayerOutcome.NoUrl
        } catch (e: StreamResolveException) {
            val reason = when (e.reason) {
                StreamResolveException.Reason.UNAVAILABLE -> "video no disponible"
                StreamResolveException.Reason.AGE_RESTRICTED ->
                    "contenido con restricción de edad"
                StreamResolveException.Reason.EXPLICIT_UNSUPPORTED ->
                    "contenido explícito no soportado"
                else -> null
            }
            if (reason != null) {
                AppLog.logAction(context, "innertubeX: no reproducible ($reason)")
                return PlayerOutcome.NotPlayable(reason)
            }
            AppLog.logAction(context, "innertubeX FALLO: ${e.reason} (${e.message}; causa: ${e.cause?.message})")
            return PlayerOutcome.NoUrl
        } catch (e: Exception) {
            AppLog.logAction(context, "innertubeX FALLO: ${e.message} (causa: ${e.cause?.message})")
            return PlayerOutcome.NoUrl
        }
        val elapsed = System.currentTimeMillis() - started
        if (stream == null) {
            AppLog.logAction(context, "innertubeX: sin stream (${elapsed}ms)")
            return PlayerOutcome.NoUrl
        }
        if (stream.sabrBootstrap != null) {
            AppLog.logAction(context, "innertubeX: solo SABR, sin URL directa (${elapsed}ms)")
            return PlayerOutcome.NoUrl
        }
        val url = stream.audioUrl
        if (url.isBlank()) {
            AppLog.logAction(context, "innertubeX: sin URL de audio (${elapsed}ms)")
            return PlayerOutcome.NoUrl
        }
        AppLog.logAction(
            context,
            "innertubeX stream: itag ${stream.itag} en ${elapsed}ms " +
                "(cliente ${stream.clientName})"
        )
        return PlayerOutcome.Url(url)
    }

    // Resolve RÁPIDO con la API interna de YouTube (youtubei player):
    // un solo POST HTTP en Kotlin por cliente, sin Python ni yt-dlp.
    // Verificado: VISIONOS ~0.7 s con 5 audios con URL directa (251,
    // 140, 250, 139, 249); ANDROID_VR 0.39 s con 4 audios (251, 140,
    // 139, 249). Los clientes ANDROID/IOS/WEB_REMIX ya NO dan URL (solo
    // SABR, formatos sin URL), por eso el yt-dlp viejo fallaba y el
    // resolve con Python tarda ~25 s. Si el cliente no da URL, se usa
    // el siguiente de la rotación; solo como último recurso, yt-dlp
    // (plan B). La key es la pública embebida de YouTube (la usan todos
    // los clientes).
    private fun resolveViaPlayerClient(
        videoId: String,
        isVideo: Boolean,
        client: InnerTubeClient,
        bitrateTier: Int = 0,
        authenticated: Boolean = false,
    ): PlayerOutcome {
        val url = URL(
            "https://www.youtube.com/youtubei/v1/player" +
                "?key=AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
        )
        val body = "{\"context\":{\"client\":{\"clientName\":\"${client.clientName}\"," +
            "\"clientVersion\":\"${client.clientVersion}\",\"deviceMake\":\"${client.deviceMake}\"," +
            "\"deviceModel\":\"${client.deviceModel}\",\"osName\":\"${client.osName}\"," +
            "\"osVersion\":\"${client.osVersion}\"" +
            (client.androidSdkVersion?.let { ",\"androidSdkVersion\":$it" } ?: "") +
            ",\"hl\":\"es\",\"gl\":\"MX\"}}," +
            "\"videoId\":\"$videoId\",\"contentCheckOk\":true,\"racyCheckOk\":true}"
        val started = System.currentTimeMillis()
        val connection = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 5000
            readTimeout = 5000
            doOutput = true
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty("User-Agent", client.userAgent)
            client.xClientName?.let { setRequestProperty("X-YouTube-Client-Name", it) }
            client.xClientVersion?.let { setRequestProperty("X-YouTube-Client-Version", it) }
            // Conexiones: intento autenticado en paralelo (ver
            // resolveViaFastPath); si la cuenta no ayuda, los
            // intentos anónimos de siempre siguen en la carrera.
            if (authenticated) {
                YouTubeSession.applyAuth(context, this, "https://www.youtube.com")
            }
        }
        try {
            connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            if (connection.responseCode != HttpURLConnection.HTTP_OK) {
                AppLog.logAction(context, "${client.tag} player FALLO: HTTP ${connection.responseCode}")
                return PlayerOutcome.NoUrl
            }
            val text = connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            val root = JSONObject(text)
            // (a) LOGUEAR el status real: con "no reproducible" a secas
            // no se podía distinguir si la canción está borrada, si pide
            // login o si YouTube solo pidió recargar la página. (b) Solo
            // lo permanente es NotPlayable; LOGIN_REQUIRED o UNPLAYABLE
            // ("recargar la página") devuelven NoUrl para que la rotación
            // pruebe el siguiente cliente en vez de fallar de inmediato.
            val playability = root.optJSONObject("playabilityStatus")
            val statusValue = playability?.optString("status") ?: ""
            if (statusValue != "OK") {
                val reason = playability?.optString("reason") ?: ""
                AppLog.logAction(
                    context,
                    "${client.tag} player: status=$statusValue reason=$reason"
                )
                return if (isPermanentNotPlayable(reason)) {
                    PlayerOutcome.NotPlayable(reason.ifBlank { statusValue })
                } else {
                    PlayerOutcome.NoUrl
                }
            }
            val sd = root.optJSONObject("streamingData") ?: return PlayerOutcome.NoUrl
            val formats = mutableListOf<JSONObject>()
            sd.optJSONArray("adaptiveFormats")?.let { arr ->
                for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { formats += it }
            }
            sd.optJSONArray("formats")?.let { arr ->
                for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { formats += it }
            }
            val elapsed = System.currentTimeMillis() - started
            if (!isVideo) {
                val audio = formats.filter {
                    it.optString("mimeType").startsWith("audio/") &&
                        it.optString("url").isNotBlank()
                }
                // Fase 3.6 (escalera de itag): tier 0 prefiere opus 251,
                // luego 250, luego aac 140, o mayor bitrate. Tier 1
                // (red lenta) prefiere 140 AAC 128 kbps y luego 139;
                // tier 2 (red muy lenta) 139 AAC 48 kbps y luego 249
                // Opus 50 kbps. En los tiers bajos el respaldo es el
                // MENOR bitrate (no el mayor: el mayor sería el 251
                // que ya se sabe que no alcanza).
                val preferred = when (bitrateTier) {
                    1 -> intArrayOf(140, 139, 249)
                    2 -> intArrayOf(139, 249)
                    else -> intArrayOf(251, 250, 140, 139, 249)
                }
                val chosen = preferred.toList().firstNotNullOfOrNull { itag ->
                    audio.firstOrNull { it.optInt("itag") == itag }
                } ?: if (bitrateTier > 0) {
                    audio.minByOrNull { it.optInt("bitrate") }
                } else {
                    audio.maxByOrNull { it.optInt("bitrate") }
                }
                val chosenUrl = chosen?.optString("url")
                if (!chosenUrl.isNullOrBlank()) {
                    AppLog.logAction(
                        context,
                        "${client.tag} stream: itag ${chosen.optInt("itag")} en ${elapsed}ms"
                    )
                    return PlayerOutcome.Url(chosenUrl)
                }
                AppLog.logAction(context, "${client.tag} stream: sin audio con URL (${elapsed}ms)")
                return PlayerOutcome.NoUrl
            } else {
                // +134 video CON audio: progresivo ≤720p con pista
                // de audio (mimeType con mp4a). Antes se comparaba
                // el ANCHO contra 720 (un 720p mide 1280 de ancho):
                // casi nunca había progresivo y se caía al
                // manifiesto DASH/HLS, que sin media3-dash/hls no
                // se reproducía y el video quedaba mudo. Ahora
                // manda el ALTO y el manifiesto sí se reproduce.
                val video = formats.filter {
                    val mime = it.optString("mimeType")
                    mime.startsWith("video/") && it.optString("url").isNotBlank() &&
                        it.optInt("height", 0) in 1..720 && mime.contains("mp4a")
                }.maxByOrNull { it.optInt("height") }
                val videoUrl = video?.optString("url")
                if (!videoUrl.isNullOrBlank()) {
                    AppLog.logAction(
                        context,
                        "${client.tag} video: ${video.optInt("height")}p con audio en ${elapsed}ms"
                    )
                    return PlayerOutcome.Url(videoUrl)
                }
                // Sin progresivo: manifest DASH o HLS (video+audio
                // adaptativo; media3-dash/hls desde +134).
                val manifest = sd.optString("dashManifestUrl").takeIf { it.isNotBlank() }
                    ?: sd.optString("hlsManifestUrl").takeIf { it.isNotBlank() }
                if (manifest != null) {
                    AppLog.logAction(context, "${client.tag} video: manifest en ${elapsed}ms")
                    return PlayerOutcome.Url(manifest)
                }
                // Sin progresivo ni manifiesto: al menos el audio
                // suena; nunca un video mudo.
                val audioFallback = formats.filter {
                    it.optString("mimeType").startsWith("audio/") &&
                        it.optString("url").isNotBlank()
                }.maxByOrNull { it.optInt("bitrate") }?.optString("url")
                if (!audioFallback.isNullOrBlank()) {
                    AppLog.logAction(context, "${client.tag} video: solo audio (sin progresivo) en ${elapsed}ms")
                    return PlayerOutcome.Url(audioFallback)
                }
                AppLog.logAction(context, "${client.tag} video: sin formato con URL (${elapsed}ms)")
                return PlayerOutcome.NoUrl
            }
        } catch (e: Exception) {
            AppLog.logAction(context, "${client.tag} player FALLO: ${e.message}")
            return PlayerOutcome.NoUrl
        } finally {
            connection.disconnect()
        }
    }

    // Probe: antes de pasarle la URL a ExoPlayer, pedir bytes con LOS
    // headers del cliente que creó la URL (BitChord StreamResolver.probe
    // + PlayerClient.forStreamUrl): googlevideo compara los headers de
    // quien descarga con los de quien creó la URL; si no coinciden,
    // estrangula la descarga hasta hacerla lentísima o la rechaza con
    // 403 (eso es lo que hacía lenta la canción aunque el resolve fuera
    // de 0.5 s). El rango es de hasta 1 MB (no un token de 1 KB): una
    // URL con reservas sirve rangos chicos y niega los grandes, así que
    // un probe chico pasa y la reproducción muere a los ~50 s. Si el
    // archivo es largo, el rango empieza pasado el primer MB, que es
    // donde algunas URLs cortan. Se exigen 2xx + Content-Type de
    // audio/video/manifest + 16 KB reales leídos (una respuesta que se
    // queda en headers es un fallo). Si falla, el resolve cae al
    // siguiente perfil en vez de dejar la canción en "Cargando…" para siempre.
    private fun probeStreamUrl(url: String, isVideo: Boolean): Boolean {
        val started = System.currentTimeMillis()
        // Longitud del archivo, si la URL la trae (parámetro clen).
        val contentLength = Regex("[?&]clen=(\\d+)").find(url)
            ?.groupValues?.getOrNull(1)?.toLongOrNull()
        val rangeStart = if (contentLength != null &&
            contentLength > PROBE_AUTH_BOUNDARY_BYTES + PROBE_READ_BYTES
        ) {
            PROBE_AUTH_BOUNDARY_BYTES
        } else {
            0L
        }
        val rangeEnd = if (contentLength != null) {
            minOf(rangeStart + PROBE_RANGE_BYTES - 1, contentLength - 1)
        } else {
            rangeStart + PROBE_RANGE_BYTES - 1
        }
        val headers = streamClientHeaders(url)
        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 5000
            readTimeout = 5000
            setRequestProperty("Range", "bytes=$rangeStart-$rangeEnd")
            headers.forEach { (name, value) -> setRequestProperty(name, value) }
        }
        try {
            val code = connection.responseCode
            val contentType = connection.contentType.orEmpty()
            val okType = if (isVideo) {
                contentType.startsWith("video/") ||
                    contentType.contains("dash") ||
                    contentType.contains("mpegurl") ||
                    contentType.contains("mpd") ||
                    contentType.contains("m3u8")
            } else {
                // Audio: se acepta audio/* y también video/* (mp4/webm
                // progresivo). Cuando no hay URL directa de audio, yt-dlp
                // devuelve el mp4 progresivo (video+audio) y ExoPlayer
                // toca su pista de audio; antes el probe lo rechazaba y
                // la canción no sonaba aunque había URL válida. El probe
                // solo descarta respuestas que no son media (HTML/error).
                contentType.startsWith("audio/") ||
                    contentType.startsWith("video/")
            }
            // Cuántos bytes hay que leer de verdad: 4 KB, o el archivo
            // entero si es más chico (un manifest, por ejemplo). Fase
            // 3.7: eran 16 KB y el probe se comía 350-600 ms de cada
            // resolve a las velocidades medidas en el teléfono (el
            // probe corre en CADA resolve, también en los prefetches):
            // 4 KB bastan para comprobar que la URL sirve bytes de
            // media, y el resolve se acorta ~0.3-0.4 s. El rango
            // pedido sigue siendo de 1 MB; solo se leen 4 KB de él.
            val needBytes = minOf(
                PROBE_READ_BYTES,
                connection.contentLength.takeIf { it > 0 } ?: PROBE_READ_BYTES
            )
            var readTotal = 0
            val buffer = ByteArray(8192)
            runCatching {
                connection.inputStream.use { input ->
                    while (readTotal < needBytes) {
                        val n = input.read(buffer, 0, minOf(buffer.size, needBytes - readTotal))
                        if (n <= 0) break
                        readTotal += n
                    }
                }
            }
            val ok = code in 200..299 && okType && readTotal >= needBytes
            val elapsed = System.currentTimeMillis() - started
            AppLog.logAction(
                context,
                "probe stream: ${if (ok) "OK" else "RECHAZADO"} " +
                    "($code, $contentType, ${readTotal}B, ${elapsed}ms)"
            )
            return ok
        } catch (e: Exception) {
            AppLog.logAction(context, "probe stream FALLO: ${e.message}")
            return false
        } finally {
            connection.disconnect()
        }
    }

    companion object {
        /** La frontera tras la que algunas URLs niegan los rangos. */
        private const val PROBE_AUTH_BOUNDARY_BYTES = 1024L * 1024
        /** Ventana máxima del probe (y bytes que hay que leer de verdad). */
        private const val PROBE_RANGE_BYTES = 1024L * 1024
        private const val PROBE_READ_BYTES = 4 * 1024

        // Fase 3.5 (frente 2): timeouts del resolve. Cada intento yt-dlp
        // (plan B) corta a los 30 s — un yt-dlp que funciona tarda ~25 s
        // según lo medido — y la espera TOTAL de un resolve (ruta rápida
        // 25 s + 2 intentos yt-dlp de 30 s + probes) corta a los 120 s.
        // Sin estos dos, un resolve colgado era "Cargando…" para siempre
        // (carga inicial, sin watchdog) o un re-resolve trabado a media
        // canción con streamRefreshInFlight bloqueando más intentos.
        private const val YTDLP_STREAM_TIMEOUT_MS = 30_000L
        private const val RESOLVE_GLOBAL_TIMEOUT_MS = 120_000L

        // Constantes de los proveedores de letras (v1.10.2).
        const val LYRICS_USER_AGENT =
            "PocoyiTUBE (https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music)"
        // Proveedores de letras en orden de intento (v1.10.3, punto 5):
        // se enseña esta lista cuando ningún proveedor trae letra.
        val LYRICS_PROVIDERS = listOf(
            "lrc.red", "LRCLIB", "Unison", "YouTube Music", "InnerTubeX"
        )
        val ISRC_REGEX = Regex("""[A-Z]{2}[A-Z0-9]{3}\d{7}""")
        val LRC_STAMP = Regex("""\[(\d{1,2}):(\d{2})[.:](\d{2,3})]""")
        val LRC_WORD_STAMP = Regex("""<(\d{1,3}):(\d{2})[.:](\d{2,3})>""")
        val ARTIST_SEPARATORS = Regex(
            """\s*(?:,|&|;|/|\s+and\s+|\s+x\s+|\s+with\s+|\s+feat\.?\s+|\s+ft\.?\s+)\s*""",
            RegexOption.IGNORE_CASE
        )
        // Filtro "Artistas" de la búsqueda de YTM (v1.11.0, punto 6):
        // con él solo vuelven filas de artista. Verificado 2026-12-07
        // contra music.youtube.com (buscar "Los Tucanes de Tijuana"
        // devuelve primero Chalino Sánchez, UC5wwVhsK9j26eewBHAucumw).
        // Filtros verificados en vivo el 2026-12-11. El anterior
        // "de artistas" era en realidad el de canciones.
        const val YTMUSIC_SONGS_SEARCH_PARAMS =
            "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"
        const val YTMUSIC_VIDEOS_SEARCH_PARAMS =
            "EgWKAQIQAWoKEAkQChAFEAMQBA%3D%3D"
        const val YTMUSIC_ALBUMS_SEARCH_PARAMS =
            "EgWKAQIYAWoKEAkQChAFEAMQBA%3D%3D"
        const val YTMUSIC_PLAYLISTS_SEARCH_PARAMS =
            "EgWKAQIoAWoKEAkQChAFEAMQBA%3D%3D"
        const val YTMUSIC_ARTIST_SEARCH_PARAMS =
            "EgWKAQIgAWoKEAkQChAFEAMQBA%3D%3D"
        val VERSION_WORDS = setOf(
            "live", "remix", "remixed", "mix", "acoustic", "unplugged",
            "instrumental", "karaoke", "cappella", "acapella", "demo", "edit",
            "version", "cover", "sped", "slowed", "reverb", "nightcore",
            "lofi", "orchestral", "extended"
        )
        val TITLE_NOISE = Regex(
            """\((?:from|feat\.?|official|lyrical|video|audio|remix)[^)]*\)|\[[^]]*]|""" +
                """\b(?:official (?:video|audio|music video)|lyrical|full song|4k video)\b""",
            RegexOption.IGNORE_CASE
        )
    }

    // Fase 3.3: saca la URL cacheada de una canción. El re-resolve tras
    // un error o cuelgue a media canción tiene que resolver DE NUEVO: sin
    // esto devolvería la misma URL muerta de la caché de 10 min y el
    // reintento fallaría igual que la primera vez.
    fun invalidateStreamCache(videoId: String, isVideo: Boolean) {
        // Fase 3.6: la caché va por tier (ver resolveStreamUrl), así
        // que se borran TODAS las entradas de la canción, no solo la del
        // tier normal: si no, el re-resolve con itag bajo podría
        // devolver la URL 251 cacheada del tier 0.
        val prefix = "$videoId:${if (isVideo) "v" else "a"}:"
        synchronized(streamCache) {
            streamCache.keys.removeAll { it.startsWith(prefix) }
        }
    }

    // Resuelve la URL directa de stream de una canción o video, SIN descargar
    // nada. Primero la caché (TTL 10 min); luego la memoria de "no
    // reproducible" (10 min); y si hay que resolver de verdad, COALESCIDO:
    // una sola resolución por videoId aunque varios lo pidan a la vez.
    // Fase 3.6: bitrateTier es la escalera de itag del re-resolve a
    // media canción (0 = normal 251, 1 = bajo 140/139, 2 = mínimo
    // 139/249). La caché y la coalescencia van por tier (una URL 251
    // no sirve para un re-resolve que pide 140); la memoria de "no
    // reproducible" es por canción, sin tier.
    // 4.3 (Bug B): una ruta de archivo local no es una URL de YouTube.
    // Las locales llegan con webpageUrl = ruta del archivo
    // (/storage/..., file://..., content://...); una URL de YouTube
    // siempre empieza por http.
    private fun isLocalPath(url: String): Boolean =
        url.startsWith("file://") ||
            url.startsWith("content://") ||
            (url.startsWith("/") && !url.startsWith("//"))

    suspend fun resolveStreamUrl(
        media: MediaItem,
        isVideo: Boolean,
        bitrateTier: Int = 0,
    ): Result<String> {
        // 4.3 (Bug B): un archivo local NUNCA se resuelve por InnerTube
        // ni por yt-dlp: no es una URL y yt-dlp falla con "'...' is not
        // a valid URL" (16 s perdidos por intento en el registro). Los
        // locales se reproducen directo desde el archivo
        // (PlayerHost.playLocal); este es el punto único por el que
        // pasan TODOS los resolves, así que ningún llamador puede
        // volver a colar una ruta local.
        if (media.id.startsWith("local:") || isLocalPath(media.webpageUrl)) {
            AppLog.logAction(
                context,
                "resolve: ${media.id} es local, no se resuelve (va directo)"
            )
            return Result.failure(
                IllegalStateException("Local file, not a stream")
            )
        }
        val baseKey = "${media.id}:${if (isVideo) "v" else "a"}"
        val cacheKey = "$baseKey:t$bitrateTier"
        unplayableReason(baseKey)?.let { reason ->
            AppLog.logAction(context, "stream no reproducible (memoria 10 min): $reason")
            // La razón guardada ya lleva el prefijo ("No reproducible:
            // <motivo>"): no volver a ponerlo o saldría duplicado.
            return Result.failure(IllegalStateException(reason))
        }
        // putIfAbsent: el que pierde la carrera espera al walk del ganador
        // en vez de arrancar el suyo. Lazy para que el Deferred descartado
        // no haya corrido ni una línea.
        val existing = inFlightResolves[cacheKey]
        val winner = if (existing != null) {
            existing
        } else {
            val created = resolveScope.async(start = CoroutineStart.LAZY) {
                doResolveStreamUrl(media, isVideo, bitrateTier)
            }
            val won = inFlightResolves.putIfAbsent(cacheKey, created) ?: created
            if (won !== created) {
                created.cancel()
            } else {
                created.invokeOnCompletion { inFlightResolves.remove(cacheKey, created) }
            }
            won
        }
        // Fase 3.5 (frente 2): timeout GLOBAL de la espera (120 s). Sin
        // él, un walk colgado (yt-dlp sin timeout, o awaitEngineReady
        // esperando un init que no termina) dejaba "Cargando…" para
        // siempre: ExoPlayer no tiene media item durante la carga inicial
        // y el watchdog de rebuffer nunca se arma. El timeout solo corta
        // la ESPERA de este llamador (el walk sigue en fondo para los
        // demás que lo esperan) y devuelve failure: playStream lo
        // convierte en failStream/PLAY_FAILED visible, y el re-resolve a
        // media canción en salto a la siguiente. 120 s = 25 s de ruta rápida
        // + 2 intentos yt-dlp de 30 s + probes. La cancelación externa
        // (nuevo tap) NO se traga: solo TimeoutCancellationException se
        // convierte en failure.
        return try {
            withTimeout(RESOLVE_GLOBAL_TIMEOUT_MS) { winner.await() }
        } catch (e: TimeoutCancellationException) {
            AppLog.logAction(
                context,
                "resolve: ${media.id} timeout global " +
                    "${RESOLVE_GLOBAL_TIMEOUT_MS / 1000} s (el walk sigue en fondo)"
            )
            Result.failure(
                IllegalStateException(
                    "timeout ${RESOLVE_GLOBAL_TIMEOUT_MS / 1000} s resolviendo el stream"
                )
            )
        }
    }

    // El resolve de verdad: escalera de 5 intentos (1 InnerTubeX + 2
    // InnerTube + 2 yt-dlp), cada URL con su probe antes de aceptarla.
    // Verificado 2026-12-06 contra youtubei: de los perfiles crudos
    // VISIONOS y ANDROID_VR devuelven URL directa de audio (TVHTML5 y
    // WEB dan UNPLAYABLE sin PoToken; IOS y ANDROID dan OK pero solo
    // SABR, sin URL), así que los intentos 4 y 5 son yt-dlp con sus
    // clientes android y web. Solo si un intento dice "no reproducible"
    // PERMANENTE (age gate, borrada, región) se falla DE INMEDIATO sin
    // quemar yt-dlp; un fallo de cliente (LOGIN_REQUIRED, UNPLAYABLE
    // "recargar la página") cae al siguiente intento.
    //
    // Fase 3.1 (H3a/H3b): el camino rápido (InnerTubeX + 2 clientes)
    // vive en resolveViaFastPath con timeout global de 25 s y los dos
    // clientes en paralelo (preferencia VISIONOS primero). La escalera
    // NO cambia de orden: InnerTubeX → VISIONOS → ANDROID_VR → yt-dlp.
    private suspend fun resolveViaFastPath(
        videoId: String?,
        isVideo: Boolean,
        cacheKey: String,
        now: Long,
        bitrateTier: Int = 0,
    ): String? {
        if (videoId == null) return null
        // Acepta una URL si pasa el probe; la guarda en caché y la devuelve.
        // Con probe=false se acepta sin comprobar (solo para URLs que se
        // acaban de mintear en el resolve: ver InnerTubeX, fase 3.8).
        fun accept(url: String, probe: Boolean = true): String? {
            if (probe && !probeStreamUrl(url, isVideo)) return null
            synchronized(streamCache) {
                streamCache[cacheKey] = CachedStream(url, now)
            }
            return url
        }

        // 1.0.8+84: InnerTubeX v0.14.0 y los clientes VISIONOS /
        // ANDROID_VR corren EN CARRERA y gana la primera URL usable.
        // Antes InnerTubeX iba solo primero con tope de 8 s: si su
        // extracción (config/PO token/cifrado/reintentos) se tardaba,
        // los clientes que medían 0.4-0.7 s ni siquiera arrancaban.
        // InnerTubeX se queda (igual que BitChord) y sigue sin probe
        // por recién minteado; los clientes sí pasan probe. Un
        // "no reproducible" permanente solo aborta si ningún intento
        // dio URL: si otro cliente sí resuelve, esa URL manda.
        // Solo intentos ANÓNIMOS en la carrera, como en la 1.0.4: el
        // autenticado puede ganar con URL atada a la cuenta (bytes
        // sin cookies: 403/estrangulada); la cuenta entra abajo,
        // solo como respaldo.
        val raceStarted = System.currentTimeMillis()
        var permanentReason: String? = null
        // Intentos en resolveScope (desacoplado): el ganador no
        // espera a perdedores bloqueantes cancelados.
        val wonUrl: String? = run {
            data class Attempt(
                val tag: String,
                val probe: Boolean,
                val deferred: Deferred<PlayerOutcome?>,
            )
            val attempts = mutableListOf<Attempt>()
            if (!isVideo) {
                attempts += Attempt(
                    tag = "innertubeX",
                    probe = false,
                    deferred = resolveScope.async {
                        val outcome = runCatching {
                            resolveViaInnerTubeX(videoId)
                        }.getOrNull()
                        // 1.0.8+84: la URL de InnerTubeX también se
                        // prueba (rango pasado 1 MiB, headers del
                        // cliente) dentro de su intento: si muere
                        // tras el primer megabyte, no gana la
                        // carrera ni cuelga la canción a media canción.
                        if (outcome is PlayerOutcome.Url &&
                            !probeStreamUrl(outcome.url, isVideo)
                        ) {
                            AppLog.logAction(
                                context,
                                "innertubeX URL no pasó el probe, sigue la carrera",
                            )
                            PlayerOutcome.NoUrl
                        } else {
                            outcome
                        }
                    },
                )
            }
            for (client in listOf(visionOsClient, androidVrClient)) {
                attempts += Attempt(
                    tag = client.tag,
                    probe = true,
                    deferred = resolveScope.async {
                        val outcome = runCatching {
                            resolveViaPlayerClient(
                                videoId, isVideo, client, bitrateTier,
                                authenticated = false,
                            )
                        }.getOrNull()
                        // Probe dentro del intento: no bloquea la
                        // selección de otro intento ya terminado.
                        if (outcome is PlayerOutcome.Url &&
                            !probeStreamUrl(outcome.url, isVideo)
                        ) {
                            PlayerOutcome.NoUrl
                        } else {
                            outcome
                        }
                    },
                )
            }
            val pending = attempts.toMutableList()
            var won: String? = null
            while (pending.isNotEmpty() && won == null) {
                val (attempt, outcome) = select<Pair<Attempt, PlayerOutcome?>> {
                    pending.forEach { candidate ->
                        candidate.deferred.onAwait { result -> candidate to result }
                    }
                }
                pending.remove(attempt)
                when (outcome) {
                    is PlayerOutcome.Url -> {
                        won = accept(outcome.url, probe = false)
                        if (won != null) {
                            AppLog.logAction(
                                context,
                                "resolve rápido: ganó ${attempt.tag} en " +
                                    "${System.currentTimeMillis() - raceStarted}ms",
                            )
                        } else {
                            AppLog.logAction(
                                context,
                                "${attempt.tag} URL no pasó el probe, sigue la carrera",
                            )
                        }
                    }
                    is PlayerOutcome.NotPlayable -> {
                        if (permanentReason == null) {
                            permanentReason = outcome.reason
                        }
                        AppLog.logAction(
                            context,
                            "${attempt.tag}: no reproducible (${outcome.reason}), " +
                                "esperando a los demás intentos",
                        )
                    }
                    else -> {
                        AppLog.logAction(
                            context,
                            "${attempt.tag}: sin URL, sigue la carrera",
                        )
                    }
                }
            }
            pending.forEach { it.deferred.cancel() }
            won
        }
        if (wonUrl != null) return wonUrl
        permanentReason?.let { error("No reproducible: $it") }

        // Respaldo con la cuenta (Conexiones): solo si el camino
        // anónimo no dio URL (p. ej. canción que pide login). Su
        // resultado jamás aborta el resolve: si tampoco da URL
        // usable, se cae a yt-dlp como siempre.
        if (YouTubeSession.isConnected(context)) {
            val authOutcome = runCatching {
                resolveViaPlayerClient(
                    videoId, isVideo, visionOsClient, bitrateTier,
                    authenticated = true,
                )
            }.getOrNull()
            if (authOutcome is PlayerOutcome.Url) {
                accept(authOutcome.url)?.let { return it }
                AppLog.logAction(
                    context,
                    "visionOS autenticado: URL no pasó el probe, cae a yt-dlp",
                )
            } else {
                AppLog.logAction(
                    context,
                    "visionOS autenticado: sin URL, cae a yt-dlp",
                )
            }
        }
        return null
    }

    private suspend fun doResolveStreamUrl(
        media: MediaItem,
        isVideo: Boolean,
        bitrateTier: Int = 0,
    ): Result<String> =
        withContext(Dispatchers.IO) {
            // Fase 3.2 (logs): una línea por resolve con su tiempo
            // total y el peldaño que ganó (cache/rápido/yt-dlp),
            // para saber en el log del teléfono dónde cae cada canción.
            val resolveStarted = System.currentTimeMillis()
            fun resolveElapsed() = System.currentTimeMillis() - resolveStarted
            runCatching {
                val cacheKey = "${media.id}:${if (isVideo) "v" else "a"}:t$bitrateTier"
                val now = System.currentTimeMillis()
                val cached = synchronized(streamCache) {
                    streamCache[cacheKey]?.takeIf { now - it.resolvedAtMs < streamCacheTtlMs }?.url
                }
                if (cached != null) {
                    AppLog.logAction(
                        context,
                        "resolve: ${media.id} OK (cache) en ${resolveElapsed()}ms"
                    )
                    return@runCatching cached
                }

                val videoId = media.id.takeIf { it.matches(Regex("[\\w-]{11}")) }
                    ?: extractVideoId(media.webpageUrl)

                // Camino rápido con timeout global (1.0.8+84): 15 s
                // para InnerTubeX + los 2 clientes; si se agota, se cae
                // al plan B (yt-dlp) en vez de quemar el minuto y medio
                // de timeouts en serie. Solo se traga el timeout de
                // ESTE withTimeout (TimeoutCancellationException): una
                // cancelación del job padre es CancellationException y
                // NO se traga. "No reproducible" permanente tampoco se
                // traga: sale como error inmediato, como antes.
                val fastUrl = try {
                    withTimeout(15_000L) {
                        resolveViaFastPath(videoId, isVideo, cacheKey, now, bitrateTier)
                    }
                } catch (e: TimeoutCancellationException) {
                    AppLog.logAction(
                        context,
                        "resolve rápido: timeout global 15 s, cae a yt-dlp"
                    )
                    null
                }
                if (fastUrl != null) {
                    AppLog.logAction(
                        context,
                        "resolve: ${media.id} OK (rápido) en ${resolveElapsed()}ms"
                    )
                    return@runCatching fastUrl
                }

                // 4) y 5) Plan B: yt-dlp -g con dos perfiles de cliente
                // (android, luego web). Cada URL pasa por el probe con
                // LOS headers de su cliente: si googlevideo no sirve los
                // bytes con esos headers, el intento cuenta como fallido
                // y se pasa al siguiente perfil (o se devuelve error
                // visible en vez de dejar la canción cargando).
                LiquidDropApp.awaitEngineReady()
                val targetUrl = media.webpageUrl
                // Fase 3.6: con itag bajo, yt-dlp también pide el
                // formato bajo (140/139) en vez de bestaudio (= 251).
                val formatSelector = if (isVideo) {
                    "best[height<=720][acodec!=none]/best[acodec!=none]"
                } else {
                    when (bitrateTier) {
                        1 -> "140/139/bestaudio/best"
                        2 -> "139/249/bestaudio/best"
                        else -> "bestaudio/best"
                    }
                }
                var lastError: Throwable? = null
                for ((attempt, playerClient) in listOf("android", "web").withIndex()) {
                    val request = YoutubeDLRequest(targetUrl).apply {
                        addOption("-f", formatSelector)
                        addOption("-g")
                        addOption("--no-playlist")
                        addOption("--no-warnings")
                        addOption("--skip-download")
                        addOption(
                            "--extractor-args",
                            "youtube:player_client=$playerClient"
                        )
                    }
                    AppLog.logAction(
                        context,
                        "yt-dlp stream: ${media.title} (${if (isVideo) "video" else "audio"}) " +
                            "perfil $playerClient (intento ${attempt + 4}/5)"
                    )
                    val outcome = runCatching {
                        // Fase 3.5 (frente 2): timeout propio por intento
                        // (30 s). YoutubeDL.execute() bloquea SIN límite:
                        // si la ruta rápida cae siempre en el teléfono,
                        // cada resolve se trababa 30-90 s+ aquí — arranque
                        // lento, cambio de canción lento, y un re-resolve a
                        // media canción colgado mientras streamRefreshInFlight
                        // bloquea más intentos. withTimeoutOrNull corta la
                        // ESPERA a los 30 s y el intento cuenta como
                        // fallido (siguiente perfil o error visible); el
                        // proceso Python huérfano termina solo — este
                        // execute sin callback no expone id para matarlo.
                        // La cancelación externa NO se traga: solo el
                        // timeout propio devuelve null.
                        val response = withTimeoutOrNull(YTDLP_STREAM_TIMEOUT_MS) {
                            YoutubeDL.getInstance().execute(request)
                        } ?: error(
                            "yt-dlp timeout ${YTDLP_STREAM_TIMEOUT_MS / 1000} s " +
                                "(perfil $playerClient)"
                        )
                        response.out.lines().firstOrNull { it.startsWith("http") }
                            ?.trim()?.takeIf { it.isNotEmpty() }
                            ?: error("yt-dlp no devolvió URL de stream")
                    }
                    if (outcome.isSuccess) {
                        val url = outcome.getOrThrow()
                        if (probeStreamUrl(url, isVideo)) {
                            synchronized(streamCache) {
                                streamCache[cacheKey] = CachedStream(url, now)
                            }
                            AppLog.logAction(
                                context,
                                "resolve: ${media.id} OK (yt-dlp $playerClient) " +
                                    "en ${resolveElapsed()}ms"
                            )
                            return@runCatching url
                        }
                        lastError = error("yt-dlp URL no pasó el probe")
                        AppLog.logAction(context, "yt-dlp stream FALLO: URL no pasó el probe")
                    } else {
                        lastError = outcome.exceptionOrNull()
                        AppLog.logAction(context, "yt-dlp stream FALLO: ${lastError?.message}")
                    }
                }
                throw lastError ?: error("No se pudo resolver el stream")
            }.onFailure {
                AppLog.logAction(
                    context,
                    "resolve: ${media.id} FALLO en ${resolveElapsed()}ms: ${it.message}"
                )
                // Memoria de "no reproducible" SOLO para el fallo
                // permanente (un cliente InnerTube dijo NotPlayable: age gate, borrada,
                // región): un fallo de red o de probe es transitorio y NO
                // se memoriza — si no, un parpadeo de red dejaría la canción
                // bloqueada 10 min aunque ya haya vuelto la conexión.
                if (it.message?.startsWith("No reproducible") == true) {
                    val cacheKey = "${media.id}:${if (isVideo) "v" else "a"}"
                    rememberUnplayable(cacheKey, it.message ?: "sin stream")
                }
            }
        }

    // 5.3 (descargas rápidas, comparable a Seal): antes la URL ya
    // resuelta de googlevideo se le pasaba a yt-dlp como enlace
    // genérico. Eso pagaba tres costos: (1) esperar al motor Python
    // (init + posible actualización diaria de yt-dlp) antes de bajar
    // un solo byte; (2) yt-dlp pedía los bytes con SUS headers, no
    // con los del cliente que creó la URL, y googlevideo estrangula
    // la descarga cuando no coinciden (ver streamClientHeaders: es
    // la misma causa que hacía lenta la reproducción) — 93 s para
    // una canción en el registro del usuario; (3) arranque de Python +
    // extractor genérico + ffmpeg aunque el formato fuente ya fuera
    // el pedido. Ahora el camino directo baja con HTTP nativo
    // (headers del cliente creador + rangos en paralelo, como el
    // aria2c de Seal), convierte con el binario ffmpeg directo (sin
    // Python) o copia sin recodificar si el formato ya coincide, y
    // yt-dlp queda de respaldo con los mismos headers y fragmentos
    // concurrentes. Cada etapa deja su tiempo en el registro.
    suspend fun executeDownload(
        downloadId: String,
        config: DownloadConfig,
        onProgress: (progress: Float, etaSeconds: Long, statusLine: String) -> Unit
    ): Result<DownloadedFileResult> = withContext(Dispatchers.IO) {
        val totalStarted = System.currentTimeMillis()
        try {
            runCatching {
                // Sin awaitEngineReady aquí: el camino directo no
                // necesita Python. Solo el respaldo yt-dlp (y la
                // primera extracción del binario ffmpeg) lo espera.
                val stagingDir = File(context.getExternalFilesDir("staging"), downloadId)
                if (stagingDir.exists()) stagingDir.deleteRecursively()
                stagingDir.mkdirs()

                val isAudio = config.mode == DownloadMode.AUDIO
                val watchUrl = config.media.webpageUrl
                var lastError: Throwable? = null

                // Respaldo yt-dlp (4.3): la URL resuelta como enlace
                // directo, o YouTube sin pin de cliente android (ese
                // pin era el "Requested format is not available").
                suspend fun attemptYtDlp(
                    label: String,
                    targetUrl: String
                ): DownloadedFileResult {
                    stagingDir.listFiles()?.forEach { it.deleteRecursively() }
                    LiquidDropApp.awaitEngineReady()
                    AppLog.logAction(
                        context,
                        "yt-dlp descargar [$label]: ${config.media.title} modo=${config.mode}"
                    )
                    val request = buildDownloadRequest(
                        targetUrl = targetUrl,
                        stagingDir = stagingDir,
                        config = config,
                        isDirectUrl = label == "directo"
                    )
                    YoutubeDL.getInstance().execute(request, downloadId) { progress, etaInSeconds, line ->
                        onProgress(progress.coerceIn(0f, 100f), etaInSeconds, line ?: "")
                    }
                    val producedFile = stagingDir.listFiles()
                        ?.filter { it.isFile && !it.name.endsWith(".part") && !it.name.endsWith(".ytdl") }
                        ?.maxByOrNull { it.length() }
                        ?: error("yt-dlp finalizó pero no se encontró el archivo resultante.")
                    val savedResult = publishToDeviceLibrary(
                        sourceFile = producedFile,
                        isAudio = isAudio,
                        // 5.1: el nombre publicado sale del título
                        // real, no del "videoplayback" de la URL.
                        preferredBaseName = config.media.title
                    )
                    stagingDir.deleteRecursively()
                    return savedResult
                }

                // Camino rápido: HTTP nativo + ffmpeg directo/copia.
                suspend fun attemptNative(
                    directUrl: String,
                    knownSourceExt: String? = null,
                ): DownloadedFileResult {
                    stagingDir.listFiles()?.forEach { it.deleteRecursively() }
                    val resolveDone = System.currentTimeMillis()
                    val sourceExt = knownSourceExt
                        ?: directSourceExtension(directUrl, isAudio)
                    val sourceFile = File(stagingDir, "fuente.$sourceExt")
                    AppLog.logAction(
                        context,
                        "descarga rápida [directo]: ${config.media.title} " +
                            "fuente=.$sourceExt modo=${config.mode}"
                    )
                    downloadNativeHttp(downloadId, directUrl, sourceFile) { fraction ->
                        // Bajar = 0..85 %; convertir/publicar = 85..99 %.
                        onProgress(fraction * 85f, -1L, "Descargando…")
                    }
                    val downloadDone = System.currentTimeMillis()
                    val sourceBytes = sourceFile.length()
                    val producedFile = convertNative(
                        downloadId, sourceFile, sourceExt, stagingDir, config
                    ) { fraction ->
                        onProgress(85f + fraction * 14f, -1L, "Convirtiendo…")
                    }
                    val convertDone = System.currentTimeMillis()
                    onProgress(99f, -1L, "Guardando…")
                    val savedResult = publishToDeviceLibrary(
                        sourceFile = producedFile,
                        isAudio = isAudio,
                        preferredBaseName = config.media.title
                    )
                    stagingDir.deleteRecursively()
                    AppLog.logAction(
                        context,
                        "descarga rápida: bajar=${downloadDone - resolveDone}ms " +
                            "(${sourceBytes / 1024} KB) " +
                            "convertir=${convertDone - downloadDone}ms " +
                            "total=${System.currentTimeMillis() - totalStarted}ms"
                    )
                    return savedResult
                }

                var produced: DownloadedFileResult? = null
                // Addons lossless: descarga FLAC pedida + addon que
                // permite descargas y tiene la grabación verificada
                // = FLAC real, sin pasar por YouTube. Si no, como hoy.
                // Orden del usuario: si existe addon, el audio se
                // pide al addon primero. FLAC real verificado se
                // guarda tal cual; otro formato del addon se
                // convierte a FLAC con ffmpeg (convertNative). Solo
                // sin addon o sin la canción en el addon entra yt-dlp,
                // y queda el motivo real en el registro: ese FLAC
                // sale de una fuente con pérdida, no es lossless.
                var addonWarning: String? = null
                if (isAudio &&
                    config.audioFormat == AudioFormatOption.FLAC &&
                    LosslessAddons.hasAddons(context)
                ) {
                    val addon = runCatching {
                        LosslessAddons.resolve(
                            context, config.media.title, config.media.channel,
                            config.media.durationSeconds, forDownload = true,
                            acceptLossyForDownload = true,
                        )
                    }.onFailure {
                        AppLog.logAction(
                            context,
                            "descarga addon FALLO al resolver: ${it.message}; " +
                                "sigue yt-dlp (fuente con pérdida)"
                        )
                    }.getOrNull()
                    if (addon == null) {
                        AppLog.logAction(
                            context,
                            "descarga FLAC: el addon no tiene " +
                                "${config.media.title}; sigue yt-dlp " +
                                "(fuente con pérdida, FLAC no lossless)"
                        )
                        addonWarning = "FLAC desde YouTube (con pérdida): " +
                            "el addon no tenía la canción"
                    } else {
                        val sourceExt = when (addon.codec) {
                            "flac" -> "flac"
                            "alac", "aac" -> "m4a"
                            "wav", "wave" -> "wav"
                            "mp3" -> "mp3"
                            "opus" -> "opus"
                            "ogg", "vorbis" -> "ogg"
                            else -> addon.codec
                        }
                        onProgress(
                            1f, -1L,
                            if (addon.verifiedLossless && sourceExt == "flac") {
                                "Descargando FLAC de ${addon.addonName}…"
                            } else {
                                "Descargando de ${addon.addonName} y " +
                                    "convirtiendo a FLAC…"
                            }
                        )
                        produced = runCatching {
                            attemptNative(addon.url, knownSourceExt = sourceExt)
                        }.onFailure {
                            lastError = it
                            AppLog.logAction(
                                context,
                                "descarga addon FLAC FALLO: ${it.message}; " +
                                    "sigue yt-dlp (fuente con pérdida)"
                            )
                            addonWarning = "FLAC desde YouTube (con pérdida): " +
                                "falló el addon (${it.message})"
                        }.getOrNull()
                        if (produced != null && !addon.verifiedLossless) {
                            produced = produced.copy(
                                warning = "FLAC convertido desde " +
                                    "${addon.codec} del addon " +
                                    "(fuente con pérdida)"
                            )
                        }
                    }
                } else if (isAudio &&
                    config.audioFormat == AudioFormatOption.FLAC
                ) {
                    AppLog.logAction(
                        context,
                        "descarga FLAC sin addon: yt-dlp " +
                            "(fuente con pérdida, FLAC no lossless)"
                    )
                    addonWarning = "FLAC desde YouTube (con pérdida): " +
                        "sin addon lossless"
                }
                if (isAudio && produced == null) {
                    val resolveStarted = System.currentTimeMillis()
                    val directUrl = runCatching {
                        resolveStreamUrl(config.media, isVideo = false).getOrNull()
                    }.getOrNull()
                    AppLog.logAction(
                        context,
                        "descarga rápida: resolve=${System.currentTimeMillis() - resolveStarted}ms " +
                            if (directUrl != null) "OK" else "sin URL"
                    )
                    if (directUrl != null) {
                        produced = runCatching { attemptNative(directUrl) }
                            .onFailure {
                                lastError = it
                                AppLog.logAction(
                                    context,
                                    "descarga rápida [directo] FALLO: ${it.message}"
                                )
                            }.getOrNull()
                        if (produced == null &&
                            downloadId !in cancelledDownloads
                        ) {
                            // Respaldo: la misma URL por yt-dlp, ahora
                            // con los headers del cliente creador.
                            produced = runCatching { attemptYtDlp("directo", directUrl) }
                                .onFailure {
                                    lastError = it
                                    AppLog.logAction(
                                        context,
                                        "yt-dlp descargar [directo] FALLO: ${it.message}"
                                    )
                                }.getOrNull()
                        }
                    }
                }
                if (produced == null && downloadId !in cancelledDownloads) {
                    produced = runCatching { attemptYtDlp("youtube", watchUrl) }
                        .onFailure {
                            lastError = it
                            AppLog.logAction(
                                context,
                                "yt-dlp descargar [youtube] FALLO: ${it.message}"
                            )
                        }.getOrNull()
                }
                if (produced == null && !isAudio &&
                    downloadId !in cancelledDownloads
                ) {
                    // VIDEO de respaldo: la URL progresiva resuelta
                    // (≤720p) por HTTP nativo, sin Python.
                    val directUrl = runCatching {
                        resolveStreamUrl(config.media, isVideo = true).getOrNull()
                    }.getOrNull()
                    if (directUrl != null) {
                        produced = runCatching { attemptNative(directUrl) }
                            .onFailure {
                                lastError = it
                                AppLog.logAction(
                                    context,
                                    "descarga rápida [directo] FALLO: ${it.message}"
                                )
                            }.getOrNull()
                    }
                }
                if (downloadId in cancelledDownloads) {
                    throw InterruptedException("Descarga cancelada")
                }
                val finalProduced = produced ?: throw (
                    lastError ?: error("No se pudo descargar")
                )
                if (addonWarning != null && finalProduced.warning == null) {
                    finalProduced.copy(warning = addonWarning)
                } else {
                    finalProduced
                }
            }.onFailure { AppLog.logAction(context, "descargar FALLO: ${it.message}") }
        } finally {
            cancelledDownloads.remove(downloadId)
            activeNativeConnections.remove(downloadId)
            activeFfmpegProcesses.remove(downloadId)
        }
    }

    // Extensión real de la fuente directa, desde el mime/itag de la
    // URL de googlevideo: itag 251/250/249 = Opus en WebM, 140/139 =
    // AAC en MP4 (m4a). Sin pista, WebM para audio y MP4 para video
    // (lo que el resolve rápido entrega casi siempre).
    private fun directSourceExtension(url: String, isAudio: Boolean): String {
        val mime = Regex("[?&]mime=([^&]+)").find(url)?.groupValues?.getOrNull(1)
            ?.let { runCatching { java.net.URLDecoder.decode(it, "UTF-8") }.getOrNull() }
            .orEmpty().lowercase()
        val itag = Regex("[?&]itag=(\\d+)").find(url)?.groupValues?.getOrNull(1)
        return when {
            mime.contains("webm") -> "webm"
            mime.contains("mp4") -> if (isAudio) "m4a" else "mp4"
            itag in setOf("251", "250", "249") -> "webm"
            itag in setOf("140", "139") -> "m4a"
            isAudio -> "webm"
            else -> "mp4"
        }
    }

    // Bajada HTTP nativa de la URL resuelta: headers del cliente que
    // la creó (sin esto googlevideo estrangula) y rangos en paralelo
    // cuando se conoce el tamaño (clen), como el aria2c -x16 -s16 de
    // Seal pero acotado a 4 conexiones para gama baja. Progreso por
    // bytes reales agregados; cancelación por marca + desconexión.
    private suspend fun downloadNativeHttp(
        downloadId: String,
        url: String,
        target: File,
        onFraction: (Float) -> Unit
    ) {
        val headers = streamClientHeaders(url)
        val total = Regex("[?&]clen=(\\d+)").find(url)
            ?.groupValues?.getOrNull(1)?.toLongOrNull()
        val downloaded = AtomicLong(0)
        val lastReport = AtomicLong(0)

        fun report() {
            val now = System.currentTimeMillis()
            val prev = lastReport.get()
            if (now - prev >= 200 && lastReport.compareAndSet(prev, now)) {
                val t = total
                if (t != null && t > 0) {
                    onFraction((downloaded.get().toFloat() / t).coerceIn(0f, 1f))
                }
            }
        }

        fun openConnection(rangeStart: Long?, rangeEnd: Long?): HttpURLConnection {
            val connection = (URL(url).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 10_000
                readTimeout = 20_000
                headers.forEach { (name, value) -> setRequestProperty(name, value) }
                if (rangeStart != null && rangeEnd != null) {
                    setRequestProperty("Range", "bytes=$rangeStart-$rangeEnd")
                }
            }
            activeNativeConnections
                .getOrPut(downloadId) { ConcurrentHashMap.newKeySet() }
                .add(connection)
            return connection
        }

        fun downloadRange(start: Long, end: Long) {
            val connection = openConnection(start, end)
            try {
                val code = connection.responseCode
                if (code != HttpURLConnection.HTTP_PARTIAL &&
                    !(code == HttpURLConnection.HTTP_OK && start == 0L)
                ) {
                    error("HTTP $code bajando la canción")
                }
                RandomAccessFile(target, "rw").use { raf ->
                    raf.seek(start)
                    connection.inputStream.use { input ->
                        val buffer = ByteArray(64 * 1024)
                        var remaining = end - start + 1
                        while (remaining > 0) {
                            if (downloadId in cancelledDownloads) {
                                throw InterruptedException("Descarga cancelada")
                            }
                            val n = input.read(
                                buffer, 0,
                                minOf(buffer.size.toLong(), remaining).toInt()
                            )
                            if (n <= 0) break
                            raf.write(buffer, 0, n)
                            remaining -= n
                            downloaded.addAndGet(n.toLong())
                            report()
                        }
                        if (remaining > 0) {
                            error("Descarga incompleta: faltaron $remaining bytes")
                        }
                    }
                }
            } finally {
                activeNativeConnections[downloadId]?.remove(connection)
                connection.disconnect()
            }
        }

        if (total != null && total >= 1024 * 1024) {
            // Pre-crear el archivo a tamaño completo para que los
            // rangos escriban en su sitio sin pisarse.
            RandomAccessFile(target, "rw").use { it.setLength(total) }
            val chunks = 4
            val chunkSize = (total + chunks - 1) / chunks
            try {
                coroutineScope {
                    (0 until chunks).map { i ->
                        async(Dispatchers.IO) {
                            val start = i * chunkSize
                            val end = minOf(start + chunkSize - 1, total - 1)
                            if (start <= end) downloadRange(start, end)
                        }
                    }.awaitAll()
                }
            } catch (t: Throwable) {
                // Un rango falló: desconectar los demás para no
                // esperar sus timeouts de lectura.
                activeNativeConnections[downloadId]?.forEach { connection ->
                    runCatching { connection.disconnect() }
                }
                throw t
            }
            if (target.length() != total) {
                error("Descarga incompleta: ${target.length()} de $total bytes")
            }
        } else {
            // Sin tamaño conocido (o archivo chico): una sola conexión
            // en flujo, progreso por Content-Length si viene.
            val connection = openConnection(null, null)
            try {
                val code = connection.responseCode
                if (code !in 200..299) error("HTTP $code bajando la canción")
                val length = connection.contentLengthLong
                target.outputStream().use { out ->
                    connection.inputStream.use { input ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            if (downloadId in cancelledDownloads) {
                                throw InterruptedException("Descarga cancelada")
                            }
                            val n = input.read(buffer)
                            if (n <= 0) break
                            out.write(buffer, 0, n)
                            downloaded.addAndGet(n.toLong())
                            if (length > 0) {
                                onFraction(
                                    (downloaded.get().toFloat() / length)
                                        .coerceIn(0f, 1f)
                                )
                            }
                        }
                    }
                }
            } finally {
                activeNativeConnections[downloadId]?.remove(connection)
                connection.disconnect()
            }
        }
        onFraction(1f)
    }

    // Conversión del archivo ya bajado, sin Python: si el formato
    // pedido ya es el de la fuente se copia/remuxa sin recodificar
    // (Opus en WebM -> .opus es solo cambio de contenedor; AAC en
    // MP4 -> .m4a es el mismo contenedor). Si hay que recodificar,
    // ffmpeg directo con la misma calidad que pedía yt-dlp.
    private suspend fun convertNative(
        downloadId: String,
        sourceFile: File,
        sourceExt: String,
        stagingDir: File,
        config: DownloadConfig,
        onFraction: (Float) -> Unit
    ): File {
        if (config.mode == DownloadMode.VIDEO) {
            val wanted = config.videoFormat.ext
            if (sourceExt == wanted) {
                onFraction(1f)
                return sourceFile
            }
            val out = File(stagingDir, "salida.$wanted")
            runFfmpeg(
                downloadId,
                listOf(
                    "-y", "-i", sourceFile.absolutePath,
                    "-c", "copy", out.absolutePath
                ),
                config.media.durationSeconds,
                onFraction
            )
            if (!out.isFile || out.length() == 0L) {
                error("ffmpeg no produjo el archivo de video")
            }
            return out
        }

        val wanted = config.audioFormat
        // FLAC real de un addon lossless pedido como FLAC: se guarda
        // tal cual, sin recodificar ni tocar bits.
        if (wanted == AudioFormatOption.FLAC && sourceExt == "flac") {
            onFraction(1f)
            return sourceFile
        }
        // AAC en MP4 pedido como M4A: mismo contenedor, cero trabajo.
        if (wanted == AudioFormatOption.M4A && sourceExt == "m4a") {
            onFraction(1f)
            return sourceFile
        }
        val out = File(stagingDir, "salida.${wanted.ext}")
        val qualityFlag = when (config.selectedQuality.audioBitrate) {
            "320K" -> "0"
            "256K" -> "2"
            "192K" -> "5"
            "128K" -> "7"
            else -> "0"
        }
        val bitrate = config.selectedQuality.audioBitrate
            ?.removeSuffix("K")?.toIntOrNull() ?: 320
        val codecArgs = when (wanted) {
            // Opus pedido y la fuente ya es Opus (WebM): remux copia,
            // sin recodificar ni perder calidad.
            AudioFormatOption.OPUS ->
                if (sourceExt == "webm") listOf("-c:a", "copy")
                else listOf("-c:a", "libopus", "-b:a", "${minOf(bitrate, 256)}k")
            AudioFormatOption.MP3 ->
                listOf("-c:a", "libmp3lame", "-q:a", qualityFlag)
            AudioFormatOption.M4A ->
                listOf("-c:a", "aac", "-b:a", "${bitrate}k")
            AudioFormatOption.FLAC -> {
                val sampleArgs = when (config.flacBitDepth) {
                    24 -> listOf(
                        "-sample_fmt", "s32", "-bits_per_raw_sample", "24"
                    )
                    32 -> listOf(
                        "-sample_fmt", "s32", "-bits_per_raw_sample", "32",
                        "-strict", "experimental"
                    )
                    else -> listOf("-sample_fmt", "s16")
                }
                listOf("-c:a", "flac") + sampleArgs
            }
        }
        runFfmpeg(
            downloadId,
            listOf("-y", "-i", sourceFile.absolutePath, "-vn") +
                codecArgs + out.absolutePath,
            config.media.durationSeconds,
            onFraction
        )
        if (!out.isFile || out.length() == 0L) {
            error("ffmpeg no produjo el archivo de audio")
        }
        return out
    }

    // Localiza el binario ffmpeg que ya trae la app (módulo ffmpeg de
    // youtubedl-android): primero libffmpeg.so en nativeLibraryDir
    // (ejecutable sin violar W^X), luego el árbol extraído en
    // noBackupFilesDir. Null si aún no se extrajo: el llamador espera
    // al motor una vez y reintenta; si sigue sin aparecer, el camino
    // nativo falla y entra el respaldo yt-dlp.
    private fun findFfmpegBinary(): File? {
        cachedFfmpegBinary?.takeIf { it.exists() }?.let { return it }
        val nativeDir = context.applicationInfo.nativeLibraryDir
        val candidates = mutableListOf<File>()
        if (!nativeDir.isNullOrBlank()) {
            candidates += File(nativeDir, "libffmpeg.so")
        }
        val extracted = File(context.noBackupFilesDir, "youtubedl-android")
        if (extracted.isDirectory) {
            extracted.walkTopDown().maxDepth(6)
                .filter {
                    it.isFile && (it.name == "ffmpeg" || it.name == "libffmpeg.so")
                }
                .sortedByDescending { it.absolutePath.contains("ffmpeg") }
                .forEach { candidates += it }
        }
        val found = candidates.firstOrNull { it.isFile && it.length() > 0 }
        if (found != null) {
            runCatching { found.setExecutable(true) }
            cachedFfmpegBinary = found
            AppLog.logAction(context, "ffmpeg directo: ${found.absolutePath}")
        }
        return found
    }

    // Corre ffmpeg como proceso directo (sin Python ni yt-dlp de por
    // medio). Progreso desde el time= de su salida si se conoce la
    // duración; cancelación matando el proceso.
    private suspend fun runFfmpeg(
        downloadId: String,
        args: List<String>,
        durationSeconds: Long,
        onFraction: (Float) -> Unit
    ) {
        var binary = findFfmpegBinary()
        if (binary == null) {
            // Primera vez: el binario se extrae al inicializar el
            // motor. Se espera una vez y se reintenta la búsqueda.
            LiquidDropApp.awaitEngineReady()
            binary = findFfmpegBinary()
        }
        val ffmpeg = binary ?: error("ffmpeg no localizado para convertir")
        val command = listOf(ffmpeg.absolutePath) + args
        val builder = ProcessBuilder(command).redirectErrorStream(true)
        // Librerías compartidas del paquete extraído + nativas.
        val libDirs = mutableListOf<String>()
        context.applicationInfo.nativeLibraryDir?.let { libDirs += it }
        val packages = File(context.noBackupFilesDir, "youtubedl-android/packages")
        packages.listFiles()?.forEach { pkg ->
            File(pkg, "usr/lib").takeIf { it.isDirectory }
                ?.let { libDirs += it.absolutePath }
            File(pkg, "lib").takeIf { it.isDirectory }
                ?.let { libDirs += it.absolutePath }
        }
        ffmpeg.parentFile?.let { libDirs += it.absolutePath }
        builder.environment()["LD_LIBRARY_PATH"] =
            libDirs.distinct().joinToString(":")
        val process = builder.start()
        activeFfmpegProcesses[downloadId] = process
        val tail = StringBuilder()
        try {
            process.inputStream.bufferedReader().useLines { lines ->
                for (line in lines) {
                    if (tail.length > 4000) tail.delete(0, tail.length - 2000)
                    tail.append(line).append('\n')
                    if (durationSeconds > 0) {
                        val match = Regex("""time=(\d+):(\d+):(\d+(?:\.\d+)?)""")
                            .find(line)
                        if (match != null) {
                            val seconds = match.groupValues[1].toLong() * 3600 +
                                match.groupValues[2].toLong() * 60 +
                                match.groupValues[3].toDouble()
                            onFraction(
                                (seconds / durationSeconds).toFloat()
                                    .coerceIn(0f, 1f)
                            )
                        }
                    }
                }
            }
            val exit = process.waitFor()
            if (downloadId in cancelledDownloads) {
                throw InterruptedException("Descarga cancelada")
            }
            if (exit != 0) {
                error("ffmpeg salió con código $exit: ${tail.takeLast(500)}")
            }
        } finally {
            activeFfmpegProcesses.remove(downloadId)
            runCatching { process.destroy() }
        }
        onFraction(1f)
    }

    // Petición de descarga de yt-dlp (respaldo 5.3): sin pin de
    // cliente android (causa del "Requested format is not
    // available"), selector flexible en audio, y velocidad tipo
    // Seal: fragmentos concurrentes, buffer grande y, con URL
    // directa, los headers del cliente que la creó (sin ellos
    // googlevideo estrangula) + rangos HTTP de 10 MB.
    private fun buildDownloadRequest(
        targetUrl: String,
        stagingDir: File,
        config: DownloadConfig,
        isDirectUrl: Boolean
    ): YoutubeDLRequest = YoutubeDLRequest(targetUrl).apply {
        addOption("--no-playlist")
        addOption("--no-warnings")
        addOption("--newline")
        addOption("--concurrent-fragments", "4")
        addOption("--buffer-size", "1M")
        if (isDirectUrl) {
            addOption("--http-chunk-size", "10485760")
            streamClientHeaders(targetUrl).forEach { (name, value) ->
                addOption("--add-header", "$name:$value")
            }
        }

        if (config.mode == DownloadMode.VIDEO) {
            if (!isDirectUrl) {
                val height = config.selectedQuality.heightLimit
                val selector = if (height != null) {
                    "bestvideo[height<=$height]+bestaudio/best[height<=$height]/best"
                } else {
                    "bestvideo+bestaudio/best"
                }
                addOption("-f", selector)
                addOption("--merge-output-format", config.videoFormat.ext)
                if (config.includeSubtitles) {
                    addOption("--write-subs")
                    addOption("--write-auto-subs")
                    addOption("--sub-langs", "es.*,en.*")
                    if (config.videoFormat.ext in listOf("mp4", "mkv", "webm")) {
                        addOption("--embed-subs")
                    }
                }
            }
        } else {
            if (!isDirectUrl) {
                addOption("-f", "bestaudio/best")
            }
            addOption("-x")
            addOption("--audio-format", config.audioFormat.ext)
            val qualityFlag = when (config.selectedQuality.audioBitrate) {
                "320K" -> "0"
                "256K" -> "2"
                "192K" -> "5"
                "128K" -> "7"
                else -> "0"
            }
            addOption("--audio-quality", qualityFlag)
            // Profundidad de bits FLAC (v1.12.0): se pasa a
            // ffmpeg con --postprocessor-args. Mapeo según el
            // codificador FLAC de ffmpeg (flacenc.c): s16 →
            // 16 bit; s32 + bits_per_raw_sample 24 → 24 bit;
            // 32 bit es EXPERIMENTAL en ffmpeg y exige
            // -strict experimental + bits_per_raw_sample 32.
            if (config.audioFormat == AudioFormatOption.FLAC) {
                val ppArgs = when (config.flacBitDepth) {
                    24 -> "-sample_fmt s32 -bits_per_raw_sample 24"
                    32 -> "-sample_fmt s32 -bits_per_raw_sample 32 -strict experimental"
                    else -> "-sample_fmt s16"
                }
                addOption("--postprocessor-args", "ffmpeg:$ppArgs")
            }
        }

        if (config.embedMetadata && !isDirectUrl) {
            addOption("--add-metadata")
            val ext = if (config.mode == DownloadMode.VIDEO) {
                config.videoFormat.ext
            } else {
                config.audioFormat.ext
            }
            if (ext in listOf("mp4", "m4a", "mp3", "opus")) {
                addOption("--embed-thumbnail")
            }
        }

        addOption("-o", "${stagingDir.absolutePath}/%(title).80s.%(ext)s")
    }

    fun cancelDownload(downloadId: String) {
        // Marca primero: los bucles nativos cortan aunque la
        // desconexión tarde, y executeDownload no entra a respaldos.
        cancelledDownloads.add(downloadId)
        activeNativeConnections.remove(downloadId)?.forEach { connection ->
            runCatching { connection.disconnect() }
        }
        activeFfmpegProcesses.remove(downloadId)?.let { process ->
            runCatching { process.destroy() }
        }
        runCatching {
            YoutubeDL.getInstance().destroyProcessById(downloadId)
        }
    }
    private fun parseEntries(dump: YtDlpDumpDto): List<MediaItem> {
        val rawEntries = dump.entries.orEmpty()
        return rawEntries.mapNotNull { entry ->
            val videoId = entry.id ?: return@mapNotNull null
            val title = entry.title?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
            val webpage = entry.webpageUrl
                ?: entry.url?.takeIf { it.startsWith("http") }
                ?: "https://www.youtube.com/watch?v=$videoId"
            // La mayor por ancho real (v1.10): la lista de yt-dlp no
            // garantiza orden, y lastOrNull a veces dejaba una chica.
            val thumb = entry.thumbnail?.let { upgradeThumbnailUrl(it) }
                ?: entry.thumbnails?.maxByOrNull { it.width ?: 0 }?.url?.let { upgradeThumbnailUrl(it) }
                ?: "https://i.ytimg.com/vi/$videoId/hqdefault.jpg"
            MediaItem(
                id = videoId,
                title = title,
                channel = entry.channel ?: entry.uploader ?: "YouTube",
                durationSeconds = entry.duration?.toLong() ?: 0L,
                thumbnailUrl = thumb,
                webpageUrl = webpage,
                viewCount = entry.viewCount,
                hasExactFormatMetadata = false
            )
        }
    }

    private fun mapDumpToMediaItem(dto: YtDlpDumpDto, fallbackUrl: String): MediaItem {
        val videoId = dto.id ?: fallbackUrl.hashCode().toString()
        val formats = dto.formats.orEmpty()

        val bestAudioSize = formats
            .filter { (it.vcodec == "none" || it.vcodec == null) && it.acodec != "none" }
            .maxOfOrNull { it.filesize ?: it.filesizeApprox ?: 0L } ?: 0L

        val videoHeights = listOf(2160, 1440, 1080, 720, 480, 360)
        val parsedVideoQualities = videoHeights.mapNotNull { h ->
            val matching = formats.filter { it.height == h && it.vcodec != "none" }
            if (matching.isEmpty()) return@mapNotNull null
            val maxVideoSize = matching.maxOfOrNull { it.filesize ?: it.filesizeApprox ?: 0L } ?: 0L
            val estTotal = if (maxVideoSize > 0L) maxVideoSize + bestAudioSize else 0L
            val label = when (h) {
                2160 -> "2160p 4K UHD"
                1440 -> "1440p 2K QHD"
                1080 -> "1080p Full HD"
                720 -> "720p HD"
                480 -> "480p SD"
                else -> "${h}p Ligero"
            }
            val badge = when (h) {
                2160 -> "4K"
                1440 -> "2K"
                else -> "${h}p"
            }
            QualityOption(
                id = "v_$h",
                label = label,
                shortBadge = badge,
                heightLimit = h,
                estimatedSizeLabel = formatBytes(estTotal).takeIf { it.isNotBlank() }
            )
        }

        val finalVideoQualities = if (parsedVideoQualities.isNotEmpty()) {
            listOf(
                QualityOption(
                    id = "v_best",
                    label = "Mejor disponible",
                    shortBadge = "MAX",
                    heightLimit = null,
                    estimatedSizeLabel = parsedVideoQualities.firstOrNull()?.estimatedSizeLabel
                )
            ) + parsedVideoQualities
        } else {
            defaultVideoQualities()
        }

        val durationSec = dto.duration?.toLong() ?: 0L
        val audioQualities = defaultAudioQualities().map { opt ->
            val kbps = opt.audioBitrate?.removeSuffix("K")?.toLongOrNull() ?: 192L
            val estBytes = if (durationSec > 0L) (kbps * 1000L / 8L) * durationSec else 0L
            opt.copy(estimatedSizeLabel = formatBytes(estBytes).takeIf { it.isNotBlank() })
        }

        return MediaItem(
            id = videoId,
            title = dto.title ?: "Video de YouTube",
            channel = dto.channel ?: dto.uploader ?: "Canal de YouTube",
            durationSeconds = durationSec,
            thumbnailUrl = upgradeThumbnailUrl(dto.thumbnail ?: "https://i.ytimg.com/vi/$videoId/hqdefault.jpg"),
            webpageUrl = dto.webpageUrl ?: fallbackUrl,
            viewCount = dto.viewCount,
            availableVideoQualities = finalVideoQualities,
            availableAudioQualities = audioQualities,
            hasExactFormatMetadata = true
        )
    }

    private suspend fun publishToDeviceLibrary(
        sourceFile: File,
        isAudio: Boolean,
        preferredBaseName: String? = null
    ): DownloadedFileResult {
        val ext = sourceFile.extension.lowercase()
        val displayName = sanitizeFileBaseName(preferredBaseName)
            ?.let { base -> if (ext.isBlank()) base else "$base.$ext" }
            ?: sourceFile.name
        val mimeType = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
            ?: if (isAudio) "audio/*" else "video/*"
        val fileSize = sourceFile.length()

        // 5.4: carpeta elegida por el usuario (SAF). Audio y video
        // van ahí en vez de crear Music/Movies PocoyiTUBE Music. Si
        // no hay carpeta, publish devuelve null y sigue el camino de
        // siempre. Si la elegida ya no está disponible, también
        // devuelve null y se guarda en la predeterminada con aviso:
        // la descarga no se pierde por un permiso revocado.
        val folderState = runCatching {
            DownloadFolder.current(context, preferencesRepository)
        }.getOrNull()
        val folderWarning = if (folderState?.isCustom == true) {
            "La carpeta elegida no estaba disponible; se guardó en la predeterminada."
        } else {
            null
        }
        val chosen = DownloadFolder.publish(
            context = context,
            preferences = preferencesRepository,
            sourceFile = sourceFile,
            displayName = displayName,
            mimeType = mimeType
        )
        if (chosen != null) {
            return DownloadedFileResult(
                uri = chosen.uri,
                absolutePath = chosen.displayPath,
                fileSizeBytes = chosen.fileSizeBytes,
                fileName = chosen.fileName
            )
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = context.contentResolver
            val (collection, relativePath) = if (isAudio) {
                MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY) to
                    "${Environment.DIRECTORY_MUSIC}/PocoyiTUBE Music"
            } else {
                MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY) to
                    "${Environment.DIRECTORY_MOVIES}/PocoyiTUBE Music"
            }

            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }

            val targetUri = resolver.insert(collection, values)
                ?: return fallbackSaveToAppDownloads(
                    sourceFile, mimeType, displayName, folderWarning
                )

            resolver.openOutputStream(targetUri)?.use { out ->
                FileInputStream(sourceFile).use { input ->
                    input.copyTo(out)
                }
            }

            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(targetUri, values, null, null)

            return DownloadedFileResult(
                uri = targetUri,
                absolutePath = "$relativePath/$displayName",
                fileSizeBytes = fileSize,
                fileName = displayName,
                warning = folderWarning
            )
        } else {
            return fallbackSaveToAppDownloads(
                sourceFile, mimeType, displayName, folderWarning
            )
        }
    }

    /** Nombre de archivo seguro desde el título de la canción (5.1). */
    private fun sanitizeFileBaseName(raw: String?): String? {
        val cleaned = raw
            ?.replace(Regex("[\\/:*?\"<>|\u0000-\u001F]"), " ")
            ?.replace(Regex("\\s+"), " ")
            ?.trim()
            ?.trim('.')
            ?.take(80)
            ?.trim()
        return cleaned?.takeIf { it.isNotBlank() }
    }

    private fun fallbackSaveToAppDownloads(
        sourceFile: File,
        mimeType: String,
        displayName: String = sourceFile.name,
        warning: String? = null
    ): DownloadedFileResult {
        val publicDir = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            "PocoyiTUBE Music"
        )
        val destDir = if (publicDir.exists() || publicDir.mkdirs()) {
            publicDir
        } else {
            File(context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "PocoyiTUBE Music").apply {
                mkdirs()
            }
        }
        val destFile = File(destDir, displayName)
        sourceFile.copyTo(destFile, overwrite = true)
        MediaScannerConnection.scanFile(
            context,
            arrayOf(destFile.absolutePath),
            arrayOf(mimeType),
            null
        )
        return DownloadedFileResult(
            uri = Uri.fromFile(destFile),
            absolutePath = destFile.absolutePath,
            fileSizeBytes = destFile.length(),
            fileName = displayName,
            warning = warning
        )
    }
}

// Nombre plegado para comparar artistas (copiado de BitChord
// ArtistCredits.normalizedArtistName,
// shared/src/jvmSharedMain/kotlin/com/music/bitchord/data/model/ArtistCredits.kt):
// solo caja, acentos y espacios; las letras de cualquier alfabeto
// sobreviven, así que un nombre cirílico o CJK no se pliega a vacío
// ni acepta a otro.
fun normalizedArtistName(raw: String): String =
    Normalizer.normalize(raw, Normalizer.Form.NFD)
        .replace(Regex("""\p{InCombiningDiacriticalMarks}+"""), "")
        .lowercase(Locale.ROOT)
        .replace(Regex("""\s+"""), " ")
        .trim()

// Si un resultado de búsqueda es el artista pedido, exactamente
// (BitChord isExactArtistMatch). Un nombre vacío no acepta nada.
// (v1.12.0): también se compara sin espacios — los canales VEVO
// pegan el nombre ("TaylorSwiftVEVO" → "TaylorSwift") y sin eso
// casi ningún artista resolvía.
fun isExactArtistMatch(answer: String, wanted: String): Boolean {
    val name = normalizedArtistName(wanted)
    if (name.isEmpty()) return false
    val ans = normalizedArtistName(answer)
    if (ans == name) return true
    return ans.replace(" ", "") == name.replace(" ", "")
}

// (v1.12.0): más separadores reales de los créditos de YTM —
// "featuring", "con", "vs."/"versus", "×", "·", "•", "+", comas
// de ancho completo (、，) y "&" de ancho completo (＆) — además de
// los que ya había (, & ; / and y x with feat. ft.).
private val ARTIST_NAME_SEPARATORS = Regex(
    """\s*(?:,|&|;|/|×|·|•|、|，|＆|\s+and\s+|\s+y\s+|\s+x\s+|\s+with\s+|\s+con\s+|\s+feat\.?\s+|\s+featuring\s+|\s+ft\.?\s+|\s+vs\.?\s+|\s+versus\s+|\s+\+\s+)\s*""",
    RegexOption.IGNORE_CASE
)

// Segmentos finales de un subtítulo de YTM que NO son artistas:
// año, duración o tipo de lanzamiento.
private val NON_ARTIST_SEGMENT = Regex(
    """(?i)^(\d{4}|\d+:\d{2}|álbum|album|sencillo|single|ep|playlist|compilación|compilation|video|vídeo)$"""
)

// Limpieza de un nombre de artista (v1.12.0): quita el sufijo
// " - Topic" de los canales autogenerados de YouTube ("Artista -
// Topic" es el canal, el artista es "Artista"), el sufijo VEVO y
// los paréntesis/corchetes que deja "(feat. X)".
private fun cleanArtistName(raw: String): String {
    var name = raw.trim()
    name = name.removeSuffix(" - Topic").removeSuffix(" – Topic")
    if (name.endsWith("VEVO", ignoreCase = true) && name.length > 4) {
        name = name.dropLast(4).trim()
    }
    name = name.trimStart('(', '[', '“', '"').trimEnd(')', ']', '”', '"')
    return name.trim()
}

// Nombres de artista de una cadena de crédito (v1.11.0, punto 6;
// v1.12.0: por qué casi ninguno era tocable): los subtítulos de YTM
// separan con " • " ("Artista1 • Artista2 • Álbum • 2024") y el
// código viejo cortaba en el PRIMER " • ", así que el 2º artista en
// adelante se perdía; además "Artista - Topic" y "(feat. X)" no se
// limpiaban y el match exacto fallaba. Ahora los segmentos
// iniciales " • " son artistas (se tiran solo los finales que son
// año/duración/tipo) y cada grupo se parte por los separadores.
// Cada nombre es un enlace a SU artista (se resuelve por nombre con
// findArtistPageId); el que no resuelve se muestra sin enlace.
fun splitArtistNames(channel: String): List<String> {
    if (channel.isBlank()) return emptyList()
    val segments = channel.split(" • ").map { it.trim() }.filter { it.isNotEmpty() }
    if (segments.isEmpty()) return emptyList()
    val artistSegments = segments.dropLastWhile { NON_ARTIST_SEGMENT.matches(it) }
    val groups = if (artistSegments.isEmpty()) segments.take(1) else artistSegments
    return groups.flatMap { it.split(ARTIST_NAME_SEPARATORS) }
        .map { cleanArtistName(it) }
        .filter { it.isNotEmpty() }
        .distinct()
}
