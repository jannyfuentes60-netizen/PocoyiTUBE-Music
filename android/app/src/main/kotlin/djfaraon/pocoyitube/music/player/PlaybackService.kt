package djfaraon.pocoyitube.music.player

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.Rating
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import androidx.media3.session.SessionCommand
import androidx.media3.session.SessionResult
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.SettableFuture
import djfaraon.pocoyitube.music.LiquidDropApp
import djfaraon.pocoyitube.music.MainActivity
import djfaraon.pocoyitube.music.util.AppLog
import djfaraon.pocoyitube.music.widget.PocoyiWidgetSync
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

// Multimedia REAL (v1.10): la sesión de Media3 con su notificación
// de medios. Antes el servicio solo tenía su notificación básica
// ("PocoyiTUBE Music / Reproduciendo") y la sesión se creaba perezosa
// al primer contcancióndor, así que la canción NO aparecía en la pantalla de
// bloqueo, la bandeja de notificaciones, el Bluetooth ni Android Auto.
// Ahora la sesión se crea al arrancar el servicio y Media3 publica la
// notificación MediaStyle con portada en alta resolución, título,
// artista, duración, posición y controles (play/pausa, anterior,
// siguiente), y el sistema la muestra en todos sus controles de medios.
@OptIn(UnstableApi::class)
class PlaybackService : MediaSessionService() {

    private var mediaSession: MediaSession? = null
    private var playerManager: PlayerManager? = null
    private var widgetScope: CoroutineScope? = null
    private var widgetJob: Job? = null
    private var deckCallback: ((androidx.media3.exoplayer.ExoPlayer) -> Unit)? = null

    override fun onCreate() {
        // (v1.12.0) Cierre limpio por falta de RAM: si el sistema
        // reinicia el servicio tras matar el proceso y algo falla al
        // arrancar (sesión, notificación, reproductor), el servicio se
        // apaga solo con stopSelf() en vez de tumbar la app — un crash
        // aquí es el que produce el diálogo "continúa fallando" al
        // morir por RAM. El fallo queda en last_action.log.
        try {
            onCreateInner()
        } catch (e: Exception) {
            AppLog.logAction(this, "PlaybackService onCreate FALLO: ${e.message} (cierre limpio)")
            runCatching { mediaSession?.release() }
            mediaSession = null
            stopSelf()
        }
    }

