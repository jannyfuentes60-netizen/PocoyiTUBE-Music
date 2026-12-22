package djfaraon.pocoyitube.music.audio

import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioManager
import androidx.media3.cast.CastPlayer
import androidx.media3.cast.SessionAvailabilityListener
import androidx.media3.common.MediaItem as ExoMediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.mediarouter.media.MediaControlIntent
import androidx.mediarouter.media.MediaRouteSelector
import androidx.mediarouter.media.MediaRouter
import com.google.android.gms.cast.CastMediaControlIntent
import com.google.android.gms.cast.framework.CastContext
import com.google.android.gms.cast.framework.CastOptions
import com.google.android.gms.cast.framework.OptionsProvider
import com.google.android.gms.cast.framework.SessionProvider
import com.google.android.gms.cast.framework.media.CastMediaOptions
import djfaraon.pocoyitube.music.player.PlayerTrack
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.io.OutputStream
import java.net.Inet4Address
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

// Salida de audio (fase 4.0, frente F): port de las partes Cast +
// teléfono/Bluetooth de `AudioOutput.kt` de la versión Kotlin
// (`~/workspace/liquiddrop/`, SIN tocarlo).
//
// Prioridad: (1) teléfono/Bluetooth + nombre REAL del sistema,
// (2) Cast (Cast SDK + media3-cast + servidor HTTP local).
// DLNA y FCast NO van en esta versión: quedan pendientes para
// después (el manager no los descubre ni los conecta).
//
// El tempo/pitch del reproductor NO se aplica al castear: el
// receptor suena normal.
//
// PEREZOSO: el manager vive `by lazy` en AppContainer y el CastSink
// crea su CastPlayer también perezoso: `CastContext.getSharedInstance`
// en el arranque tumbaba la app Kotlin (v1.12.0), así que nada de
// Cast se toca hasta que se abre la hoja de salida de audio.

/** Dónde suena el audio ahora. */
data class AudioRouteInfo(
    val label: String,
    val kind: Kind,
    val isCasting: Boolean = false
) {
    enum class Kind { PHONE, BLUETOOTH, CAST }

    companion object {
        fun default() = AudioRouteInfo("Teléfono", Kind.PHONE)
    }
}

/** Una ruta de salida del selector de MediaRouter (nombre REAL). */
data class AudioRoute(
    val id: String,
    val name: String,
    val kind: AudioRouteInfo.Kind,
    val isSelected: Boolean,
    val isCast: Boolean
)

/** Destino remoto de audio (Cast). El PlayerManager lo usa en vez
 * del ExoPlayer mientras isCasting == true. */
interface RemoteSink {
    val isCasting: Boolean
    fun load(url: String, track: PlayerTrack)
    fun play()
    fun pause()
    fun seekTo(positionMs: Long)
    fun stop()
    fun setVolume(volume: Float)
    val positionMs: Long
    val durationMs: Long
    val isPlaying: Boolean
}

// ---------------------------------------------------------------------
// Servidor HTTP local: sirve los archivos locales a Cast con soporte
// Range. Puerto efímero; la IP es la LAN del teléfono. Las URLs
// remotas de googlevideo se pasan directas al TV, sin pasar por aquí.
// ---------------------------------------------------------------------
class LocalMediaServer(private val context: Context) {
    private var serverSocket: ServerSocket? = null
    private var acceptThread: Thread? = null
    private val tokens = ConcurrentHashMap<String, File>()

    val port: Int get() = serverSocket?.localPort ?: -1

    fun start(): Boolean {
        if (serverSocket != null) return true
        return try {
            val socket = ServerSocket(0)
            serverSocket = socket
            acceptThread = Thread({
                while (!socket.isClosed) {
                    try {
                        val client = socket.accept()
                        Thread({ handle(client) }, "pocoymedia-${UUID.randomUUID()}").start()
                    } catch (_: Exception) {
                        break
                    }
                }
            }, "pocoymedia-accept").apply { isDaemon = true; start() }
            true
        } catch (_: Exception) {
            false
        }
    }

    fun stop() {
        runCatching { serverSocket?.close() }
        serverSocket = null
        tokens.clear()
    }

    /** URL local para un archivo, o null si no se puede servir. */
    fun urlFor(file: File): String? {
        if (!start()) return null
        val ip = lanIp() ?: return null
        val token = tokens.entries.firstOrNull { it.value == file }?.key
            ?: UUID.randomUUID().toString().also { tokens[it] = file }
        return "http://$ip:$port/$token/${file.name}"
    }

