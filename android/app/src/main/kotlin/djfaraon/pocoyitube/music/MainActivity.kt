package djfaraon.pocoyitube.music

import android.Manifest
import android.app.Activity
import android.app.Dialog
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentValues
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioManager
import android.media.MediaCodecList
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import android.util.Log
import android.webkit.MimeTypeMap
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.mediarouter.app.MediaRouteChooserDialog
import androidx.mediarouter.app.MediaRouteChooserDialogFragment
import djfaraon.pocoyitube.music.audio.RemoteSink
import djfaraon.pocoyitube.music.data.DiscordTokenStore
import djfaraon.pocoyitube.music.data.DownloadFolder
import djfaraon.pocoyitube.music.data.LosslessAddons
import djfaraon.pocoyitube.music.data.YouTubeSession
import djfaraon.pocoyitube.music.data.local.DownloadDao
import djfaraon.pocoyitube.music.data.local.DownloadEntity
import djfaraon.pocoyitube.music.data.local.SearchHistoryEntity
import djfaraon.pocoyitube.music.service.DownloadForegroundService
import djfaraon.pocoyitube.music.host.artistPageToMap
import djfaraon.pocoyitube.music.host.collectionPageToMap
import djfaraon.pocoyitube.music.host.composeHomeSections
import djfaraon.pocoyitube.music.host.composedSectionToMap
import djfaraon.pocoyitube.music.host.homeSectionToMap
import djfaraon.pocoyitube.music.host.downloadEntityToMap
import djfaraon.pocoyitube.music.host.lyricsResultToMap
import djfaraon.pocoyitube.music.host.mediaFromJson
import djfaraon.pocoyitube.music.host.mediaToMap
import djfaraon.pocoyitube.music.host.parseHomeLayout
import djfaraon.pocoyitube.music.host.parseRecentlyPlayed
import djfaraon.pocoyitube.music.host.playerStateToMap
import djfaraon.pocoyitube.music.host.PlayerHost
import djfaraon.pocoyitube.music.host.DjVoice
import djfaraon.pocoyitube.music.host.DiscordLoginView
import djfaraon.pocoyitube.music.host.DiscordLoginViewFactory
import djfaraon.pocoyitube.music.host.YouTubeLoginView
import djfaraon.pocoyitube.music.host.YouTubeLoginViewFactory
import djfaraon.pocoyitube.music.host.VideoSurfaceView
import djfaraon.pocoyitube.music.host.VideoSurfaceViewFactory
import djfaraon.pocoyitube.music.host.ytmSearchResultToMap
import djfaraon.pocoyitube.music.model.AudioFormatOption
import djfaraon.pocoyitube.music.model.DownloadConfig
import djfaraon.pocoyitube.music.model.DownloadMode
import djfaraon.pocoyitube.music.model.DownloadStatus
import djfaraon.pocoyitube.music.model.VideoFormatOption
import djfaraon.pocoyitube.music.model.defaultAudioQualities
import djfaraon.pocoyitube.music.model.defaultVideoQualities
import djfaraon.pocoyitube.music.util.AppLog
import djfaraon.pocoyitube.music.widget.PocoyiWidgetSync
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.shareIn
import kotlinx.coroutines.launch

import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.util.UUID

/**
 * Actividad principal de PocoyiTUBE Music (Flutter).
 *
 * La UI es Flutter; el motor vive en el host nativo Kotlin y se expone a
 * Dart por platform channels (mismo patrón que Mornye: su `CastOutput`
 * usa `MethodChannel 'com.zarz.mornye/cast'` + `EventChannel`).
 *
 * Fase 2: el canal host despacha al motor real, copiado del proyecto
 * Kotlin (`~/workspace/liquiddrop/`, SIN tocarlo): `AppContainer`
 * (Room, `YoutubeDlRepository`) + `HomeComposer` (home Mornye).
 * El EventChannel de descargas ya emite la lista real de Room; los
 * de estado del reproductor y ruta de audio siguen vacíos hasta las
 * fases 3 y 5.
 */
class MainActivity : FlutterFragmentActivity() {

    // +144: señal del hint de rendimiento (FrameBoost, Mornye).
    private val frameBoost = FrameBoostSignal(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestMaxRefreshRate()
    }

    override fun onResume() {
        super.onResume()
        // 1.0.6+58: el modo preferido se reaplica al volver (el
        // sistema lo puede soltar al pasar a segundo plano o al
        // cambiar de pantalla): la app siempre a la tasa máxima.
        requestMaxRefreshRate()
    }