    private fun onCreateInner() {
        super.onCreate()
        // Android exige startForeground() poco después de
        // startForegroundService(). Si eso se deja solo en manos del
        // notification manager de Media3 y la reproducción tarda en
        // arrancar, el sistema mata la app con
        // ForegroundServiceDidNotStartInTimeException (eso pasó al dar
        // play a una local). Por eso el servicio se pone en primer plano
        // aquí mismo, con una notificación básica que Media3 reemplaza
        // por la del medio en cuanto empieza a sonar (mismo id 1001).
        createChannel()
        startForeground(NOTIFICATION_ID, buildNotification())
        // Notificación de medios de Media3 en el mismo canal y con el
        // mismo id: al sonar la primera canción reemplaza a la básica.
        setMediaNotificationProvider(
            DefaultMediaNotificationProvider.Builder(this)
                .setNotificationId(NOTIFICATION_ID)
                .setChannelId(CHANNEL_ID)
                .build()
        )
        // Sesión creada desde el arranque (no perezosa): los controles
        // del sistema la ven en cuanto hay algo sonando. Tocar la
        // notificación abre la app.
        val playerManager = (application as LiquidDropApp).container.playerManager
        this.playerManager = playerManager
        val sessionActivity = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE
        )
        mediaSession = MediaSession.Builder(this, ExternalControlsPlayer(this, playerManager))
            .setSessionActivity(sessionActivity)
            .setCallback(PocoyiSessionCallback(playerManager))
            .build()
        // REGISTRAR la sesión en el servicio (v1.10.1): construirla NO
        // basta. Sin addSession(), el MediaNotificationManager de Media3
        // jamás se crea (es lazy y solo nace en addSession/onGetSession)
        // y la notificación MediaStyle nunca se publica: One UI no ve
        // tarjeta viva y cae al slot de reanudación ("última canción",
        // sin título ni portada). El startForeground manual de arriba
        // se queda: el manager reemplaza esa notificación plana por la
        // de medios con el mismo id 1001 en cuanto suena la canción.
        addSession(mediaSession!!)
        // Decks DJ de AutoMix: al terminar una mezcla el deck
        // entrante queda como principal (sin seek de entrega, para
        // que la canción no se regrese unos milisegundos). La sesión
        // debe apuntar al deck nuevo o los controles externos y la
        // notificación seguirían hablando con el deck apagado.
        val callback: (androidx.media3.exoplayer.ExoPlayer) -> Unit = { deck ->
            runCatching {
                mediaSession?.setPlayer(
                    ExternalControlsPlayer(this, playerManager, deck)
                )
                AppLog.logAction(
                    this,
                    "sesión: deck publicado " +
                        (deck.currentMediaItem?.mediaMetadata?.title ?: "?")
                )
            }.onFailure {
                AppLog.logAction(
                    this,
                    "PlaybackService setPlayer FALLO: ${it.message}"
                )
            }
        }
        deckCallback = callback
        playerManager.onActiveDeckChanged = callback
        // Widget de inicio (1.0.13+126): el servicio vive mientras
        // hay canción cargada, también con la app en segundo plano
        // o la actividad muerta. PocoyiWidgetSync ignora estados
        // repetidos, así que colectar el flujo no cuesta por tick.
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        widgetScope = scope
        widgetJob = scope.launch {
            playerManager.state.collect { state ->
                PocoyiWidgetSync.update(this@PlaybackService, state)
            }
        }
    }

    // Fase 3.10: no reiniciar el servicio tras una muerte por RAM.
    // MediaSessionService es START_STICKY: el sistema lo recrea en
    // segundo plano y el startForeground() de onCreateInner falla con
    // "mAllowStartForeground false" (el registro lo muestra en cada
    // reinicio de la app: 21:05:58, 21:47:45, 22:10:55). Sin
    // reproducción no hay nada que mostrar: el servicio solo debe
    // vivir cuando la app lo arranca para sonar
    // (PlayerManager.startPlaybackService). El arranque normal no
    // cambia: startForegroundService() sigue llegando y onCreate
    // sigue poniendo el servicio en primer plano.
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        return START_NOT_STICKY
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? =
        mediaSession

    // 1.0.1: pausar con audífonos/bocina NO debe cerrar la app.
    // Media3 1.5.1 baja el servicio de primer plano en cuanto
    // playWhenReady pasa a false (MediaNotificationManager.
    // shouldRunInForeground exige playWhenReady) y el
    // onTaskRemoved por defecto hace stopSelf() si no hay
    // reproducción en curso: pausado + tarea fuera = servicio
    // muerto, sesión liberada y proceso a caché, que One UI mata
    // enseguida. Resultado para el usuario: pausar con los
    // audífonos cerraba la app y el mismo botón ya no reanudaba.
    // Con una canción cargada, la pausa solo pausa: el servicio se
    // queda en primer plano con su notificación de medios y la
    // sesión viva para reanudar con el mismo botón. Sin canción
    // cargada sí se apaga, como antes.
    override fun onUpdateNotification(
        session: MediaSession,
        startInForegroundRequired: Boolean
    ) {
        val hasCurrent = playerManager?.state?.value?.current != null
        super.onUpdateNotification(
            session,
            startInForegroundRequired || hasCurrent
        )
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        val hasCurrent = playerManager?.state?.value?.current != null
        AppLog.logAction(
            this,
            "PlaybackService onTaskRemoved (canción cargada=$hasCurrent)"
        )
        if (!hasCurrent) {
            super.onTaskRemoved(rootIntent)
            return
        }
        // Sin super: el de Media3 haría stopSelf() al estar
        // pausado. Se reafirma primer plano (si no, el sistema
        // puede tumbar un servicio en segundo plano sin tarea) y
        // la sesión queda viva para el botón de los audífonos.
        runCatching { startForeground(NOTIFICATION_ID, buildNotification()) }
    }

    override fun onDestroy() {
        AppLog.logAction(this, "PlaybackService onDestroy")
        // Solo limpiar si sigue siendo NUESTRO callback: un
        // servicio viejo muriendo no debe borrar el del nuevo
        // (1.0.8+93, Samsung quedaba con el deck viejo).
        if (playerManager?.onActiveDeckChanged === deckCallback) {
            playerManager?.onActiveDeckChanged = null
        }
        widgetJob?.cancel()
        widgetJob = null
        widgetScope?.cancel()
        widgetScope = null
        mediaSession?.release()
        mediaSession = null
        super.onDestroy()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Reproducción",
                NotificationManager.IMPORTANCE_LOW
            )
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .createNotificationChannel(channel)
        }
    }

    private fun buildNotification(): Notification =
        NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle("PocoyiTUBE Music")
            .setContentText("Reproduciendo")
            .setOngoing(true)
            .build()

    companion object {
        private const val CHANNEL_ID = "pocoyitube_playback"
        private const val NOTIFICATION_ID = 1001
    }
}