    /** Resuelve un uri de la app (content://, file:// o ruta) a URL
     * local servible, o null si no es un archivo local. */
    fun urlForUri(uri: String): String? {
        val file = when {
            uri.startsWith("content://") -> null
            uri.startsWith("file://") -> File(uri.removePrefix("file://"))
            uri.startsWith("/") -> File(uri)
            else -> null
        } ?: return null
        if (!file.exists()) return null
        return urlFor(file)
    }

    private fun lanIp(): String? {
        return try {
            NetworkInterface.getNetworkInterfaces().toList()
                .flatMap { it.inetAddresses.toList() }
                .firstOrNull { it is Inet4Address && !it.isLoopbackAddress }
                ?.hostAddress
        } catch (_: Exception) {
            null
        }
    }

    private fun handle(socket: Socket) {
        try {
            socket.soTimeout = 10_000
            val reader = BufferedReader(InputStreamReader(socket.getInputStream()))
            val requestLine = reader.readLine() ?: return
            val parts = requestLine.split(" ")
            if (parts.size < 2) return
            val path = parts[1]
            var range: String? = null
            var line: String?
            while (reader.readLine().also { line = it } != null && line!!.isNotEmpty()) {
                if (line!!.startsWith("Range:", ignoreCase = true)) {
                    range = line!!.substringAfter(":").trim()
                }
            }
            val token = path.trimStart('/').substringBefore('/')
            val file = tokens[token] ?: run {
                writeResponse(socket.getOutputStream(), 404, "text/plain", "not found".toByteArray())
                return
            }
            val length = file.length()
            val mime = mimeFor(file.name)
            val out = socket.getOutputStream()
            if (range != null) {
                val m = Regex("bytes=(\\d*)-(\\d*)").find(range)
                val start = m?.groupValues?.getOrNull(1)?.toLongOrNull() ?: 0L
                val end = m?.groupValues?.getOrNull(2)?.toLongOrNull()?.takeIf { it < length }
                    ?: (length - 1)
                val count = (end - start + 1).coerceAtLeast(0L)
                val headers = "HTTP/1.1 206 Partial Content\r\n" +
                    "Content-Type: $mime\r\n" +
                    "Content-Length: $count\r\n" +
                    "Content-Range: bytes $start-$end/$length\r\n" +
                    "Accept-Ranges: bytes\r\n\r\n"
                out.write(headers.toByteArray())
                file.inputStream().use { input ->
                    input.skip(start)
                    copyRange(input, out, count)
                }
            } else {
                val headers = "HTTP/1.1 200 OK\r\n" +
                    "Content-Type: $mime\r\n" +
                    "Content-Length: $length\r\n" +
                    "Accept-Ranges: bytes\r\n\r\n"
                out.write(headers.toByteArray())
                file.inputStream().use { it.copyTo(out) }
            }
            out.flush()
        } catch (_: Exception) {
            // El receptor cortó: nada que hacer.
        } finally {
            runCatching { socket.close() }
        }
    }

    private fun writeResponse(out: OutputStream, code: Int, mime: String, body: ByteArray) {
        val headers = "HTTP/1.1 $code\r\nContent-Type: $mime\r\nContent-Length: ${body.size}\r\n\r\n"
        out.write(headers.toByteArray())
        out.write(body)
        out.flush()
    }

    private fun copyRange(input: java.io.InputStream, out: OutputStream, count: Long) {
        val buffer = ByteArray(64 * 1024)
        var remaining = count
        while (remaining > 0) {
            val read = input.read(buffer, 0, minOf(buffer.size.toLong(), remaining).toInt())
            if (read <= 0) break
            out.write(buffer, 0, read)
            remaining -= read
        }
    }

    private fun mimeFor(name: String): String = when (name.substringAfterLast('.', "").lowercase()) {
        "mp3" -> "audio/mpeg"
        "flac" -> "audio/flac"
        "wav" -> "audio/x-wav"
        "ogg", "opus" -> "audio/ogg"
        "m4a" -> "audio/mp4"
        "mp4" -> "video/mp4"
        "webm" -> "video/webm"
        else -> "application/octet-stream"
    }
}