    /**
     * 5.7 fluidez: pedir la frecuencia máxima del panel (90 Hz en el
     * A07, 120/144 donde haya). Sin esto Android puede dejar la app
     * en 60 Hz aunque la pantalla dé más; Flutter dibuja a vsync,
     * así que todo (scroll, animaciones, barrido de letra) corre a
     * la frecuencia que la ventana pida. Sin tope en ningún lado.
     */
    private fun requestMaxRefreshRate() {
        try {
            val modes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display?.supportedModes
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay.supportedModes
            }
            if (modes.isNullOrEmpty()) return
            // 1.0.6+58: pedir el MODO completo, no solo los Hz.
            // `preferredRefreshRate` solo es una pista y en varios
            // equipos (Samsung incluido) la ventana se queda en
            // 60 Hz; `preferredDisplayModeId` sí cambia el modo.
            // Se elige la tasa máxima A LA MISMA resolución actual
            // para no bajar la resolución por ganar Hz.
            val current = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display?.mode
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay.mode
            }
            val best = modes
                .filter {
                    current == null ||
                        (it.physicalWidth == current.physicalWidth &&
                            it.physicalHeight == current.physicalHeight)
                }
                .maxByOrNull { it.refreshRate }
                ?: modes.maxByOrNull { it.refreshRate }
                ?: return
            val attrs = window.attributes
            attrs.preferredDisplayModeId = best.modeId
            attrs.preferredRefreshRate = best.refreshRate
            window.attributes = attrs
        } catch (_: Exception) {
            // Si el equipo no deja, vsync manda como siempre.
        }
    }

    companion object {
        const val HOST_CHANNEL = "djfaraon.pocoyitube.music/host"
        const val PLAYER_STATE_CHANNEL = "djfaraon.pocoyitube.music/playerState"
        const val DOWNLOADS_CHANNEL = "djfaraon.pocoyitube.music/downloads"
        const val AUDIO_ROUTE_CHANNEL = "djfaraon.pocoyitube.music/audioRoute"

        /** Tag del diálogo del selector de salida (anti doble-toque). */
        const val OUTPUT_SWITCHER_TAG = "media_route_chooser"

        /** Permiso READ_MEDIA_AUDIO para importar las descargas Kotlin. */
        const val KOTLIN_IMPORT_PERMISSION_REQUEST = 1001

        /** Selector SAF de carpeta de descargas (5.4). */
        const val DOWNLOAD_FOLDER_REQUEST = 1002
        const val MEDIA_PERMISSION_REQUEST = 1003
        const val NOTIFICATION_PERMISSION_REQUEST = 1004

        // Fase 3.10: tope de lo que devuelve getLogText ("Copiar
        // registro"): últimos ~200 KB del registro. El archivo
        // completo puede pasar de 1 MB y el portapapeles no es para
        // tanto; lo útil es el final (las sesiones recientes).
        const val LOG_TEXT_MAX_BYTES = 200 * 1024L
    }

    /**
     * Fragmento del selector de salida con tema AppCompat COMPLETO y
     * fondo de ventana OPACO (ver `showSystemOutputSwitcher`).
     *
     * CAUSA DEL CRASH 3.5 (log del teléfono, 2 veces idéntico:
     * 17:10:55 y 17:17:05, justo al tocar el botón de salida de audio,
     * confirmado por `CRASH en hilo main` en action_plain.log):
     * `IllegalArgumentException: background can not be translucent: #0`.
     * El diálogo se crea desde la actividad Flutter, cuya ventana es
     * translúcida, y el fondo de la ventana del diálogo resuelve a
     * transparente (#0): el diálogo NO acepta fondo translúcido y
     * tira EN SU CONSTRUCTOR (el stack ofuscado lo muestra en
     * `xk1.<init>`, llamado desde el `onCreateDialog` del fragmento),
     * antes de pintar nada. Por eso la app se cerraba al tocar el
     * botón aunque el `show()` no tirara nada: el tiro ocurre al
     * ejecutar la transacción del fragmento, fuera del try/catch de
     * quien muestra.
     *
     * ARREGLO (dos capas + red de seguridad):
     * 1) El diálogo se crea con `Theme_AppCompat_Dialog` (tema
     *    AppCompat COMPLETO con fondo de ventana OPACO) vía
     *    `onCreateChooserDialog`, el punto de personalización
     *    documentado del fragmento.
     * 2) `onCreateDialog` pone el fondo de la ventana EXPLÍCITO a
     *    un color opaco: aunque la cadena de temas resolviera a
     *    transparente en algún equipo, la ventana ya no es
     *    translúcida.
     * 3) `NormalTheme` desciende de `Theme.AppCompat.Light.NoActionBar`
     *    (styles.xml): defensa para diálogos AppCompat futuros.
     * Si TODO falla, `showSystemOutputSwitcher` devuelve error visible
     * al Dart (mensaje honesto) en vez de cerrar la app.
     */
    class ThemedChooserFragment : MediaRouteChooserDialogFragment() {
        override fun onCreateChooserDialog(
            context: Context,
            savedInstanceState: Bundle?,
        ): MediaRouteChooserDialog {
            return MediaRouteChooserDialog(
                context,
                androidx.appcompat.R.style.Theme_AppCompat_Dialog,
            )
        }

        override fun onCreateDialog(savedInstanceState: Bundle?): Dialog {
            val dialog = super.onCreateDialog(savedInstanceState)
            // Fondo opaco EXPLÍCITO (crash 3.5: `background can not be
            // translucent: #0`): la ventana de la actividad Flutter es
            // translúcida y el diálogo tira si su fondo resuelve a
            // transparente. El tema AppCompat de arriba ya trae fondo
            // opaco; esto lo garantiza aunque la cadena de temas
            // resolviera distinto en algún equipo.
            dialog.window?.setBackgroundDrawableResource(
                android.R.color.background_dark
            )
            return dialog
        }
    }

    private val hostScope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    // Contenedor perezoso: EL MISMO que crea LiquidDropApp.onCreate
    // (la app Flutter lo usa como Application). NUNCA se crea un
    // segundo AppContainer aquí: Room y DataStore son singletons por
    // proceso y dos contenedores romperían la caché y el estado.
    private var container: AppContainer? = null

    // Lógica de reproducción (fase 3): un solo PlayerHost por actividad.
    private var playerHost: PlayerHost? = null

    // Voz DJ Pocoyin IA (1.0.11+111): TTS local, perezoso.
    private var djVoice: DjVoice? = null

    // Canal host (para empujar el enlace compartido a Dart en vivo) y
    // enlace compartido pendiente (arranque en frío desde YouTube).
    private var hostChannel: MethodChannel? = null
    private var pendingShareUrl: String? = null

    // Resultado Dart esperando al selector SAF de carpeta (5.4).
    private var pendingDownloadFolderResult: MethodChannel.Result? = null
    private val pendingPermissionResults =
        mutableMapOf<Int, MethodChannel.Result>()

    private fun playerHost(): PlayerHost {
        playerHost?.let { return it }
        return PlayerHost(applicationContext, container()).also { playerHost = it }
    }

    private fun container(): AppContainer {
        container?.let { return it }
        return try {
            val c = (application as LiquidDropApp).container
            AppLog.startupLog(applicationContext, "MainActivity: AppContainer OK")
            container = c
            c
        } catch (t: Throwable) {
            AppLog.startupLog(
                applicationContext,
                "MainActivity: AppContainer FALLO: ${t::class.java.name}: ${t.message}\n" +
                    Log.getStackTraceString(t)
            )
            throw t
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        frameBoost.start(flutterEngine)

        // Canal de métodos: Dart pide, el host responde.
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            HOST_CHANNEL,
        )
        hostChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "ensureEngineReady" -> ensureEngineReady(result)
                "getHomeSections" -> getHomeSections(result)
                "getRadioMixes" -> getRadioMixes(result)
                "getRadioTracks" -> getRadioTracks(call, result)
                "getRadioMixPage" -> getRadioMixPage(call, result)
                "restoreSession" -> restoreSession(call, result)
                "searchYtmusic" -> searchYtmusic(call, result)
                "searchSuggestions" -> searchSuggestions(call, result)
                // 5.5: colección/artista reales, compartir del
                // sistema, biblioteca del usuario y favorito.
                "getCollection" -> getCollection(call, result)
                "getArtistPage" -> getArtistPage(call, result)
                "resolveArtist" -> resolveArtist(call, result)
                "shareText" -> shareText(call, result)
                "getUserLibrary" -> getUserLibrary(result)
                "saveUserLibrary" -> saveUserLibrary(call, result)
                "setLiked" -> runPlayerOp(result) {
                    val args = callArgs(call)
                    container().playerManager.setLiked(
                        title = (args["title"] as? String).orEmpty(),
                        channel = (args["channel"] as? String).orEmpty(),
                        liked = args["liked"] as? Boolean ?: false
                    )
                }
                "resolveStreamUrl" -> resolveStreamUrl(call, result)
                // Addons lossless: Dart sincroniza la lista; el host
                // resuelve contra ellos antes de YouTube.
                "setLosslessAddons" -> {
                    val args = callArgs(call)
                    LosslessAddons.save(
                        this,
                        (args["addonsJson"] as? String).orEmpty()
                    )
                    result.success(null)
                }
                // Descargas (fase 4): yt-dlp dentro del teléfono.
                "startDownload" -> startDownload(call, result)
                "cancelDownload" -> cancelDownload(call, result)
                "deleteDownload" -> deleteDownload(call, result)
                "retryDownload" -> retryDownload(call, result)
                // Carpeta de descargas SAF (5.4): elegir/cambiar/volver
                // a la predeterminada desde Ajustes y primer arranque.
                "getDownloadFolder" -> getDownloadFolder(result)
                "chooseDownloadFolder" -> chooseDownloadFolder(result)
                "clearDownloadFolder" -> clearDownloadFolder(result)
                // Permisos de la configuración inicial (5.4), cada uno
                // en su propio paso y sin bloquear la entrada.
                "getInitialPermissions" -> result.success(initialPermissionsMap())
                "requestMediaPermission" -> requestInitialPermission(
                    mediaPermissions(), MEDIA_PERMISSION_REQUEST, result
                )
                "requestNotificationPermission" -> requestInitialPermission(
                    notificationPermissions(), NOTIFICATION_PERMISSION_REQUEST, result
                )
                // Descargas Mornye (4.5): Dart baja el FLAC por
                // Subsonic, el host solo toca Room + MediaStore.
                "startMornyeDownload" -> startMornyeDownload(call, result)
                "updateMornyeDownloadProgress" ->
                    updateMornyeDownloadProgress(call, result)
                "finishMornyeDownload" -> finishMornyeDownload(call, result)
                "failMornyeDownload" -> failMornyeDownload(call, result)
                // 4.3 (Bug C): foto actual de Room para Dart.
                "getDownloads" -> getDownloads(result)
                // Compartir desde YouTube (fase 4): datos del video
                // del enlace + enlace pendiente del arranque en frío.
                "fetchVideoDetails" -> fetchVideoDetails(call, result)
                "getPendingShareUrl" -> getPendingShareUrl(result)
                // Importar las descargas de la versión Kotlin (fase 4).
                "importKotlinDownloads" -> importKotlinDownloads(result)
                // Registro desde Dart (actualizador, fase 4): el motivo
                // real del fallo en action_plain.log.
                "logLine" -> logLine(call, result)
                // Salida de audio (fase 4): rutas reales + Cast.
                "getAudioRoutes" -> getAudioRoutes(result)
                "selectAudioRoute" -> selectAudioRoute(call, result)
                "castDisconnect" -> castDisconnect(result)
                // Fase 3.12: pre-resolver + pre-bufferear las primeras
                // canciones visibles de Inicio/Buscar (el tap suena al
                // instante, no solo la siguiente canción de la cola).
                "prebufferVisible" -> prebufferVisible(call, result)
                "getHomeLayout" -> getHomeLayout(result)
                "setHomeLayout" -> setHomeLayout(call, result)
                // Reproductor (fase 3): PlayerManager + PlayerHost.
                "playStream" -> playStream(call, result)
                "switchCurrentTrack" -> switchCurrentTrack(call, result)
                "playNext" -> playNext(call, result)
                "addToQueue" -> addToQueue(call, result)
                "stopRadio" -> runPlayerOp(result) { playerHost().stopRadio() }
                "retryRadio" -> runPlayerOp(result) { playerHost().retryRadio() }
                "loadMoreRadio" -> runPlayerOp(result) {
                    playerHost().loadMoreRadio()
                }
                "togglePlay" -> runPlayerOp(result) {
                    playerHost().togglePlay()
                }
                // 1.0.13+126: pausa explícita del temporizador.
                "pausePlayback" -> runPlayerOp(result) {
                    playerHost().pausePlayback()
                }
                "seekTo" -> runPlayerOp(result) {
                    val ms = (call.arguments as? Map<*, *>)?.get("ms") as? Number
                    container().playerManager.seekTo(ms?.toLong() ?: 0L)
                }
                "next" -> runPlayerOp(result) { container().playerManager.next() }
                "previous" -> runPlayerOp(result) {
                    container().playerManager.previous()
                }
                "cycleRepeatMode" -> runPlayerOp(result) {
                    container().playerManager.cycleRepeatMode()
                }
                "toggleShuffle" -> runPlayerOp(result) {
                    container().playerManager.toggleShuffle()
                }
                "setPlaybackSpeed" -> runPlayerOp(result) {
                    val speed = (call.arguments as? Map<*, *>)?.get("speed") as? Number
                    container().playerManager.setPlaybackSpeed(
                        speed?.toFloat() ?: 1f
                    )
                }
                "setVolume" -> runPlayerOp(result) {
                    val volume = (call.arguments as? Map<*, *>)?.get("volume") as? Number
                    container().playerManager.setVolume(volume?.toFloat() ?: 1f)
                }
                "setAutoMix" -> runPlayerOp(result) {
                    val args = call.arguments as? Map<*, *>
                    container().playerManager.setAutoMix(
                        enabled = args?.get("enabled") as? Boolean ?: true,
                        seconds = (args?.get("seconds") as? Number)?.toInt() ?: 8,
                        harmonic = args?.get("harmonic") as? Boolean ?: true
                    )
                }
                "setCustomTransitions" -> runPlayerOp(result) {
                    val args = callArgs(call)
                    val transitions = (args["transitions"] as? List<*>)
                        .orEmpty()
                        .filterIsInstance<Map<String, Any?>>()
                    container().playerManager.setCustomTransitions(transitions)
                }
                // 1.0.8+95: ecualizador Manual/Dinámico + mejora
                // DSP por canción; aplica en vivo a ambos decks.
                "setAudioProcessing" -> runPlayerOp(result) {
                    container().playerManager.setAudioProcessing(
                        callArgs(call)
                    )
                }
                "getDolbyAtmosStatus" -> result.success(dolbyAtmosStatus())
                "openSoundSettings" -> {
                    openSoundSettings()
                    result.success(null)
                }
                "getAutoMixAnalysis" -> {
                    val args = callArgs(call)
                    result.success(
                        container().playerManager.autoMixAnalysisMap(
                            (args["videoId"] as? String).orEmpty()
                        )
                    )
                }
                "getAccountPlaylists" -> accountPlaylists(result)
                "createAccountPlaylist" -> createAccountPlaylist(call, result)
                "addToAccountPlaylist" -> addToAccountPlaylist(call, result)
                "playAt" -> runPlayerOp(result) {
                    val index = (call.arguments as? Map<*, *>)?.get("index") as? Number
                    container().playerManager.playAt(index?.toInt() ?: 0)
                }
                "toggleLike" -> runPlayerOp(result) {
                    container().playerManager.toggleLike()
                }
                "stopPlayback" -> runPlayerOp(result) {
                    container().playerManager.stop()
                }
                "fetchAutoplay" -> fetchAutoplay(call, result)
                "fetchLyrics" -> fetchLyrics(call, result)
                // Hoja Audio info (fase 3.4): metadata real de la canción
                // que suena (archivo local o track de ExoPlayer).
                "getAudioInfo" -> getAudioInfo(result)
                // Selector de salida de audio del sistema (fase 3.5):
                // diálogo de MediaRouter (teléfono/Bluetooth). Sin
                // Cast: eso sigue en fase 5.
                "showSystemOutputSwitcher" -> showSystemOutputSwitcher(result)
                // Ajustes > Registros (fase 3.5): compartir el registro
                // con ACTION_SEND, sin buscar carpetas.
                "shareLog" -> shareLog(result)
                // Fase 3.10: "Copiar registro" — el host devuelve el
                // texto del registro para el portapapeles (no depende
                // del chooser ni de la app receptora).
                "getLogText" -> getLogText(result)
                // Actualización dentro de la app (sideload desde GitHub):
                // Dart descarga el APK al caché y el host abre el
                // instalador del sistema.
                "installApk" -> installApk(call, result)
                "canInstallPackages" -> result.success(canInstallPackages())
                "deviceAbis" -> result.success(Build.SUPPORTED_ABIS.toList())
                "updateApkPath" -> result.success(
                    File(cacheDir, "updates/pocoyitube-update.apk").absolutePath
                )
                "openUnknownSourcesSettings" -> openUnknownSourcesSettings(result)
                // Conexiones: cuenta de YouTube (solo nombre/foto/
                // estado cruzan a Dart; las cookies nunca).
                "getYouTubeAccount" -> youTubeAccount(result, refresh = true)
                "captureYouTubeSession" -> youTubeAccount(result, capture = true)
                "saveYouTubeCookie" -> youTubeAccount(
                    result,
                    pastedCookie = call.argument<String>("cookie") ?: "",
                )
                "disconnectYouTube" -> {
                    YouTubeSession.disconnect(this)
                    lastGoodHomeSections = emptyList()
                    result.success(YouTubeSession.cachedAccount(this).toMap())
                }
                // Discord Rich Presence (1.0.7): login dentro de la
                // app con WebView propio, como YouTube. Al tocar
                // «Listo» el host captura la sesión que Discord dejó
                // en el WebView y la cifra con Keystore.
                "discordCaptureSession" ->
                    DiscordLoginView.captureSession(this) { ok ->
                        result.success(ok)
                    }
                "discordSaveToken" -> {
                    DiscordTokenStore.save(
                        this, call.argument<String>("token").orEmpty()
                    )
                    result.success(null)
                }
                "discordLoadToken" ->
                    result.success(DiscordTokenStore.load(this))
                "discordClearToken" -> {
                    DiscordTokenStore.clear(this)
                    DiscordLoginView.clearWebSession()
                    result.success(null)
                }
                // DJ Pocoyin IA (1.0.11+111): voz TTS local en
                // español; responde al terminar la frase.
                "speakDj" -> {
                    val text = call.argument<String>("text").orEmpty()
                    val voice = djVoice ?: DjVoice(this).also { djVoice = it }
                    voice.speak(text) { ok -> result.success(ok) }
                }
                "playDjVoice" -> {
                    val asset = call.argument<String>("asset").orEmpty()
                    val voice = djVoice ?: DjVoice(this).also { djVoice = it }
                    voice.playAsset(asset) { ok -> result.success(ok) }
                }
                "stopDjVoice" -> {
                    djVoice?.stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // Canales de eventos: el host empuja el estado; Dart solo escucha.
        // Descargas ya emite la lista real de Room (fix2 fase 2: el canal
        // vacío dejaba la pestaña en "cargando" para siempre). El estado
        // del reproductor emite de verdad desde la fase 3 (ticker 250 ms,
        // solo si algo cambió); la ruta de audio sigue vacía hasta la
        // fase 5.
        // Navegador de inicio de sesión de YouTube dentro de la app.
        flutterEngine.platformViewsController.registry.registerViewFactory(
            YouTubeLoginView.VIEW_TYPE,
            YouTubeLoginViewFactory()
        )
        flutterEngine.platformViewsController.registry.registerViewFactory(
            DiscordLoginView.VIEW_TYPE,
            DiscordLoginViewFactory()
        )
        // +134: superficie de video del reproductor (PlayerView).
        flutterEngine.platformViewsController.registry.registerViewFactory(
            VideoSurfaceView.VIEW_TYPE,
            VideoSurfaceViewFactory { container().playerManager }
        )
        registerPlayerStateEventChannel(flutterEngine)
        registerDownloadsEventChannel(flutterEngine)
        registerAudioRouteEventChannel(flutterEngine)

        // Compartir desde YouTube (fase 4): si la app se abrió por el
        // intent ACTION_SEND/ACTION_VIEW, el enlace queda pendiente
        // para que Dart lo consuma al arrancar.
        handleShareIntent(intent)
        // Cast (fase 4): espejar el sink remoto al PlayerManager
        // (mientras se castea, play/pausa/seek van al TV).
        observeRemoteSink()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShareIntent(intent)
    }

    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?
    ) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != DOWNLOAD_FOLDER_REQUEST) return
        val result = pendingDownloadFolderResult ?: return
        pendingDownloadFolderResult = null
        val treeUri = data?.data
        if (resultCode != Activity.RESULT_OK || treeUri == null) {
            // Cancelar no es error: Dart se queda como estaba y la
            // configuración inicial nunca se bloquea por esto.
            result.success(null)
            return
        }
        hostScope.launch {
            try {
                val flags = (data.flags and
                    (Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION))
                require(flags ==
                    (Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION)) {
                    "El sistema no dio permiso de lectura y escritura."
                }
                contentResolver.takePersistableUriPermission(treeUri, flags)
                val state = DownloadFolder.saveChosen(
                    this@MainActivity,
                    container().preferencesRepository,
                    treeUri
                )
                result.success(state.toMap())
            } catch (t: Throwable) {
                AppLog.logAction(
                    this@MainActivity,
                    "descargas: elegir carpeta FALLO: ${t.message}"
                )
                runCatching {
                    result.error(
                        "DOWNLOAD_FOLDER_FAILED",
                        t.message ?: "No se pudo elegir esa carpeta.",
                        null
                    )
                }
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        pendingPermissionResults.remove(requestCode)?.let { result ->
            val granted = grantResults.isNotEmpty() &&
                grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            AppLog.logAction(
                this,
                "configuración inicial: permiso $requestCode " +
                    (if (granted) "concedido" else "no concedido")
            )
            result.success(granted)
            return
        }
        if (requestCode == KOTLIN_IMPORT_PERMISSION_REQUEST) {
            if (grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            ) {
                hostScope.launch {
                    runCatching { importKotlinDownloadsInternal() }
                }
            } else {
                AppLog.logAction(
                    this,
                    "import: permiso de audio denegado, se reintentará al abrir la app"
                )
            }
        }
    }

    override fun onDestroy() {
        frameBoost.stop()
        djVoice?.shutdown()
        hostScope.cancel()
        super.onDestroy()
    }

    // ---- Métodos del canal host (fase 2) ----

    /**
     * Dolby Atmos del celular (1.0.13+125), detección genérica:
     * cualquier fabricante (Samsung, Motorola, Xiaomi, Sony…).
     * Señales: decodificador Dolby en MediaCodecList (nombre
     * dolby o mime E-AC-3 JOC / AC-4), Spatializer de Android
     * 12+ disponible/activado, y claves de ajuste conocidas de
     * fabricantes cuando existen. Si el interruptor no se puede
     * leer, systemEnabled va null: no se inventa.
     */
    private fun dolbyAtmosStatus(): Map<String, Any?> {
        var dolbyDecoder = false
        try {
            val codecs = MediaCodecList(MediaCodecList.REGULAR_CODECS)
            for (info in codecs.codecInfos) {
                if (info.isEncoder) continue
                val name = info.name.lowercase()
                val types = info.supportedTypes.map { it.lowercase() }
                if (name.contains("dolby") ||
                    types.any {
                        it == "audio/eac3-joc" || it == "audio/ac4"
                    }
                ) {
                    dolbyDecoder = true
                    break
                }
            }
        } catch (_: Exception) {
        }
        var spatializerAvailable = false
        var systemEnabled: Boolean? = null
        if (Build.VERSION.SDK_INT >= 32) {
            try {
                val audioManager =
                    getSystemService(Context.AUDIO_SERVICE) as AudioManager
                val spatializer = audioManager.spatializer
                spatializerAvailable = spatializer.isAvailable
                if (spatializerAvailable) {
                    systemEnabled = spatializer.isEnabled
                }
            } catch (_: Exception) {
            }
        }
        if (systemEnabled == null) {
            // Claves que algunos fabricantes guardan en ajustes.
            val keys = listOf(
                "dolby_atmos", "dolby_atmos_enabled",
                "audio_dolby_atmos", "dolby_audio",
                "surround_sound_enabled", "spatial_audio_enabled",
            )
            for (key in keys) {
                val value = try {
                    Settings.System.getInt(contentResolver, key, -1)
                } catch (_: Exception) {
                    -1
                }
                if (value == 0 || value == 1) {
                    systemEnabled = value == 1
                    break
                }
            }
        }
        return mapOf(
            "manufacturer" to (Build.MANUFACTURER ?: ""),
            "dolbyDecoder" to dolbyDecoder,
            "spatializerAvailable" to spatializerAvailable,
            "systemEnabled" to systemEnabled,
        )
    }

    /** Ajustes de sonido del sistema: ahí vive el interruptor
     * Dolby Atmos del fabricante; la app no puede encenderlo. */
    private fun openSoundSettings() {
        val intents = listOf(
            Intent(Settings.ACTION_SOUND_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )
        for (intent in intents) {
            try {
                startActivity(intent)
                return
            } catch (_: ActivityNotFoundException) {
            } catch (_: Exception) {
            }
        }
    }

    private fun youTubeAccount(
        result: MethodChannel.Result,
        refresh: Boolean = false,
        capture: Boolean = false,
        pastedCookie: String? = null,
    ) {
        hostScope.launch(Dispatchers.IO) {
            val account = runCatching {
                when {
                    pastedCookie != null ->
                        YouTubeSession.savePastedCookie(this@MainActivity, pastedCookie)
                    capture -> YouTubeSession.captureFromWebView(this@MainActivity)
                    refresh && YouTubeSession.isConnected(this@MainActivity) ->
                        YouTubeSession.refreshAccount(this@MainActivity)
                    else -> YouTubeSession.cachedAccount(this@MainActivity)
                }
            }.getOrElse {
                YouTubeSession.Account(connected = false, error = it.message)
            }
            if (account.connected) {
                // Inicio personalizado: la caché anónima ya no vale.
                lastGoodHomeSections = emptyList()
            }
            launch(Dispatchers.Main) { result.success(account.toMap()) }
        }
    }

    private fun ensureEngineReady(result: MethodChannel.Result) {
        hostScope.launch {
            try {
                LiquidDropApp.awaitEngineReady()
                // Descargas que quedaron a medias al morir el proceso:
                // a FAILED, para que no se queden "descargando" siempre.
                hostScope.launch {
                    runCatching {
                        container().downloadManager.markStaleActiveAsFailed()
                    }
                }
                // InnerTubeX también se precalienta al abrir: la primera
                // extracción descarga la config del player y compila el
                // descifrador; si eso pasara al primer tap, la canción
                // tardaría segundos de más. Best-effort, no bloquea nada.
                hostScope.launch {
                    runCatching { container().youtubeDlRepository.prewarmInnerTubeX() }
                }
                result.success("Ready")
            } catch (t: Throwable) {
                result.success("Error")
            }
        }
    }

    // 5.3: última respuesta buena de Inicio en memoria. Si un browse
    // posterior falla o viene vacío (red que parpadea al abrir, por
    // ejemplo), se sirve esta en vez de dejar el placeholder: las
    // secciones de hace un rato valen más que una pantalla vacía.
    @Volatile
    private var lastGoodHomeSections: List<Map<String, Any?>> = emptyList()

    private fun getHomeSections(result: MethodChannel.Result) {
        hostScope.launch {
            // 5.3 (Inicio vacío en 5.2): antes TODO el camino iba en
            // un solo try y cualquier fallo —browse, preferencias,
            // Room o composición— se convertía en lista vacía
            // silenciosa, y Dart pintaba el placeholder de
            // desarrollo como si el motor no estuviera conectado.
            // Ahora cada etapa falla por separado: un fallo local
            // (preferencias/Room/layout/composición) ya NO tira las
            // secciones que el browse sí trajo, un browse vacío se
            // reintenta una vez, y si aun así no hay nada se sirve
            // la última respuesta buena de la sesión. Cada etapa
            // deja su línea en el registro para poder diagnosticar.
            try {
                val c = container()

                suspend fun fetchBrowse() = coroutineScope {
                    val home = async {
                        c.youtubeDlRepository.fetchYtmusicPage("FEmusic_home")
                            .getOrNull().orEmpty()
                    }
                    val charts = async {
                        c.youtubeDlRepository.fetchYtmusicPage("FEmusic_charts")
                            .getOrNull().orEmpty()
                    }
                    home.await() + charts.await()
                }

                // Secciones del inicio: home y charts EN PARALELO.
                // Es HTTP puro, no espera al motor yt-dlp.
                var sections = fetchBrowse()
                if (sections.isEmpty()) {
                    // Al abrir la app la red puede tardar en estar
                    // lista (o el browse fallar una vez): un reintento
                    // acotado antes de rendirse.
                    AppLog.logAction(
                        this@MainActivity,
                        "inicio: browse vacío, reintento en 1.5 s"
                    )
                    delay(1500)
                    sections = fetchBrowse()
                }

                // Preferencias/historial/layout: si fallan, se sigue
                // con valores de fábrica; las secciones no dependen
                // de esto para existir.
                val prefs = runCatching {
                    c.preferencesRepository.preferencesFlow.first()
                }.onFailure {
                    AppLog.logAction(
                        this@MainActivity,
                        "inicio: preferencias FALLO (${it.javaClass.simpleName}: " +
                            "${it.message}), sigo con valores de fábrica"
                    )
                }.getOrNull()
                val history = prefs?.let { parseRecentlyPlayed(it.recentlyPlayedRaw) }
                    .orEmpty()
                val layout = parseHomeLayout(prefs?.homeLayout.orEmpty())

                // Descargas (Room): si falla, composición sin locales.
                val downloads = runCatching {
                    c.database.downloadDao().observeAllDownloads().first()
                }.onFailure {
                    AppLog.logAction(
                        this@MainActivity,
                        "inicio: Room FALLO (${it.javaClass.simpleName}: " +
                            "${it.message}), sigo sin descargas locales"
                    )
                }.getOrDefault(emptyList())

                // Composición: si truena, se devuelven las secciones
                // crudas de YouTube Music tal cual llegaron.
                val composed = runCatching {
                    composeHomeSections(sections, history, downloads, layout)
                        .map { composedSectionToMap(it) }
                }.onFailure {
                    AppLog.logAction(
                        this@MainActivity,
                        "inicio: composición FALLO (${it.javaClass.simpleName}: " +
                            "${it.message}), devuelvo secciones crudas"
                    )
                }.getOrElse {
                    sections.map { homeSectionToMap(it) }
                }

                AppLog.logAction(
                    this@MainActivity,
                    "inicio: browse=${sections.size} secciones, " +
                        "historial=${history.size}, descargas=${downloads.size}, " +
                        "compuestas=${composed.size}"
                )
                if (composed.isNotEmpty()) {
                    lastGoodHomeSections = composed
                    result.success(composed)
                } else if (lastGoodHomeSections.isNotEmpty()) {
                    AppLog.logAction(
                        this@MainActivity,
                        "inicio: sin secciones nuevas, sirvo la última respuesta buena " +
                            "(${lastGoodHomeSections.size})"
                    )
                    result.success(lastGoodHomeSections)
                } else {
                    result.success(emptyList<Map<String, Any?>>())
                }
            } catch (t: Throwable) {
                // Nunca error hacia Dart: caché de la sesión o vacío,
                // pero el fallo SÍ queda en el registro (antes se
                // tragaba sin dejar rastro).
                AppLog.logAction(
                    this@MainActivity,
                    "inicio: FALLO (${t.javaClass.simpleName}: ${t.message})"
                )
                result.success(lastGoodHomeSections)
            }
        }
    }

    private fun searchSuggestions(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val query = (callArgs(call)["query"] as? String).orEmpty()
                result.success(
                    container().youtubeDlRepository
                        .fetchSearchSuggestions(query)
                )
            } catch (t: Throwable) {
                result.success(emptyList<String>())
            }
        }
    }

    // 1.0.9+99 Radio: mixes de FEmusic_mixed_for_you con cuenta,
    // recomendados sin sesión (ver YoutubeDlRepository).
    private fun getRadioMixes(result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val mixes = container().youtubeDlRepository
                    .fetchRadioMixes().getOrThrow()
                result.success(mixes.map { mix ->
                    mediaToMap(mix.item) + ("englishTitle" to mix.englishTitle)
                })
            } catch (t: Throwable) {
                result.error(
                    "radio_mixes",
                    t.message ?: "No se pudieron cargar los mixes",
                    null
                )
            }
        }
    }

    // 1.0.9+101: canciones de un mix en una página (ver
    // fetchRadioMixTracks); error real si la fuente falla.
    private fun getRadioTracks(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                val seed = mediaFromJson(args)
                val browseId = (args["browseId"] as? String)
                    ?.takeIf { it.isNotBlank() } ?: seed.browseId
                val tracks = container().youtubeDlRepository.fetchRadioMixTracks(
                    seed.copy(
                        browseId = browseId,
                        browseParams = (args["browseParams"] as? String)
                            ?: seed.browseParams
                    )
                ).getOrThrow()
                result.success(tracks.map { mediaToMap(it) })
            } catch (t: Throwable) {
                result.error(
                    "radio_tracks",
                    t.message ?: "No se pudo abrir el mix",
                    null
                )
            }
        }
    }

    // 1.0.9+102: página del mix como BitChord (encabezado real +
    // canciones de una página); error real si la fuente falla.
    private fun getRadioMixPage(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                val seed = mediaFromJson(args)
                val browseId = (args["browseId"] as? String)
                    ?.takeIf { it.isNotBlank() } ?: seed.browseId
                val page = container().youtubeDlRepository.fetchRadioMixPage(
                    seed.copy(
                        browseId = browseId,
                        browseParams = (args["browseParams"] as? String)
                            ?: seed.browseParams
                    )
                ).getOrThrow()
                result.success(collectionPageToMap(page))
            } catch (t: Throwable) {
                result.error(
                    "radio_mix_page",
                    t.message ?: "No se pudo abrir el mix",
                    null
                )
            }
        }
    }

    // 1.0.9+99: sesión guardada por Dart (cola/posición/radio)
    // restaurada en pausa si el host no tiene canción viva.
    private fun restoreSession(call: MethodCall, result: MethodChannel.Result) {
        try {
            val args = callArgs(call)
            val queue = (args["queue"] as? List<*>).orEmpty()
                .filterIsInstance<Map<String, Any?>>()
                .map { djfaraon.pocoyitube.music.host.mediaFromJson(it) }
                .filter { it.id.isNotBlank() && it.title.isNotBlank() }
            playerHost().restoreSession(
                queue = queue,
                index = (args["currentIndex"] as? Number)?.toInt() ?: 0,
                positionMs = (args["positionMs"] as? Number)?.toLong() ?: 0L,
                durationMs = (args["durationMs"] as? Number)?.toLong() ?: 0L,
                radio = args["radioActive"] as? Boolean ?: false,
                radioTitle = args["radioTitle"] as? String,
            )
            result.success(null)
        } catch (t: Throwable) {
            result.error("restore_session", t.message, null)
        }
    }

    private fun searchYtmusic(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                val query = (args["query"] as? String).orEmpty()
                val limit = (args["limit"] as? Number)?.toInt() ?: 12
                if (query.isBlank()) {
                    result.success(emptySearchResult())
                    return@launch
                }
                val c = container()
                c.database.searchHistoryDao().upsert(SearchHistoryEntity(query = query))
                // Búsqueda con tipos (v1.10): primero YouTube Music, que
                // separa canciones, videos y listas. Si falla, yt-dlp.
                val ytm = c.youtubeDlRepository.searchYtmusic(query, limit)
                if (ytm.isSuccess) {
                    result.success(ytmSearchResultToMap(ytm.getOrThrow()))
                    return@launch
                }
                val fallback = c.youtubeDlRepository.searchYouTube(query, limit)
                if (fallback.isSuccess) {
                    val items = fallback.getOrThrow().map { mediaToMap(it) }
                    result.success(
                        mapOf(
                            "songs" to items,
                            "videos" to emptyList<Any>(),
                            "albums" to emptyList<Any>(),
                            "playlists" to emptyList<Any>(),
                            "artists" to emptyList<Any>(),
                            "lists" to emptyList<Any>()
                        )
                    )
                } else {
                    result.success(emptySearchResult())
                }
            } catch (t: Throwable) {
                result.success(emptySearchResult())
            }
        }
    }

    // Playlists de la cuenta de YouTube (Biblioteca > Playlists).
    private fun accountPlaylists(result: MethodChannel.Result) {
        hostScope.launch {
            container().youtubeDlRepository.fetchAccountPlaylists().fold(
                onSuccess = { items ->
                    result.success(items.map { mediaToMap(it) })
                },
                onFailure = {
                    result.error(
                        "ACCOUNT_PLAYLISTS_FAILED",
                        it.message ?: "No se pudieron traer tus playlists",
                        null
                    )
                }
            )
        }
    }

    private fun createAccountPlaylist(
        call: MethodCall,
        result: MethodChannel.Result
    ) {
        hostScope.launch {
            val args = callArgs(call)
            val title = (args["title"] as? String).orEmpty()
            val videoIds = (args["videoIds"] as? List<*>)
                .orEmpty().filterIsInstance<String>()
            container().youtubeDlRepository
                .createAccountPlaylist(title, videoIds).fold(
                    onSuccess = { result.success(mediaToMap(it)) },
                    onFailure = {
                        result.error(
                            "ACCOUNT_PLAYLIST_CREATE_FAILED",
                            it.message ?: "No se pudo crear la playlist",
                            null
                        )
                    }
                )
        }
    }

    private fun addToAccountPlaylist(
        call: MethodCall,
        result: MethodChannel.Result
    ) {
        hostScope.launch {
            val args = callArgs(call)
            val playlistId = (args["playlistId"] as? String).orEmpty()
            val videoIds = (args["videoIds"] as? List<*>)
                .orEmpty().filterIsInstance<String>()
            container().youtubeDlRepository
                .addToAccountPlaylist(playlistId, videoIds).fold(
                    onSuccess = { result.success(true) },
                    onFailure = {
                        result.error(
                            "ACCOUNT_PLAYLIST_ADD_FAILED",
                            it.message ?: "No se pudo agregar a la playlist",
                            null
                        )
                    }
                )
        }
    }

    // 5.5: abre un álbum/single/EP/playlist. Dart manda el media
    // PLANO en args (con browseId/browseParams); el host devuelve
    // encabezado real + pistas (ver fetchCollectionPage).
    private fun getCollection(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                val seed = mediaFromJson(args)
                val browseId = (args["browseId"] as? String)
                    ?.takeIf { it.isNotBlank() } ?: seed.browseId
                if (browseId.isNullOrBlank()) {
                    result.error(
                        "COLLECTION_FAILED",
                        "La colección no trae browseId",
                        null
                    )
                    return@launch
                }
                val page = container().youtubeDlRepository.fetchCollectionPage(
                    seed.copy(
                        browseId = browseId,
                        browseParams = (args["browseParams"] as? String)
                            ?: seed.browseParams
                    )
                )
                page.fold(
                    onSuccess = { result.success(collectionPageToMap(it)) },
                    onFailure = {
                        result.error(
                            "COLLECTION_FAILED",
                            it.message ?: "No se pudo abrir la colección",
                            null
                        )
                    }
                )
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "COLLECTION_FAILED",
                        t.message ?: "No se pudo abrir la colección",
                        null
                    )
                }
            }
        }
    }

    // 5.5: perfil real del artista registrado (browse de YTM).
    private fun getArtistPage(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                val seed = mediaFromJson(args)
                val browseId = (args["browseId"] as? String)
                    ?.takeIf { it.isNotBlank() }
                    ?: seed.browseId ?: seed.artistBrowseId
                if (browseId.isNullOrBlank()) {
                    result.error(
                        "ARTIST_FAILED",
                        "El artista no trae browseId",
                        null
                    )
                    return@launch
                }
                val page = container().youtubeDlRepository
                    .fetchArtistPage(browseId, seed)
                page.fold(
                    onSuccess = { result.success(artistPageToMap(it)) },
                    onFailure = {
                        result.error(
                            "ARTIST_FAILED",
                            it.message ?: "No se pudo abrir el artista",
                            null
                        )
                    }
                )
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "ARTIST_FAILED",
                        t.message ?: "No se pudo abrir el artista",
                        null
                    )
                }
            }
        }
    }

    // 5.5: artista registrado por nombre exacto; null si no hay
    // match exacto (nunca un canal/perfil cualquiera).
    private fun resolveArtist(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val name = (callArgs(call)["name"] as? String).orEmpty()
                if (name.isBlank()) {
                    result.success(null)
                    return@launch
                }
                val found = container().youtubeDlRepository
                    .resolveArtist(name)
                found.fold(
                    onSuccess = { item ->
                        result.success(item?.let { mediaToMap(it) })
                    },
                    onFailure = {
                        AppLog.logAction(
                            this@MainActivity,
                            "resolveArtist FALLO: ${it.message}"
                        )
                        result.success(null)
                    }
                )
            } catch (t: Throwable) {
                AppLog.logAction(
                    this@MainActivity,
                    "resolveArtist FALLO: ${t.message}"
                )
                runCatching { result.success(null) }
            }
        }
    }

    // 5.5: compartir real con el selector del sistema. True SOLO
    // si el chooser se lanzó; sin app que reciba, false visible.
    private fun shareText(call: MethodCall, result: MethodChannel.Result) {
        val args = callArgs(call)
        val text = (args["text"] as? String).orEmpty()
        val title = (args["title"] as? String)?.takeIf { it.isNotBlank() }
        if (text.isBlank()) {
            result.success(false)
            return
        }
        try {
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, text)
                if (title != null) putExtra(Intent.EXTRA_SUBJECT, title)
            }
            startActivity(Intent.createChooser(sendIntent, title))
            result.success(true)
        } catch (t: ActivityNotFoundException) {
            AppLog.logAction(
                this,
                "shareText FALLO: sin app para compartir (${t.message})"
            )
            result.success(false)
        } catch (t: Throwable) {
            AppLog.logAction(this, "shareText FALLO: ${t.message}")
            result.success(false)
        }
    }

    // 5.5: biblioteca del usuario (favoritos/deseos/listas) como
    // JSON en el DataStore EXISTENTE del único AppContainer
    // (clave user_library_v1 en UserPreferencesRepository).
    private fun getUserLibrary(result: MethodChannel.Result) {
        hostScope.launch {
            try {
                result.success(
                    container().preferencesRepository.getUserLibraryJson()
                )
            } catch (t: Throwable) {
                AppLog.logAction(
                    this@MainActivity,
                    "getUserLibrary FALLO: ${t.message}"
                )
                runCatching { result.success(null) }
            }
        }
    }

    private fun saveUserLibrary(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val json = callArgs(call)["json"] as? String
                if (json == null) {
                    result.success(false)
                    return@launch
                }
                container().preferencesRepository.saveUserLibraryJson(json)
                result.success(true)
            } catch (t: Throwable) {
                AppLog.logAction(
                    this@MainActivity,
                    "saveUserLibrary FALLO: ${t.message}"
                )
                runCatching { result.success(false) }
            }
        }
    }

    private fun resolveStreamUrl(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                // OJO: Dart manda los campos del media PLANOS en args
                // ({...media.toJson(), 'isVideo': ...}), NO anidados
                // bajo una clave "media". El mapa de args ES el media.
                val mediaMap = args
                val isVideo = args["isVideo"] as? Boolean ?: false
                val media = mediaFromJson(mediaMap)
                // Las locales se abren como archivo local, no como
                // stream: el id "local:<entityId>" las delata.
                val isLocal = (mediaMap["isLocal"] as? Boolean) == true ||
                    media.id.startsWith("local:")
                if (isLocal) {
                    result.error("LOCAL", "Local file, not a stream", null)
                    return@launch
                }
                val url = container().youtubeDlRepository.resolveStreamUrl(media, isVideo)
                url.fold(
                    onSuccess = { result.success(mapOf("url" to it)) },
                    onFailure = {
                        result.error(
                            "RESOLVE_FAILED",
                            it.message ?: "No se pudo resolver el stream",
                            null
                        )
                    }
                )
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "RESOLVE_FAILED",
                        t.message ?: "Error al resolver el stream",
                        null
                    )
                }
            }
        }
    }

    // Fase 3.12: pre-resuelve + pre-bufferea las primeras canciones
    // visibles de Inicio/Buscar (Dart manda máx. 3). Fire-and-forget:
    // el trabajo corre en el job del host; la respuesta solo confirma
    // que se recibió. Lista vacía = cancelar el pre-buffer en vuelo
    // (el usuario cambió de lista o de pantalla). Cada ítem trae su
    // isVideo propio (el mapa de Dart lo incluye): un video no se
    // resuelve como audio ni al revés.
    private fun prebufferVisible(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                val items = (args["items"] as? List<*>)
                    ?.mapNotNull { (it as? Map<*, *>)?.entries?.associate { (k, v) -> k.toString() to v } }
                    ?.map { mediaFromJson(it) to ((it["isVideo"] as? Boolean) ?: false) }
                    .orEmpty()
                playerHost().prebufferVisible(items)
                result.success(true)
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "PREBUFFER_FAILED",
                        t.message ?: "No se pudo pre-bufferear",
                        null
                    )
                }
            }
        }
    }

    private fun getHomeLayout(result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val prefs = container().preferencesRepository.preferencesFlow.first()
                val entries = parseHomeLayout(prefs.homeLayout)
                result.success(entries.map { mapOf("id" to it.id, "visible" to it.visible) })
            } catch (t: Throwable) {
                // Sin preferencias legibles, orden de fábrica.
                val entries = parseHomeLayout(emptyList())
                result.success(entries.map { mapOf("id" to it.id, "visible" to it.visible) })
            }
        }
    }

    private fun setHomeLayout(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                // Ocultos con "-" delante, igual que en DataStore.
                val ids = (args["ids"] as? List<*>)
                    ?.mapNotNull { it as? String }.orEmpty()
                container().preferencesRepository.setHomeLayout(ids)
                result.success(true)
            } catch (t: Throwable) {
                result.error(
                    "LAYOUT_FAILED",
                    t.message ?: "No se pudo guardar el layout",
                    null
                )
            }
        }
    }

    // ---- Reproductor (fase 3) ----

    // Operación simple del reproductor (sin respuesta de datos): corre
    // en el scope del host y contesta true al terminar.
    private fun runPlayerOp(
        result: MethodChannel.Result,
        op: () -> Unit,
    ) {
        hostScope.launch {
            try {
                op()
                result.success(true)
            } catch (t: Throwable) {
                result.error(
                    "PLAYER_FAILED",
                    t.message ?: "Falló la operación del reproductor",
                    null
                )
            }
        }
    }

    private fun playStream(call: MethodCall, result: MethodChannel.Result) {
        val args = callArgs(call)
        val media = mediaFromJson(args)
        val isVideo = args["isVideo"] as? Boolean ?: false
        val fromSearch = args["fromSearch"] as? Boolean ?: false
        val orderedCollection = args["orderedCollection"] as? Boolean ?: false
        val radio = args["radio"] as? Boolean ?: false
        val radioTitle = args["radioTitle"] as? String
        val queueContext = (args["queue"] as? List<*>)
            ?.mapNotNull { (it as? Map<*, *>)?.entries?.associate { (k, v) -> k.toString() to v } }
            ?.map { mediaFromJson(it) }
            .orEmpty()
        // Una playlist/álbum/artista (browseId) no es una canción: Dart ya
        // no lo manda a reproducir; si llega, error visible, no silencio.
        if (media.browseId != null) {
            result.error("BROWSE", "Es una lista, no una canción", null)
            return
        }
        // Locales: id "local:<entityId>" → archivo de Room, no stream.
        val isLocal = (args["isLocal"] as? Boolean) == true ||
            media.id.startsWith("local:")
        if (isLocal) {
            val downloadId = media.id.removePrefix("local:")
            playerHost().playLocal(downloadId) { ok, message ->
                if (ok) result.success(true)
                else result.error("PLAY_FAILED", message ?: "No se pudo reproducir", null)
            }
            return
        }
        playerHost().playStream(media, isVideo, queueContext, fromSearch, orderedCollection, radio, radioTitle) { ok, message ->
            if (ok) result.success(true)
            else result.error("PLAY_FAILED", message ?: "No se pudo cargar la canción", null)
        }
    }

    // +134: convertir la pista actual a video/canción en el
    // mismo segundo, conservando la cola.
    private fun switchCurrentTrack(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        val args = callArgs(call)
        val media = mediaFromJson(args)
        val isVideo = args["isVideo"] as? Boolean ?: false
        val positionMs = (args["positionMs"] as? Number)?.toLong() ?: 0L
        if (media.browseId != null) {
            result.error("BROWSE", "Es una lista, no una canción", null)
            return
        }
        playerHost().switchCurrentTrack(media, isVideo, positionMs) { ok, message ->
            if (ok) result.success(true)
            else result.error(
                "SWITCH_FAILED",
                message ?: "No se pudo convertir",
                null
            )
        }
    }

    // 1.0.9+101: Reproducir siguiente justo tras la actual.
    private fun playNext(call: MethodCall, result: MethodChannel.Result) {
        val args = callArgs(call)
        val media = mediaFromJson(args)
        if (media.browseId != null) {
            result.error("BROWSE", "Es una lista, no una canción", null)
            return
        }
        playerHost().playNext(media) { ok, message ->
            if (ok) result.success(true)
            else result.error(
                "PLAY_NEXT_FAILED",
                message ?: "No se pudo poner como siguiente",
                null
            )
        }
    }

    // +143 Live TikTok: pedido del chat al final de la cola.
    private fun addToQueue(call: MethodCall, result: MethodChannel.Result) {
        val args = callArgs(call)
        val media = mediaFromJson(args)
        if (media.browseId != null) {
            result.error("BROWSE", "Es una lista, no una canción", null)
            return
        }
        playerHost().addToQueue(media) { ok, message ->
            if (ok) result.success(true)
            else result.error(
                "ADD_TO_QUEUE_FAILED",
                message ?: "No se pudo agregar a la cola",
                null
            )
        }
    }

    private fun fetchAutoplay(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                val videoId = (args["videoId"] as? String).orEmpty()
                val limit = (args["limit"] as? Number)?.toInt() ?: 15
                if (videoId.isBlank()) {
                    result.success(emptyList<Map<String, Any?>>())
                    return@launch
                }
                val items = container().youtubeDlRepository
                    .fetchAutoplay(videoId, limit)
                result.success(items.map { mediaToMap(it) })
            } catch (t: Throwable) {
                result.success(emptyList<Map<String, Any?>>())
            }
        }
    }

    private fun fetchLyrics(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                val videoId = (args["videoId"] as? String).orEmpty()
                val title = (args["title"] as? String).orEmpty()
                val artist = (args["artist"] as? String).orEmpty()
                val durationMs = (args["durationMs"] as? Number)?.toLong() ?: 0L
                if (videoId.isBlank()) {
                    result.error("NO_LYRICS", "Sin videoId, no hay letra", null)
                    return@launch
                }
                val lyrics = container().youtubeDlRepository
                    .fetchLyrics(videoId, title, artist, durationMs)
                lyrics.fold(
                    onSuccess = { result.success(lyricsResultToMap(it)) },
                    onFailure = {
                        result.error(
                            "NO_LYRICS",
                            it.message ?: "Sin letra para esta canción",
                            null
                        )
                    }
                )
            } catch (t: Throwable) {
                result.error(
                    "NO_LYRICS",
                    t.message ?: "No se pudo pedir la letra",
                    null
                )
            }
        }
    }

    // Hoja Audio info (fase 3.4): metadata real de la canción que suena.
    private fun getAudioInfo(result: MethodChannel.Result) {
        hostScope.launch {
            try {
                result.success(playerHost().getAudioInfo())
            } catch (t: Throwable) {
                result.error(
                    "AUDIO_INFO_FAILED",
                    t.message ?: "No se pudo leer la info del audio",
                    null
                )
            }
        }
    }

    // Selector de salida de audio del sistema (fase 3.5, botón del
    // reproductor y Ajustes > Reproducción; CRASH 3.5 corregido en
    // 3.6). MediaRouter muestra el diálogo del sistema con teléfono
    // y Bluetooth. Requiere androidx.mediarouter:mediarouter
    // (build.gradle.kts) y que la actividad sea FlutterFragmentActivity
    // (supportFragmentManager). Sin Cast: el Cast/DLNA/FCast real
    // sigue en fase 5.
    //
    // CAUSA DEL CRASH 3.5 (log del teléfono, NO hipótesis: 2 veces
    // idéntico, 17:10:55 y 17:17:05, `CRASH en hilo main` en
    // action_plain.log justo tras tocar el botón):
    // `IllegalArgumentException: background can not be translucent: #0`.
    // El diálogo del selector (`MediaRouteChooserDialog`, un
    // `AppCompatDialog`) se crea desde la actividad Flutter, cuya
    // ventana es translúcida, y su fondo de ventana resuelve a
    // transparente (#0): el diálogo no acepta fondo translúcido y
    // tira EN SU CONSTRUCTOR. El tiro ocurre al ejecutar la
    // transacción del fragmento, DESPUÉS del `commit()` y FUERA del
    // try/catch de aquí — por eso la app se cerraba al tocar el botón
    // aunque el `show()` no tirara nada. La línea que buscar en el
    // crash.log si vuelve a pasar:
    // `IllegalArgumentException: background can not be translucent: #0`.
    // (Nota: el primer diagnóstico — `IllegalStateException` por tema
    // AppCompat en `createSubDecor()` — era una hipótesis contra el
    // código de la librería, no lo que pasó: el log muestra otra
    // excepción. El tema AppCompat se mantiene como defensa, pero el
    // arreglo real es el fondo opaco.)
    //
    // ARREGLO (dos capas, ninguna confía en la otra):
    // 1) El diálogo se crea con tema AppCompat COMPLETO y fondo opaco
    // (`Theme_AppCompat_Dialog`) vía `ThemedChooserFragment`
    // (`onCreateChooserDialog`), y `onCreateDialog` pone el fondo de
    // la ventana EXPLÍCITO a un color opaco.
    // 2) `NormalTheme` pasa a descender de
    // `Theme.AppCompat.Light.NoActionBar` (styles.xml): cualquier
    // diálogo AppCompat futuro (p. ej. el de Cast en fase 5) hereda
    // los atributos y no vuelve a caer por lo mismo.
    // Además: si el fragmento ya está abierto no se vuelve a mostrar
    // (doble toque), si la actividad se está cerrando no se intenta, y
    // la transacción usa `commitAllowingStateLoss` (sin "after
    // onSaveInstanceState"). Si TODO falla, error visible al Dart y
    // mensaje honesto en vez de cerrar la app.
    private fun showSystemOutputSwitcher(result: MethodChannel.Result) {
        try {
            if (isFinishing || isDestroyed) {
                result.error(
                    "OUTPUT_FAILED",
                    "La actividad se está cerrando",
                    null,
                )
                return
            }
            val fm = supportFragmentManager
            if (fm.findFragmentByTag(OUTPUT_SWITCHER_TAG) != null) {
                result.success(true)
                return
            }
            fm.beginTransaction()
                .add(ThemedChooserFragment(), OUTPUT_SWITCHER_TAG)
                .commitAllowingStateLoss()
            result.success(true)
        } catch (t: Throwable) {
            result.error(
                "OUTPUT_FAILED",
                t.message ?: "No se pudo abrir el selector de salida",
                null
            )
        }
    }

    // Ajustes > Registros (fase 3.5): compartir action_plain.log, el
    // registro confiable (AppLog lo escribe a archivo plano en
    // getExternalFilesDir; el de Descargas por MediaStore falla en
    // silencio en algunos builds). FileProvider solo expone cache-path /
    // files-path / external-path (file_paths.xml): el log vive en
    // getExternalFilesDir, así que se copia al caché y se comparte la
    // copia con ACTION_SEND. Sin log, error visible, no silencio.
    // Fase 3.10 (diagnóstico real): el usuario reporta que Compartir
    // no hace nada (ni chooser ni SnackBar) y tuvo que pegar el
    // registro a mano dos veces. Antes el fallo volvía como
    // result.error y Dart mostraba un mensaje genérico ("Aún no hay
    // registro para compartir") aunque el archivo SÍ existiera, así
    // que el motivo quedaba sin diagnosticar. Ahora cada intento deja
    // su motivo en el registro ("registro: compartir intento…") y
    // vuelve como mapa {ok, reason}: la app muestra el motivo real.
    // Los motivos posibles: sin archivo (LOG_MISSING), o excepción
    // en copyTo/getUriForFile/startActivity (SHARE_FAILED con el
    // mensaje real). Si el chooser se abre, el motivo ya no es este
    // método: es el receptor (Muse) o el SnackBar invisible.
    private fun shareLog(result: MethodChannel.Result) {
        val logFile = File(
            getExternalFilesDir(null),
            AppLog.PLAIN_ACTION_LOG_NAME
        )
        AppLog.logAction(
            this,
            "registro: compartir intento (existe=${logFile.exists()}, ${logFile.length()} bytes)"
        )
        if (!logFile.exists() || logFile.length() == 0L) {
            AppLog.logAction(this, "registro: compartir FALLO sin registro")
            result.success(
                mapOf(
                    "ok" to false,
                    "reason" to "Aún no hay registro en el teléfono"
                )
            )
            return
        }
        try {
            val shareFile = File(cacheDir, AppLog.PLAIN_ACTION_LOG_NAME)
            logFile.copyTo(shareFile, overwrite = true)
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                shareFile
            )
            // Fase 3.8: ClipData con la URI. Antes el intent llevaba
            // solo EXTRA_STREAM + FLAG_GRANT_READ_URI_PERMISSION y el
            // registro NO llegaba a Muse (el usuario tuvo que pegarlo
            // a mano): algunos receptores exigen que la URI vaya
            // también en ClipData para que el permiso de lectura
            // aplique. El archivo es la copia real de action_plain.log.
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                clipData = ClipData.newUri(contentResolver, "registro", uri)
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(intent, "Compartir registro"))
            AppLog.logAction(
                this,
                "registro: compartido (${shareFile.length()} bytes)"
            )
            result.success(mapOf("ok" to true))
        } catch (t: Throwable) {
            AppLog.logAction(this, "registro: compartir FALLO ${t.message}")
            result.success(
                mapOf(
                    "ok" to false,
                    "reason" to "No se pudo abrir el selector: ${t.message ?: "error"}"
                )
            )
        }
    }

    // Fase 3.10: "Copiar registro" (Ajustes > Registros). El host
    // lee action_plain.log y devuelve el texto (últimos ~200 KB);
    // Dart lo pone en el portapapeles. No depende del chooser ni de
    // la app receptora: si Compartir falla, este es el camino que
    // siempre funciona. Null si no hay registro (Dart avisa
    // "Aún no hay registro"); error solo si no se pudo leer.
    private fun getLogText(result: MethodChannel.Result) {
        try {
            val logFile = File(
                getExternalFilesDir(null),
                AppLog.PLAIN_ACTION_LOG_NAME
            )
            if (!logFile.exists() || logFile.length() == 0L) {
                AppLog.logAction(this, "registro: copiar FALLO sin registro")
                result.success(null)
                return
            }
            val size = logFile.length()
            val start = maxOf(0L, size - LOG_TEXT_MAX_BYTES)
            val bytes = RandomAccessFile(logFile, "r").use { raf ->
                raf.seek(start)
                val buf = ByteArray((size - start).toInt())
                raf.readFully(buf)
                buf
            }
            var text = String(bytes, Charsets.UTF_8)
            if (start > 0) {
                // Cortado a mitad de línea: quitar la primera línea
                // parcial para que el texto empiece limpio.
                val nl = text.indexOf('\n')
                if (nl >= 0) text = text.substring(nl + 1)
            }
            AppLog.logAction(this, "registro: copiado (${text.length} caracteres)")
            result.success(text)
        } catch (t: Throwable) {
            AppLog.logAction(this, "registro: copiar FALLO ${t.message}")
            result.error("COPY_FAILED", t.message ?: "No se pudo leer el registro", null)
        }
    }

    // Estado del reproductor: ticker de 250 ms que emite el mapa
    // completo SOLO si algo cambió (sin pista: emite una vez el estado
    // vacío y luego calla, para no recomponer Dart 4 veces por segundo
    // sin motivo). La letra interpola la posición en Dart desde estos
    // anclajes, así que 250 ms bastan.
    private fun registerPlayerStateEventChannel(flutterEngine: FlutterEngine) {
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PLAYER_STATE_CHANNEL,
        ).setStreamHandler(object : EventChannel.StreamHandler {
            private var job: Job? = null

            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                job = hostScope.launch {
                    var last: Map<String, Any?>? = null
                    try {
                        val pm = container().playerManager
                        while (true) {
                            val map = playerStateToMap(
                                pm.state.value,
                                pm.positionMs.value,
                                // Formato de la pista ACTUAL: al pasar
                                // con siguiente a otra canción, la
                                // etiqueta sigue a esa pista.
                                pm.state.value.current?.formatInfo,
                                playerHost().radioActive,
                                playerHost().radioTitle,
                                playerHost().radioLoading,
                                playerHost().radioError
                            )
                            if (map != last) {
                                last = map
                                runCatching { events.success(map) }
                            }
                            // Widget de inicio (1.0.13+126): cubre
                            // la sesión restaurada en pausa, antes
                            // de que PlaybackService exista. La
                            // sincronización ignora repetidos.
                            PocoyiWidgetSync.update(
                                this@MainActivity,
                                pm.state.value
                            )
                            delay(250)
                        }
                    } catch (t: Throwable) {
                        runCatching {
                            events.success(
                                playerStateToMap(
                                    djfaraon.pocoyitube.music.player.PlayerState(),
                                    0L,
                                    null
                                )
                            )
                        }
                    }
                }
            }

            override fun onCancel(arguments: Any?) {
                job?.cancel()
                job = null
            }
        })
    }

    // ---- Actualización dentro de la app (sideload desde GitHub) ----

    // Abre el instalador del sistema para el APK en `path` (Dart ya lo
    // descargó al caché de la app). El FileProvider ya está declarado en
    // el manifest (autoridad "<applicationId>.fileprovider", cache-path
    // en file_paths.xml). Sin Play Store: in_app_update no sirve aquí.
    private fun installApk(call: MethodCall, result: MethodChannel.Result) {
        try {
            val path = (call.arguments as? Map<*, *>)?.get("path") as? String
            val file = path?.let { File(it) }
            if (file == null || !file.exists()) {
                result.error(
                    "APK_MISSING",
                    "El archivo de la actualización no está en el teléfono. " +
                        "Vuelve a descargarla.",
                    null
                )
                return
            }
            if (file.length() < 1_000_000L) {
                result.error(
                    "APK_INCOMPLETE",
                    "La descarga quedó incompleta (${file.length()} bytes). " +
                        "Revisa tu conexión y vuelve a intentarlo.",
                    null
                )
                return
            }
            // 1.0: validar que el archivo ES un APK instalable de esta
            // app antes de abrir el instalador. Antes, un archivo
            // corrupto/incompleto o de otra arquitectura llegaba al
            // instalador (o ni eso) y la UI solo decía el genérico
            // "no se pudo abrir el instalador".
            @Suppress("DEPRECATION")
            val archive = packageManager.getPackageArchiveInfo(file.absolutePath, 0)
            if (archive == null) {
                result.error(
                    "APK_INVALID",
                    "El archivo descargado no es un APK válido. " +
                        "Vuelve a descargarlo.",
                    null
                )
                return
            }
            if (archive.packageName != packageName) {
                result.error(
                    "APK_WRONG_PACKAGE",
                    "El archivo descargado es de otra app " +
                        "(${archive.packageName}). Vuelve a descargarlo.",
                    null
                )
                return
            }
            @Suppress("DEPRECATION")
            val archiveCode = archive.versionCode
            @Suppress("DEPRECATION")
            val installedCode =
                packageManager.getPackageInfo(packageName, 0).versionCode
            if (archiveCode < installedCode) {
                result.error(
                    "APK_DOWNGRADE",
                    "El archivo descargado es de una versión anterior a " +
                        "la instalada y Android no deja bajar de versión. " +
                        "Descarga la actualización desde Ajustes.",
                    null
                )
                return
            }
            if (!canInstallPackages()) {
                result.error(
                    "INSTALL_PERMISSION",
                    "Falta el permiso de instalar apps desconocidas " +
                        "para PocoyiTUBE Music.",
                    null
                )
                return
            }
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                file
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                // Samsung/One UI: el instalador lee la URI desde el
                // ClipData; sin esto a veces abre y muere sin acceso
                // al archivo aunque vaya el flag de permiso.
                clipData = ClipData.newRawUri("pocoyitube-update", uri)
            }
            val installers = packageManager.queryIntentActivities(
                intent,
                PackageManager.MATCH_DEFAULT_ONLY
            )
            if (installers.isEmpty()) {
                result.error(
                    "NO_INSTALLER",
                    "Este teléfono no tiene instalador de paquetes " +
                        "disponible para abrir el APK.",
                    null
                )
                return
            }
            for (installer in installers) {
                grantUriPermission(
                    installer.activityInfo.packageName,
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION
                )
            }
            startActivity(intent)
            result.success(true)
        } catch (t: ActivityNotFoundException) {
            result.error(
                "NO_INSTALLER",
                "No se encontró el instalador del sistema en este teléfono.",
                null
            )
        } catch (t: Throwable) {
            result.error(
                "INSTALL_FAILED",
                "No se pudo abrir el instalador: " +
                    (t.message ?: t.javaClass.simpleName),
                null
            )
        }
    }

    // ¿Puede esta app pedir instalar APKs? (Ajuste "Instalar apps
    // desconocidas", API 26+. En API 24/25 no existe el API: el ajuste
    // era global y el sistema decide al instalar.)
    private fun canInstallPackages(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            packageManager.canRequestPackageInstalls()
        } else {
            true
        }

    // Abre Ajustes del sistema en "Instalar apps desconocidas" para esta
    // app. Al volver, Dart reintenta la descarga (vuelve a preguntar el
    // permiso).
    private fun openUnknownSourcesSettings(result: MethodChannel.Result) {
        try {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            result.success(true)
        } catch (t: Throwable) {
            result.error(
                "SETTINGS_FAILED",
                t.message ?: "No se pudo abrir Ajustes",
                null
            )
        }
    }

    // ---- Descargas (fase 4) ----

    // 4.3 (Bug C): foto actual de Room para Dart. El EventChannel emite
    // en vivo, pero si su job muere o el provider se re-suscribe, Dart
    // necesita la lista actual sin esperar al siguiente cambio: al
    // abrir Biblioteca/Descargas y al encolar una descarga, la fila
    // aparece aunque el canal esté atascado.
    private fun getDownloads(result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val list = container().database.downloadDao()
                    .observeAllDownloads().first()
                result.success(list.map { downloadEntityToMap(it) })
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "DOWNLOADS_FAILED",
                        t.message ?: "No se pudo leer las descargas",
                        null
                    )
                }
            }
        }
    }

    // Encola una descarga con yt-dlp. Dart manda el media plano +
    // mode/audioFormat/audioBitrate/videoFormat/videoHeight/
    // flacBitDepth (la hoja de descarga). Devuelve el id "dl_…".
    private fun startDownload(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                val media = mediaFromJson(args)
                if (media.id.isBlank()) {
                    // 4.2: el motivo real al registro (ver el catch
                    // de abajo): antes el fallo era silencioso.
                    AppLog.logAction(
                        this@MainActivity,
                        "descarga: no se pudo iniciar: sin canción para descargar"
                    )
                    result.error("DOWNLOAD_FAILED", "Sin canción para descargar", null)
                    return@launch
                }
                val mode = when ((args["mode"] as? String)?.uppercase()) {
                    "VIDEO" -> DownloadMode.VIDEO
                    else -> DownloadMode.AUDIO
                }
                val audioFormat = runCatching {
                    AudioFormatOption.valueOf(
                        (args["audioFormat"] as? String)?.uppercase() ?: "MP3"
                    )
                }.getOrDefault(AudioFormatOption.MP3)
                val videoFormat = runCatching {
                    VideoFormatOption.valueOf(
                        (args["videoFormat"] as? String)?.uppercase() ?: "MP4"
                    )
                }.getOrDefault(VideoFormatOption.MP4)
                val bitrate = (args["audioBitrate"] as? String) ?: "320"
                val audioQuality = defaultAudioQualities()
                    .firstOrNull { it.audioBitrate == "${bitrate}K" }
                    ?: defaultAudioQualities().first()
                val videoHeight = (args["videoHeight"] as? Number)?.toInt()
                val videoQuality = defaultVideoQualities()
                    .firstOrNull { it.heightLimit == videoHeight }
                    ?: defaultVideoQualities().first()
                val flacBits = (args["flacBitDepth"] as? Number)?.toInt() ?: 16
                val config = DownloadConfig(
                    media = media,
                    mode = mode,
                    videoFormat = videoFormat,
                    audioFormat = audioFormat,
                    selectedQuality = if (mode == DownloadMode.VIDEO) {
                        videoQuality
                    } else {
                        audioQuality
                    },
                    embedMetadata = true,
                    includeSubtitles = false,
                    flacBitDepth = flacBits.coerceIn(16, 32)
                )
                val id = container().downloadManager.enqueueDownload(config)
                AppLog.logAction(
                    this@MainActivity,
                    "descarga: encolada $id (${media.title})"
                )
                result.success(id)
            } catch (t: Throwable) {
                // 4.2: el motivo real al registro (antes solo volvía
                // como PlatformException y Dart lo tragaba: el fallo
                // era silencioso para el usuario).
                AppLog.logAction(
                    this@MainActivity,
                    "descarga: no se pudo iniciar: ${t.message ?: "No se pudo iniciar la descarga"}"
                )
                runCatching {
                    result.error(
                        "DOWNLOAD_FAILED",
                        t.message ?: "No se pudo iniciar la descarga",
                        null
                    )
                }
            }
        }
    }

    private fun mediaPermissions(): Array<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            arrayOf(
                Manifest.permission.READ_MEDIA_AUDIO,
                Manifest.permission.READ_MEDIA_VIDEO
            )
        } else {
            arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
        }

    private fun notificationPermissions(): Array<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            arrayOf(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            emptyArray()
        }

    private fun permissionsGranted(permissions: Array<String>): Boolean =
        permissions.all {
            ContextCompat.checkSelfPermission(this, it) ==
                PackageManager.PERMISSION_GRANTED
        }

    private fun initialPermissionsMap(): Map<String, Any?> {
        val media = mediaPermissions()
        val notifications = notificationPermissions()
        return mapOf(
            "mediaGranted" to permissionsGranted(media),
            "notificationsGranted" to permissionsGranted(notifications),
            "mediaRequired" to media.isNotEmpty(),
            "notificationsRequired" to notifications.isNotEmpty()
        )
    }

    private fun requestInitialPermission(
        permissions: Array<String>,
        requestCode: Int,
        result: MethodChannel.Result
    ) {
        if (permissions.isEmpty() || permissionsGranted(permissions)) {
            result.success(true)
            return
        }
        if (pendingPermissionResults.containsKey(requestCode)) {
            result.error(
                "PERMISSION_BUSY",
                "Ya hay una solicitud de permiso abierta.",
                null
            )
            return
        }
        pendingPermissionResults[requestCode] = result
        runCatching { requestPermissions(permissions, requestCode) }
            .onFailure { error ->
                pendingPermissionResults.remove(requestCode)
                result.error(
                    "PERMISSION_FAILED",
                    error.message ?: "No se pudo pedir el permiso.",
                    null
                )
            }
    }

    private fun getDownloadFolder(result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val state = DownloadFolder.current(
                    this@MainActivity,
                    container().preferencesRepository
                )
                result.success(state.toMap())
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "DOWNLOAD_FOLDER_FAILED",
                        t.message ?: "No se pudo leer la carpeta de descargas.",
                        null
                    )
                }
            }
        }
    }

    private fun chooseDownloadFolder(result: MethodChannel.Result) {
        if (pendingDownloadFolderResult != null) {
            result.error(
                "DOWNLOAD_FOLDER_BUSY",
                "Ya hay un selector de carpeta abierto.",
                null
            )
            return
        }
        pendingDownloadFolderResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addCategory(Intent.CATEGORY_DEFAULT)
                addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                        Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
                )
            }
            startActivityForResult(intent, DOWNLOAD_FOLDER_REQUEST)
        } catch (t: Throwable) {
            pendingDownloadFolderResult = null
            result.error(
                "DOWNLOAD_FOLDER_FAILED",
                t.message ?: "No se pudo abrir el selector de carpeta.",
                null
            )
        }
    }

    private fun clearDownloadFolder(result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val state = DownloadFolder.clear(
                    this@MainActivity,
                    container().preferencesRepository
                )
                result.success(state.toMap())
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "DOWNLOAD_FOLDER_FAILED",
                        t.message
                            ?: "No se pudo volver a la carpeta predeterminada.",
                        null
                    )
                }
            }
        }
    }

    private fun cancelDownload(call: MethodCall, result: MethodChannel.Result) {
        // 5.1: esperar a que Room tenga el CANCELLED antes de
        // responder; Dart refresca Biblioteca al volver de aquí.
        hostScope.launch {
            try {
                val id = (callArgs(call)["downloadId"] as? String).orEmpty()
                if (id.isBlank()) {
                    result.error("DOWNLOAD_FAILED", "Sin id de descarga", null)
                    return@launch
                }
                container().downloadManager.cancelDownload(id)
                result.success(true)
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "DOWNLOAD_FAILED",
                        t.message ?: "No se pudo cancelar la descarga",
                        null
                    )
                }
            }
        }
    }

    private fun deleteDownload(call: MethodCall, result: MethodChannel.Result) {
        // 5.1: esperar a que el registro salga de Room antes de
        // responder; Dart refresca Biblioteca al volver de aquí.
        hostScope.launch {
            try {
                val id = (callArgs(call)["downloadId"] as? String).orEmpty()
                if (id.isBlank()) {
                    result.error("DOWNLOAD_FAILED", "Sin id de descarga", null)
                    return@launch
                }
                container().downloadManager.deleteRecord(id)
                result.success(true)
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "DOWNLOAD_FAILED",
                        t.message ?: "No se pudo borrar la descarga",
                        null
                    )
                }
            }
        }
    }

    private fun retryDownload(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val id = (callArgs(call)["downloadId"] as? String).orEmpty()
                if (id.isBlank()) {
                    result.error("DOWNLOAD_FAILED", "Sin id de descarga", null)
                    return@launch
                }
                val newId = container().downloadManager.retryDownload(id)
                if (newId != null) {
                    result.success(newId)
                } else {
                    result.error(
                        "DOWNLOAD_FAILED",
                        "Esa descarga no se puede reintentar",
                        null
                    )
                }
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "DOWNLOAD_FAILED",
                        t.message ?: "No se pudo reintentar la descarga",
                        null
                    )
                }
            }
        }
    }

    // ---- Descargas Mornye (4.5) ----
    //
    // Dart hace toda la HTTP (Mornye /api/v1 + Subsonic /rest) y la
    // bajada del archivo al caché; el host solo toca Room + MediaStore,
    // igual que el import de la Kotlin. La fila aparece en vivo en
    // Biblioteca/Descargas por el canal 4.4 (Flow de Room).
    //
    // El `videoId` queda vacío a propósito: el reintento del host
    // (`DownloadManager.retryDownload`) reconstruye una config yt-dlp
    // y eso no aplica a Mornye; una fila Mornye fallida se vuelve a
    // bajar desde su hoja (con otra plataforma o por YouTube).

    private fun startMornyeDownload(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                val title = (args["title"] as? String).orEmpty()
                if (title.isBlank()) {
                    result.error("MORNYE_FAILED", "Sin canción para descargar", null)
                    return@launch
                }
                val downloadId = "dl_${UUID.randomUUID().toString().take(8)}"
                val entity = DownloadEntity(
                    id = downloadId,
                    videoId = "",
                    title = title,
                    channel = (args["channel"] as? String).orEmpty(),
                    thumbnailUrl = (args["thumbnailUrl"] as? String).orEmpty(),
                    sourceUrl = "",
                    mode = DownloadMode.AUDIO.name,
                    formatExt = (args["formatExt"] as? String)
                        .orEmpty().ifBlank { "FLAC" }.uppercase(),
                    qualityLabel = (args["qualityLabel"] as? String)
                        .orEmpty().ifBlank { "FLAC" },
                    status = DownloadStatus.QUEUED.value,
                    progress = 0f,
                    statusLine = "Mornye: ${(args["providerName"] as? String).orEmpty()} — en cola..."
                )
                container().database.downloadDao().upsert(entity)
                // Servicio en primer plano: la notificación sigue el
                // progreso de Room y la descarga sobrevive al segundo
                // plano (igual que yt-dlp). Se apaga solo cuando ya
                // no hay descargas activas.
                runCatching {
                    val intent = Intent(
                        this@MainActivity,
                        DownloadForegroundService::class.java
                    )
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                }
                AppLog.logAction(
                    this@MainActivity,
                    "mornye: descarga encolada $downloadId ($title)"
                )
                result.success(downloadId)
            } catch (t: Throwable) {
                AppLog.logAction(
                    this@MainActivity,
                    "mornye: no se pudo encolar: ${t.message ?: "error"}"
                )
                runCatching {
                    result.error(
                        "MORNYE_FAILED",
                        t.message ?: "No se pudo iniciar la descarga",
                        null
                    )
                }
            }
        }
    }

    private fun updateMornyeDownloadProgress(
        call: MethodCall,
        result: MethodChannel.Result
    ) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                val id = (args["downloadId"] as? String).orEmpty()
                if (id.isBlank()) {
                    result.error("MORNYE_FAILED", "Sin id de descarga", null)
                    return@launch
                }
                val progress = ((args["progress"] as? Number)?.toFloat() ?: 0f)
                    .coerceIn(0f, 100f)
                val line = (args["line"] as? String).orEmpty()
                container().database.downloadDao().updateProgress(
                    id = id,
                    status = DownloadStatus.DOWNLOADING.value,
                    progress = progress,
                    eta = -1L,
                    line = line.take(120)
                )
                result.success(true)
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "MORNYE_FAILED",
                        t.message ?: "No se pudo actualizar el progreso",
                        null
                    )
                }
            }
        }
    }

    private fun finishMornyeDownload(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                val id = (args["downloadId"] as? String).orEmpty()
                val cachePath = (args["cachePath"] as? String).orEmpty()
                val fileName = (args["fileName"] as? String).orEmpty()
                val relativePath = (args["relativePath"] as? String).orEmpty()
                    .ifBlank { "Music/PocoyiTUBE Music" }
                val sizeBytes = (args["sizeBytes"] as? Number)?.toLong() ?: 0L
                if (id.isBlank() || cachePath.isBlank() || fileName.isBlank()) {
                    result.error(
                        "MORNYE_FAILED",
                        "Faltan datos para guardar el archivo",
                        null
                    )
                    return@launch
                }
                val sourceFile = File(cachePath)
                if (!sourceFile.exists()) {
                    result.error(
                        "MORNYE_FAILED",
                        "El archivo descargado ya no está en el caché",
                        null
                    )
                    return@launch
                }
                val chosen = DownloadFolder.publish(
                    context = this@MainActivity,
                    preferences = container().preferencesRepository,
                    sourceFile = sourceFile,
                    displayName = fileName,
                    mimeType = MimeTypeMap.getSingleton()
                        .getMimeTypeFromExtension(
                            fileName.substringAfterLast('.', "").lowercase()
                        ) ?: "audio/*"
                )
                val published = if (chosen != null) {
                    chosen.uri.toString() to chosen.displayPath
                } else {
                    publishMornyeFile(sourceFile, fileName, relativePath)
                }
                container().database.downloadDao().markCompleted(
                    id = id,
                    status = DownloadStatus.COMPLETED.value,
                    fileUri = published.first,
                    filePath = published.second,
                    sizeBytes = sizeBytes,
                    line = "Guardado: $fileName"
                )
                AppLog.logAction(
                    this@MainActivity,
                    "mornye: descarga completada $id -> $fileName"
                )
                result.success(published.first ?: published.second)
            } catch (t: Throwable) {
                AppLog.logAction(
                    this@MainActivity,
                    "mornye: no se pudo guardar: ${t.message ?: "error"}"
                )
                runCatching {
                    result.error(
                        "MORNYE_FAILED",
                        t.message ?: "No se pudo guardar el archivo",
                        null
                    )
                }
            }
        }
    }

    // Publica el archivo del caché en la biblioteca del dispositivo
    // (MediaStore, Music/PocoyiTUBE Music/<Artista>/<Álbum>). Espejo
    // de `publishToDeviceLibrary` en YoutubeDlRepository, pero con la
    // ruta relativa que trae el `path` de Subsonic. Devuelve
    // (contentUri, ruta visible).
    private fun publishMornyeFile(
        sourceFile: File,
        fileName: String,
        relativePath: String
    ): Pair<String?, String> {
        val ext = fileName.substringAfterLast('.', "").lowercase()
        val mimeType = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
            ?: "audio/*"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            val collection = MediaStore.Audio.Media.getContentUri(
                MediaStore.VOLUME_EXTERNAL_PRIMARY
            )
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val targetUri = resolver.insert(collection, values)
                ?: throw IllegalStateException(
                    "No se pudo crear el archivo en la biblioteca"
                )
            resolver.openOutputStream(targetUri)?.use { out ->
                FileInputStream(sourceFile).use { input -> input.copyTo(out) }
            }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(targetUri, values, null, null)
            return targetUri.toString() to "$relativePath/$fileName"
        }
        // Android < 10: escritura directa a la carpeta pública.
        val destDir = File(
            Environment.getExternalStoragePublicDirectory(
                Environment.DIRECTORY_MUSIC
            ),
            relativePath.removePrefix("Music/")
        ).apply { if (!exists()) mkdirs() }
        val dest = File(destDir, fileName)
        FileInputStream(sourceFile).use { input ->
            FileOutputStream(dest).use { out -> input.copyTo(out) }
        }
        return null to dest.absolutePath
    }

    private fun failMornyeDownload(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val args = callArgs(call)
                val id = (args["downloadId"] as? String).orEmpty()
                if (id.isBlank()) {
                    result.error("MORNYE_FAILED", "Sin id de descarga", null)
                    return@launch
                }
                val cancelled = args["cancelled"] as? Boolean ?: false
                val error = (args["error"] as? String).orEmpty()
                if (cancelled) {
                    container().database.downloadDao().markFailed(
                        id = id,
                        status = DownloadStatus.CANCELLED.value,
                        error = null,
                        line = "Descarga cancelada"
                    )
                } else {
                    container().database.downloadDao().markFailed(
                        id = id,
                        status = DownloadStatus.FAILED.value,
                        error = error.ifBlank { "Falló la descarga" },
                        line = "Falló la descarga"
                    )
                }
                AppLog.logAction(
                    this@MainActivity,
                    "mornye: descarga ${if (cancelled) "cancelada" else "FALLO"} $id: $error"
                )
                result.success(true)
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "MORNYE_FAILED",
                        t.message ?: "No se pudo marcar el fallo",
                        null
                    )
                }
            }
        }
    }

    // ---- Compartir desde YouTube (fase 4) ----

    // Datos del video de un enlace (yt-dlp --dump-single-json): la
    // hoja de descarga flotante lo usa al compartir desde YouTube.
    private fun fetchVideoDetails(call: MethodCall, result: MethodChannel.Result) {
        hostScope.launch {
            try {
                val url = (callArgs(call)["url"] as? String).orEmpty()
                if (url.isBlank()) {
                    result.error("NO_VIDEO", "Sin enlace", null)
                    return@launch
                }
                val details = container().youtubeDlRepository.fetchVideoDetails(url)
                details.fold(
                    onSuccess = { result.success(mediaToMap(it)) },
                    onFailure = {
                        result.error(
                            "NO_VIDEO",
                            it.message ?: "No se pudo leer el video",
                            null
                        )
                    }
                )
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "NO_VIDEO",
                        t.message ?: "No se pudo leer el video",
                        null
                    )
                }
            }
        }
    }

    // Enlace compartido del arranque en frío (se consume una sola vez).
    private fun getPendingShareUrl(result: MethodChannel.Result) {
        val url = pendingShareUrl
        pendingShareUrl = null
        result.success(url)
    }

    // Extrae el enlace de YouTube del intent (ACTION_SEND con texto o
    // ACTION_VIEW con la URL). En caliente se empuja a Dart en vivo
    // por el canal; en frío queda pendiente para getPendingShareUrl.
    private fun handleShareIntent(intent: Intent) {
        val raw = when (intent.action) {
            Intent.ACTION_SEND -> intent.getStringExtra(Intent.EXTRA_TEXT)
            Intent.ACTION_VIEW -> intent.dataString
            else -> null
        } ?: return
        val url = runCatching {
            container().youtubeDlRepository.extractYoutubeUrl(raw)
        }.getOrNull() ?: return
        pendingShareUrl = url
        AppLog.logAction(this, "share: enlace recibido $url")
        runCatching { hostChannel?.invokeMethod("onShareUrl", url) }
    }

    // ---- Importar las descargas de la versión Kotlin (fase 4) ----

    private fun importKotlinDownloads(result: MethodChannel.Result) {
        hostScope.launch {
            try {
                result.success(importKotlinDownloadsInternal())
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "IMPORT_FAILED",
                        t.message ?: "No se pudo importar",
                        null
                    )
                }
            }
        }
    }

    // Una sola vez (bandera en DataStore): escanea MediaStore en
    // busca de los audios de Music/PocoyiTUBE Music y de la carpeta
    // vieja Music/LiquidDrop, y los registra como COMPLETED para que
    // aparezcan en Biblioteca y suenen local. Si falta el permiso,
    // lo pide y el import corre al concederlo (onRequestPermissionsResult).
    private suspend fun importKotlinDownloadsInternal(): Map<String, Any?> {
        val prefs = container().preferencesRepository
        // 4.1: rellenar las portadas que faltan a las descargas ya
        // importadas (la 4.0 las dejó con `thumbnailUrl` vacío, así que
        // en Quick play salían con el ♪). Una sola vez, solo si ya se
        // puede leer el audio; sin permiso todavía no se marca y se
        // reintenta al abrir de nuevo.
        if (!prefs.isThumbnailsBackfilled()) {
            val canRead = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.READ_MEDIA_AUDIO
                ) == PackageManager.PERMISSION_GRANTED
            if (canRead) {
                LiquidDropApp.awaitEngineReady()
                val dao = container().database.downloadDao()
                val fixed = backfillMissingThumbnails(dao)
                prefs.setThumbnailsBackfilled()
                if (fixed > 0) {
                    AppLog.logAction(
                        this,
                        "import: $fixed portadas recuperadas de archivos importados"
                    )
                }
            }
        }
        if (prefs.isKotlinImportDone()) {
            return mapOf("imported" to 0, "already" to true)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.READ_MEDIA_AUDIO
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                requestPermissions(
                    arrayOf(Manifest.permission.READ_MEDIA_AUDIO),
                    KOTLIN_IMPORT_PERMISSION_REQUEST
                )
                return mapOf("imported" to 0, "permissionNeeded" to true)
            }
        }
        LiquidDropApp.awaitEngineReady()
        val dao = container().database.downloadDao()
        val existingUris = dao.getAllFileUris().toSet()
        val imported = scanKotlinAudioFiles(existingUris, dao)
        prefs.setKotlinImportDone()
        AppLog.logAction(
            this,
            "import: $imported archivos importados de la versión Kotlin"
        )
        return mapOf("imported" to imported, "already" to false)
    }

    private suspend fun scanKotlinAudioFiles(
        existingUris: Set<String>,
        dao: DownloadDao
    ): Int {
        val uri = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.DISPLAY_NAME,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.SIZE,
            MediaStore.Audio.Media.DATA
        )
        val selection = "${MediaStore.Audio.Media.RELATIVE_PATH} LIKE ? " +
            "OR ${MediaStore.Audio.Media.RELATIVE_PATH} LIKE ?"
        val args = arrayOf("Music/PocoyiTUBE Music/%", "Music/LiquidDrop/%")
        var count = 0
        runCatching {
            contentResolver.query(uri, projection, selection, args, null)?.use { cursor ->
                val idCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                val nameCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DISPLAY_NAME)
                val titleCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
                val artistCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
                val sizeCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.SIZE)
                val dataCol = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATA)
                while (cursor.moveToNext()) {
                    val mediaId = cursor.getLong(idCol)
                    val contentUri = ContentUris.withAppendedId(uri, mediaId).toString()
                    if (contentUri in existingUris) continue
                    val displayName = cursor.getString(nameCol).orEmpty()
                    val title = cursor.getString(titleCol)?.takeIf { it.isNotBlank() }
                        ?: displayName.substringBeforeLast('.')
                    val artist = cursor.getString(artistCol).orEmpty()
                    val size = cursor.getLong(sizeCol)
                    val path = cursor.getString(dataCol).orEmpty()
                    val ext = displayName.substringAfterLast('.', "")
                        .uppercase().ifBlank { "MP3" }
                    // 4.1: la carátula incrustada del archivo (los de
                    // yt-dlp la llevan). Sin ella la tarjeta queda con
                    // el ♪; con ella Dart la muestra con Image.file.
                    val downloadId = "restored_$mediaId"
                    val thumbnailUrl = extractEmbeddedArt(path, downloadId)
                        ?: ""
                    dao.upsert(
                        DownloadEntity(
                            id = downloadId,
                            videoId = "",
                            title = title,
                            channel = artist,
                            thumbnailUrl = thumbnailUrl,
                            sourceUrl = "",
                            mode = DownloadMode.AUDIO.name,
                            formatExt = ext,
                            qualityLabel = "Importado",
                            status = DownloadStatus.COMPLETED.value,
                            progress = 100f,
                            statusLine = "Importado de la versión Kotlin",
                            fileUri = contentUri,
                            filePath = path,
                            fileSizeBytes = size
                        )
                    )
                    count++
                }
            }
        }
        return count
    }

    // 4.1: carátula incrustada de un archivo de audio. Los archivos
    // que baja yt-dlp llevan la miniatura incrustada; se extrae y se
    // guarda como JPEG (máx. 1024 px de lado, 4.2: antes 512 y en el
    // reproductor completo se veía borrosa) en files/covers, y esa
    // ruta es la `thumbnailUrl` que Dart muestra con Image.file.
    // Si el archivo no trae arte (o no se puede leer), null: la
    // tarjeta se queda con el ♪. Nunca tumba el import.
    private fun extractEmbeddedArt(filePath: String, downloadId: String): String? {
        if (filePath.isBlank()) return null
        if (!filePath.startsWith("content://") && !File(filePath).exists()) {
            return null
        }
        return runCatching {
            val retriever = MediaMetadataRetriever()
            try {
                if (filePath.startsWith("content://")) {
                    retriever.setDataSource(this, Uri.parse(filePath))
                } else {
                    retriever.setDataSource(filePath)
                }
                val bytes = retriever.embeddedPicture ?: return null
                val bounds = BitmapFactory.Options()
                    .apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                val maxSide = maxOf(bounds.outWidth, bounds.outHeight)
                var sample = 1
                while (maxSide / sample > 1024) sample *= 2
                val opts = BitmapFactory.Options()
                    .apply { inSampleSize = sample }
                val bitmap =
                    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
                        ?: return null
                val coversDir = File(filesDir, "covers")
                    .apply { if (!exists()) mkdirs() }
                val outFile = File(coversDir, "$downloadId.jpg")
                FileOutputStream(outFile).use { out ->
                    bitmap.compress(Bitmap.CompressFormat.JPEG, 90, out)
                }
                if (!bitmap.isRecycled) bitmap.recycle()
                outFile.absolutePath
            } finally {
                runCatching { retriever.release() }
            }
        }.getOrNull()
    }

    // 4.1: rellenar la portada de las descargas completadas que la
    // importaron vacía (la 4.0 dejó `thumbnailUrl = ""` en las de la
    // Kotlin). 4.2: además se RE-EXTRAEN las portadas que ya existen
    // pero quedaron a 512 px (el tope de la 4.1): con el tope nuevo
    // de 1024 se vuelven a sacar del archivo y se pisan en el mismo
    // archivo, así la biblioteca que ya tiene el usuario también
    // gana calidad. Extrae la carátula incrustada del archivo y la
    // guarda. Devuelve cuántas se rellenaron o mejoraron.
    private suspend fun backfillMissingThumbnails(dao: DownloadDao): Int {
        var fixed = 0
        runCatching {
            val all = dao.observeAllDownloads().first()
            for (entity in all) {
                if (entity.status != DownloadStatus.COMPLETED.value) continue
                val path = entity.fileUri ?: entity.filePath.orEmpty()
                if (path.isBlank()) continue
                val existing = entity.thumbnailUrl.orEmpty()
                if (existing.isBlank()) {
                    val art = extractEmbeddedArt(path, entity.id) ?: continue
                    dao.upsert(entity.copy(thumbnailUrl = art))
                    fixed++
                } else if (existing.startsWith(filesDir.absolutePath)) {
                    // Portada local ya guardada: si es de la 4.1
                    // (lado mayor ≤ 512), se re-extrae a 1024 en el
                    // mismo archivo; la `thumbnailUrl` no cambia.
                    val side = imageMaxSide(existing) ?: continue
                    if (side > 512) continue
                    extractEmbeddedArt(path, entity.id) ?: continue
                    fixed++
                }
            }
        }
        return fixed
    }

    // Lado mayor de un JPEG en disco (null si no se puede leer).
    private fun imageMaxSide(path: String): Int? {
        return runCatching {
            val bounds = BitmapFactory.Options()
                .apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) null
            else maxOf(bounds.outWidth, bounds.outHeight)
        }.getOrNull()
    }

    // ---- Registro desde Dart (fase 4) ----

    // Dart no escribe action_plain.log: esta línea deja el motivo real
    // (p. ej. el error de Dio del actualizador) en el registro del
    // teléfono, que es el que el usuario comparte.
    private fun logLine(call: MethodCall, result: MethodChannel.Result) {
        val message = (callArgs(call)["message"] as? String).orEmpty()
        if (message.isNotBlank()) AppLog.logAction(this, message)
        result.success(true)
    }

    // ---- Salida de audio (fase 4) ----

    // Rutas reales de MediaRouter (teléfono/Bluetooth/Cast) + la
    // actual. La hoja de salida las lista; el EventChannel las
    // actualiza en vivo. `startDiscovery` es perezoso: nada de Cast
    // se toca hasta abrir la hoja.
    private fun getAudioRoutes(result: MethodChannel.Result) {
        hostScope.launch {
            try {
                container().audioOutputManager.startDiscovery()
                result.success(audioRoutesMap())
            } catch (t: Throwable) {
                runCatching {
                    result.error(
                        "ROUTES_FAILED",
                        t.message ?: "No se pudieron listar las salidas",
                        null
                    )
                }
            }
        }
    }

    private fun audioRoutesMap(): Map<String, Any?> {
        val manager = container().audioOutputManager
        val current = manager.route.value
        return mapOf(
            "current" to mapOf(
                "label" to current.label,
                "kind" to current.kind.name,
                "isCasting" to current.isCasting
            ),
            "routes" to manager.routes.value.map { route ->
                mapOf(
                    "id" to route.id,
                    "name" to route.name,
                    "kind" to route.kind.name,
                    "isSelected" to route.isSelected,
                    "isCast" to route.isCast
                )
            }
        )
    }

    private fun selectAudioRoute(call: MethodCall, result: MethodChannel.Result) {
        try {
            val routeId = (callArgs(call)["routeId"] as? String).orEmpty()
            val ok = container().audioOutputManager.selectRoute(routeId)
            if (ok) {
                result.success(true)
            } else {
                result.error(
                    "ROUTE_FAILED",
                    "Esa salida ya no está disponible",
                    null
                )
            }
        } catch (t: Throwable) {
            result.error(
                "ROUTE_FAILED",
                t.message ?: "No se pudo cambiar la salida",
                null
            )
        }
    }

    private fun castDisconnect(result: MethodChannel.Result) {
        try {
            container().audioOutputManager.disconnect()
            result.success(true)
        } catch (t: Throwable) {
            result.error(
                "CAST_FAILED",
                t.message ?: "No se pudo desconectar",
                null
            )
        }
    }

    // Espeja el sink remoto al PlayerManager: mientras se castea,
    // play/pausa/seek van al TV; al desconectar, el PlayerManager
    // reanuda en local desde la posición del receptor. Una sola vía
    // (este flujo): el callback onRemoteDisconnected queda sin usar
    // para no reanudar dos veces.
    private fun observeRemoteSink() {
        hostScope.launch {
            var previous: RemoteSink? = null
            try {
                val manager = container().audioOutputManager
                manager.onCastEnded = {
                    container().playerManager.next()
                }
                manager.remoteSinkFlow.collect { sink ->
                    val pm = container().playerManager
                    if (sink != null && previous == null) {
                        pm.remoteSink = sink
                        pm.remoteUrlResolver = { uri ->
                            manager.remoteUrlFor(uri)
                        }
                        pm.loadRemoteCurrent()
                        AppLog.logAction(
                            this@MainActivity,
                            "cast: sesión activa, canción actual al TV"
                        )
                    } else if (sink == null && previous != null) {
                        val (positionMs, wasPlaying) = manager.lastRemoteState()
                        pm.resumeLocalAfterCast(positionMs, wasPlaying)
                        AppLog.logAction(
                            this@MainActivity,
                            "cast: sesión cerrada, vuelta al teléfono en ${positionMs}ms"
                        )
                    }
                    previous = sink
                }
            } catch (t: Throwable) {
                AppLog.logAction(
                    this@MainActivity,
                    "cast: observador FALLO ${t.message}"
                )
            }
        }
    }

    // Salida de audio: emite el mapa de rutas al suscribirse y en
    // cada cambio (el EventChannel vacío de la fase 3 dejaba la hoja
    // sin datos). La ruta de audio ya no es un canal vacío.
    private fun registerAudioRouteEventChannel(flutterEngine: FlutterEngine) {
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            AUDIO_ROUTE_CHANNEL,
        ).setStreamHandler(object : EventChannel.StreamHandler {
            private var job: Job? = null

            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                job = hostScope.launch {
                    try {
                        val manager = container().audioOutputManager
                        manager.startDiscovery()
                        manager.routes.collect {
                            runCatching { events.success(audioRoutesMap()) }
                        }
                    } catch (t: Throwable) {
                        runCatching { events.success(emptyMap<String, Any?>()) }
                    }
                }
            }

            override fun onCancel(arguments: Any?) {
                job?.cancel()
                job = null
            }
        })
    }

    // ---- Utilidades ----

    private fun callArgs(call: MethodCall): Map<String, Any?> =
        (call.arguments as? Map<*, *>)?.entries
            ?.associate { (k, v) -> k.toString() to v }
            ?: emptyMap()

    private fun emptySearchResult(): Map<String, Any?> = mapOf(
        "songs" to emptyList<Any>(),
        "videos" to emptyList<Any>(),
        "albums" to emptyList<Any>(),
        "playlists" to emptyList<Any>(),
        "artists" to emptyList<Any>(),
        // Compatibilidad con lectores viejos de "lists".
        "lists" to emptyList<Any>()
    )

    // 4.4: la lista de descargas se colecciona de Room UNA sola vez
    // en un SharedFlow con replay=1. Antes cada onListen del
    // EventChannel arrancaba su propia colección del Flow de Room y
    // cada onCancel la mataba: con los re-suscribes de Dart (bump al
    // abrir la pantalla, al encolar, y los 3 bumps de las secciones al
    // montar) el alta/baja del canal dejaba el job muerto y la UI se
    // quedaba con la lista vieja hasta reiniciar — la descarga sí
    // bajaba y el borrado sí borraba en Room, pero nada lo publicaba
    // (por eso el registro de la 4.3 no muestra ni "completada" ni
    // "FALLO" para dl_22af7604: Room sí la tenía, el canal no la
    // emitió). Ahora la colección vive mientras viva la actividad
    // (SharingStarted.Eagerly: no depende de que haya suscriptores) y
    // cada suscripción recibe la última lista al instante; el onCancel
    // solo mata el reenvío, nunca la colección.
    private val downloadsSharedFlow: SharedFlow<List<Map<String, Any?>>> by lazy {
        flow {
            while (true) {
                try {
                    emitAll(
                        container().database.downloadDao().observeAllDownloads()
                            .map { list -> list.map { downloadEntityToMap(it) } }
                    )
                } catch (t: kotlinx.coroutines.CancellationException) {
                    throw t
                } catch (t: Throwable) {
                    AppLog.logAction(
                        this@MainActivity,
                        "descargas: canal FALLO (${t.message}), reintentando en 1 s"
                    )
                    delay(1_000)
                }
            }
        }.shareIn(hostScope, SharingStarted.Eagerly, replay = 1)
    }

    // Descargas: emite la lista actual de Room al suscribirse y cada
    // cambio después. Sin esto Dart se queda en "cargando" para siempre
    // (el canal vacío no emitía nada). La fase 4 lo amplía con las
    // acciones cancelar/borrar/reintentar.
    private fun registerDownloadsEventChannel(flutterEngine: FlutterEngine) {
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DOWNLOADS_CHANNEL,
        ).setStreamHandler(object : EventChannel.StreamHandler {
            private var job: Job? = null

            // 4.4: aquí solo se REENVÍA `downloadsSharedFlow` (la
            // colección de Room vive aparte y nunca muere por el
            // alta/baja del canal). El SharedFlow reemite la última
            // lista al suscribirse, así que Dart la recibe al instante
            // aunque se haya suscrito tarde: la descarga completada y
            // el borrado aparecen en vivo, sin reiniciar.
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                job?.cancel()
                job = hostScope.launch {
                    downloadsSharedFlow.collect { list ->
                        runCatching { events.success(list) }
                    }
                }
            }

            override fun onCancel(arguments: Any?) {
                job?.cancel()
                job = null
            }
        })
    }

    private fun registerEmptyEventChannel(
        flutterEngine: FlutterEngine,
        name: String,
    ) {
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            name,
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                // TODO (fase 3/4/5): suscribir el Flow nativo y emitir
                // por `events.success(...)`. Por ahora no emite nada.
            }

            override fun onCancel(arguments: Any?) {
                // TODO (fase 3/4/5): cancelar la suscripción al Flow.
            }
        })
    }
}