/**
 * Callback de la sesión para el panel de medios del sistema (One UI
 * "Salida multimedia", pantalla de bloqueo, Bluetooth, Android Auto).
 *
 * El video de Mornye muestra en ese panel: portada, título, artista,
 * progreso, estrella de "me gusta", anterior / play / siguiente y
 * shuffle. Portada, título, artista y progreso ya vienen de los
 * metadatos que pone PlayerManager (`toMediaItem`) y de los comandos
 * por defecto del reproductor; lo que faltaba era la estrella:
 *
 * * La estrella solo aparece si la sesión anuncia el comando de
 *   rating (`COMMAND_CODE_SESSION_SET_RATING`). Sin anunciarlo, el
 *   panel no la dibuja y `onSetRating` jamás llega.
 * * Al tocarla, alterna el like de la canción actual: el mismo
 *   `toggleLike()` del reproductor (y de la estrella del reproductor
 *   completo en Flutter).
 *
 * Estado de la estrella (llena/vacía): lo lee el sistema de
 * `MediaMetadata.userRating` de la canción actual. Eso lo pone
 * PlayerManager al construir los metadatos, NO este archivo: hasta
 * que PlayerManager lo ponga, la estrella aparece pero siempre
 * vacía. Pendiente en ese frente.
 *
 * Shuffle: NO se anuncia aquí a propósito. El shuffle de la app es
 * de cola (PlayerManager reordena su propia cola y la vuelve a poner
 * en ExoPlayer); si la sesión anunciara `SET_SHUFFLE_MODE`, el
 * sistema lo mandaría a ExoPlayer, que reordenaría su timeline por
 * su cuenta y desincronizaría la cola (`currentIndex`,
 * `onMediaItemTransition`). Publicar el botón sin poder reportar su
 * estado real sería peor que no tenerlo: tocarlo no se reflejaría.
 * El arreglo correcto vive en PlayerManager (sincronizar
 * `player.shuffleModeEnabled` con un `ShuffleOrder` identidad, o
 * exponer el estado del shuffle a la sesión).
 */
@OptIn(UnstableApi::class)
private class PocoyiSessionCallback(
    private val playerManager: PlayerManager,
) : MediaSession.Callback {

    override fun onConnect(
        session: MediaSession,
        controller: MediaSession.ControllerInfo,
    ): MediaSession.ConnectionResult {
        // Se conservan los comandos de sesión por defecto
        // (`DEFAULT_SESSION_COMMANDS`) y solo se agrega el de rating.
        val commands = MediaSession.ConnectionResult.DEFAULT_SESSION_COMMANDS
            .buildUpon()
            .add(SessionCommand.COMMAND_CODE_SESSION_SET_RATING)
            .build()
        return MediaSession.ConnectionResult.AcceptedResultBuilder(session)
            .setAvailableSessionCommands(commands)
            .build()
    }

    override fun onSetRating(
        session: MediaSession,
        controller: MediaSession.ControllerInfo,
        rating: Rating,
    ): ListenableFuture<SessionResult> {
        // La estrella es un "me gusta" sin más: alterna el like de la
        // canción actual, sea corazón o porcentaje lo que mande el panel.
        playerManager.toggleLike()
        val result = SettableFuture.create<SessionResult>()
        result.set(SessionResult(SessionResult.RESULT_SUCCESS))
        return result
    }
}