// ---------------------------------------------------------------------
// Cast (Google Cast): CastPlayer de media3-cast. La conexión se elige
// con MediaRouter (la hoja de salida): al seleccionar una ruta Cast,
// el framework abre la sesión solo; una vez conectado, CastPlayer
// toma la sesión.
// ---------------------------------------------------------------------
class CastSink(context: Context) : RemoteSink {
    private val castPlayer: CastPlayer? = runCatching {
        // CastPlayer pide CastContext, no Context: se obtiene la
        // instancia compartida (requiere el CastOptionsProvider del
        // manifiesto). Si falla, el sink queda inútil pero no tumba
        // nada: isCasting es false y la app sigue en local.
        CastPlayer(CastContext.getSharedInstance(context))
    }.getOrNull()

    /** true cuando hay sesión Cast activa (lo avisa el listener). */
    private var sessionAvailable = false

    /** Lo llama AudioOutputManager cuando cambia la sesión. */
    var onSessionChanged: ((Boolean) -> Unit)? = null

    /** La canción terminó en el receptor: avanzar a la siguiente. */
    var onEnded: (() -> Unit)? = null

    init {
        castPlayer?.setSessionAvailabilityListener(
            object : SessionAvailabilityListener {
                override fun onCastSessionAvailable() {
                    sessionAvailable = true
                    onSessionChanged?.invoke(true)
                }

                override fun onCastSessionUnavailable() {
                    sessionAvailable = false
                    onSessionChanged?.invoke(false)
                }
            }
        )
        castPlayer?.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                if (playbackState == Player.STATE_ENDED) {
                    onEnded?.invoke()
                }
            }
        })
    }

    override val isCasting: Boolean
        get() = sessionAvailable && castPlayer?.isCastSessionAvailable == true

    override fun load(url: String, track: PlayerTrack) {
        val player = castPlayer ?: return
        val metadata = MediaMetadata.Builder()
            .setTitle(track.title)
            .setArtist(track.channel)
            .setAlbumTitle(track.albumTitle)
            .setArtworkUri(
                track.thumbnailUrl.takeIf { it.isNotBlank() }
                    ?.let { android.net.Uri.parse(it) }
            )
            .build()
        player.setMediaItem(
            ExoMediaItem.Builder().setUri(url).setMediaMetadata(metadata).build()
        )
        player.prepare()
        player.play()
    }

    override fun play() {
        castPlayer?.play()
    }

    override fun pause() {
        castPlayer?.pause()
    }

    override fun seekTo(positionMs: Long) {
        castPlayer?.seekTo(positionMs)
    }

    override fun stop() {
        castPlayer?.stop()
    }

    override fun setVolume(volume: Float) {
        castPlayer?.volume = volume
    }

    override val positionMs: Long get() = castPlayer?.currentPosition ?: 0L
    override val durationMs: Long get() = castPlayer?.duration?.takeIf { it > 0 } ?: 0L
    override val isPlaying: Boolean get() = castPlayer?.isPlaying == true
}

// ---------------------------------------------------------------------
// Manager: ruta actual, rutas de MediaRouter y conexión Cast.
// ---------------------------------------------------------------------
class AudioOutputManager(private val context: Context) {
    private val audioManager =
        context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val mediaRouter = MediaRouter.getInstance(context)
    private val mediaServer = LocalMediaServer(context)

    private val castSelector: MediaRouteSelector = MediaRouteSelector.Builder()
        .addControlCategory(MediaControlIntent.CATEGORY_LIVE_AUDIO)
        .addControlCategory(
            CastMediaControlIntent.categoryForCast(
                castReceiverApplicationId(context)
            )
        )
        .build()

    private val _route = MutableStateFlow(AudioRouteInfo.default())
    val route: StateFlow<AudioRouteInfo> = _route.asStateFlow()

    private val _routes = MutableStateFlow<List<AudioRoute>>(emptyList())
    val routes: StateFlow<List<AudioRoute>> = _routes.asStateFlow()

    /** Sink activo (Cast) o null si suena en el teléfono.
     * MainActivity lo espeja a PlayerManager.remoteSink. */
    var remoteSink: RemoteSink? = null
        private set(value) {
            field = value
            _remoteSinkFlow.value = value
        }

    private val _remoteSinkFlow = MutableStateFlow<RemoteSink?>(null)
    val remoteSinkFlow: StateFlow<RemoteSink?> = _remoteSinkFlow.asStateFlow()

    /** Última posición/estado del receptor antes de desconectar:
     * el PlayerManager reanuda en local desde ahí. */
    private var lastRemotePositionMs: Long = 0L
    private var lastRemoteWasPlaying: Boolean = false

