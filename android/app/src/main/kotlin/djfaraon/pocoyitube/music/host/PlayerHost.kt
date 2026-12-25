package djfaraon.pocoyitube.music.host

import android.content.Context
import android.media.MediaMetadataRetriever
import android.net.Uri
import androidx.media3.common.Player
import djfaraon.pocoyitube.music.data.LosslessAddons
import djfaraon.pocoyitube.music.data.ytdlp.YoutubeDlRepository
import djfaraon.pocoyitube.music.model.MediaItem
import djfaraon.pocoyitube.music.player.PlayerManager
import djfaraon.pocoyitube.music.player.RepeatMode
import djfaraon.pocoyitube.music.util.AppLog
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.io.File

/**
 * Lógica de reproducción del host (fase 3).
 *
 * Espejo de `MainViewModel.playStream` + `refillAutoplay` + `recordPlayed`
 * de la app Kotlin, sin ViewModel ni Compose: Dart pide por MethodChannel
 * y este objeto maneja el PlayerManager, la cola y el autoplay.
 *
 * - `playStream`: muestra la canción al instante ("Cargando…"), resuelve
 *   el stream, suena, y rellena la cola con el autoplay REAL de YouTube
 *   Music (next "A continuación"; si falla, radio RDAMVM barajado; si
 *   eso también falla, el resto de la lista de donde salió la canción).
 * - `refillAutoplay`: cuando la canción que empieza es la penúltima de
 *   la cola (margen fase 3.1) o el reproductor se quedó sin canciones,
 *   pide el autoplay de la canción que suena y lo agrega (mismo
 *   prefetch que al inicio).
 * - `playLocal`: reproduce un archivo descargado (Room) por su URI.
 * - `formatInfo`: formato/muestreo/kbps del archivo local actual, para
 *   la pastilla de formato (qualityLabel en Dart). En streams es null:
 *   el resolve solo devuelve la URL, sin metadata de formato.
 */