/**
 * 1.0 oficial: controles de dispositivos externos (botones de
 * audífonos/bocinas con cable y Bluetooth, AVRCP de bocina/carro,
 * pantalla de bloqueo y notificación multimedia).
 *
 * En local todo se delega al ExoPlayer de siempre: la sesión ya
 * publica título, artista, portada, posición y cola reales desde su
 * timeline. Al castear, el ExoPlayer local está pausado y los
 * comandos externos deben mandar sobre el receptor, no sobre el
 * teléfono: por eso play/pausa/seek/siguiente/anterior se desvían
 * al PlayerManager, que ya sabe hablar con el sink remoto. Sin
 * esto, picarle play a la bocina mientras se castea arrancaba la
 * canción en el teléfono a la vez que en el TV.
 */
@OptIn(UnstableApi::class)
private class ExternalControlsPlayer(
    private val context: Context,
    private val playerManager: PlayerManager,
    deck: androidx.media3.exoplayer.ExoPlayer = playerManager.player,
) : ForwardingPlayer(deck) {
    // 1.0.8+93: TODO comando externo pasa por PlayerManager, no
    // solo en Cast. Antes delegaba directo al deck saliente: en
    // plena mezcla, pausa/Next desde Samsung/audífonos actuaban
    // sobre la saliente mientras la entrante seguía sonando y la
    // metadata quedaba en la canción equivocada. PlayerManager
    // cancela la mezcla y actúa sobre lo audible.

    // 1.0.1: ningún comando externo puede tumbar la app. Si algo
    // falla al pausar/reanudar en segundo plano, queda en el
    // registro y la app sigue viva; antes una excepción aquí
    // llegaba al handler global y el proceso se cerraba.
    override fun play() {
        AppLog.logAction(context, "externo: play (cast=${playerManager.isCasting})")
        runCatching {
            playerManager.playExternal()
        }.onFailure {
            AppLog.logAction(context, "externo: play FALLO ${it.message}")
        }
    }

    override fun pause() {
        AppLog.logAction(context, "externo: pause (cast=${playerManager.isCasting})")
        runCatching {
            playerManager.pauseExternal()
        }.onFailure {
            AppLog.logAction(context, "externo: pause FALLO ${it.message}")
        }
    }

    override fun setPlayWhenReady(playWhenReady: Boolean) {
        if (playWhenReady) {
            playerManager.playExternal()
        } else {
            playerManager.pauseExternal()
        }
    }

    override fun seekTo(positionMs: Long) {
        playerManager.seekTo(positionMs)
    }

    override fun seekTo(mediaItemIndex: Int, positionMs: Long) {
        if (mediaItemIndex == playerManager.state.value.currentIndex) {
            playerManager.seekTo(positionMs)
        } else {
            playerManager.playAt(mediaItemIndex)
            if (positionMs > 0L) playerManager.seekTo(positionMs)
        }
    }

    override fun seekBack() {
        playerManager.seekRelative(-10)
    }

    override fun seekForward() {
        playerManager.seekRelative(10)
    }

    override fun seekToNext() {
        playerManager.next()
    }

    override fun seekToNextMediaItem() {
        playerManager.next()
    }

    override fun seekToPrevious() {
        // Como el botón anterior de siempre: si ya avanzó la canción,
        // regresa a su inicio; si va empezando, a la anterior.
        if (playerManager.positionMs.value > 3_000L) playerManager.seekTo(0L)
        else playerManager.previous()
    }

    override fun seekToPreviousMediaItem() {
        playerManager.previous()
    }

    override fun setShuffleModeEnabled(shuffleModeEnabled: Boolean) {
        // Shuffle de la app es de cola: si el panel del sistema lo
        // pide, se alterna por PlayerManager, nunca en ExoPlayer
        // solo (desincronizaba cola y standby).
        if (shuffleModeEnabled != playerManager.state.value.shuffle) {
            playerManager.toggleShuffle()
        }
    }

    override fun getShuffleModeEnabled(): Boolean =
        playerManager.state.value.shuffle

    override fun setRepeatMode(repeatMode: Int) {
        playerManager.setRepeatModeExternal(repeatMode)
    }

    override fun stop() {
        // 1.0.1: un STOP externo (algunos audífonos/bocinas lo
        // mandan al pausar) NO para el reproductor: super.stop()
        // dejaba ExoPlayer en STATE_IDLE, Media3 retiraba la
        // notificación y bajaba el servicio, y la app se cerraba
        // sin poder reanudar. Stop externo = pausa, con la canción,
        // la posición y la cola intactas.
        AppLog.logAction(context, "externo: stop -> pausa")
        pause()
    }
}