    fun lastRemoteState(): Pair<Long, Boolean> =
        lastRemotePositionMs to lastRemoteWasPlaying

    private fun captureRemoteState() {
        val sink = remoteSink ?: return
        lastRemotePositionMs = sink.positionMs
        lastRemoteWasPlaying = sink.isPlaying
    }

    val castSink: CastSink by lazy {
        CastSink(context).also { sink ->
            sink.onEnded = { onCastEnded?.invoke() }
            sink.onSessionChanged = { available ->
                if (available) {
                    remoteSink = sink
                    _route.value = AudioRouteInfo(
                        label = currentCastName(),
                        kind = AudioRouteInfo.Kind.CAST,
                        isCasting = true
                    )
                } else if (remoteSink === sink) {
                    captureRemoteState()
                    remoteSink = null
                    refreshRoute()
                }
                refreshRoutes()
            }
        }
    }

    /** El PlayerManager lo usa para volver al ExoPlayer al desconectar. */
    var onRemoteDisconnected: (() -> Unit)? = null

    /** La canción terminó en el TV: MainActivity avanza a la siguiente. */
    var onCastEnded: (() -> Unit)? = null

    private val routerCallback = object : MediaRouter.Callback() {
        override fun onRouteAdded(router: MediaRouter, route: MediaRouter.RouteInfo) {
            refreshRoutes()
        }

        override fun onRouteRemoved(router: MediaRouter, route: MediaRouter.RouteInfo) {
            refreshRoutes()
        }

        override fun onRouteChanged(router: MediaRouter, route: MediaRouter.RouteInfo) {
            refreshRoutes()
        }

        override fun onRouteSelected(
            router: MediaRouter,
            route: MediaRouter.RouteInfo,
            reason: Int
        ) {
            // Seleccionar una ruta Cast abre la sesión en el
            // framework; el CastSink avisa cuando queda. Si es una
            // ruta local, la salida cambia sola y se actualiza la
            // etiqueta. Si se vuelve a la ruta por defecto, se sale
            // del Cast si lo había.
            if (!isCastRoute(route)) {
                if (remoteSink != null) {
                    captureRemoteState()
                    remoteSink = null
                    onRemoteDisconnected?.invoke()
                }
                refreshRoute()
            }
            refreshRoutes()
        }

        override fun onRouteUnselected(router: MediaRouter, route: MediaRouter.RouteInfo) {
            refreshRoutes()
        }
    }

    private var discoveryStarted = false

    /** Empieza a descubrir rutas (teléfono/Bluetooth/Cast). Se llama
     * al abrir la hoja de salida; perezoso: nada de Cast se toca
     * antes. El callback queda registrado mientras viva el proceso. */
    fun startDiscovery() {
        if (discoveryStarted) {
            refreshRoutes()
            return
        }
        discoveryStarted = true
        runCatching {
            mediaRouter.addCallback(
                castSelector,
                routerCallback,
                MediaRouter.CALLBACK_FLAG_REQUEST_DISCOVERY
            )
        }
        // Tocar el sink perezoso inicializa CastContext (y con él el
        // proveedor de rutas Cast de MediaRouter). Si el framework no
        // está (sin Play Services), el sink queda nulo y solo se
        // listan las rutas locales: sin crash.
        runCatching { castSink }
        refreshRoute()
        refreshRoutes()
    }

    private fun currentCastName(): String {
        return runCatching {
            val castContext = CastContext.getSharedInstance(context)
            castContext.sessionManager.currentCastSession?.castDevice?.friendlyName
        }.getOrNull() ?: "TV"
    }

    /** Lee la salida real: Bluetooth A2DP conectado o el teléfono.
     * El nombre es el REAL del sistema (`productName`), nunca
     * inventado: Mornye nunca muestra "Playing on Phone" y aquí
     * tampoco se inventa ese texto. */
    fun refreshRoute() {
        if (remoteSink?.isCasting == true) return
        val bt = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            .firstOrNull { it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP }
        _route.value = if (bt != null) {
            AudioRouteInfo(
                bt.productName?.toString() ?: "Bluetooth",
                AudioRouteInfo.Kind.BLUETOOTH
            )
        } else {
            AudioRouteInfo.default()
        }
    }

    private fun isCastRoute(route: MediaRouter.RouteInfo): Boolean {
        val castCategory = CastMediaControlIntent.categoryForCast(
            castReceiverApplicationId(context)
        )
        return route.matchesSelector(
            MediaRouteSelector.Builder().addControlCategory(castCategory).build()
        )
    }