class PlayerHost(
    private val context: Context,
    private val container: djfaraon.pocoyitube.music.AppContainer,
) {
    companion object {
        // Fase 3.8 (prefetch): colchón de buffer que debe tener la
        // canción que suena antes de gastar red en la cola (15 s por
        // delante) y tope de espera por ese colchón (90 s).
        private const val BUFFER_HEADROOM_MS = 15_000L
        private const val BUFFER_HEADROOM_TIMEOUT_MS = 90_000L
        // Fase 3.10 (prefetch): pausa entre resolves de la cola
        // (750 ms) y tope de espera a que la canción que suena empiece
        // de verdad antes de gastar red en la cola (30 s).
        private const val PREFETCH_GAP_MS = 750L
        private const val PREFETCH_PLAYING_TIMEOUT_MS = 30_000L
    }

    // Fase 3.10 (prefetch): un solo resolve de cola en vuelo en TODA
    // la app. Antes cada llamada a resolveAndAppendTail lanzaba sus
    // ~15 resolves a la vez y la ráfaga competía con la descarga de
    // la canción que suena (el registro 3.9 muestra ~15 resolves en
    // 1-2 s tras el tap mientras el exo no recibía ni un byte en 5 s).
    private val prefetchMutex = Mutex()

    // 1.0.8+95: lossless SOLO en segundo plano, uno a la vez y
    // sin repetir la misma canción mientras ya se está buscando.
    private val losslessMutex = Mutex()
    private val losslessScheduled = mutableSetOf<String>()

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val playerManager: PlayerManager get() = container.playerManager
    private val repo: YoutubeDlRepository get() = container.youtubeDlRepository

    private var streamJob: Job? = null
    private var autoplayJob: Job? = null
    private var lastAutoplaySeed: String? = null
    private var refillConnected = false
    // Contexto de lista de la canción que suena (canción + siguientes de su
    // sección): la "siguiente conocida" para el prefetch (H1a) y el
    // refill (H2d). Se actualiza en cada playStream.
    private var lastQueueContext: List<MediaItem> = emptyList()
    // 1.0: true cuando lo que suena es un álbum, playlist o artista
    // en orden. Mientras queden canciones de la colección, el refill
    // apenda las siguientes EN ORDEN y NO pide música similar; lo
    // similar entra solo cuando la última de la colección ya suena
    // (o ya está en cola detrás de la actual).
    private var orderedCollectionActive = false
    // Seed del refill en vuelo (H2b): si el aviso es para la misma
    // canción que suena, el job en curso NO se cancela.
    private var refillSeed: String? = null
    // Fase 3.12 (pre-buffer de visibles): job en vuelo del
    // pre-buffer de las canciones visibles de Inicio/Buscar. Cada
    // llamada nueva lo cancela (la lista cambió o el usuario
    // navegó a otra pantalla).
    private var visiblePrebufferJob: Job? = null
    // Fase 3.3: generación de la reproducción actual. Cada tap nuevo
    // (playStream/playLocal) la sube: un re-resolve que termina
    // DESPUÉS de que el usuario picó otra canción se descarta en vez de
    // pisar la canción nueva con la URL vieja.
    private var streamGeneration = 0

    // 1.0.9+98 radio infinita: modo explícito sobre el autoplay
    // real de YouTube Music. La cola es solo de similares, el
    // relleno entra con margen amplio (quedan <=6) y se repite
    // sin fin; el estado viaja a Dart en cada PlayerState.
    @Volatile var radioActive = false
        private set
    @Volatile var radioTitle: String? = null
        private set
    @Volatile var radioLoading = false
        private set
    @Volatile var radioError: String? = null
        private set
    // Últimas canciones que entraron a la radio: no se repiten en
    // corto aunque el servidor las vuelva a mandar.
    private val radioRecentIds = LinkedHashSet<String>()

    private fun rememberRadio(id: String) {
        if (id.isBlank()) return
        synchronized(radioRecentIds) {
            radioRecentIds.remove(id)
            radioRecentIds.add(id)
            while (radioRecentIds.size > 60) {
                radioRecentIds.remove(radioRecentIds.first())
            }
        }
    }

    private fun radioRecentSnapshot(): Set<String> =
        synchronized(radioRecentIds) { radioRecentIds.toSet() }

    /** Sale de la radio: la cola ya cargada sigue y el autoplay
     * normal retoma el relleno con su margen de siempre. */
    // 1.0.9+101 «Reproducir siguiente»: sin canción sonando,
    // reproduce; con una sonando, resuelve y la mete justo
    // después sin cortarla (en radio, las ya cargadas esperan).
    fun playNext(item: MediaItem, onDone: (Boolean, String?) -> Unit) {
        val state = playerManager.state.value
        if (state.current == null || state.queue.isEmpty()) {
            if (item.id.startsWith("local:")) {
                playLocal(item.id.removePrefix("local:"), onDone)
            } else {
                playStream(item, item.isVideo, emptyList(), false) { ok, msg ->
                    onDone(ok, msg)
                }
            }
            return
        }
        scope.launch {
            val isLocal = item.id.startsWith("local:")
            val url: String?
            var formatInfo: Map<String, Any?>? = null
            if (isLocal) {
                val entity = runCatching {
                    container.database.downloadDao()
                        .getById(item.id.removePrefix("local:"))
                }.getOrNull()
                url = entity?.fileUri ?: entity?.filePath
                    ?: item.webpageUrl.takeIf {
                        it.startsWith("file://") || it.startsWith("content://")
                    }
                if (url.isNullOrBlank() || !localFileExists(url)) {
                    onDone(false, "Archivo no encontrado")
                    return@launch
                }
                formatInfo = readLocalFormatInfo(url)
            } else {
                val resolved = resolveForPlayback(
                    item, item.isVideo, bitrateTier = 0,
                    label = "reproducir siguiente",
                )
                url = resolved.url
                formatInfo = resolved.formatInfo
                if (url.isNullOrBlank()) {
                    onDone(
                        false,
                        resolved.error?.message
                            ?: "No se pudo cargar la canción"
                    )
                    return@launch
                }
            }
            val videoId = item.id.takeIf {
                it.matches(Regex("[A-Za-z0-9_-]{11}"))
            }.orEmpty()
            val ok = playerManager.insertNextTrack(
                url, item.title, item.channel, item.thumbnailUrl,
                item.isVideo, videoId,
                explicit = item.explicit,
                artistBrowseId = item.artistBrowseId,
                albumBrowseId = item.albumBrowseId,
                albumTitle = item.albumTitle,
                artists = item.artists,
                formatInfo = formatInfo
            )
            if (radioActive && videoId.isNotBlank()) rememberRadio(videoId)
            onDone(ok, if (ok) null else "No hay canción sonando")
        }
    }

    fun stopRadio() {
        radioActive = false
        radioTitle = null
        radioLoading = false
        radioError = null
        AppLog.logAction(context, "radio: apagada por el usuario")
    }

    /** Reintento tras fallo de la fuente: rellena ya, y si el
     * reproductor estaba en ENDED, al apendar sigue sonando. */
    fun retryRadio() {
        if (!radioActive) return
        radioError = null
        lastAutoplaySeed = null
        refillSeed = null
        refillAutoplay(fromEnded = true, force = true)
    }

    /** Más canciones ya (al bajar en A continuación): rellena si
     * quedan menos de 15 detrás de la actual. */
    fun loadMoreRadio() {
        if (!radioActive || radioLoading) return
        val state = playerManager.state.value
        if (state.queue.size - 1 - state.currentIndex >= 15) return
        lastAutoplaySeed = null
        refillAutoplay(fromEnded = false, force = true)
    }

    /** Formato del archivo local que suena (null en streams). */
    @Volatile
    var currentFormatInfo: Map<String, Any?>? = null
        private set

    /** URI del archivo local que suena (null en streams). */
    private var currentLocalUri: String? = null

    private fun connectAutoplayRefill() {
        if (refillConnected) return
        refillConnected = true
        playerManager.onQueueRunningLow = { refillAutoplay(fromEnded = false) }
        playerManager.onPlaybackEnded = { refillAutoplay(fromEnded = true) }
        // Fase 3.3: el reproductor pide re-resolver la canción actual
        // cuando su stream falla o se queda colgado a media canción.
        // Fase 3.6: el cuarto parámetro es la escalera de bitrate
        // (0 = 251, 1 = 140/139, 2 = 139/249), decidida por el
        // watchdog con el ancho medido y el número de intento.
        // Fase 3.8: el quinto (fromError) dice si fue un error duro
        // de ExoPlayer (la URL está muerta) o solo un trabón de
        // buffer (la URL original muchas veces se recupera sola).
        playerManager.onStreamRefreshNeeded = { videoId, positionMs, isVideo, bitrateTier, fromError ->
            refreshCurrentStream(videoId, positionMs, isVideo, bitrateTier, fromError)
        }
        // Fase 3.10: la canción arrancó con itag bajo y la red mejoró:
        // subir a 251 en caliente (ver PlayerManager
        // .maybeUpgradeQuality y upgradeCurrentStream).
        playerManager.onQualityUpgradeNeeded = { videoId, positionMs, isVideo ->
            upgradeCurrentStream(videoId, positionMs, isVideo)
        }
    }

    private data class PlaybackResolve(
        val url: String?,
        val formatInfo: Map<String, Any?>?,
        val error: Throwable?,
    )

    /**
     * 1.0.8+95: arranque SIN espera lossless (orden de Linejaque:
     * "DSP y lossless en segundo plano sin retrasar").
     *
     * - FLAC verificado ya en caché: gana al instante, sin red.
     * - Si no está en caché, suena ya la fuente rápida de YouTube
     *   con la mejora DSP; NO hay gracia ni carrera que retenga
     *   el arranque.
     * - La búsqueda lossless se programa aparte, en segundo
     *   plano y con colchón de buffer (scheduleLosslessBackground):
     *   si llega, entra en una canción futura de la cola sin corte
     *   o queda en caché para la próxima reproducción/repeat.
     * La descarga FLAC no pasa por aquí: sigue pidiendo addon
     * primero con su paciencia completa.
     */
    private suspend fun resolveForPlayback(
        item: MediaItem,
        isVideo: Boolean,
        bitrateTier: Int,
        label: String,
    ): PlaybackResolve {
        if (!isVideo && LosslessAddons.hasAddons(context)) {
            LosslessAddons.peekCached(
                item.title, item.channel, item.durationSeconds,
            )?.let { cached ->
                AppLog.logAction(
                    context,
                    "carga: $label FLAC de caché (${item.title})"
                )
                return PlaybackResolve(
                    cached.url, cached.formatInfoMap(), null
                )
            }
        }
        val result = repo.resolveStreamUrl(item, isVideo, bitrateTier)
        return PlaybackResolve(
            result.getOrNull(), null, result.exceptionOrNull(),
        )
    }

    /**
     * Busca lossless verificado en segundo plano para la canción que
     * suena o la siguiente inmediata. Nunca retrasa tap, Next ni
     * AutoMix: espera a que la actual suene con colchón, corre de
     * una en una y, si encuentra, solo toca una canción futura no
     * armada en AutoMix; la que suena no se cambia (sin seek).
     */
    private fun scheduleLosslessBackground(
        item: MediaItem,
        isVideo: Boolean,
        label: String,
    ) {
        if (isVideo || item.id.isBlank() ||
            item.id.startsWith("local:") ||
            !LosslessAddons.hasAddons(context)
        ) {
            return
        }
        if (LosslessAddons.peekCached(
                item.title, item.channel, item.durationSeconds,
            ) != null
        ) {
            return
        }
        val key = "${item.id}|${item.title}|${item.channel}"
        synchronized(losslessScheduled) {
            if (!losslessScheduled.add(key)) return
        }
        scope.launch(Dispatchers.IO) {
            try {
                val started = System.currentTimeMillis()
                while (true) {
                    val state = playerManager.state.value
                    val relevant = state.queue.any { it.videoId == item.id }
                    val elapsed = System.currentTimeMillis() - started
                    if (!relevant && elapsed > 5_000L) return@launch
                    if (playerManager.isCasting) {
                        // El receptor suena por su cuenta; no
                        // competir con su arranque.
                        if (elapsed >= 3_000L) break
                    } else {
                        // 1.0.10+110 crash Moto G85: ExoPlayer solo
                        // se toca en main; esta corrutina corre en IO.
                        val readyWithBuffer = withContext(Dispatchers.Main) {
                            val player = playerManager.player
                            val aheadMs = runCatching {
                                player.bufferedPosition -
                                    player.currentPosition
                            }.getOrDefault(0L)
                            player.playbackState == Player.STATE_READY &&
                                player.isPlaying && aheadMs >= 10_000L
                        }
                        if (readyWithBuffer) {
                            break
                        }
                        if (elapsed > 60_000L) break
                    }
                    delay(500L)
                }
                losslessMutex.withLock {
                    if (playerManager.state.value.queue.none {
                            it.videoId == item.id
                        }
                    ) {
                        return@withLock
                    }
                    val searchStarted = System.currentTimeMillis()
                    val resolved = withTimeoutOrNull(25_000L) {
                        LosslessAddons.resolve(
                            context, item.title, item.channel,
                            item.durationSeconds,
                            fastPlayback = false,
                        )
                    }
                    if (resolved == null) {
                        AppLog.logAction(
                            context,
                            "lossless fondo: $label sin FLAC " +
                                "verificado (${item.title}); sigue " +
                                "la fuente rápida con DSP"
                        )
                        return@withLock
                    }
                    val replaced = withContext(Dispatchers.Main) {
                        playerManager.replaceQueuedTrackWithLossless(
                            item.id, resolved.url,
                            resolved.formatInfoMap(),
                        )
                    }
                    AppLog.logAction(
                        context,
                        "lossless fondo: $label FLAC verificado en " +
                            "${System.currentTimeMillis() - searchStarted}ms " +
                            "(${item.title}) -> " +
                            if (replaced) {
                                "entra en cola futura sin corte"
                            } else {
                                "queda en caché para próxima " +
                                    "reproducción/repeat, sin tocar " +
                                    "la que suena"
                            }
                    )
                }
            } finally {
                synchronized(losslessScheduled) {
                    losslessScheduled.remove(key)
                }
            }
        }
    }

    // 1.0.9+99 restauración de sesión: cola guardada en pausa,
    // sin resolver nada hasta que el usuario pica play. Si el
    // servicio seguía vivo (canción cargada), no se toca.
    private data class RestoredPending(
        val queue: List<MediaItem>,
        val index: Int,
        val positionMs: Long,
    )
    private var restoredPending: RestoredPending? = null

    fun restoreSession(
        queue: List<MediaItem>,
        index: Int,
        positionMs: Long,
        durationMs: Long,
        radio: Boolean,
        radioTitle: String?,
    ) {
        if (queue.isEmpty()) return
        if (playerManager.state.value.current != null) return
        connectAutoplayRefill()
        val safeIndex = index.coerceIn(0, queue.size - 1)
        radioActive = radio
        this.radioTitle = if (radio) radioTitle else null
        radioLoading = false
        radioError = null
        synchronized(radioRecentIds) { radioRecentIds.clear() }
        if (radio) queue.forEach { rememberRadio(it.id) }
        lastQueueContext = queue.drop(safeIndex)
        orderedCollectionActive = radio && queue.size > safeIndex + 1
        restoredPending = RestoredPending(queue, safeIndex, positionMs)
        playerManager.restorePaused(queue, safeIndex, positionMs, durationMs)
        AppLog.logAction(
            context,
            "sesión restaurada: ${queue[safeIndex].title} en ${positionMs}ms" +
                if (radio) " (radio ${this.radioTitle})" else ""
        )
    }

    /** Play/pausa: si hay sesión restaurada sin resolver, play la
     * resuelve y reanuda en su posición; si no, toggle normal. */
    fun togglePlay() {
        val pending = restoredPending
        if (pending == null) {
            playerManager.togglePlay()
            return
        }
        restoredPending = null
        val item = pending.queue[pending.index]
        playStream(
            item = item,
            isVideo = item.isVideo,
            queueContext = pending.queue.drop(pending.index),
            fromSearch = false,
            orderedCollection = true,
            radio = radioActive,
            radioTitle = radioTitle,
            startPositionMs = pending.positionMs,
        ) { ok, message ->
            if (!ok) {
                AppLog.logAction(
                    context,
                    "sesión restaurada no resolvió: $message"
                )
            }
        }
    }

    /**
     * Pausa explícita (1.0.13+126, temporizador): con sesión
     * restaurada sin resolver no hay nada sonando; la sesión se
     * conserva para que play siga reanudando en su posición.
     */
    fun pausePlayback() {
        if (restoredPending != null) return
        playerManager.pausePlayback()
    }

    /**
     * +134: convierte la pista que suena a video oficial o de
     * vuelta a canción, en el mismo segundo y sin perder la cola.
     * Resuelve el destino (video con audio o audio) y reemplaza
     * solo la pista actual; si el resolve falla, la que suena no
     * se toca.
     */
    fun switchCurrentTrack(
        item: MediaItem,
        isVideo: Boolean,
        positionMs: Long,
        onDone: (Boolean, String?) -> Unit,
    ) {
        val current = playerManager.state.value.current
        if (current == null) {
            onDone(false, "No hay canción sonando")
            return
        }
        scope.launch {
            val result = resolveForPlayback(
                item, isVideo, playerManager.startupBitrateTier(),
                label = if (isVideo) "video" else "canción",
            )
            val url = result.url
            if (url == null) {
                onDone(
                    false,
                    result.error?.message ?: "No se pudo cargar el video",
                )
                return@launch
            }
            // Si mientras resolvía cambió la canción, no pisarla.
            if (playerManager.state.value.current?.videoId != current.videoId) {
                onDone(false, "La canción cambió")
                return@launch
            }
            currentFormatInfo = result.formatInfo
            val ok = playerManager.replaceCurrentTrack(
                url = url,
                title = item.title,
                channel = item.channel,
                thumbnail = item.thumbnailUrl,
                isVideo = isVideo,
                videoId = item.id,
                positionMs = positionMs,
                explicit = item.explicit,
                artistBrowseId = item.artistBrowseId,
                albumBrowseId = item.albumBrowseId,
                albumTitle = item.albumTitle,
                artists = item.artists,
            )
            if (ok && result.formatInfo == null) {
                scheduleLosslessBackground(item, isVideo, "actual")
            }
            onDone(ok, if (ok) null else "No se pudo convertir")
        }
    }

    fun playStream(
        item: MediaItem,
        isVideo: Boolean,
        queueContext: List<MediaItem>,
        fromSearch: Boolean,
        orderedCollection: Boolean = false,
        radio: Boolean = false,
        radioTitle: String? = null,
        startPositionMs: Long = 0L,
        onDone: (Boolean, String?) -> Unit,
    ) {
        connectAutoplayRefill()
        streamJob?.cancel()
        visiblePrebufferJob?.cancel()
        resetAutoplay()
        radioActive = radio
        this.radioTitle = if (radio) {
            radioTitle?.takeIf { it.isNotBlank() } ?: item.title
        } else {
            null
        }
        radioError = null
        radioLoading = radio
        synchronized(radioRecentIds) { radioRecentIds.clear() }
        if (radio) {
            rememberRadio(item.id)
            AppLog.logAction(
                context, "radio: inicia de ${this.radioTitle}"
            )
        }
        currentFormatInfo = null
        currentLocalUri = null
        // Cola de respaldo: la canción tocada + las siguientes canciones
        // de su lista (máx. 10). En búsqueda no hay respaldo.
        // 1.0 colección en orden: TODAS las que siguen en la
        // colección, en su orden (sin tope de 10: un álbum largo o
        // una playlist grande no se corta a la mitad para meter
        // similares). Se apendan de a poco (prefetch + refill), no
        // se resuelven todas de golpe.
        val startIndex =
            queueContext.indexOfFirst { it.id == item.id }.takeIf { it >= 0 } ?: 0
        // 1.0.9+99: un mix de Radio trae su cola real: entra en
        // orden como colección y al acabarse sigue el relleno
        // infinito de similares (radio sigue activa).
        orderedCollectionActive = orderedCollection && queueContext.isNotEmpty()
        val queueItems = if (queueContext.isEmpty() || fromSearch) {
            listOf(item)
        } else if (orderedCollectionActive) {
            listOf(item) + queueContext.drop(startIndex + 1)
                .filter { it.browseId == null && it.id != item.id }
        } else {
            listOf(item) + queueContext.drop(startIndex + 1)
                .filter { it.browseId == null && it.id != item.id }
                .take(10)
        }
        lastQueueContext = queueItems
        if (radio) queueItems.forEach { rememberRadio(it.id) }
        restoredPending = null
        // La pastilla sale AL INSTANTE con la canción y "Cargando…": el
        // reproductor completo se abre al picar la pastilla.
        playerManager.showLoadingTrack(
            item.title, item.channel, item.thumbnailUrl, isVideo, item.id,
            explicit = item.explicit,
            artistBrowseId = item.artistBrowseId,
            albumBrowseId = item.albumBrowseId,
            albumTitle = item.albumTitle,
            artists = item.artists
        )
        recordPlayed(item)
        // Fase 3.2 (logs): ms desde el tap hasta que suena, para medir
        // en el log del teléfono si "tarda en cargar" es el resolve.
        // Fase 3.7: la línea "sonó en" de antes mentía — medía solo
        // hasta que llegó la URL, no hasta que sonó de verdad (falta
        // el prepare de ExoPlayer + el primer byte + 1.5 s de buffer).
        // Ahora se llama "URL en" y el "sonó en" real lo loguea el
        // PlayerManager al llegar a READY (ver pendingStartLog).
        val tapStarted = System.currentTimeMillis()
        streamJob = scope.launch {
            // Fase 3.7: el fetch de autoplay NO depende de la URL:
            // arranca EN PARALELO al resolve, no después. Antes el
            // tail esperaba a que el resolve terminara para pedir el
            // next (~1 s de POST), y con cola de 1 (búsqueda) la
            // siguiente canción no tenía URL lista al acabar la actual.
            // El fetch solo trae la lista; el resolve+append del tail
            // sigue después de que suena la actual. Si el resolve
            // falla, el fetch se cancela con el job.
            // 1.0: en colección en orden NO se pide lo similar al
            // empezar; entra hasta el final (refillAutoplayOnce).
            val autoplayDeferred = async {
                if (orderedCollectionActive) emptyList()
                else repo.fetchAutoplay(item.id, 15)
            }
            // Fase 3.10 (arranque barato): el itag de esta canción se
            // elige ANTES del resolve según la red medida en la canción
            // anterior (ver PlayerManager.startupBitrateTier): si la
            // red iba a ~30 kbps, el 251 no junta ni los 800 ms
            // iniciales y la canción tarda 5-13 s en sonar; el 139 sí
            // los junta en ~1.3 s. Si la red mejora, la calidad sube
            // sola en caliente (maybeUpgradeQuality).
            val startupTier = playerManager.startupBitrateTier()
            // Fase 3.12: un fallo TRANSITORIO de resolve (red, probe,
            // cliente que falló) no deja al reproductor en "sin pista"
            // sin más: un reintento, una sola vez, 1 s después. Un
            // fallo PERMANENTE ("No reproducible": age gate, borrada,
            // región) o un timeout global (120 s: algo está muy mal)
            // no se reintenta: el segundo intento fallaría igual y
            // solo alargaría la espera. Si el usuario pica otra canción,
            // el job se cancela y el reintento no corre (el delay
            // lanza CancellationException). El reintento NO memoriza
            // nada: solo los fallos permanentes van a la memoria de
            // 10 min del repo, así que el segundo intento resuelve
            // de verdad.
            // 1.0.8+95: sin espera lossless en el tap (ver
            // resolveForPlayback). Solo FLAC ya en caché gana al
            // instante; si no, suena YouTube con DSP y el lossless
            // se busca en segundo plano ya sonando.
            var resolvedUrl: String? = null
            var resolveError: Throwable? = null
            var attempt = 0
            while (resolvedUrl == null) {
                val result = resolveForPlayback(
                    item, isVideo, startupTier,
                    label = "tap",
                )
                resolvedUrl = result.url
                currentFormatInfo = result.formatInfo
                if (resolvedUrl != null) break
                resolveError = result.error
                val message = resolveError?.message.orEmpty()
                val retryable = !message.startsWith("No reproducible") &&
                    !message.startsWith("timeout")
                if (!retryable || attempt >= 1) break
                attempt++
                AppLog.logAction(
                    context,
                    "carga: ${item.title} resolve FALLO ($message), " +
                        "reintento 1/1 en 1 s"
                )
                delay(1_000)
            }
            val url = resolvedUrl
            if (url == null) {
                autoplayDeferred.cancel()
                failStream(item, resolveError?.message ?: "error")
                onDone(false, resolveError?.message ?: "No se pudo cargar la canción")
                return@launch
            }
            val resolveMs = System.currentTimeMillis() - tapStarted
            playerManager.playStream(
                url, item.title, item.channel, item.thumbnailUrl,
                isVideo, item.id, resolveMs = resolveMs,
                // FLAC de caché no es arranque barato: sin tier,
                // para que la subida a 251 nunca lo degrade.
                bitrateTier = if (currentFormatInfo != null) {
                    0
                } else {
                    startupTier
                },
                explicit = item.explicit,
                artistBrowseId = item.artistBrowseId,
                albumBrowseId = item.albumBrowseId,
                albumTitle = item.albumTitle,
                artists = item.artists,
                formatInfo = currentFormatInfo
            )
            AppLog.logAction(
                context,
                "carga: ${item.title} URL en ${resolveMs}ms"
            )
            onDone(true, null)
            // 1.0.8+95: ya sonando la fuente rápida con DSP, el
            // lossless se busca en fondo sin retrasar nada.
            if (currentFormatInfo == null) {
                scheduleLosslessBackground(item, isVideo, "actual")
            }
            // Fase 3.1 (H1a): la siguiente canción conocida se
            // resuelve EN PARALELO al fetch de autoplay, sin
            // esperar a sus 15. Si hay contexto de lista, es
            // queueItems[1]; si no (búsqueda), el primer item
            // del autoplay en cuanto llegue (resolveAndAppendTail
            // ya resuelve la primera en serie antes del resto).
            // El dedupe vive en resolveAndAppendTail: un videoId
            // que ya está en la cola no se apenda dos veces.
            if (orderedCollectionActive) {
                // Siguientes de la colección EN ORDEN, de a poco: las
                // primeras 5 detrás de la actual. El resto entra por
                // refill conforme avanza la colección. Nada de
                // similares aquí: eso es hasta el final.
                resolveAndAppendTail(queueItems.drop(1).take(5), isVideo)
            } else {
                coroutineScope {
                    val prefetchKnown = async {
                        val nextKnown = queueItems.drop(1).firstOrNull()
                        if (nextKnown != null) {
                            resolveAndAppendTail(listOf(nextKnown), isVideo)
                        }
                    }
                    val tailJob = async {
                        val autoplay = runCatching { autoplayDeferred.await() }
                            .getOrDefault(emptyList())
                        val recommendations = if (autoplay.isEmpty()) {
                            repo.fetchRecommendations(item.id, 15)
                        } else {
                            emptyList()
                        }
                        val tail = when {
                            autoplay.isNotEmpty() -> autoplay
                            recommendations.isNotEmpty() -> recommendations.shuffled()
                            radio -> emptyList()
                            else -> queueItems.drop(1)
                        }
                        if (radio && tail.isEmpty()) {
                            // Sin cola falsa: error real visible
                            // con reintento en A continuación.
                            radioError = "La radio no encontró canciones " +
                                "parecidas para ${this@PlayerHost.radioTitle}. " +
                                "Revisa tu conexión y reintenta."
                            AppLog.logAction(
                                context,
                                "radio: sin similares de ${item.title}"
                            )
                        }
                        resolveAndAppendTail(tail, isVideo)
                        if (radio) radioLoading = false
                    }
                    prefetchKnown.await()
                    tailJob.await()
                }
            }
        }
    }

    /** Reproduce un archivo descargado (por id de Room). */
    // 4.3: ¿existe el archivo local? file:// y rutas sueltas van por
    // File; content:// se abre por el resolver (un Uri de MediaStore
    // puede existir aunque el File no).
    private fun localFileExists(uri: String): Boolean = when {
        uri.startsWith("content://") -> runCatching {
            context.contentResolver.openInputStream(Uri.parse(uri))?.close()
            true
        }.getOrDefault(false)
        uri.startsWith("file://") -> File(Uri.parse(uri).path ?: uri).exists()
        else -> File(uri).exists()
    }

    fun playLocal(downloadId: String, onDone: (Boolean, String?) -> Unit) {
        connectAutoplayRefill()
        streamJob?.cancel()
        visiblePrebufferJob?.cancel()
        resetAutoplay()
        radioActive = false
        radioTitle = null
        radioLoading = false
        radioError = null
        orderedCollectionActive = false
        currentFormatInfo = null
        currentLocalUri = null
        scope.launch {
            val entity = runCatching {
                container.database.downloadDao().getById(downloadId)
            }.getOrNull()
            val uri = entity?.fileUri ?: entity?.filePath
            if (entity == null || uri.isNullOrBlank()) {
                onDone(false, "Archivo no encontrado")
                return@launch
            }
            // 4.3 (Bug B): si el archivo ya no existe (se borró fuera de
            // la app y la fila quedó con la ruta vieja: es el
            // ERROR_CODE_IO_FILE_NOT_FOUND del registro con OLIVIA LA
            // FLAKA, cuya descarga falló y no dejó archivo), fallar
            // limpio aquí en vez de dejar que ExoPlayer truene con el
            // archivo que no está.
            if (!localFileExists(uri)) {
                AppLog.logAction(
                    context,
                    "playLocal: archivo no existe: $uri (${entity.title})"
                )
                onDone(false, "Archivo no encontrado")
                return@launch
            }
            currentLocalUri = uri
            currentFormatInfo = readLocalFormatInfo(uri)
            val localVideoId = entity.videoId.takeIf {
                it.matches(Regex("[A-Za-z0-9_-]{11}"))
            }.orEmpty()
            playerManager.showLoadingTrack(
                entity.title, entity.channel, entity.thumbnailUrl, false,
                localVideoId,
                explicit = entity.explicit,
                artistBrowseId = entity.artistBrowseId,
                albumBrowseId = entity.albumBrowseId,
                albumTitle = entity.albumTitle,
            )
            recordPlayed(
                MediaItem(
                    id = "local:${entity.id}",
                    title = entity.title,
                    channel = entity.channel,
                    durationSeconds = 0L,
                    thumbnailUrl = entity.thumbnailUrl,
                    webpageUrl = uri,
                    explicit = entity.explicit,
                    artistBrowseId = entity.artistBrowseId,
                    albumBrowseId = entity.albumBrowseId,
                    albumTitle = entity.albumTitle,
                    year = entity.year
                )
            )
            playerManager.playStream(
                uri, entity.title, entity.channel, entity.thumbnailUrl,
                false, localVideoId,
                explicit = entity.explicit,
                artistBrowseId = entity.artistBrowseId,
                albumBrowseId = entity.albumBrowseId,
                albumTitle = entity.albumTitle,
                formatInfo = currentFormatInfo
            )
            onDone(true, null)
        }
    }

    // Fase 3.12 (pre-buffer de visibles): pre-resuelve + pre-bufferea
    // las primeras canciones visibles de Inicio/Buscar (máx. 3, lo acota
    // Dart; 256 KB cada una: ~768 KB máx.). El usuario pica una canción
    // de la lista y quiere que suene al instante: el pre-buffer de la
    // 3.11 solo ayudaba a la SIGUIENTE canción de la cola, no al tap.
    // Aquí el primer byte ya está en el teléfono ANTES del tap: de
    // una en una, bajo el candado del prefetch (un resolve a la vez
    // en toda la app) y con el caché de resolve (TTL 10 min,
    // coalescido: si el usuario pica una de estas canciones, el tap
    // reusa la URL ya resuelta y el primer byte sale del caché de
    // ExoPlayer). El tier es el mismo que usaría el tap
    // (startupBitrateTier): si no, la URL sería otra y el pre-buffer
    // no serviría. Si la URL caducó o el caché no tiene los bytes,
    // el tap cae al camino normal (no peor que antes). Cada llamada
    // nueva cancela el job anterior (la lista cambió o el usuario
    // navegó); lista vacía = solo cancelar. Corre en IO: el primer
    // byte del pre-buffer también tarda ~5 s, pero en segundo plano
    // no se siente. La canción que ya está en la cola (sonando o
    // siguiente) no se pre-bufferea dos veces.
    fun prebufferVisible(items: List<Pair<MediaItem, Boolean>>) {
        visiblePrebufferJob?.cancel()
        val playable = items.filter { (item, _) ->
            item.id.isNotBlank() && item.browseId == null &&
                !item.id.startsWith("local:")
        }.take(3)
        if (playable.isEmpty()) return
        visiblePrebufferJob = scope.launch(Dispatchers.IO) {
            val startupTier = playerManager.startupBitrateTier()
            for ((item, isVideo) in playable) {
                if (playerManager.state.value.queue.any { it.videoId == item.id }) {
                    continue
                }
                val url = prefetchMutex.withLock {
                    repo.resolveStreamUrl(item, isVideo, startupTier).getOrNull()
                } ?: continue
                playerManager.prebufferNow(url, item.title)
            }
        }
    }

    // Resuelve en segundo plano las siguientes canciones de la cola y las
    // agrega sin cortar la que suena. Fase 3.10 (prefetch): TODO en
    // serie y con pausa, y solo cuando la canción que suena YA está
    // sonando. La 3.8 limitó el tail a 2 inmediatas + resto con
    // colchón, pero el registro 3.9 sigue mostrando ~15 resolves en
    // 1-2 s tras el tap: eran DOS llamadas a la vez (prefetchKnown +
    // tailJob del autoplay) y las 2 primeras de cada una iban sin
    // freno, con sus probes a googlevideo compitiendo con la
    // descarga inicial del exo (que no recibía ni un byte en 5 s).
    // Ahora: esperar a que suene (awaitPlaying), resolver de una en
    // una bajo un solo candado para toda la app (prefetchMutex) y
    // con 750 ms entre resolves; a partir de la tercera, además con
    // colchón de buffer (≥15 s por delante). La cola puede esperar
    // minutos: la canción que suena no.
    private suspend fun resolveAndAppendTail(
        items: List<MediaItem>,
        isVideo: Boolean,
    ) {
        // En radio la cola es el producto: apendar sigue aunque
        // la canción actual avance mientras se resuelve el tail
        // (antes el cambio de canción cortaba el tail a la mitad).
        val followQueue = radioActive
        if (items.isEmpty()) return
        // Dedupe (fase 3.1, H1a): el prefetch paralelo y el tail del
        // autoplay pueden traer el mismo videoId (p. ej. el fallback
        // queueItems.drop(1)); un videoId que ya está en la cola del
        // PlayerManager no se resuelve ni se apenda dos veces.
        val queuedIds = playerManager.state.value.queue.map { it.videoId }.toSet()
        val pending = items.filter { it.id !in queuedIds }
        if (pending.isEmpty()) return
        val seedVideoId = playerManager.state.value.current?.videoId.orEmpty()
        if (!awaitPlaying(seedVideoId, followQueue)) return
        for ((index, track) in pending.withIndex()) {
            // 4.3 (Bug B): un local en la cola (p. ej. la siguiente canción
            // de una lista con descargadas) NO se resuelve por yt-dlp:
            // su "URL" es la ruta del archivo. Se salta sin intento: el
            // respaldo del repo (resolveStreamUrl) también lo rechaza.
            if (track.id.startsWith("local:")) continue
            val current = playerManager.state.value.current ?: return
            if (!followQueue && current.videoId != seedVideoId) return
            if (index >= 1) {
                if (!awaitBufferHeadroom(seedVideoId, followQueue)) return
            }
            var tailFormatInfo: Map<String, Any?>? = null
            val url = prefetchMutex.withLock {
                // La siguiente tampoco espera lossless: su URL de
                // YouTube queda lista para Next/AutoMix y el FLAC
                // se busca en fondo para entrar en la cola.
                val resolved = resolveForPlayback(
                    track, isVideo, bitrateTier = 0,
                    label = "siguiente",
                )
                tailFormatInfo = resolved.formatInfo
                resolved.url
            } ?: continue
            if (!followQueue &&
                playerManager.state.value.current?.videoId != seedVideoId
            ) {
                return
            }
            if (radioActive) {
                rememberRadio(track.id)
                // Ya hay cola sonando detrás: el resto del tail
                // sigue en fondo sin marcar "cargando" eterno.
                radioLoading = false
            }
            playerManager.appendStreamTrack(
                url, track.title, track.channel, track.thumbnailUrl,
                isVideo, track.id,
                explicit = track.explicit,
                artistBrowseId = track.artistBrowseId,
                albumBrowseId = track.albumBrowseId,
                albumTitle = track.albumTitle,
                artists = track.artists,
                formatInfo = tailFormatInfo
            )
            // Solo las dos siguientes: preparar Next/AutoMix sin
            // convertir el fondo en una ráfaga de búsquedas.
            if (tailFormatInfo == null && index < 2) {
                scheduleLosslessBackground(track, isVideo, "siguiente")
            }
            if (index < pending.lastIndex) delay(PREFETCH_GAP_MS)
        }
    }

    // Espera a que la canción que suena (seedVideoId) esté sonando de
    // verdad (READY + isPlaying) antes de gastar red en prefetch.
    // Devuelve false si se paró la reproducción o cambió la canción
    // (este tail ya no vale); si pasan 30 s sin sonar, se sigue de
    // todos modos (la cola no se queda muerta: p. ej. red muy lenta
    // que tarda en arrancar). En locales no hay red que pelear: true.
    private suspend fun awaitPlaying(seedVideoId: String, followQueue: Boolean = false): Boolean {
        if (seedVideoId.isBlank()) return true
        val started = System.currentTimeMillis()
        while (true) {
            val current = playerManager.state.value.current ?: return false
            if (!followQueue && current.videoId != seedVideoId) return false
            val player = playerManager.player
            if (player.playbackState == Player.STATE_READY && player.isPlaying) {
                return true
            }
            if (System.currentTimeMillis() - started > PREFETCH_PLAYING_TIMEOUT_MS) {
                AppLog.logAction(
                    context,
                    "prefetch: la canción no empezó en ${PREFETCH_PLAYING_TIMEOUT_MS / 1000}s, se sigue de todos modos"
                )
                return true
            }
            delay(500)
        }
    }

    // Espera a que la canción que suena (seedVideoId) tenga colchón de
    // buffer (≥15 s por delante) antes de gastar red en prefetch.
    // Devuelve false si se acabó la canción, se paró la reproducción,
    // cambió la canción que suena (este tail ya no vale) o pasaron 90 s
    // sin colchón (la cola no se queda muerta para siempre: se sigue
    // de todos modos). En locales no hay red que pelear: true.
    private suspend fun awaitBufferHeadroom(seedVideoId: String, followQueue: Boolean = false): Boolean {
        if (seedVideoId.isBlank()) return true
        val started = System.currentTimeMillis()
        while (true) {
            val current = playerManager.state.value.current ?: return false
            if (!followQueue && current.videoId != seedVideoId) return false
            val aheadMs = runCatching {
                playerManager.player.bufferedPosition -
                    playerManager.player.currentPosition
            }.getOrDefault(0L)
            if (aheadMs >= BUFFER_HEADROOM_MS) return true
            if (System.currentTimeMillis() - started > BUFFER_HEADROOM_TIMEOUT_MS) {
                AppLog.logAction(
                    context,
                    "prefetch: sin colchón en 90 s, se sigue de todos modos"
                )
                return true
            }
            delay(1_000)
        }
    }

    private fun resetAutoplay() {
        autoplayJob?.cancel()
        autoplayJob = null
        lastAutoplaySeed = null
        refillSeed = null
        lastQueueContext = emptyList()
        // Fase 3.3: tap nuevo = generación nueva; un re-resolve en
        // vuelo de la canción anterior se descarta al terminar.
        streamGeneration++
    }

    // Rellena la cola con el autoplay real de la canción que suena (se lee
    // el estado al ejecutar, no al dispararse el aviso). Solo si no es
    // local (videoId vacío), no hay repetición y no se rellenó ya para
    // esta misma canción.
    // Fase 3.1 (H2): margen de 2 canciones (guarda `> 2` en
    // refillAutoplayOnce); no se cancela un refill en vuelo para la
    // misma seed (H2b); la siguiente conocida se resuelve ANTES del
    // autoplay (H2d); y si el refill disparado por ENDED falla, se
    // reintenta con backoff (5 s, 15 s) antes de rendirse (H2c).
    private fun refillAutoplay(fromEnded: Boolean = false, force: Boolean = false) {
        val state = playerManager.state.value
        val seed = state.current?.takeIf { it.videoId.isNotBlank() }
            ?: return
        if (state.repeatMode != RepeatMode.OFF) return
        if (!radioActive && lastAutoplaySeed == seed.videoId) return
        // H2b: un refill en vuelo para la MISMA seed no se cancela: el
        // aviso nuevo (p. ej. ENDED tras RunningLow) lo deja terminar.
        if (autoplayJob?.isActive == true && refillSeed == seed.videoId) return
        refillSeed = seed.videoId
        autoplayJob?.cancel()
        autoplayJob = scope.launch {
            val added = refillAutoplayOnce(seed.videoId, seed.title, seed.isVideo, force)
            if (!added && fromEnded) {
                // H2c: la música está parada y el refill falló: reintento
                // con backoff antes de dejar la cola muerta en silencio.
                for (attempt in 1..2) {
                    val waitMs = if (attempt == 1) 5_000L else 15_000L
                    AppLog.logAction(
                        context,
                        "autoplay: reintento $attempt en ${waitMs / 1000}s " +
                            "(${seed.title})"
                    )
                    delay(waitMs)
                    if (playerManager.state.value.current?.videoId != seed.videoId) {
                        return@launch
                    }
                    if (refillAutoplayOnce(seed.videoId, seed.title, seed.isVideo, force)) {
                        return@launch
                    }
                }
                AppLog.logAction(
                    context,
                    "autoplay: refill fallido tras reintentos, se queda en ENDED"
                )
            }
            if (refillSeed == seed.videoId) refillSeed = null
        }
    }

    // Un intento de refill para [seedVideoId]. Devuelve true si la cola
    // creció (se apendó al menos una canción nueva).
    private suspend fun refillAutoplayOnce(
        seedVideoId: String,
        seedTitle: String,
        seedIsVideo: Boolean,
        force: Boolean = false,
    ): Boolean {
        val state = playerManager.state.value
        val seed = state.current?.takeIf { it.videoId == seedVideoId }
            ?: return false
        if (state.repeatMode != RepeatMode.OFF) return false
        if (!radioActive && lastAutoplaySeed == seedVideoId) return false
        val before = state.queue.size
        // Margen: radio rellena con <=6 detrás (antes de que se
        // acabe, sin corte); autoplay normal sigue con <=2. El
        // guarda va ANTES de pedir a la red.
        val remaining = state.queue.size - 1 - state.currentIndex
        val threshold = if (radioActive) 6 else 2
        val ended = playerManager.player.playbackState ==
            Player.STATE_ENDED
        if (!force && remaining > threshold && !ended) return false
        if (radioActive) radioLoading = true
        // 1.0 colección en orden: mientras queden canciones de la
        // colección sin apendar, entran las siguientes EN ORDEN y
        // no se pide música similar. Lo similar solo cuando ya no
        // queda colección por apendar (la última suena o ya va en
        // cola): ahí cae al autoplay de abajo, detrás de la última.
        if (orderedCollectionActive) {
            val queuedIds = state.queue.map { it.videoId }.toSet()
            val seedIndex = lastQueueContext.indexOfFirst { it.id == seedVideoId }
            val remaining = if (seedIndex >= 0) {
                lastQueueContext.drop(seedIndex + 1)
                    .filter { it.id !in queuedIds }
            } else {
                emptyList()
            }
            if (remaining.isNotEmpty()) {
                resolveAndAppendTail(remaining.take(5), seedIsVideo)
                return playerManager.state.value.queue.size > before
            }
            // Colección terminada: de aquí en adelante, similar.
            orderedCollectionActive = false
            AppLog.logAction(
                context,
                "colección terminada: entra música similar tras $seedTitle"
            )
        }
        // H2d: si la siguiente canción ya es conocida (la que sigue a la
        // seed en el contexto de lista de donde salió), se resuelve y
        // se apenda ANTES de pedir el autoplay: la sucesora no espera
        // a los 2 POSTs de youtubei/v1/next.
        val seedIndex = lastQueueContext.indexOfFirst { it.id == seedVideoId }
        val knownNext = if (!radioActive && seedIndex >= 0) {
            lastQueueContext.getOrNull(seedIndex + 1)?.takeIf { known ->
                state.queue.none { it.videoId == known.id }
            }
        } else {
            null
        }
        if (knownNext != null) {
            resolveAndAppendTail(listOf(knownNext), seedIsVideo)
        }
        val autoplay = repo.fetchAutoplay(seedVideoId, 15)
        val tail = if (autoplay.isNotEmpty()) {
            autoplay
        } else {
            repo.fetchRecommendations(seedVideoId, 15).shuffled()
        }
        if (tail.isEmpty()) {
            if (radioActive) {
                radioLoading = false
                radioError = "La radio no pudo cargar más canciones " +
                    "parecidas. Revisa tu conexión y reintenta."
                AppLog.logAction(
                    context, "radio: refill sin canciones de $seedTitle"
                )
            }
            return playerManager.state.value.queue.size > before
        }
        val freshState = playerManager.state.value
        val freshCurrent = freshState.current ?: run {
            if (radioActive) radioLoading = false
            return false
        }
        // En radio la tanda vale aunque la canción haya avanzado
        // mientras se pedía: son similares de la misma semilla.
        if (!radioActive && freshCurrent.videoId != seedVideoId) {
            return false
        }
        // H2a: margen — radio <=6, normal <=2 detrás de la actual.
        if (!force &&
            freshState.queue.size - 1 - freshState.currentIndex > threshold &&
            playerManager.player.playbackState != Player.STATE_ENDED
        ) {
            if (radioActive) radioLoading = false
            return playerManager.state.value.queue.size > before
        }
        val queuedIds = freshState.queue.map { it.videoId }.toSet()
        val recent = if (radioActive) radioRecentSnapshot() else emptySet()
        val fresh = tail.filter {
            it.id != seedVideoId && it.id !in queuedIds && it.id !in recent
        }
        if (fresh.isEmpty()) {
            if (radioActive) {
                radioLoading = false
                radioError = "La radio no encontró canciones nuevas " +
                    "parecidas. Reintenta en un momento."
            }
            return playerManager.state.value.queue.size > before
        }
        resolveAndAppendTail(fresh, seedIsVideo)
        val grown = playerManager.state.value.queue.size > before
        if (radioActive) {
            radioLoading = false
            if (grown) radioError = null
        }
        if (grown) {
            lastAutoplaySeed = seedVideoId
            AppLog.logAction(
                context,
                "autoplay: cola rellenada con ${fresh.size} similares de $seedTitle"
            )
        }
        return grown
    }

    // Fase 3.3: re-resolve de la canción actual tras error o cuelgue a
    // media canción. La caché se invalida ANTES de resolver (si no, el
    // re-resolve devolvería la misma URL muerta) y se reanuda en la
    // posición donde se quedó. Si el usuario ya picó otra canción, el
    // resultado se descarta.
    // Fase 3.6: bitrateTier es la escalera de itag (0 = 251, 1 =
    // 140/139, 2 = 139/249) que decide el watchdog.
    // Fase 3.8: si el re-resolve FALLA a media canción por trabón
    // (fromError=false), NO se salta de inmediato a la siguiente:
    // la URL original muchas veces se recupera sola (el registro
    // muestra reanudaciones de 6-15 s) y el watchdog en bucle
    // reintenta con el siguiente intento; solo se libera el candado
    // (abortStreamRefresh). Solo se salta si el fallo fue un ERROR
    // DURO de ExoPlayer (fromError=true: la URL está muerta, el
    // reproductor ya se rindió) o si se acabaron los 3 intentos
    // (eso lo decide el watchdog, no aquí).
    private fun refreshCurrentStream(
        videoId: String,
        positionMs: Long,
        isVideo: Boolean,
        bitrateTier: Int = 0,
        fromError: Boolean = false,
    ) {
        val generation = streamGeneration
        scope.launch {
            repo.invalidateStreamCache(videoId, isVideo)
            AppLog.logAction(
                context,
                "stream: re-resolve con itag tier $bitrateTier ($videoId)"
            )
            val result = repo.resolveStreamUrl(
                MediaItem(
                    id = videoId,
                    title = "",
                    channel = "",
                    durationSeconds = 0L,
                    thumbnailUrl = "",
                    webpageUrl = "https://www.youtube.com/watch?v=$videoId"
                ),
                isVideo,
                bitrateTier
            )
            if (generation != streamGeneration) {
                playerManager.abortStreamRefresh()
                return@launch
            }
            result.fold(
                onSuccess = { url ->
                    if (playerManager.state.value.current?.videoId == videoId) {
                        // La URL fresca es de YouTube: la etiqueta
                        // FLAC anterior ya no aplica a esta canción.
                        currentFormatInfo = null
                        playerManager.refreshCurrentStream(videoId, url, positionMs, bitrateTier)
                    } else {
                        playerManager.abortStreamRefresh()
                    }
                },
                onFailure = { error ->
                    AppLog.logAction(context, "stream: re-resolve FALLO: ${error.message}")
                    if (fromError) {
                        playerManager.skipAfterStreamError()
                    } else {
                        // Trabón, no error duro: no saltar. El
                        // watchdog en bucle reintentará (o la URL
                        // original se recuperará sola).
                        playerManager.abortStreamRefresh()
                    }
                }
            )
        }
    }

    // Fase 3.10: subir de itag en caliente (ver
    // PlayerManager.maybeUpgradeQuality): la canción arrancó barata
    // (139/140) porque la red iba lenta y la red mejoró, así que se
    // re-resuelve con el 251 y se cambia en el punto exacto. Si el
    // usuario ya picó otra canción, se descarta (generación). Si el
    // re-resolve falla, la canción sigue con el itag bajo: no se salta
    // ni se reintenta (el próximo trabón lo maneja el watchdog).
    private fun upgradeCurrentStream(videoId: String, positionMs: Long, isVideo: Boolean) {
        val generation = streamGeneration
        scope.launch {
            repo.invalidateStreamCache(videoId, isVideo)
            val result = repo.resolveStreamUrl(
                MediaItem(
                    id = videoId,
                    title = "",
                    channel = "",
                    durationSeconds = 0L,
                    thumbnailUrl = "",
                    webpageUrl = "https://www.youtube.com/watch?v=$videoId"
                ),
                isVideo,
                0
            )
            if (generation != streamGeneration) return@launch
            result.fold(
                onSuccess = { url ->
                    if (playerManager.state.value.current?.videoId == videoId) {
                        currentFormatInfo = null
                        playerManager.upgradeCurrentStream(videoId, url, positionMs)
                    }
                },
                onFailure = { error ->
                    AppLog.logAction(
                        context,
                        "stream: subida a 251 FALLO: ${error.message} (sigue con itag bajo)"
                    )
                }
            )
        }
    }

    private fun failStream(item: MediaItem, detail: String) {
        if (playerManager.state.value.isLoadingStream) {
            playerManager.stop()
        }
        // Fase 3.12: el motivo real Y el resultado (se queda sin
        // pista): antes solo salía el fallo y el "player stop" aparte,
        // sin decir que el reproductor quedó vacío.
        AppLog.logAction(
            context,
            "player fallo al cargar ${item.title}: $detail (se queda sin pista)"
        )
    }

    // Registra una canción en el historial real (máx. 10, sin duplicados,
    // la más reciente primero). Mismo formato que MainViewModel: 6
    // campos separados por \t por línea.
    private fun recordPlayed(item: MediaItem) {
        scope.launch {
            runCatching {
                val prefs = container.preferencesRepository.preferencesFlow
                val current = prefs.first().recentlyPlayedRaw
                val entries = current.lines().filter { it.isNotBlank() }.toMutableList()
                val clean = { s: String -> s.replace("\t", " ").replace("\n", " ") }
                val encoded = listOf(
                    item.id, clean(item.title), clean(item.channel),
                    item.thumbnailUrl, item.webpageUrl,
                    item.durationSeconds.toString()
                ).joinToString("\t")
                entries.removeAll { it.split("\t").firstOrNull() == item.id }
                entries.add(0, encoded)
                container.preferencesRepository.setRecentlyPlayed(
                    entries.take(10).joinToString("\n")
                )
            }
        }
    }

    // Metadata de formato de un archivo local (MediaMetadataRetriever):
    // formato (de la MIME), códec, sampleRate en Hz, bitDepth, bitrate
    // en kbps, duración y ubicación. Null si no se pudo leer. En streams
    // no se llama: el resolve solo devuelve la URL, sin metadata de
    // formato (el formato del stream lo lee getAudioInfo del track de
    // ExoPlayer). El host NO expone ffprobe (solo ffmpeg como
    // postprocesador de yt-dlp en descargas): MediaMetadataRetriever es
    // lo que ya existe, sin binarios nuevos. Las claves nuevas (codec,
    // durationMs, location) son aditivas: la pastilla de formato solo
    // lee las 4 de antes.
    private fun readLocalFormatInfo(uri: String): Map<String, Any?>? {
        return runCatching {
            val retriever = MediaMetadataRetriever()
            try {
                val parsed = Uri.parse(uri)
                if (parsed.scheme == "content" || parsed.scheme == "file") {
                    retriever.setDataSource(context, parsed)
                } else {
                    retriever.setDataSource(uri)
                }
                val mime = retriever.extractMetadata(
                    MediaMetadataRetriever.METADATA_KEY_MIMETYPE
                ).orEmpty()
                // 4.2: si el retriever no da una MIME conocida, el
                // formato se saca de la extensión del archivo (sin
                // esto, un MP3/WAV/FLAC sin MIME legible quedaba en
                // "No disponible" y la hoja no podía decir si es con
                // o sin pérdida).
                val format = formatFromMime(mime)
                    ?: formatFromExtension(uri)
                    ?: return null
                val sampleRate = retriever.extractMetadata(
                    MediaMetadataRetriever.METADATA_KEY_SAMPLERATE
                )?.toIntOrNull()
                val bitDepth = retriever.extractMetadata(
                    MediaMetadataRetriever.METADATA_KEY_BITS_PER_SAMPLE
                )?.toIntOrNull()
                val bitrateKbps = retriever.extractMetadata(
                    MediaMetadataRetriever.METADATA_KEY_BITRATE
                )?.toLongOrNull()?.let { it / 1000L }
                val durationMs = retriever.extractMetadata(
                    MediaMetadataRetriever.METADATA_KEY_DURATION
                )?.toLongOrNull()
                mapOf<String, Any?>(
                    "format" to format,
                    "codec" to (codecFromMime(mime) ?: codecFromFormat(format)),
                    "sampleRateHz" to sampleRate,
                    "bitDepth" to bitDepth,
                    "bitrateKbps" to bitrateKbps,
                    "durationMs" to durationMs,
                    // Mornye: content:// → "Shared folder"; ruta → local.
                    "location" to
                        if (parsed.scheme == "content") "shared" else "local"
                )
            } finally {
                runCatching { retriever.release() }
            }
        }.getOrNull()
    }

    // Contenedor de una MIME de audio, mismo mapa que usa la pastilla
    // (MP3/M4A/FLAC/OPUS/OGG/WAV). Null si la MIME no se reconoce.
    private fun formatFromMime(mime: String): String? = when {
        mime.contains("mpeg", ignoreCase = true) -> "MP3"
        mime.contains("mp4", ignoreCase = true) ||
            mime.contains("aac", ignoreCase = true) -> "M4A"
        mime.contains("flac", ignoreCase = true) -> "FLAC"
        mime.contains("opus", ignoreCase = true) -> "OPUS"
        mime.contains("ogg", ignoreCase = true) -> "OGG"
        mime.contains("wav", ignoreCase = true) -> "WAV"
        // El audio webm de YouTube es Opus (el track de ExoPlayer lo
        // confirma por su `codecs`; aquí solo es la etiqueta).
        mime.contains("webm", ignoreCase = true) -> "OPUS"
        else -> null
    }

    // Formato por extensión de archivo (respaldo cuando el retriever
    // no da una MIME conocida). En un content:// no siempre hay
    // extensión y devuelve null.
    private fun formatFromExtension(uri: String): String? = when (
        uri.substringAfterLast('.', "").lowercase()
    ) {
        "mp3" -> "MP3"
        "m4a", "aac" -> "M4A"
        "flac" -> "FLAC"
        "opus" -> "OPUS"
        "ogg" -> "OGG"
        "wav" -> "WAV"
        else -> null
    }

    // Códec por formato (respaldo del de MIME cuando el formato vino
    // de la extensión del archivo).
    private fun codecFromFormat(format: String): String? = when (format) {
        "MP3" -> "MP3"
        "M4A" -> "AAC"
        "FLAC" -> "FLAC"
        "OPUS" -> "OPUS"
        "OGG" -> "VORBIS"
        "WAV" -> "PCM"
        else -> null
    }

    // Códec de una MIME de audio (AAC en M4A, Vorbis en OGG...).
    private fun codecFromMime(mime: String): String? = when {
        mime.contains("opus", ignoreCase = true) -> "OPUS"
        mime.contains("flac", ignoreCase = true) -> "FLAC"
        mime.contains("mp4", ignoreCase = true) ||
            mime.contains("aac", ignoreCase = true) -> "AAC"
        mime.contains("mpeg", ignoreCase = true) -> "MP3"
        mime.contains("ogg", ignoreCase = true) -> "VORBIS"
        mime.contains("wav", ignoreCase = true) -> "PCM"
        else -> null
    }

    // Códec del `codecs` de ExoPlayer ("opus", "mp4a.40.2"...).
    private fun codecFromCodecs(codecs: String?): String? = when (
        codecs?.substringBefore(".")?.lowercase()
    ) {
        "opus" -> "OPUS"
        "mp4a" -> "AAC"
        "mp3" -> "MP3"
        "vorbis" -> "VORBIS"
        "flac" -> "FLAC"
        "alac" -> "ALAC"
        else -> null
    }

    // Formato REAL del track de audio que ExoPlayer reproduce (mime,
    // códec, muestreo, bitrate, canales). Es la única fuente de formato
    // para streams: el resolve solo devuelve la URL y descarta el
    // formato elegido (`PlayerOutcome.Url` lleva solo la URL). Null si
    // no hay track de audio seleccionado o no se pudo leer. Se llama en
    // el hilo principal, que es donde vive el reproductor.
    private fun readExoTrackFormat(): Map<String, Any?>? {
        return runCatching {
            val groups = playerManager.player.currentTracks.groups
            val format = groups.asSequence()
                .filter { it.isSelected }
                .flatMap { group ->
                    (0 until group.length).map { group.getTrackFormat(it) }
                }
                .firstOrNull {
                    (it.sampleMimeType ?: "").startsWith("audio/")
                } ?: return null
            val mime = format.sampleMimeType.orEmpty()
            mapOf<String, Any?>(
                "format" to formatFromMime(mime),
                "codec" to (codecFromCodecs(format.codecs) ?: codecFromMime(mime)),
                "sampleRateHz" to format.sampleRate.takeIf { it > 0 },
                "bitrateKbps" to format.bitrate.takeIf { it > 0 }?.let { it / 1000 },
                "channels" to format.channelCount.takeIf { it > 0 }
            )
        }.getOrNull()
    }

    /**
     * Info técnica de la canción que suena, para la hoja Audio info
     * (fase 3.4). Local: metadata del archivo (MediaMetadataRetriever)
     * + ubicación; stream: formato real del track de ExoPlayer (el
     * resolve no trae formato). Sin canción: solo `source: none`. Los
     * campos que no se saben NO van (null): Dart los muestra como
     * "No disponible", nunca inventados.
     *
     * La metadata del archivo se lee en IO; el track de ExoPlayer en
     * el hilo principal, que es donde vive el reproductor.
     */
    suspend fun getAudioInfo(): Map<String, Any?> {
        val state = playerManager.state.value
        val current = state.current ?: return mapOf("source" to "none")
        val isLocal = current.videoId.isBlank()
        val result = mutableMapOf<String, Any?>(
            "source" to if (isLocal) "local" else "stream",
            "durationMs" to state.durationMs.takeIf { it > 0 },
        )
        if (isLocal) {
            // Archivo: MMR fresco (IO) + el track de ExoPlayer para
            // tapar los huecos que el retriever no da.
            val uri = currentLocalUri
            val local = uri?.let {
                withContext(Dispatchers.IO) { readLocalFormatInfo(it) }
            }
            local?.let { result.putAll(it) }
            readExoTrackFormat()?.forEach { (key, value) ->
                if (result[key] == null && value != null) result[key] = value
            }
            // La duración manda la del reproductor (la que usa toda la
            // UI); la del archivo solo si el reproductor no la sabe.
            result["durationMs"] = state.durationMs.takeIf { it > 0 }
                ?: (local?.get("durationMs") as? Number)?.toLong()
            if (result["location"] == null && uri != null) {
                result["location"] =
                    if (Uri.parse(uri).scheme == "content") "shared" else "local"
            }
        } else {
            // Stream: el resolve no trae formato; el track sí.
            readExoTrackFormat()?.let { result.putAll(it) }
        }
        return result
    }
}