    /** Rutas de MediaRouter: la del teléfono (por defecto), las
     * Bluetooth y las Cast descubiertas. Nombres REALES del sistema. */
    fun refreshRoutes() {
        val list = runCatching {
            mediaRouter.routes.mapNotNull { route ->
                val isCast = isCastRoute(route)
                val kind = when {
                    isCast -> AudioRouteInfo.Kind.CAST
                    route.deviceType == MediaRouter.RouteInfo.DEVICE_TYPE_BLUETOOTH_A2DP ->
                        AudioRouteInfo.Kind.BLUETOOTH
                    else -> AudioRouteInfo.Kind.PHONE
                }
                // Rutas de control remoto sin audio (p. ej. rutas de
                // presentación) no se listan: solo las que suenan.
                if (!isCast && !route.matchesSelector(castSelector)) return@mapNotNull null
                AudioRoute(
                    id = route.id,
                    name = route.name?.toString() ?: "Dispositivo",
                    kind = kind,
                    isSelected = route.isSelected,
                    isCast = isCast
                )
            }
        }.getOrDefault(emptyList())
        _routes.value = list
    }

    /** Selecciona una ruta por id. Una ruta Cast abre la sesión en
     * el framework (el CastSink avisa al conectar); una local cambia
     * la salida en el acto. Devuelve false si la ruta no existe. */
    fun selectRoute(routeId: String): Boolean {
        val route = mediaRouter.routes.firstOrNull { it.id == routeId } ?: return false
        return runCatching {
            mediaRouter.selectRoute(route)
            true
        }.getOrDefault(false)
    }

    /** URL que se le pasa al receptor: remota tal cual, local por el
     * servidor HTTP embebido. Null si no se puede servir. */
    fun remoteUrlFor(uri: String): String? {
        if (uri.startsWith("http://") || uri.startsWith("https://")) return uri
        return mediaServer.urlForUri(uri)
    }

    /** Vuelve al teléfono: para el sink, cierra el servidor, vuelve
     * a la ruta por defecto y reanuda en local (lo hace el
     * PlayerManager vía callback). */
    fun disconnect() {
        captureRemoteState()
        remoteSink = null
        mediaServer.stop()
        runCatching { mediaRouter.selectRoute(mediaRouter.defaultRoute) }
        refreshRoute()
        refreshRoutes()
        onRemoteDisconnected?.invoke()
    }
}

// ---------------------------------------------------------------------
// CastOptionsProvider (manifiesto): receptor por defecto, sin sesión
// multimedia propia, sin reanudar sesiones guardadas, y al terminar
// la sesión se detiene la app receptora.
// ---------------------------------------------------------------------
class PocoyiCastOptionsProvider : OptionsProvider {
    override fun getCastOptions(context: Context): CastOptions {
        return CastOptions.Builder()
            .setReceiverApplicationId(castReceiverApplicationId(context))
            // mediaSessionEnabled NO es de CastOptions.Builder: vive en
            // CastMediaOptions (la app ya tiene su propia MediaSession, la
            // del Cast SDK no debe crear otra).
            .setCastMediaOptions(
                CastMediaOptions.Builder().setMediaSessionEnabled(false).build()
            )
            .setResumeSavedSession(false)
            .setStopReceiverApplicationWhenEndingSession(true)
            .build()
    }

    override fun getAdditionalSessionProviders(context: Context): List<SessionProvider>? = null
}

/** ID del receptor Cast propio (diseño PocoyiTUBE en la tele).
 * Vacío = receptor genérico de Google. Se guarda cuando el usuario
 * registra el receptor (cast-receiver/) en Cast SDK Developer
 * Console y pega su ID; sin registro no hay ID propio posible. */
fun castReceiverApplicationId(context: Context): String {
    val saved = context.getSharedPreferences("pocoyitube_cast", Context.MODE_PRIVATE)
        .getString("receiver_app_id", "")?.trim().orEmpty()
    return saved.ifBlank {
        CastMediaControlIntent.DEFAULT_MEDIA_RECEIVER_APPLICATION_ID
    }
}

fun setCastReceiverApplicationId(context: Context, appId: String) {
    context.getSharedPreferences("pocoyitube_cast", Context.MODE_PRIVATE)
        .edit().putString("receiver_app_id", appId.trim()).apply()
}
