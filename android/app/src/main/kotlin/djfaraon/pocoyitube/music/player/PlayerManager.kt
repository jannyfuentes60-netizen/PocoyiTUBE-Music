package djfaraon.pocoyitube.music.player

import djfaraon.pocoyitube.music.model.ArtistRef
import android.content.Context
import android.content.Intent
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.database.ContentObserver
import android.provider.Settings
import android.net.Uri
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.HeartRating
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import android.media.audiofx.Equalizer
import androidx.media3.common.Player
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.TransferListener
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.PlayerView
import java.lang.ref.WeakReference
import djfaraon.pocoyitube.music.data.ytdlp.VISIONOS_USER_AGENT
import djfaraon.pocoyitube.music.data.ytdlp.streamClientHeaders
import djfaraon.pocoyitube.music.util.AppLog
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlin.math.abs

data class PlayerTrack(
    val title: String,
    val channel: String,
    val thumbnailUrl: String,
    val uri: String,
    val isVideo: Boolean,
    // Id de YouTube de la canción (vacío en locales): con él se pide la
    // letra (transcript de YouTube Music) y el radio. Sin él no hay letra.
    val videoId: String = "",
    // 5.5: E y enlaces de álbum/artista para reproductor, mini y
    // cola. La E solo viene marcada desde YouTube Music.
    val explicit: Boolean = false,
    val artistBrowseId: String? = null,
    val albumBrowseId: String? = null,
    val albumTitle: String? = null,
    // Formato de ESTA pista (local MP3/FLAC o addon lossless);
    // null en stream de YouTube. Por pista, no global: al pasar
    // con siguiente de una descargada a una de YouTube la etiqueta
    // se quita sola porque la pista nueva no trae formato.
    val formatInfo: Map<String, Any?>? = null,
    // Artistas estructurados (1.0.9+100): todos, cada uno picable.
    val artists: List<ArtistRef> = emptyList()
)

enum class RepeatMode { OFF, ALL, ONE }

data class PlayerState(
    val current: PlayerTrack? = null,
    val queue: List<PlayerTrack> = emptyList(),
    val currentIndex: Int = -1,
    val durationMs: Long = 0L,
    val isPlaying: Boolean = false,
    val isBuffering: Boolean = false,
    val isLoadingStream: Boolean = false,
    // Adelantando (v1.10): el usuario está moviendo el slider. El
    // reproductor sigue en play y solo carga: el icono de play NO
    // debe cambiar a "pausa" y volver, como hacía antes (ExoPlayer
    // pone isPlaying=false mientras busca la posición).
    val isSeeking: Boolean = false,
    val repeatMode: RepeatMode = RepeatMode.OFF,
    val shuffle: Boolean = false,
    val playbackSpeed: Float = 1f,
    val volume: Float = 1f,
    val isLiked: Boolean = false,
    // AutoMix mezclando ahora mismo (pastilla "Mezclando…" en el reproductor).
    val isMixing: Boolean = false,
    val mixingNextTitle: String? = null,
    // Portada entrante y avance 0..1 del fundido de audio: la UI
    // desvanece la portada anterior y aparece la siguiente justo
    // durante la transición, sincronizada con la mezcla.
    val mixingNextThumbnailUrl: String? = null,
    val mixingNextVideoId: String? = null,
    val mixProgress: Float = 0f
)

class PlayerManager(private val context: Context) {

    // Las descargas de stream (googlevideo) se piden vestidas como el
    // cliente que CREÓ la URL: mismo User-Agent, Origin y Referer de ese
    // cliente (BitChord PlayerClient.forStreamUrl — la URL lleva el
    // cliente en `c=`). googlevideo compara esos headers con los de la
    // petición que creó la URL y si no coinciden estrangula la descarga
    // (la canción tardaba en cargar aunque el resolve fuera de 0.5 s). La
    // URL de VISIONOS se pide con headers VISIONOS; la de yt-dlp (plan
    // B, cliente android) con headers android. Los archivos locales
    // (content:// y file://) no pasan por HTTP: DefaultDataSource los
    // resuelve con sus fuentes locales, así que estos headers solo
    // afectan a los streams de YouTube.
    private val streamHttpDataSourceFactory =
        ClientAwareHttpDataSourceFactory(
            onBytesRead = { addStreamBytes(it) },
            // Fase 3.10 (instrumentación exo): la duración del open()
            // dice si la conexión a googlevideo se abre rápido o se
            // queda colgada (proxy/DNS), y el primer byte separa el
            // TTFB del goteo del buffer.
            onOpenMs = { ms ->
                AppLog.logAction(context, "exo: abrir URL en ${ms}ms (${prepareTitle})")
            },
            onFirstByte = {
                if (firstByteAtMs == 0L && prepareStartedAtMs != 0L) {
                    firstByteAtMs = System.currentTimeMillis()
                    val sincePrepare = (firstByteAtMs - prepareStartedAtMs)
                        .coerceAtLeast(0L)
                    AppLog.logAction(
                        context,
                        "exo: primer byte en ${sincePrepare}ms desde prepare (${prepareTitle})"
                    )
                }
            },
        )

    // Fase 3.11 (pre-buffer): caché de stream de ExoPlayer. El
    // registro 3.10 probó que el primer byte del PRIMER request de
    // cada canción tarda ~5-7 s (el segundo request al mismo host, en
    // cambio, trae el primer byte en ~450-800 ms) y que la red NO es
    // lenta (~781-1131 kbps: la canción sube sola a 251). El itag bajo
    // de la 3.10 no arregla el primer byte: lo que falta es que el
    // primer pedazo ya esté en el teléfono cuando la canción empiece.
    // SimpleCache en el caché de la app (64 MB, LRU): el pre-buffer
    // descarga los primeros 256 KB de la siguiente canción cuando su
    // URL ya está resuelta (ver prebufferNext), y el reproductor lee
    // ese pedazo del caché en vez de esperar los ~5 s del servidor.
    // El caché también guarda lo que se va sonando (útil al
    // rebobinar); el LRU lo mantiene en 64 MB. Los archivos locales
    // no pasan por aquí: CacheDataSource los delega al
    // DefaultDataSource de siempre.
    private val exoCache: SimpleCache by lazy {
        SimpleCache(
            java.io.File(context.cacheDir, "exo-stream"),
            LeastRecentlyUsedCacheEvictor(64L * 1024L * 1024L),
            StandaloneDatabaseProvider(context)
        )
    }

    // Factoría con caché para el reproductor: el upstream es el
    // DefaultDataSource de siempre (locales + HTTP con los headers
    // del cliente que creó la URL). FLAG_IGNORE_CACHE_ON_ERROR: si
    // el caché falla, se lee directo de la red como antes.
    private val cachedDataSourceFactory: CacheDataSource.Factory by lazy {
        CacheDataSource.Factory()
            .setCache(exoCache)
            .setUpstreamDataSourceFactory(
                DefaultDataSource.Factory(context, streamHttpDataSourceFactory)
            )
            .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
    }

    // Factoría con caché para el pre-buffer: el MISMO caché que el
    // reproductor, pero SIN los contadores de la 3.6/3.10 (los bytes
    // del pre-buffer NO son descarga de la canción que suena: si se
    // contaran, el ancho sostenido se inflaría y el watchdog y el
    // itag de arranque decidirían mal).
    private val prebufferDataSourceFactory: CacheDataSource.Factory by lazy {
        CacheDataSource.Factory()
            .setCache(exoCache)
            .setUpstreamDataSourceFactory(
                DefaultDataSource.Factory(
                    context,
                    ClientAwareHttpDataSourceFactory()
                )
            )
            .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
    }
    // Audio focus (v1.12.0): contenido música / uso media y
    // handleAudioFocus = true — ExoPlayer pide el foco al sonar y lo
    // suelta al parar. Si otra app suena (llamada, video, otro
    // reproductor), la pérdida de foco PAUSA nuestra música; la
    // pérdida transitoria pausa y reanuda sola al recuperar el foco;
    // "can duck" solo baja el volumen mientras dura. La MediaSession
    // de PlaybackService no necesita nada más: el foco vive en el
    // reproductor que la sesión envuelve.
    // Decks DJ (1.0.6+52): hay DOS reproductores idénticos que se
    // alternan. `player` es el deck activo (el que suena y el que
    // ve la sesión multimedia); el otro es el standby donde se arma
    // la entrante de AutoMix. Al terminar la mezcla el standby SE
    // QUEDA como principal, sin seek de entrega: el arreglo anterior
    // (seek predictivo + resincronización del principal a la
    // posición del secundario) seguía regresando unos milisegundos
    // al apagar el secundario, porque la latencia de salida de los
    // dos AudioTrack nunca se alinea de verdad midiendo posiciones.
    // Sin seek no hay nada que alinear: la canción entrante nunca deja
    // de sonar ni se repite un pedazo.
    // 1.0.8+95: un procesador DSP por deck (EQ Manual/Dinámico +
    // mejora por canción + balance). Viaja con su deck en el
    // intercambio AutoMix: ni deck sin EQ ni EQ doble.
    private var activeDspProcessor = PocoyiAudioProcessor()
    private var standbyDspProcessor: PocoyiAudioProcessor? = null

    var player: ExoPlayer = buildDeck(activeDspProcessor)
        private set

    /** Ajustes de EQ/mejora desde Dart; aplica en vivo a ambos decks. */
    fun setAudioProcessing(settings: Map<String, Any?>) {
        val config = AudioProcessingController.update(settings)
        AppLog.logAction(
            context,
            "audio DSP: EQ=${config.equalizerEnabled} " +
                "modo=${if (config.dynamicMode) "dinámico" else "manual"} " +
                "mejora=${config.enhancementEnabled} " +
                "intensidad=${config.enhancementIntensity} " +
                "balance=${config.balance} espacial=${config.spatialMode}" +
                if (isCasting) {
                    " (Cast: el receptor no recibe EQ/mejora local)"
                } else {
                    ""
                }
        )
    }

    // Avisa a PlaybackService que el deck activo cambió, para que
    // la sesión multimedia apunte al nuevo (MediaSession.setPlayer).
    var onActiveDeckChanged: ((ExoPlayer) -> Unit)? = null

    // +134: superficie de video (PlayerView de la UI). Se engancha
    // al deck ACTIVO; al entregar AutoMix se re-engancha al nuevo
    // principal para que el video no se quede en el deck saliente.
    private var videoSurface: WeakReference<PlayerView>? = null

    fun attachVideoSurface(view: PlayerView?) {
        videoSurface = view?.let { WeakReference(it) }
        runCatching { view?.player = player }
    }

    fun detachVideoSurface(view: PlayerView) {
        if (videoSurface?.get() === view) videoSurface = null
        runCatching { if (view.player === player) view.player = null }
    }

    private fun reattachVideoSurface() {
        val view = videoSurface?.get() ?: return
        runCatching { view.player = player }
    }

    private fun buildDeck(dspProcessor: PocoyiAudioProcessor): ExoPlayer {
        // Cadena por defecto de Media3 (silencio + Sonic para
        // tempo/pitch) con nuestro procesador delante: el tempo de
        // AutoMix y el ±10 s no se tocan.
        val renderersFactory = object : DefaultRenderersFactory(context) {
            @androidx.annotation.OptIn(
                androidx.media3.common.util.UnstableApi::class
            )
            override fun buildAudioSink(
                context: Context,
                enableFloatOutput: Boolean,
                enableAudioTrackPlaybackParams: Boolean,
            ): AudioSink {
                // Media3 1.5.1: buildAudioSink solo recibe float y
                // playback params; DefaultAudioSink.Builder no tiene
                // setOffloadMode (llegó en una versión posterior).
                return DefaultAudioSink.Builder(context)
                    .setEnableFloatOutput(enableFloatOutput)
                    .setEnableAudioTrackPlaybackParams(
                        enableAudioTrackPlaybackParams
                    )
                    .setAudioProcessors(
                        arrayOf<AudioProcessor>(dspProcessor)
                    )
                    .build()
            }
        }
        val deck = ExoPlayer.Builder(context, renderersFactory)
        .setWakeMode(C.WAKE_MODE_LOCAL)
        // 1.0 oficial: controles externos (audífonos/bocinas/carro).
        // Al desconectar audífonos o bocina, pausa en vez de seguir
        // sonando por el altavoz del teléfono (becoming noisy). En
        // los dos decks: durante la mezcla suenan ambos.
        .setHandleAudioBecomingNoisy(true)
        // Adelantar/retroceder de dispositivos externos: 10 s, el
        // mismo salto que usa la app.
        .setSeekBackIncrementMs(10_000)
        .setSeekForwardIncrementMs(10_000)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
                .setUsage(C.USAGE_MEDIA)
                .build(),
            // Foco de audio MANUAL (ver audioFocusListener): si cada
            // deck pidiera el suyo, el standby le quitaría el foco al
            // activo al arrancar la mezcla y ExoPlayer pausaría la
            // canción saliente a media transición.
            false
        )
        // Buffer grande (fase 3.6): mínimo 45 s, máximo 120 s,
        // arranque 800 ms y 1.5 s tras rebuffer (1.0.8+84: pedir 5 s
        // para reanudar alargaba cada trabón aunque ya hubiera
        // audio suficiente para sonar). Igual en los dos decks
        // para que el standby, ya como principal, siga con el mismo
        // colchón que tenía el deck anterior.
        .setLoadControl(
            DefaultLoadControl.Builder()
                .setBufferDurationsMs(
                    /* minBufferMs */ 45_000,
                    /* maxBufferMs */ 120_000,
                    /* bufferForPlaybackMs */ 800,
                    /* bufferForPlaybackAfterRebufferMs */ 1_500
                )
                .build()
        )
        .setMediaSourceFactory(
            DefaultMediaSourceFactory(context)
                // Fase 3.11: el reproductor lee por el caché (ver
                // exoCache): el primer pedazo pre-buffereado de la
                // siguiente canción ya está en el teléfono al empezar.
                .setDataSourceFactory(cachedDataSourceFactory)
        )
        .build()
        return deck
    }

    // ---------- Foco de audio manual (decks DJ) ----------
    // Un solo foco para la app, no por deck: se pide cuando el deck
    // activo quiere sonar y se suelta al pausar/parar. Pérdida
    // permanente o transitoria (llamada, otra app) pausa; la
    // transitoria reanuda sola al recuperar; "can duck" baja el
    // volumen con duckFactor sin tocar el volumen del usuario.
    private val audioManager: AudioManager? =
        context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
    // +132: el slider manda sobre el volumen del celular
    // (STREAM_MUSIC), no un volumen interno. Cambios externos
    // (botones físicos, ajustes) se reflejan en el estado y
    // volumen 0 pausa.
    private fun systemVolumeFraction(): Float {
        val am = audioManager ?: return 1f
        val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        if (max <= 0) return 1f
        return am.getStreamVolume(AudioManager.STREAM_MUSIC).toFloat() / max
    }
    // +134: _state/state ANTES del init y del volumeObserver que lo
    // usan (Kotlin inicializa en orden textual; regresión de +132:
    // el init tocaba _state declarado ~100 líneas abajo y no
    // compilaba). Nace ya con el volumen del sistema.
    private val _state = MutableStateFlow(PlayerState(volume = systemVolumeFraction()))
    val state: StateFlow<PlayerState> = _state.asStateFlow()
    // +141: solo reanuda al subir volumen si la pausa fue por
    // llegar a 0; una pausa manual limpia esta marca.
    private var pausedByZeroVolume = false
    private fun onVolumeChanged(fraction: Float) {
        _state.update { it.copy(volume = fraction) }
        if (fraction <= 0f) {
            if (player.playWhenReady) {
                pausedByZeroVolume = true
                runCatching { player.pause() }
                runCatching { mixPlayerInstance?.pause() }
            }
        } else if (pausedByZeroVolume) {
            pausedByZeroVolume = false
            if (_state.value.current != null && !player.playWhenReady) {
                startPlaybackService()
                runCatching { player.play() }
                if (autoMixActive) runCatching { mixPlayerInstance?.play() }
            }
        }
    }
    private val volumeObserver = object : ContentObserver(Handler(Looper.getMainLooper())) {
        override fun onChange(selfChange: Boolean) {
            onVolumeChanged(systemVolumeFraction())
        }
    }
    init {
        runCatching {
            context.contentResolver.registerContentObserver(
                Settings.System.CONTENT_URI, true, volumeObserver)
        }
    }
    private var audioFocusRequest: AudioFocusRequest? = null
    private var focusHeld = false
    private var resumeOnFocusGain = false
    private var duckFactor = 1f

    private val audioFocusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS -> {
                focusHeld = false
                resumeOnFocusGain = false
                cancelAutoMix(restoreVolume = true)
                runCatching { player.pause() }
                runCatching { mixPlayerInstance?.pause() }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                if (player.playWhenReady) {
                    resumeOnFocusGain = true
                    runCatching { player.pause() }
                    runCatching { mixPlayerInstance?.pause() }
                }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                duckFactor = 0.2f
                if (!autoMixActive) {
                    runCatching { player.volume = duckFactor }
                }
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                focusHeld = true
                if (duckFactor != 1f) {
                    duckFactor = 1f
                    if (!autoMixActive) {
                        runCatching { player.volume = 1f }
                    }
                }
                if (resumeOnFocusGain) {
                    resumeOnFocusGain = false
                    runCatching { player.play() }
                }
            }
        }
    }

    private fun requestAudioFocus() {
        val manager = audioManager ?: return
        if (focusHeld) return
        val result = runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val request = audioFocusRequest ?: AudioFocusRequest.Builder(
                    AudioManager.AUDIOFOCUS_GAIN
                )
                    .setAudioAttributes(
                        android.media.AudioAttributes.Builder()
                            .setContentType(
                                android.media.AudioAttributes.CONTENT_TYPE_MUSIC
                            )
                            .setUsage(android.media.AudioAttributes.USAGE_MEDIA)
                            .build()
                    )
                    .setOnAudioFocusChangeListener(
                        audioFocusListener,
                        Handler(Looper.getMainLooper())
                    )
                    .setAcceptsDelayedFocusGain(true)
                    .build()
                    .also { audioFocusRequest = it }
                manager.requestAudioFocus(request)
            } else {
                @Suppress("DEPRECATION")
                manager.requestAudioFocus(
                    audioFocusListener,
                    AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN
                )
            }
        }.getOrDefault(AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
        when (result) {
            AudioManager.AUDIOFOCUS_REQUEST_GRANTED -> focusHeld = true
            AudioManager.AUDIOFOCUS_REQUEST_DELAYED -> resumeOnFocusGain = true
            else -> {
                // Sin foco (llamada en curso): no sonar encima.
                AppLog.logAction(context, "foco de audio denegado, pausa")
                runCatching { player.pause() }
            }
        }
    }

    private fun abandonAudioFocus() {
        if (!focusHeld) return
        focusHeld = false
        val manager = audioManager ?: return
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                audioFocusRequest?.let { manager.abandonAudioFocusRequest(it) }
            } else {
                @Suppress("DEPRECATION")
                manager.abandonAudioFocus(audioFocusListener)
            }
        }
    }

    // La posición va en su propio flujo (v1.8): el ticker la actualiza
    // cada 500 ms y SOLO el slider/la hora del reproductor la leen. Si
    // fuera parte de PlayerState, cada tick recompondría el reproductor
    // completo — incluido el fondo a pantalla completa — y el A07 se
    // lagueaba.
    private val _positionMs = MutableStateFlow(0L)
    val positionMs: StateFlow<Long> = _positionMs.asStateFlow()

    // Posición a ritmo de frame SOLO para la letra (v1.10.3, punto 2):
    // el ticker de 500 ms hacía que el barrido de la letra saltara a
    // ~2 fps. Este flujo se actualiza cada ~16 ms y solo lo lee la
    // vista de letra (en fase de dibujo), así no recompone el resto
    // del reproductor.
    private val _lyricsPositionMs = MutableStateFlow(0L)
    val lyricsPositionMs: StateFlow<Long> = _lyricsPositionMs.asStateFlow()

    // Likes solo en memoria (sin persistir): la clave es título+canal,
    // porque la URL del stream cambia en cada resolve.
    private val likedKeys = mutableSetOf<String>()
    private fun likeKey(track: PlayerTrack) = "${track.title}|${track.channel}"
    private fun isLiked(track: PlayerTrack) = likeKey(track) in likedKeys

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var tickerJob: Job? = null
    private var lyricsTickerJob: Job? = null
    private var originalQueue: List<PlayerTrack> = emptyList()

    // Salida de audio remota (fase 4, solo Cast): sink activo, la
    // reproducción va por él y NO por el ExoPlayer. El tempo/pitch NO
    // se aplica al castear: el receptor suena normal. El refill de
    // autoplay no corre mientras se castea (los avisos
    // onQueueRunningLow/onPlaybackEnded solo los dispara el ExoPlayer,
    // que está parado). Al desconectar, resumeLocalAfterCast vuelve al
    // ExoPlayer en la posición del sink.
    var remoteSink: djfaraon.pocoyitube.music.audio.RemoteSink? = null

    /** Traduce un uri de la app a URL servible por el receptor
     * (remota tal cual, local por el servidor HTTP embebido). */
    var remoteUrlResolver: ((String) -> String?)? = null

    val isCasting: Boolean get() = remoteSink?.isCasting == true

    private fun remoteUrlFor(track: PlayerTrack): String? =
        remoteUrlResolver?.invoke(track.uri) ?: track.uri

    /** Carga una canción en el receptor (si se puede servir su URL) y
     * actualiza el estado visible. Devuelve false si no se pudo. */
    private fun loadRemote(track: PlayerTrack, positionMs: Long = 0L): Boolean {
        val sink = remoteSink ?: return false
        val url = remoteUrlFor(track) ?: return false
        // El ExoPlayer local se pausa: si no, la canción sonaría en el
        // teléfono Y en el TV a la vez.
        player.pause()
        val dsp = AudioProcessingController.config
        if (!dsp.isBypass) {
            AppLog.logAction(
                context,
                "cast: EQ/mejora DSP no se aplican en el receptor " +
                    "(${track.title}); suena la fuente tal cual"
            )
        }
        sink.load(url, track)
        if (positionMs > 0L) sink.seekTo(positionMs)
        startTicker()
        return true
    }

    /** Carga la canción actual en el receptor (al conectar el Cast),
     * desde la posición en la que iba en el teléfono. */
    fun loadRemoteCurrent(): Boolean {
        val track = _state.value.current ?: return false
        return loadRemote(track, _positionMs.value)
    }

    /** Vuelve al ExoPlayer tras desconectar el receptor: misma cola,
     * misma canción, posición del sink; suena si sonaba. Si la canción
     * actual es el placeholder de carga (uri vacía), no se toca el
     * ExoPlayer: la resolución pendiente la pondrá al llegar. */
    fun resumeLocalAfterCast(positionMs: Long, wasPlaying: Boolean) {
        remoteSink = null
        stopTicker()
        val tracks = _state.value.queue
        val index = _state.value.currentIndex
        if (tracks.isEmpty() || index !in tracks.indices) return
        val track = tracks[index]
        if (track.uri.isBlank()) return
        activeDspProcessor.setTrackKey(analysisKey(track))
        applyToPlayer(tracks, index, positionMs)
        player.prepare()
        if (wasPlaying) player.play()
    }

    // Autoplay (v1.11.0): avisos para que el ViewModel rellene la
    // cola con el autoplay real de YouTube Music antes de que se
    // acabe. onQueueRunningLow se dispara cuando la canción que
    // empieza a sonar es la penúltima de la cola (quedan 2 canciones:
    // margen fase 3.1 H2a): el ViewModel pide el next del video
    // actual y agrega las similares. onPlaybackEnded se dispara
    // cuando el reproductor se quedó sin canciones (STATE_ENDED):
    // último intento de rellenar y seguir. Las pone el ViewModel
    // en su init.
    var onQueueRunningLow: ((PlayerTrack) -> Unit)? = null
    var onPlaybackEnded: (() -> Unit)? = null

    // Fase 3.3 (re-resolve a media canción): cuando el stream falla o se
    // queda colgado, el host re-resuelve la canción actual y se reanuda
    // donde se quedó, en vez de saltar a la siguiente o quedarse
    // parado. Lo pone el PlayerHost (es el que conoce el repo).
    // Fase 3.6: el cuarto parámetro es la escalera de bitrate del
    // re-resolve (0 = itag normal 251, 1 = bajo 140/139, 2 = mínimo
    // 139/249): lo decide el watchdog con el ancho medido y el número
    // de intento (ver maybeRefreshStream). Fase 3.8: el quinto
    // parámetro dice si el fallo fue un ERROR DURO de ExoPlayer
    // (fromError=true: la URL está muerta y el reproductor ya se
    // rindió) o solo un TRABÓN de buffer (false: la URL original
    // muchas veces se recupera sola y el host NO debe saltar de
    // inmediato a la siguiente).
    var onStreamRefreshNeeded: ((videoId: String, positionMs: Long, isVideo: Boolean, bitrateTier: Int, fromError: Boolean) -> Unit)? = null

    // Intentos de re-resolve de la canción actual (máx. 3 por canción): si la
    // URL está vencida o googlevideo corta la descarga, 3 re-resolves
    // bastan para distinguir "fallo transitorio" de "canción muerta"; más
    // sería un bucle infinito de reintentos en silencio.
    private var streamRefreshAttempts = 0
    private var streamRefreshInFlight = false

    // Watchdog de rebuffer (fase 3.3): ExoPlayer NO avisa cuando se
    // queda en BUFFERING para siempre (red que se cae sin error de
    // socket): sin esto la canción se quedaba "colgada" a media canción
    // sin ningún log ni reintento. A los 5 s se loguea el vacío; a los
    // 6 s (fase 3.6, antes 20 s) se dispara el re-resolve como si
    // fuera un error.
    private var bufferingSinceMs = 0L
    private var bufferWatchdogJob: Job? = null

    // Velocidad sostenida de descarga del stream actual (fase 3.6):
    // el DataSource suma cada byte leído desde que empezó la canción; el
    // watchdog la lee para decidir si baja de itag. Sin esto el único
    // dato era el probe de 16 KB (350-600 ms, con el handshake
    // incluido: no mide la descarga sostenida). -1 = aún sin medida
    // (menos de 1 s de canción). Solo mide la canción que suena (el probe y
    // el prefetch no pasan por este DataSource).
    @Volatile private var streamBytesSinceStart = 0L
    @Volatile private var streamStartedAtMs = 0L

    fun sustainedKbps(): Long {
        val elapsedMs = System.currentTimeMillis() - streamStartedAtMs
        if (streamStartedAtMs == 0L || elapsedMs < 1_000L) return -1L
        return streamBytesSinceStart * 8L / elapsedMs
    }

    internal fun addStreamBytes(n: Int) {
        streamBytesSinceStart += n
    }

    private fun resetStreamThroughput() {
        // Fase 3.10: antes de borrar la medida, guardarla como la
        // red de la canción ANTERIOR: startupBitrateTier() la usa para
        // elegir el itag de arranque de la siguiente (ver
        // playStream). -1 = aún sin medida (menos de 1 s de canción).
        val kbps = sustainedKbps()
        if (kbps >= 0) lastSustainedKbps = kbps
        streamBytesSinceStart = 0L
        streamStartedAtMs = System.currentTimeMillis()
    }

    // Fase 3.10: itag de arranque de la siguiente canción según la red
    // medida en la anterior (<100 kbps → 139; 100-200 → 140; si no
    // se sabe o va bien → 251). Lo lee PlayerHost al resolver el
    // tap, ANTES de llamar a playStream (que resetea la medida).
    fun startupBitrateTier(): Int = when {
        lastSustainedKbps in 0L until 100L -> 2
        lastSustainedKbps in 100L until 200L -> 1
        else -> 0
    }

    // Fase 3.11 (pre-buffer): descarga el primer pedazo de la
    // siguiente canción (URL ya resuelta por el prefetch) al caché
    // local, en segundo plano mientras suena la actual. El primer
    // byte del primer request tarda ~5-7 s en googlevideo; el
    // pre-buffer paga esa espera ANTES, así que al empezar la canción
    // el primer byte ya está en el teléfono. Solo la siguiente
    // canción, primeros 256 KB (~13 s de Opus 251, ~42 s de AAC 139:
    // de sobra para el arranque de 800 ms). Si el usuario salta de
    // canción, el pre-buffer en vuelo se cancela; si el pedazo ya está
    // en caché, no se descarga dos veces. Corre en IO: el primer
    // byte del pre-buffer también tarda ~5 s, pero en segundo plano
    // no se siente. La llama PlayerHost tras resolver la URL de la
    // siguiente canción (resolveAndAppendTail).
    fun prebufferNext(url: String, title: String) {
        if (!url.startsWith("http")) return
        if (url == prebufferedUrl && cachedPrefixBytes(url) > 0) return
        prebufferJob?.cancel()
        prebufferedUrl = url
        prebufferJob = scope.launch(Dispatchers.IO) {
            downloadPrefix(url, title, visible = false)
        }
    }

    // Fase 3.12 (pre-buffer de visibles): descarga el primer pedazo
    // de [url] al caché, en el hilo que llama (suspende, no lanza
    // job): PlayerHost la llama en serie para las primeras 3 canciones
    // visibles de Inicio/Buscar, ANTES de que el usuario pique una.
    // Devuelve los bytes leídos (los que ya había en caché, si los
    // había). Si el pedazo ya está en caché, no descarga nada: el
    // tap leerá de ahí. También marca prebufferedUrl para que el
    // pre-buffer de la cola no vuelva a descargar lo mismo.
    suspend fun prebufferNow(url: String, title: String): Long {
        if (!url.startsWith("http")) return 0L
        val cached = cachedPrefixBytes(url)
        if (cached > 0) return cached
        prebufferedUrl = url
        return downloadPrefix(url, title, visible = true)
    }

    // Descarga el primer pedazo de [url] (256 KB) al caché, con el
    // mismo DataSource del pre-buffer (sin los contadores de la canción
    // que suena). Devuelve los bytes leídos. El log dice "visible"
    // cuando es de las canciones visibles de Inicio/Buscar (fase 3.12)
    // y sin él cuando es de la siguiente canción de la cola (3.11):
    // el registro distingue de dónde salió el primer byte del tap.
    private suspend fun downloadPrefix(
        url: String,
        title: String,
        visible: Boolean,
    ): Long {
        val startedAt = System.currentTimeMillis()
        var read = 0L
        var ok = false
        // El receptor aquí es PlayerManager, no un Job ni un
        // CoroutineScope: se captura el Job de la corrutina que
        // ejecuta esta función (la de prebufferNext o la de
        // prebufferNow de PlayerHost) para poder cancelar el loop
        // si el usuario saltó de canción. Tiene que ser antes del
        // runCatching porque su lambda no es suspend.
        val job = currentCoroutineContext()[Job]
        runCatching {
            val dataSource = prebufferDataSourceFactory.createDataSource()
            try {
                val spec = DataSpec(Uri.parse(url), 0, PREBUFFER_BYTES, null)
                dataSource.open(spec)
                val buffer = ByteArray(32 * 1024)
                while (read < PREBUFFER_BYTES) {
                    // Si el usuario saltó de canción, el pre-buffer
                    // se cancela aquí (no sigue descargando 256 KB
                    // de una canción que ya no viene).
                    job?.ensureActive()
                    val n = dataSource.read(buffer, 0, buffer.size)
                    if (n == C.RESULT_END_OF_INPUT) break
                    if (n > 0) read += n
                }
                ok = true
            } finally {
                runCatching { dataSource.close() }
            }
        }.onFailure {
            // Un pre-buffer cancelado (el usuario saltó de canción
            // y otro pre-buffer lo reemplazó) no es un fallo: no
            // se loguea como tal.
            if (it is CancellationException) return@onFailure
            AppLog.logAction(
                context,
                "prefetch: pre-buffer ${if (visible) "visible " else ""}" +
                    "FALLO ($title): ${it.message}"
            )
        }
        if (ok) {
            val tookMs = System.currentTimeMillis() - startedAt
            AppLog.logAction(
                context,
                "prefetch: pre-buffer ${if (visible) "visible " else ""}" +
                    "$title ${read / 1024} KB en ${tookMs}ms"
            )
        }
        return read
    }

    // Fase 3.11 (pre-buffer): si la SIGUIENTE canción de la cola ya
    // tiene su URL resuelta (la apendió el prefetch o ya estaba en
    // la cola), descarga su primer pedazo al caché local mientras
    // suena la actual. Se llama al apendar una canción y al cambiar de
    // canción: así cada canción que empieza deja pre-buffereada la
    // siguiente, no solo la primera de la cola. Si la siguiente es
    // la misma que ya se está pre-buffereando, no se reinicia.
    // Las locales (uri sin http) no pasan por aquí.
    private fun maybePrebufferNext() {
        val state = _state.value
        val next = state.queue.getOrNull(state.currentIndex + 1) ?: return
        if (!next.uri.startsWith("http") || next.uri == prebufferedUrl) return
        // 1.0.8+84: el pre-buffer de la siguiente no compite con una
        // canción que todavía no tiene colchón. Se reintenta desde el
        // ticker (updatePosition) y entra cuando hay ≥15 s por
        // delante, la actual es local o ya quedan ≤30 s (ahí la
        // siguiente sí urge para Next/AutoMix).
        val current = state.current
        val local = current == null || !current.uri.startsWith("http")
        val aheadMs = runCatching {
            player.bufferedPosition - player.currentPosition
        }.getOrDefault(0L)
        val remainingMs = if (state.durationMs > 0) {
            state.durationMs - runCatching { player.currentPosition }
                .getOrDefault(0L)
        } else {
            Long.MAX_VALUE
        }
        if (!local && aheadMs < 15_000L && remainingMs > 30_000L) return
        prebufferNext(next.uri, next.title)
    }

    // Bytes del principio de [url] que ya están en el caché (0 si
    // no hay nada). La clave del caché es la URL tal cual: la
    // misma que usa el reproductor al arrancar la canción.
    private fun cachedPrefixBytes(url: String): Long = runCatching {
        val key = url
        exoCache.getCachedBytes(key, 0, PREBUFFER_BYTES)
    }.getOrDefault(0L)

    // ¿El arranque de [url] sale del caché? Se llama en playStream
    // (y en los re-arranques) justo antes del prepare: si el primer
    // byte ya está en el teléfono, el "sonó en" lo dice y no usa el
    // tiempo del upstream (que para los bytes del caché ni se
    // dispara). Devuelve los KB en caché para el log.
    private fun markCacheStart(url: String): Long {
        val cachedBytes = if (url.startsWith("http")) cachedPrefixBytes(url) else 0L
        firstByteFromCache = cachedBytes > 0
        cacheFirstByteMs = if (firstByteFromCache) {
            (System.currentTimeMillis() - prepareStartedAtMs).coerceAtLeast(0L)
        } else {
            -1L
        }
        if (firstByteFromCache) {
            // Fase 3.11: el primer byte ya estaba en el teléfono
            // (pre-buffer): el arranque no paga los ~5 s del
            // servidor. cacheFirstByteMs es el tiempo desde el
            // prepare hasta saber que el byte está en caché (~0 ms).
            AppLog.logAction(
                context,
                "exo: primer byte desde caché en ${cacheFirstByteMs}ms " +
                    "(${cachedBytes / 1024} KB en caché)"
            )
        }
        return cachedBytes
    }

    // Fase 3.2 (logs): instante en que el reproductor se quedó sin
    // canciones (STATE_ENDED). Al arrancar la siguiente se mide el hueco
    // real sin música; un tap nuevo lo limpia (el tiempo que el
    // usuario tarda en picar no es hueco).
    private var endedAtMs: Long = 0L

    // Fase 3.7 (logs): instante del tap + título + duración del resolve
    // del arranque en curso. Al llegar a READY con ganas de sonar se
    // loguea el "sonó en" REAL (tap → sonido, no tap → URL como medía
    // la línea vieja de PlayerHost): total, resolve y arranque de
    // ExoPlayer por separado. Solo para arranques frescos (playStream /
    // playQueue); un re-resolve o un cambio de canción no lo ponen.
    private var pendingStartAtMs: Long = 0L
    private var pendingStartTitle: String? = null
    private var pendingStartResolveMs: Long = -1L

    // Fase 3.10 (instrumentación exo): instante del prepare() y del
    // primer byte del stream. El registro 3.9 muestra "exo 5-13 s"
    // sin decir si los segundos se van en el primer byte (TTFB de
    // googlevideo) o en el goteo del buffer: con estas dos marcas el
    // "sonó en" se parte en prepare → primer byte → READY.
    private var prepareStartedAtMs: Long = 0L
    private var prepareTitle: String? = null
    @Volatile
    private var firstByteAtMs: Long = 0L

    // Fase 3.11 (pre-buffer): ¿el primer byte del arranque salió
    // del caché (pre-buffereado) y en cuántos ms desde prepare?
    // El callback onFirstByte del upstream NO se dispara por los
    // bytes que vienen del caché (CacheDataSource no toca la red
    // para ellos), así que el arranque desde caché se mide aquí:
    // en playStream se revisa si el primer byte de la URL ya está
    // en el caché y se guarda su tiempo. Sin esto el "sonó en"
    // mentiría: diría que el primer byte tardó lo del upstream
    // cuando en realidad ya estaba en el teléfono.
    private var firstByteFromCache = false
    private var cacheFirstByteMs: Long = -1L
    // Pre-buffer en vuelo (solo uno a la vez: si el usuario salta
    // de canción, el anterior se cancela) y la URL que ya se
    // pre-buffereó (para no descargarla dos veces).
    private var prebufferJob: Job? = null
    private var prebufferedUrl: String? = null

    // Fase 3.10 (arranque barato + subida de calidad): el itag con
    // el que suena la canción actual (0 = 251, 1 = 140, 2 = 139) y el
    // ancho sostenido de la canción ANTERIOR. En el registro 3.9 la red
    // va a ~25-35 kbps sostenidos: el 251 (~160 kbps) no junta los
    // 800 ms iniciales ni en 5-13 s, mientras el 139 (48 kbps) los
    // junta en ~1.3 s. La canción siguiente arranca con el itag que la
    // red anterior aguantó; si la red mejora, se sube a 251 en
    // caliente (ver maybeUpgradeQuality).
    private var currentBitrateTier = 0
    private var lastSustainedKbps = -1L
    private var qualityUpgradedThisTrack = false
    private var playingSinceMs = 0L

    // Fase 3.10 (subida de calidad): PlayerHost lo asigna al
    // conectar. Se invoca cuando la canción arrancó con itag bajo y la
    // red mejoró: PlayerHost re-resuelve con el 251 y llama a
    // upgradeCurrentStream para cambiar en el punto exacto.
    var onQualityUpgradeNeeded: ((videoId: String, positionMs: Long, isVideo: Boolean) -> Unit)? = null

    companion object {
        // Fase 3.3: reintentos de re-resolve por canción, y tiempos del
        // watchdog de rebuffer (ver maybeRefreshStream/startBufferWatchdog).
        private const val MAX_STREAM_REFRESH_ATTEMPTS = 3
        private const val BUFFER_EMPTY_LOG_MS = 3_000L
        // Fase 3.6: el trabón se ataca a los 6 s, no a los 20 s. El log
        // del teléfono prueba que el watchdog de 20 s NUNCA disparaba:
        // los trabones se resuelven solos en 6-15 s, así que la canción
        // se quedaba colgada 6-15 s sin que nadie hiciera nada. A los
        // 6 s el re-resolve ya está en marcha (URL fresca + itag más
        // bajo si la descarga no alcanza): en el peor caso la música
        // vuelve antes que esperando a que se resuelva sola.
        private const val BUFFER_STUCK_MS = 4_000L
        // Escalera de bitrate del re-resolve (fase 3.6): 0 = itag
        // normal (251 Opus ~160 kbps), 1 = bajo (140 AAC 128 kbps,
        // luego 139), 2 = mínimo (139 AAC 48 kbps, luego 249 Opus
        // 50 kbps). Un itag más bajo necesita menos descarga sostenida:
        // en los trabones de Frecuencia la música avanzaba ~7 s por
        // cada ~13 s de trabón (~35% de la velocidad del 251): el 140
        // va justo y el 139 sí aguanta.
        // Umbrales de ancho medido (kbps sostenidos desde que empezó
        // la canción): por debajo de 200 el 251 (~160 kbps + cabeceras)
        // no tiene margen y se baja directo al itag bajo; por debajo
        // de 80 ni el 140 (128 kbps) alcanza y se va al mínimo.
        // Fase 3.11 (pre-buffer): primeros 256 KB de la siguiente
        // canción al caché local. Es el arranque que la 3.10 midió
        // perdiendo ~5-7 s esperando el primer byte de googlevideo;
        // 256 KB es ~13 s de Opus 251 y ~42 s de AAC 139: sobra para
        // el arranque de 800 ms y cabe en el caché de 64 MB aunque
        // el usuario salte de canción varias veces.
        private const val PREBUFFER_BYTES = 256L * 1024L
        // AutoMix: armar la entrante 15 s antes de mezclar.
        private const val ARM_LEAD_MS = 15_000L
        private const val LOW_BITRATE_KBPS = 200L
        private const val MIN_BITRATE_KBPS = 80L
    }

    // Listener del deck ACTIVO: se mueve de deck en cada entrega
    // AutoMix; el standby no lo lleva para que sus eventos (armado,
    // buffer) no pinten estado en la UI ni en la sesión.
    private val playerListener = object : Player.Listener {
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                // Durante la mezcla la entrante ya suena en el
                // secundario: el seek de entrega del principal no
                // debe pintar "pausa" ni encoger la portada.
                val effective = isPlaying || autoMixActive
                _state.update { it.copy(isPlaying = effective) }
                // Fase 3.10: instante desde el que la canción suena de
                // verdad (ver maybeUpgradeQuality: no subir de itag
                // antes de llevar 20 s sonando).
                playingSinceMs = if (isPlaying) System.currentTimeMillis() else 0L
                if (effective) startTicker() else stopTicker()
                updatePosition()
            }

            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                if (playWhenReady) requestAudioFocus()
                else if (!resumeOnFocusGain) abandonAudioFocus()
            }

            override fun onPlaybackStateChanged(playbackState: Int) {
                _state.update {
                    it.copy(
                        isBuffering = playbackState == Player.STATE_BUFFERING &&
                            !autoMixActive,
                        // Al llegar a READY después de un adelanto, el
                        // seek ya terminó: el icono vuelve a ser el real.
                        isSeeking = if (playbackState == Player.STATE_READY) false else it.isSeeking
                    )
                }
                // Fase 3.3 (watchdog): entrar en BUFFERING con ganas de
                // sonar arranca el reloj; salir de él lo para (y loguea
                // la reanudación si el hueco fue largo).
                if (playbackState == Player.STATE_BUFFERING && player.playWhenReady) {
                    startBufferWatchdog()
                } else {
                    cancelBufferWatchdog(logResume = playbackState == Player.STATE_READY)
                }
                // Fase 3.7: primer READY con ganas de sonar tras un
                // arranque fresco = la canción ya suena: el "sonó en"
                // real (tap → sonido). El split dice dónde se van los
                // segundos: URL (resolve) o exo (prepare + primer byte
                // + 1.5 s de buffer). Solo se loguea una vez por tap.
                if (playbackState == Player.STATE_READY && player.playWhenReady &&
                    pendingStartAtMs != 0L
                ) {
                    val totalMs = System.currentTimeMillis() - pendingStartAtMs
                    val resolveMs = pendingStartResolveMs
                    // Fase 3.10: el split del exo (prepare → primer
                    // byte → READY). Si el primer byte tardó, el
                    // cuello es la conexión a googlevideo; si llegó
                    // rápido y el READY tardó, es el goteo del buffer.
                    val firstByteMs = if (firstByteFromCache) {
                        // Fase 3.11: el primer byte salió del caché
                        // (pre-buffer) y el callback del upstream ni
                        // se dispara para esos bytes.
                        cacheFirstByteMs
                    } else if (firstByteAtMs != 0L && prepareStartedAtMs != 0L) {
                        (firstByteAtMs - prepareStartedAtMs).coerceAtLeast(0L)
                    } else {
                        -1L
                    }
                    AppLog.logAction(
                        context,
                        if (resolveMs >= 0) {
                            "carga: ${pendingStartTitle} sonó en ${totalMs}ms " +
                                "(URL en ${resolveMs}ms, exo ${totalMs - resolveMs}ms" +
                                if (firstByteMs >= 0) {
                                    if (firstByteFromCache) {
                                        ", primer byte desde caché en ${firstByteMs}ms"
                                    } else {
                                        ", primer byte en ${firstByteMs}ms"
                                    }
                                } else "" +
                                ")"
                        } else {
                            "carga: ${pendingStartTitle} sonó en ${totalMs}ms"
                        }
                    )
                    pendingStartAtMs = 0L
                    pendingStartTitle = null
                    pendingStartResolveMs = -1L
                }
                // Autoplay (v1.11.0): sin canciones que seguir, avisar
                // para un último intento de rellenar con el autoplay
                // real y seguir sonando.
                if (playbackState == Player.STATE_ENDED) {
                    endedAtMs = System.currentTimeMillis()
                    onPlaybackEnded?.invoke()
                }
                updatePosition()
            }

            override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
                // Índice REAL del timeline: al insertar «Reproducir
                // siguiente» los mediaId (índice viejo) se desplazan.
                val index = player.currentMediaItemIndex
                val queue = _state.value.queue
                if (index in queue.indices) {
                    // Fase 3.3: cambió la canción (no un re-resolve del
                    // mismo videoId): el contador de reintentos es por
                    // canción, así que la nueva empieza con 3 intentos.
                    val oldVideoId = _state.value.current?.videoId
                    if (queue[index].videoId != oldVideoId) {
                        streamRefreshAttempts = 0
                        streamRefreshInFlight = false
                        // La siguiente de cola ya viene en tier 0:
                        // no hereda el arranque barato del tap ni
                        // dispara una subida innecesaria. El cambio
                        // de playlist del tap conserva su tier.
                        if (reason !=
                            Player.MEDIA_ITEM_TRANSITION_REASON_PLAYLIST_CHANGED
                        ) {
                            currentBitrateTier = 0
                            qualityUpgradedThisTrack = false
                        }
                    }
                    activeDspProcessor.setTrackKey(
                        analysisKey(queue[index])
                    )
                    _state.update {
                        it.copy(
                            current = queue[index],
                            currentIndex = index,
                            isLiked = isLiked(queue[index])
                        )
                    }
                    // Autoplay (v1.11.0, margen fase 3.1 H2a): la canción
                    // que empieza es la PENÚLTIMA de la cola (quedan
                    // 2 en cola): avisar para rellenar con similares
                    // del autoplay real antes de que se acabe la
                    // música. Antes avisaba solo en la última canción.
                    // Fase 3.2: con UNA sola canción en cola no avisar —
                    // esa canción es la que playStream acaba de poner y
                    // su propio tailJob ya está pidiendo el autoplay
                    // para ella; avisar aquí duplicaba el fetch (2
                    // POSTs) y el resolve del tail. Con cola de 1 el
                    // respaldo es el ENDED (refill con reintento).
                    if (queue.size >= 2 && index >= queue.size - 7) {
                        onQueueRunningLow?.invoke(queue[index])
                    }
                    // Fase 3.2 (logs): si veníamos de STATE_ENDED, la
                    // música estuvo parada este tiempo: el hueco real.
                    if (endedAtMs != 0L) {
                        AppLog.logAction(
                            context,
                            "hueco: ${System.currentTimeMillis() - endedAtMs}ms " +
                                "sin música antes de ${queue[index].title}"
                        )
                        endedAtMs = 0L
                    }
                    // Fase 3.11 (pre-buffer): la canción que empieza deja
                    // pre-buffereada la siguiente de la cola (su URL
                    // ya está resuelta desde el prefetch): así cada
                    // canción arranca con el primer byte ya en el
                    // teléfono, no solo la primera de la cola.
                    maybePrebufferNext()
                }
                updatePosition()
            }

            override fun onPlayerError(error: PlaybackException) {
                // Un error antes del primer READY no es un arranque: el
                // "sonó en" pendiente no aplica a la siguiente canción.
                pendingStartAtMs = 0L
                pendingStartTitle = null
                pendingStartResolveMs = -1L
                // Un archivo local malo no debe cerrar la app: se registra y
                // se salta a la siguiente canción; si no hay más, se queda parado.
                AppLog.logAction(
                    context,
                    "player ERROR: ${error.errorCodeName} ${error.message} " +
                        "(canción=${_state.value.current?.title})"
                )
                // Fase 3.3: un stream que falla a media canción NO se salta
                // de inmediato: la URL puede estar vencida o googlevideo
                // haber cortado la descarga, y un re-resolve fresco en
                // la misma posición lo arregla. Solo si el re-resolve
                // falla (o se acaban los 3 intentos) se salta a la
                // siguiente, como antes.
                val position = runCatching { player.currentPosition }.getOrDefault(0L)
                AppLog.logAction(
                    context,
                    "stream: error ${error.errorCodeName} ${error.message} " +
                        "(canción=${_state.value.current?.title}, pos=${position}ms)"
                )
                if (maybeRefreshStream("error ${error.errorCodeName}")) return
                skipOrStopAfterError()
            }
    }

    init {
        player.addListener(playerListener)
    }

    fun playQueue(tracks: List<PlayerTrack>, index: Int) {
        cancelAutoMix(restoreVolume = true)
        if (tracks.isEmpty() || index !in tracks.indices) return
        endedAtMs = 0L
        streamRefreshAttempts = 0
        streamRefreshInFlight = false
        cancelBufferWatchdog(logResume = false)
        resetStreamThroughput()
        // Fase 3.7: marca el arranque para el "sonó en" real.
        pendingStartAtMs = System.currentTimeMillis()
        pendingStartTitle = tracks[index].title
        pendingStartResolveMs = -1L
        // Fase 3.10: la cola local arranca con el 251 (tier 0) y sin
        // subida pendiente; prepare/primer byte para el split del exo.
        prepareStartedAtMs = System.currentTimeMillis()
        prepareTitle = tracks[index].title
        firstByteAtMs = 0L
        // Fase 3.11: el primer byte de la canción de la cola puede ya
        // estar en el caché (pre-buffer): se mide igual que en
        // playStream.
        markCacheStart(tracks[index].uri)
        currentBitrateTier = 0
        qualityUpgradedThisTrack = false
        AppLog.logAction(
            context,
            "player playQueue: ${tracks[index].title} (${tracks.size} en cola)"
        )
        originalQueue = tracks
        _state.update {
            it.copy(
                queue = tracks,
                current = tracks[index],
                currentIndex = index,
                shuffle = false,
                isLoadingStream = false,
                isLiked = isLiked(tracks[index])
            )
        }
        activeDspProcessor.setTrackKey(analysisKey(tracks[index]))
        applyToPlayer(tracks, index, 0L)
        player.prepare()
        player.play()
        startPlaybackService()
    }

    private fun applyToPlayer(tracks: List<PlayerTrack>, index: Int, positionMs: Long) {
        player.setMediaItems(
            tracks.mapIndexed { i, track -> track.toMediaItem(i.toString()) },
            index,
            positionMs
        )
    }

    fun playStream(url: String, title: String, channel: String, thumbnail: String, isVideo: Boolean, videoId: String = "", resolveMs: Long = -1, bitrateTier: Int = 0, explicit: Boolean = false, artistBrowseId: String? = null, albumBrowseId: String? = null, albumTitle: String? = null, formatInfo: Map<String, Any?>? = null, artists: List<ArtistRef> = emptyList()) {
        cancelAutoMix(restoreVolume = true)
        val track = PlayerTrack(
            title = title,
            channel = channel,
            thumbnailUrl = thumbnail,
            uri = url,
            isVideo = isVideo,
            videoId = videoId,
            explicit = explicit,
            artistBrowseId = artistBrowseId,
            albumBrowseId = albumBrowseId,
            albumTitle = albumTitle,
            formatInfo = formatInfo,
            artists = artists
        )
        endedAtMs = 0L
        analysisJob?.cancel()
        streamRefreshAttempts = 0
        streamRefreshInFlight = false
        cancelBufferWatchdog(logResume = false)
        resetStreamThroughput()
        // Fase 3.7: marca el arranque para el "sonó en" real. El tap
        // fue hace resolveMs (PlayerHost lo mide desde el tap); sin
        // resolveMs, el arranque se mide desde aquí.
        pendingStartAtMs = if (resolveMs >= 0) {
            System.currentTimeMillis() - resolveMs
        } else {
            System.currentTimeMillis()
        }
        pendingStartTitle = title
        pendingStartResolveMs = resolveMs
        // Fase 3.10: itag de arranque (PlayerHost lo elige según la
        // red medida en la canción anterior) y marcas de prepare para el
        // split del exo.
        currentBitrateTier = bitrateTier
        qualityUpgradedThisTrack = false
        prepareStartedAtMs = System.currentTimeMillis()
        prepareTitle = title
        firstByteAtMs = 0L
        // Fase 3.11: si el primer byte ya está en el caché (el
        // pre-buffer lo descargó mientras sonaba la anterior), el
        // arranque no espera los ~5 s del servidor: markCacheStart
        // lo mide y lo deja en el registro.
        markCacheStart(url)
        AppLog.logAction(
            context,
            "player playStream: $title (${if (isVideo) "video" else "audio"}" +
                if (bitrateTier > 0) ", arranque itag tier $bitrateTier (red lenta)" else "" +
                ")"
        )
        originalQueue = listOf(track)
        _state.update { it.copy(queue = listOf(track), current = track, currentIndex = 0, shuffle = false, isLoadingStream = false) }
        activeDspProcessor.setTrackKey(analysisKey(track))
        if (isCasting) {
            // La canción nueva va al TV, no al ExoPlayer local. El "sonó
            // en" es local: se limpia para que no se loguee rancio en
            // el próximo arranque local.
            pendingStartAtMs = 0L
            pendingStartTitle = null
            pendingStartResolveMs = -1L
            loadRemote(track)
            startPlaybackService()
            return
        }
        player.setMediaItem(track.toMediaItem("0"))
        player.prepare()
        player.play()
        startPlaybackService()
    }

    // Muestra la canción en el reproductor ANTES de que se resuelva su
    // stream: el reproductor completo se abre al instante con la imagen
    // y "Cargando…", y la reproducción arranca cuando llega la URL. No
    // toca el ExoPlayer (uri vacía): solo es el estado visible.
    // 1.0.9+99: cola restaurada en pausa (uri vacía, sin tocar
    // ExoPlayer ni autoplay): se ve la canción/cola/posición tal
    // cual quedó; PlayerHost resuelve al picar play.
    fun restorePaused(
        items: List<djfaraon.pocoyitube.music.model.MediaItem>,
        index: Int,
        positionMs: Long,
        durationMs: Long,
    ) {
        if (items.isEmpty()) return
        val tracks = items.map { item ->
            PlayerTrack(
                title = item.title,
                channel = item.channel,
                thumbnailUrl = item.thumbnailUrl,
                uri = "",
                isVideo = item.isVideo,
                videoId = item.id,
                explicit = item.explicit,
                artistBrowseId = item.artistBrowseId,
                albumBrowseId = item.albumBrowseId,
                albumTitle = item.albumTitle,
                artists = item.artists
            )
        }
        val safeIndex = index.coerceIn(0, tracks.size - 1)
        _positionMs.value = positionMs
        originalQueue = tracks
        _state.update {
            it.copy(
                queue = tracks,
                current = tracks[safeIndex],
                currentIndex = safeIndex,
                durationMs = durationMs,
                isPlaying = false,
                isBuffering = false,
                isLoadingStream = false,
                isLiked = isLiked(tracks[safeIndex])
            )
        }
    }

    fun showLoadingTrack(title: String, channel: String, thumbnail: String, isVideo: Boolean, videoId: String = "", explicit: Boolean = false, artistBrowseId: String? = null, albumBrowseId: String? = null, albumTitle: String? = null, artists: List<ArtistRef> = emptyList()) {
        val track = PlayerTrack(
            title, channel, thumbnail, "", isVideo, videoId,
            explicit, artistBrowseId, albumBrowseId, albumTitle,
            artists = artists
        )
        endedAtMs = 0L
        streamRefreshAttempts = 0
        streamRefreshInFlight = false
        cancelBufferWatchdog(logResume = false)
        originalQueue = listOf(track)
        _state.update {
            it.copy(
                queue = listOf(track),
                current = track,
                currentIndex = 0,
                shuffle = false,
                isLoadingStream = true,
                isBuffering = true,
                isLiked = isLiked(track)
            )
        }
    }

    // Agrega una canción resuelta por stream al final de la cola sin cortar
    // la que está sonando (para las playlists de YT Music, que se van
    // resolviendo en segundo plano mientras suena la primera).
    fun appendStreamTrack(url: String, title: String, channel: String, thumbnail: String, isVideo: Boolean, videoId: String = "", explicit: Boolean = false, artistBrowseId: String? = null, albumBrowseId: String? = null, albumTitle: String? = null, formatInfo: Map<String, Any?>? = null, artists: List<ArtistRef> = emptyList()) {
        // Fase 3.2 (dedupe): el tailJob de playStream y un refill
        // pueden traer el mismo videoId a la vez (el filtro de
        // resolveAndAppendTail se toma al entrar, antes de que el
        // otro apende); sin este guarda la canción caía dos veces en
        // la cola. Los locales tienen videoId vacío: no se dedupean.
        if (videoId.isNotBlank() && _state.value.queue.any { it.videoId == videoId }) {
            AppLog.logAction(context, "player append duplicado, se ignora: $title")
            return
        }
        val track = PlayerTrack(
            title, channel, thumbnail, url, isVideo, videoId,
            explicit, artistBrowseId, albumBrowseId, albumTitle, formatInfo,
            artists = artists
        )
        val queue = _state.value.queue + track
        val index = queue.size - 1
        originalQueue = originalQueue + track
        _state.update { it.copy(queue = queue) }
        runCatching {
            player.addMediaItem(track.toMediaItem(index.toString()))
            // Deck standby armado con la cola: la apendada también va
            // a su timeline, o tras la entrega AutoMix la cola del
            // nuevo principal quedaría corta.
            if (armedKey != null) {
                mixPlayerInstance?.addMediaItem(track.toMediaItem(index.toString()))
            }
            // Autoplay (v1.11.0): si el reproductor ya se había
            // quedado sin canciones (STATE_ENDED) y acaba de llegar una
            // nueva, seguir con ella en vez de quedarse parado con
            // cola nueva.
            if (player.playbackState == Player.STATE_ENDED && player.hasNextMediaItem()) {
                player.seekToNextMediaItem()
                player.prepare()
                player.play()
            }
        }
        // Fase 3.11 (pre-buffer): si la canción apendada quedó como la
        // siguiente de la que suena, su primer pedazo se descarga al
        // caché local mientras suena la actual.
        maybePrebufferNext()
    }

    /**
     * 1.0.9+101 «Reproducir siguiente»: inserta justo después de
     * la actual sin cortarla. En radio, las ya cargadas esperan
     * después de la elegida (no se borran ni se reordenan) y el
     * relleno sigue tras ellas. Si ya era la siguiente, no duplica;
     * si estaba más adelante, se mueve a siguiente. El deck
     * standby de AutoMix recibe la misma inserción para mezclar
     * a la elegida.
     */
    fun insertNextTrack(
        url: String, title: String, channel: String, thumbnail: String,
        isVideo: Boolean, videoId: String = "", explicit: Boolean = false,
        artistBrowseId: String? = null, albumBrowseId: String? = null,
        albumTitle: String? = null, formatInfo: Map<String, Any?>? = null,
        artists: List<ArtistRef> = emptyList()
    ): Boolean {
        val state = _state.value
        if (state.current == null || state.queue.isEmpty()) return false
        val insertAt = (state.currentIndex + 1).coerceIn(0, state.queue.size)
        if (insertAt < state.queue.size &&
            videoId.isNotBlank() && state.queue[insertAt].videoId == videoId
        ) return true
        val track = PlayerTrack(
            title, channel, thumbnail, url, isVideo, videoId,
            explicit, artistBrowseId, albumBrowseId, albumTitle, formatInfo,
            artists = artists
        )
        val rest = state.queue.drop(insertAt)
            .filter { videoId.isBlank() || it.videoId != videoId }
        val queue = state.queue.take(insertAt) + track + rest
        originalQueue = queue
        _state.update { it.copy(queue = queue) }
        runCatching {
            // Quitar la copia vieja más adelante y meter la elegida
            // en su sitio, en ambos decks.
            fun apply(deck: ExoPlayer) {
                if (videoId.isNotBlank()) {
                    for (i in deck.mediaItemCount - 1 downTo insertAt) {
                        val id = deck.getMediaItemAt(i).mediaId
                            .substringAfter('|', "")
                        if (id == videoId) deck.removeMediaItem(i)
                    }
                }
                deck.addMediaItem(insertAt, track.toMediaItem(insertAt.toString()))
            }
            apply(player)
            if (armedKey != null) mixPlayerInstance?.let { apply(it) }
        }
        maybePrebufferNext()
        AppLog.logAction(context, "player reproducir siguiente: $title")
        return true
    }

    /**
     * 1.0.8+95: lossless verificado que llegó en segundo plano.
     * Solo reemplaza una canción FUTURA de la cola que aún no suena
     * ni está armada como entrante AutoMix: sin corte, sin seek y
     * sin retroceso. La que suena jamás se cambia por esta vía
     * (quedó en caché para la próxima reproducción/repeat).
     */
    /**
     * +134: convierte la pista que suena a video o de vuelta a
     * canción, en el mismo segundo y conservando el resto de la
     * cola. La URL ya viene resuelta por PlayerHost; aquí solo se
     * reemplaza el MediaItem actual y se busca la posición.
     */
    fun replaceCurrentTrack(
        url: String,
        title: String,
        channel: String,
        thumbnail: String,
        isVideo: Boolean,
        videoId: String,
        positionMs: Long,
        explicit: Boolean = false,
        artistBrowseId: String? = null,
        albumBrowseId: String? = null,
        albumTitle: String? = null,
        artists: List<ArtistRef> = emptyList(),
    ): Boolean {
        val state = _state.value
        val index = state.currentIndex
        if (index !in state.queue.indices || url.isBlank()) return false
        cancelAutoMix(restoreVolume = true)
        val wasPlaying = player.playWhenReady
        val track = PlayerTrack(
            title = title,
            channel = channel,
            thumbnailUrl = thumbnail,
            uri = url,
            isVideo = isVideo,
            videoId = videoId,
            explicit = explicit,
            artistBrowseId = artistBrowseId,
            albumBrowseId = albumBrowseId,
            albumTitle = albumTitle,
            artists = artists,
        )
        val queue = state.queue.toMutableList().also { it[index] = track }
        originalQueue = queue
        _state.update {
            it.copy(queue = queue, current = track, isLoadingStream = false)
        }
        _positionMs.value = positionMs
        activeDspProcessor.setTrackKey(analysisKey(track))
        if (isCasting) {
            loadRemote(track, positionMs)
            return true
        }
        runCatching {
            player.replaceMediaItem(index, track.toMediaItem(index.toString()))
            player.seekTo(index, positionMs)
            player.prepare()
            if (wasPlaying) player.play() else player.pause()
        }
        reattachVideoSurface()
        AppLog.logAction(
            context,
            "player convertir a ${if (isVideo) "video" else "canción"}: " +
                "$title en ${positionMs}ms"
        )
        return true
    }

    fun replaceQueuedTrackWithLossless(
        videoId: String,
        url: String,
        formatInfo: Map<String, Any?>?,
    ): Boolean {
        val state = _state.value
        val index = state.queue.indexOfFirst { it.videoId == videoId }
        if (index <= state.currentIndex || index !in state.queue.indices) {
            return false
        }
        val old = state.queue[index]
        if (old.formatInfo != null || !old.uri.startsWith("http")) {
            return false
        }
        if (armedKey != null && armedKey == analysisKey(old)) {
            AppLog.logAction(
                context,
                "lossless fondo: ${old.title} ya está armada en " +
                    "AutoMix; queda en caché, no se toca la mezcla"
            )
            return false
        }
        val track = old.copy(uri = url, formatInfo = formatInfo)
        val queue = state.queue.toMutableList().also { it[index] = track }
        originalQueue = originalQueue.map {
            if (it.videoId == videoId) track else it
        }
        _state.update { it.copy(queue = queue) }
        runCatching {
            player.replaceMediaItem(index, track.toMediaItem(index.toString()))
            if (armedKey != null) {
                mixPlayerInstance?.replaceMediaItem(
                    index, track.toMediaItem(index.toString())
                )
            }
        }.onFailure {
            AppLog.logAction(
                context,
                "lossless fondo: no se pudo poner en cola " +
                    "${track.title}: ${it.message}"
            )
            return false
        }
        AppLog.logAction(
            context,
            "lossless fondo: ${track.title} entra en la cola " +
                "(posición ${index + 1}) sin cortar la que suena"
        )
        return true
    }

    // Fase 3.3: reanuda la canción actual con una URL recién resuelta,
    // en la posición donde se quedó (la llama el PlayerHost cuando el
    // re-resolve termina bien). Si la canción ya cambió, se descarta: el
    // usuario picó otra cosa mientras se resolvía.
    fun refreshCurrentStream(videoId: String, url: String, positionMs: Long, bitrateTier: Int = 0) {
        val state = _state.value
        val index = state.currentIndex
        val current = state.current
        if (current == null || current.videoId != videoId || index !in state.queue.indices) {
            streamRefreshInFlight = false
            AppLog.logAction(
                context,
                "stream: re-resuelto pero la canción cambió, se descarta ($videoId)"
            )
            return
        }
        // Fase 3.8: si la canción YA volvió a sonar sola con la URL vieja
        // mientras el re-resolve estaba en vuelo, la URL fresca se
        // descarta: reemplazarla rebobinaría la canción a la posición del
        // trabón. El re-resolve solo vale si sigue trabada.
        if (player.playbackState == Player.STATE_READY && player.isPlaying) {
            streamRefreshInFlight = false
            AppLog.logAction(
                context,
                "stream: re-resuelto pero la canción ya sonaba sola, se descarta ($videoId)"
            )
            return
        }
        val track = current.copy(uri = url, formatInfo = null)
        val queue = state.queue.toMutableList().also { it[index] = track }
        originalQueue = originalQueue.map { if (it.videoId == videoId) track else it }
        _state.update { it.copy(queue = queue, current = track) }
        if (isCasting) {
            // URL fresca en el TV, desde donde iba la canción.
            streamRefreshInFlight = false
            AppLog.logAction(
                context,
                "stream: re-resuelto, recargando en el TV en ${positionMs}ms (${track.title})"
            )
            loadRemote(track, positionMs)
            return
        }
        streamRefreshInFlight = false
        // URL nueva = medida nueva: el ancho sostenido se mide desde
        // este re-resolve, no desde el arranque de la canción.
        resetStreamThroughput()
        // Fase 3.10: la URL fresca trae su propio itag (el re-resolve
        // bajó de tier si la red no alcanzaba): si luego la red
        // mejora, la subida de calidad vuelve a estar disponible.
        currentBitrateTier = bitrateTier
        qualityUpgradedThisTrack = false
        prepareStartedAtMs = System.currentTimeMillis()
        prepareTitle = track.title
        firstByteAtMs = 0L
        // Fase 3.11: la URL fresca casi nunca está en el caché (es
        // nueva), pero si el re-resolve devolvió la misma URL que ya
        // se pre-buffereó, el arranque sí sale del caché.
        markCacheStart(url)
        AppLog.logAction(
            context,
            "stream: re-resuelto, reanudando en ${positionMs}ms (${track.title})"
        )
        runCatching {
            player.replaceMediaItem(index, track.toMediaItem(index.toString()))
            if (armedKey != null) {
                mixPlayerInstance?.replaceMediaItem(
                    index, track.toMediaItem(index.toString())
                )
            }
            player.seekTo(index, positionMs.coerceAtLeast(0L))
            player.prepare()
            player.play()
        }
    }

    // Fase 3.10: ¿subir de itag en caliente? Solo si la canción
    // arrancó barata (139/140) porque la red iba lenta y la red
    // mejoró de verdad: ≥200 kbps sostenidos, ≥20 s de colchón y
    // ≥20 s sonando. Una sola vez por canción: el cambio cuesta un
    // re-buffer, así que no se hace a la primera medida buena (la
    // red sube y baja por momentos). Si la red sigue lenta, la canción
    // sigue con el itag bajo y suena bien: la calidad no vale un
    // trabón. La subida la ejecuta PlayerHost (re-resolve con el
    // 251) y aterriza en upgradeCurrentStream.
    private fun maybeUpgradeQuality() {
        if (currentBitrateTier <= 0 || qualityUpgradedThisTrack) return
        val current = _state.value.current ?: return
        // FLAC/lossless jamás se "sube" a YouTube 251.
        if (current.formatInfo != null) return
        if (current.videoId.isBlank() || !current.uri.startsWith("http")) return
        if (playingSinceMs == 0L ||
            System.currentTimeMillis() - playingSinceMs < 20_000L
        ) return
        val kbps = sustainedKbps()
        if (kbps < 200L) return
        val headroomMs = runCatching {
            player.bufferedPosition - player.currentPosition
        }.getOrDefault(0L)
        if (headroomMs < 20_000L) return
        qualityUpgradedThisTrack = true
        val position = runCatching { player.currentPosition }.getOrDefault(0L)
        AppLog.logAction(
            context,
            "stream: subiendo a itag 251 (red a ~${kbps} kbps, colchón ${headroomMs / 1000}s)"
        )
        onQualityUpgradeNeeded?.invoke(current.videoId, position, current.isVideo)
    }

    // Fase 3.10: cambio a itag alto en caliente (ver
    // maybeUpgradeQuality). Igual que refreshCurrentStream pero SIN
    // el guarda de "ya suena sola" — el cambio ES mientras suena, en
    // la posición actual: no rebobina ni para la canción más que el
    // re-buffer del cambio. Si la canción cambió mientras se resolvía,
    // se descarta (la subida era para la anterior).
    fun upgradeCurrentStream(videoId: String, url: String, positionMs: Long) {
        val state = _state.value
        val index = state.currentIndex
        val current = state.current
        if (current == null || current.videoId != videoId || index !in state.queue.indices) {
            AppLog.logAction(context, "stream: subida descartada, la canción cambió ($videoId)")
            return
        }
        val track = current.copy(uri = url, formatInfo = null)
        val queue = state.queue.toMutableList().also { it[index] = track }
        originalQueue = originalQueue.map { if (it.videoId == videoId) track else it }
        _state.update { it.copy(queue = queue, current = track) }
        currentBitrateTier = 0
        qualityUpgradedThisTrack = true
        resetStreamThroughput()
        prepareStartedAtMs = System.currentTimeMillis()
        prepareTitle = track.title
        firstByteAtMs = 0L
        // Fase 3.11: la URL del 251 es fresca (no está en el caché),
        // pero se mide igual por si el pre-buffer la alcanzó.
        markCacheStart(url)
        AppLog.logAction(context, "stream: subido a itag 251 en ${positionMs}ms (${track.title})")
        runCatching {
            player.replaceMediaItem(index, track.toMediaItem(index.toString()))
            if (armedKey != null) {
                mixPlayerInstance?.replaceMediaItem(
                    index, track.toMediaItem(index.toString())
                )
            }
            player.seekTo(index, positionMs.coerceAtLeast(0L))
            player.prepare()
            player.play()
        }
    }

    // Fase 3.3: el re-resolve falló con ERROR DURO de ExoPlayer (o se
    // acabaron los intentos y lo decide el watchdog): se salta a la
    // siguiente canción, como hacía el error antes. La llama el
    // PlayerHost solo cuando fromError=true (3.8): un re-resolve
    // fallido a media canción por trabón ya NO salta (abortStreamRefresh
    // + el watchdog reintenta).
    fun skipAfterStreamError() {
        streamRefreshInFlight = false
        AppLog.logAction(context, "stream: re-resolve fallido, se salta a la siguiente")
        skipOrStopAfterError()
    }
    // Fase 3.3: el re-resolve ya no aplica (la canción cambió mientras se
    // resolvía): solo libera el candado para que la canción nueva pueda
    // reintentarlo si le toca.
    fun abortStreamRefresh() {
        streamRefreshInFlight = false
    }

    // El comportamiento viejo del error: siguiente canción si hay, si no
    // parar. Sin esto, una canción sin re-resolve posible se quedaba
    // colgada en error.
    private fun skipOrStopAfterError() {
        if (player.hasNextMediaItem()) {
            player.seekToNextMediaItem()
            player.prepare()
            player.play()
        } else {
            stopTicker()
            _state.update { it.copy(isPlaying = false, isBuffering = false, isSeeking = false) }
        }
    }

    // Fase 3.3: ¿vale re-resolver la canción actual? Solo streams de
    // YouTube (videoId + URL http): un local malo no se arregla
    // resolviendo. Máx. 3 intentos por canción y uno en vuelo. Devuelve
    // true si disparó el re-resolve (el llamador no debe hacer nada
    // más); false si no aplica y hay que seguir con el camino viejo.
    // Fase 3.6 (escalera de itag): el intento 1 pide la URL fresca
    // con el mismo itag (una URL nueva, otro servidor de googlevideo,
    // a veces basta); el 2 baja a 140/139 y el 3 a 139/249. Si la
    // descarga medida ya va por debajo del umbral, el intento 1 baja
    // directo al itag bajo sin quemar un intento en el 251 que ya se
    // sabe que no alcanza. La reanudación es en la posición EXACTA
    // capturada aquí (ver refreshCurrentStream): nunca se salta
    // adelante. Fase 3.8: el fromError se deriva del motivo — "error
    // ..." es un error duro de ExoPlayer, "buffer trabado ..." es
    // solo un trabón (ver onStreamRefreshNeeded).
    private fun maybeRefreshStream(reason: String): Boolean {
        val track = _state.value.current ?: return false
        if (track.videoId.isBlank() || !track.uri.startsWith("http")) return false
        val callback = onStreamRefreshNeeded ?: return false
        if (streamRefreshInFlight || streamRefreshAttempts >= MAX_STREAM_REFRESH_ATTEMPTS) {
            return false
        }
        val position = runCatching { player.currentPosition }.getOrDefault(0L)
        val kbps = sustainedKbps()
        val attempt = streamRefreshAttempts + 1
        val bitrateTier = when {
            attempt >= MAX_STREAM_REFRESH_ATTEMPTS -> 2
            kbps in 0L until MIN_BITRATE_KBPS -> 2
            attempt >= 2 || kbps in 0L until LOW_BITRATE_KBPS -> 1
            else -> 0
        }
        streamRefreshAttempts++
        streamRefreshInFlight = true
        AppLog.logAction(
            context,
            "stream: re-resolviendo ${track.videoId} en ${position}ms " +
                "(intento $attempt/$MAX_STREAM_REFRESH_ATTEMPTS, $reason, " +
                "itag tier $bitrateTier, ancho ~${if (kbps < 0) "?" else "$kbps"} kbps)"
        )
        callback(track.videoId, position, track.isVideo, bitrateTier, reason.startsWith("error"))
        return true
    }

    // Watchdog de rebuffer (fase 3.3): arranca al entrar en BUFFERING
    // con ganas de sonar. A los 5 s loguea el vacío (con el ancho
    // medido, para saber si la descarga no alcanza); a los 6 s
    // dispara el re-resolve como si fuera un error (fase 3.6: antes
    // 20 s, que el log del teléfono probó que NUNCA disparaba porque
    // los trabones se resuelven solos en 6-15 s). Si la música
    // vuelve antes, no pasa nada.
    // Fase 3.8: BUCLE mientras siga en BUFFERING. Antes el watchdog
    // disparaba UNA vez por entrada en BUFFERING: si el re-resolve
    // fallaba, el candado se liberaba pero nadie volvía a intentarlo
    // (la canción se quedaba colgada en silencio hasta que la URL
    // original se recuperara sola). Ahora, tras un re-resolve
    // fallido, el bucle espera a que termine y vuelve a intentarlo
    // con el siguiente intento, hasta agotar los 3: solo entonces se
    // salta a la siguiente canción. Si la música vuelve en medio, el
    // bucle sale solo (la condición del while ya no entra).
    private fun startBufferWatchdog() {
        if (bufferWatchdogJob?.isActive == true) return
        if (bufferingSinceMs == 0L) bufferingSinceMs = System.currentTimeMillis()
        val trackTitle = _state.value.current?.title
        bufferWatchdogJob = scope.launch {
            var firstCheck = true
            while (player.playbackState == Player.STATE_BUFFERING && player.playWhenReady) {
                // 1.0.8+84: primer ataque a los 4 s y reintentos cada
                // 2 s. Antes cada vuelta del bucle volvía a esperar
                // 5+1 s aunque el re-resolve ya hubiera fallado, así
                // que el segundo intento llegaba tardísimo.
                delay(if (firstCheck) BUFFER_STUCK_MS else 2_000L)
                firstCheck = false
                if (player.playbackState != Player.STATE_BUFFERING || !player.playWhenReady) {
                    return@launch
                }
                val pos = runCatching { player.currentPosition }.getOrDefault(0L)
                val kbps = sustainedKbps()
                val stalledMs = System.currentTimeMillis() - bufferingSinceMs
                AppLog.logAction(
                    context,
                    "buffer: trabado ${stalledMs}ms en ${pos}ms " +
                        "($trackTitle, ancho ~${if (kbps < 0) "?" else "$kbps"} kbps)",
                )
                if (streamRefreshInFlight) continue
                analysisJob?.cancel()
                if (!maybeRefreshStream("buffer trabado ${stalledMs}ms")) {
                    val track = _state.value.current
                    if (track != null && track.videoId.isNotBlank() &&
                        streamRefreshAttempts >= MAX_STREAM_REFRESH_ATTEMPTS
                    ) {
                        AppLog.logAction(
                            context,
                            "buffer: sin intentos de re-resolve, se salta a la siguiente",
                        )
                        skipOrStopAfterError()
                    }
                    return@launch
                }
            }
        }
    }

    // Para el watchdog al salir de BUFFERING. Si el hueco fue de 5 s o
    // más y la música volvió (READY), se loguea la reanudación con su
    // duración: es lo que distingue "microcorte" de "cuelgue".
    private fun cancelBufferWatchdog(logResume: Boolean) {
        bufferWatchdogJob?.cancel()
        bufferWatchdogJob = null
        if (bufferingSinceMs != 0L) {
            val stalledMs = System.currentTimeMillis() - bufferingSinceMs
            bufferingSinceMs = 0L
            if (logResume && stalledMs >= BUFFER_EMPTY_LOG_MS) {
                val pos = runCatching { player.currentPosition }.getOrDefault(0L)
                AppLog.logAction(
                    context,
                    "buffer: reanudado tras ${stalledMs}ms en ${pos}ms " +
                        "(${_state.value.current?.title})"
                )
            }
        }
    }

    fun togglePlay() {
        startPlaybackService()
        if (_state.value.current == null) return
        if (isCasting) {
            val sink = remoteSink ?: return
            val playing = _state.value.isPlaying
            if (playing) sink.pause() else sink.play()
            _state.update { it.copy(isPlaying = !playing) }
            if (playing) stopTicker() else startTicker()
            return
        }
        if (player.isPlaying) {
            pausedByZeroVolume = false
            cancelAutoMix(restoreVolume = true)
            player.pause()
        } else player.play()
    }

    /** Play desde dispositivo externo / sesión multimedia. */
    fun playExternal() {
        startPlaybackService()
        if (_state.value.current == null) return
        if (isCasting) {
            remoteSink?.play()
            _state.update { it.copy(isPlaying = true) }
            startTicker()
            return
        }
        player.play()
    }

    /**
     * Pausa explícita (1.0.13+126, temporizador de apagado): pausa
     * si suena y no hace nada si ya estaba en pausa. Nunca reanuda
     * (a diferencia de togglePlay) y no limpia la cola (a
     * diferencia de stop). Si AutoMix está mezclando, la mezcla se
     * cancela restaurando el volumen, igual que al pausar a mano.
     */
    fun pausePlayback() {
        pausedByZeroVolume = false
        if (_state.value.current == null) return
        if (isCasting) {
            remoteSink?.pause()
            _state.update { it.copy(isPlaying = false) }
            stopTicker()
            return
        }
        cancelAutoMix(restoreVolume = true)
        player.pause()
    }

    /** Pausa desde dispositivo externo / sesión multimedia. */
    fun pauseExternal() {
        pausedByZeroVolume = false
        if (isCasting) {
            remoteSink?.pause()
            _state.update { it.copy(isPlaying = false) }
            stopTicker()
            return
        }
        player.pause()
    }

    fun seekTo(ms: Long) {
        cancelAutoMix(restoreVolume = true)
        if (isCasting) {
            remoteSink?.seekTo(ms.coerceAtLeast(0L))
            updatePosition()
            return
        }
        // Adelanto sin pausa (v1.10): si estaba sonando, el seek NO
        // pausa el reproductor — solo queda cargando (isSeeking) hasta
        // que ExoPlayer llega a READY en la posición nueva. El
        // playWhenReady se queda en true todo el tiempo.
        if (player.isPlaying) {
            _state.update { it.copy(isSeeking = true) }
        }
        val target = ms.coerceIn(0L, player.duration.coerceAtLeast(0L))
        player.seekTo(target)
        updatePosition()
    }

    fun next() {
        startPlaybackService()
        cancelAutoMix(restoreVolume = true)
        if (isCasting) {
            val state = _state.value
            val index = state.currentIndex + 1
            if (index !in state.queue.indices) return
            _state.update {
                it.copy(
                    current = state.queue[index],
                    currentIndex = index,
                    isLiked = isLiked(state.queue[index])
                )
            }
            loadRemoteCurrent()
            return
        }
        if (player.hasNextMediaItem()) player.seekToNextMediaItem()
    }

    fun previous() {
        startPlaybackService()
        cancelAutoMix(restoreVolume = true)
        if (isCasting) {
            val state = _state.value
            val index = state.currentIndex - 1
            if (index !in state.queue.indices) return
            _state.update {
                it.copy(
                    current = state.queue[index],
                    currentIndex = index,
                    isLiked = isLiked(state.queue[index])
                )
            }
            loadRemoteCurrent()
            return
        }
        if (player.hasPreviousMediaItem()) player.seekToPreviousMediaItem()
    }

    /** Repeat desde el panel del sistema: sincroniza estado y decks. */
    fun setRepeatModeExternal(mode: Int) {
        val repeat = when (mode) {
            Player.REPEAT_MODE_ALL -> RepeatMode.ALL
            Player.REPEAT_MODE_ONE -> RepeatMode.ONE
            else -> RepeatMode.OFF
        }
        _state.update { it.copy(repeatMode = repeat) }
        player.repeatMode = mode
        mixPlayerInstance?.repeatMode = mode
    }

    fun cycleRepeatMode() {
        val next = when (_state.value.repeatMode) {
            RepeatMode.OFF -> RepeatMode.ALL
            RepeatMode.ALL -> RepeatMode.ONE
            RepeatMode.ONE -> RepeatMode.OFF
        }
        _state.update { it.copy(repeatMode = next) }
        val mode = when (next) {
            RepeatMode.OFF -> Player.REPEAT_MODE_OFF
            RepeatMode.ALL -> Player.REPEAT_MODE_ALL
            RepeatMode.ONE -> Player.REPEAT_MODE_ONE
        }
        player.repeatMode = mode
        mixPlayerInstance?.repeatMode = mode
    }

    fun toggleShuffle() {
        // 1.0.8+93: reordenar con standby armado dejaba su timeline
        // viejo; al promover, el índice caía en otra canción de la cola
        // nueva y Samsung/UI decían una canción distinta a la audible.
        cancelAutoMix(restoreVolume = true)
        val state = _state.value
        val current = state.current
        if (current == null) {
            _state.update { it.copy(shuffle = !it.shuffle) }
            return
        }
        val position = player.currentPosition
        val wasPlaying = player.isPlaying
        if (!state.shuffle) {
            val rest = state.queue.filterIndexed { i, _ -> i != state.currentIndex }.shuffled()
            val newQueue = listOf(current) + rest
            _state.update { it.copy(queue = newQueue, currentIndex = 0, shuffle = true) }
            applyToPlayer(newQueue, 0, position)
        } else {
            val restored = originalQueue
            val index = restored.indexOfFirst { it == current }.takeIf { it >= 0 } ?: 0
            _state.update { it.copy(queue = restored, currentIndex = index, shuffle = false) }
            applyToPlayer(restored, index, position)
        }
        player.prepare()
        if (wasPlaying) player.play()
    }

    fun setPlaybackSpeed(speed: Float) {
        tempoReturnJob?.cancel()
        _state.update { it.copy(playbackSpeed = speed) }
        player.setPlaybackSpeed(speed)
    }

    fun setVolume(volume: Float) {
        val clamped = volume.coerceIn(0f, 1f)
        val am = audioManager
        if (am != null) {
            val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
            val index = kotlin.math.round(clamped * max).toInt().coerceIn(0, max)
            runCatching {
                am.setStreamVolume(AudioManager.STREAM_MUSIC, index, 0)
            }
        }
        if (isCasting) remoteSink?.setVolume(clamped)
        // Volumen interno siempre pleno (manda el del celular);
        // solo el ducking de foco lo baja.
        if (!autoMixActive) player.volume = duckFactor
        // Fracción real: un paso de volumen ya reanuda; un valor
        // del slider que redondea a 0 pasos sigue en silencio.
        onVolumeChanged(if (am != null) systemVolumeFraction() else clamped)
    }

    fun toggleLike() {
        val current = _state.value.current ?: return
        val key = likeKey(current)
        if (key in likedKeys) likedKeys.remove(key) else likedKeys.add(key)
        _state.update { it.copy(isLiked = key in likedKeys) }
    }

    // 5.5: favorito persistente vive en la biblioteca de Dart; esto
    // solo sincroniza la estrella/MediaSession sin alternar a ciegas.
    fun setLiked(title: String, channel: String, liked: Boolean) {
        val key = "$title|$channel"
        if (liked) likedKeys.add(key) else likedKeys.remove(key)
        val current = _state.value.current
        if (current != null && likeKey(current) == key) {
            _state.update { it.copy(isLiked = liked) }
        }
    }

    fun seekRelative(seconds: Long) {
        val pos = if (isCasting) remoteSink?.positionMs ?: 0L else player.currentPosition
        seekTo(pos + seconds * 1000L)
    }

    fun playAt(index: Int) {
        startPlaybackService()
        cancelAutoMix(restoreVolume = true)
        val queue = _state.value.queue
        if (index !in queue.indices) return
        if (isCasting) {
            _state.update {
                it.copy(
                    current = queue[index],
                    currentIndex = index,
                    isLiked = isLiked(queue[index])
                )
            }
            loadRemoteCurrent()
            return
        }
        player.seekTo(index, 0L)
        player.prepare()
        player.play()
    }

    fun stop() {
        cancelAutoMix(restoreVolume = true)
        AppLog.logAction(context, "player stop")
        if (isCasting) remoteSink?.stop()
        endedAtMs = 0L
        streamRefreshAttempts = 0
        streamRefreshInFlight = false
        streamStartedAtMs = 0L
        pendingStartAtMs = 0L
        pendingStartTitle = null
        pendingStartResolveMs = -1L
        // Fase 3.10: limpiar las marcas de la 3.10 (prepare, itag,
        // subida) para que la siguiente canción empiece limpia.
        prepareStartedAtMs = 0L
        prepareTitle = null
        firstByteAtMs = 0L
        currentBitrateTier = 0
        qualityUpgradedThisTrack = false
        playingSinceMs = 0L
        cancelBufferWatchdog(logResume = false)
        stopTicker()
        player.stop()
        abandonAudioFocus()
        originalQueue = emptyList()
        activeDspProcessor.setTrackKey(null)
        standbyDspProcessor?.setTrackKey(null)
        _positionMs.value = 0L
        _lyricsPositionMs.value = 0L
        // El volumen es propiedad del player (persiste entre canciones): no
        // resetearlo al parar.
        _state.update { PlayerState(volume = it.volume) }
        runCatching { context.stopService(Intent(context, PlaybackService::class.java)) }
    }

    fun release() {
        AppLog.logAction(context, "player release")
        stopTicker()
        runCatching { context.stopService(Intent(context, PlaybackService::class.java)) }
        cancelAutoMix(restoreVolume = false)
        abandonAudioFocus()
        runCatching { mixPlayerInstance?.release() }
        mixPlayerInstance = null
        player.release()
    }

    // ---------- AutoMix (1.0.6) ----------
    // Mezcla tipo DJ entre la canción que suena y la siguiente:
    // análisis BPM/tonalidad en el teléfono (AutoMixAnalyzer),
    // beatmatch con pitch corregido (PlaybackParameters velocidad
    // sin ardilla), fundido equal-power con intercambio de bajos
    // (Equalizer por sesión) y arranque en el outro/cue reales.
    // Apagado = ni análisis ni segundo reproductor: cero gasto.
    private var autoMixEnabled = false
    private var autoMixSeconds = 8
    private var autoMixHarmonic = true
    private var autoMixActive = false
    private var autoMixJob: Job? = null
    private var tempoReturnJob: Job? = null
    private var analysisJob: Job? = null
    private val analysisAttempted = mutableSetOf<String>()
    private var mixPlayerInstance: ExoPlayer? = null
    private var mixEqualizerOut: Equalizer? = null
    private var mixEqualizerIn: Equalizer? = null
    private var autoMixForKey: String? = null
    private var armedKey: String? = null
    // La sesión ya apunta al deck entrante (mitad del fundido).
    private var sessionOnIncoming = false

    // Transiciones creadas por el usuario entre dos canciones de una
    // playlist (tipo Spotify Mix): mandan sobre AutoMix general y
    // se aplican aunque AutoMix esté apagado.
    data class CustomTransition(
        val preset: String = "auto",
        val bars: Int = 4,
        val seconds: Double = 8.0,
        val curve: String = "smooth",
        val bassSwap: Double = 0.5,
        val bassPoint: Double = 0.5,
        val filter: String = "none",
        val beatmatch: Boolean = true,
        val tempoPercent: Double = 0.0,
        val cueOffsetMs: Long = 0L,
        val exitOffsetMs: Long = 0L,
        val loopMs: Long = 0L,
        val loopCount: Int = 0
    )

    private var customTransitions: Map<String, CustomTransition> = emptyMap()

    fun setCustomTransitions(transitions: List<Map<String, Any?>>) {
        customTransitions = transitions.mapNotNull { map ->
            val from = map["fromId"] as? String ?: return@mapNotNull null
            val to = map["toId"] as? String ?: return@mapNotNull null
            "$from>$to" to CustomTransition(
                preset = map["preset"] as? String ?: "auto",
                bars = (map["bars"] as? Number)?.toInt() ?: 4,
                seconds = (map["seconds"] as? Number)?.toDouble() ?: 8.0,
                curve = map["curve"] as? String ?: "smooth",
                bassSwap = (map["bassSwap"] as? Number)?.toDouble() ?: 0.5,
                bassPoint = (map["bassPoint"] as? Number)?.toDouble() ?: 0.5,
                filter = map["filter"] as? String ?: "none",
                beatmatch = map["beatmatch"] as? Boolean ?: true,
                tempoPercent = (map["tempoPercent"] as? Number)?.toDouble() ?: 0.0,
                cueOffsetMs = (((map["cueOffsetSeconds"] as? Number)?.toDouble() ?: 0.0) * 1000).toLong(),
                exitOffsetMs = (((map["exitOffsetSeconds"] as? Number)?.toDouble() ?: 0.0) * 1000).toLong(),
                loopMs = (((map["loopSeconds"] as? Number)?.toDouble() ?: 0.0) * 1000).toLong(),
                loopCount = (map["loopCount"] as? Number)?.toInt() ?: 0
            )
        }.toMap()
        AppLog.logAction(context, "transiciones: ${customTransitions.size} creadas")
    }

    fun autoMixAnalysisMap(videoId: String): Map<String, Any?>? {
        val a = AutoMixAnalyzer.loadPersisted(context, videoId) ?: return null
        return mapOf(
            "bpm" to a.bpm,
            "camelot" to a.camelotLabel,
            "cueMs" to a.cueMs,
            "confidence" to a.confidence
        )
    }

    fun setAutoMix(enabled: Boolean, seconds: Int, harmonic: Boolean) {
        autoMixEnabled = enabled
        // Segundos = duración del fundido MANUAL (AutoMix apagado).
        // Encendido, la duración es inteligente y este valor no manda.
        autoMixSeconds = seconds.coerceIn(0, 16)
        autoMixHarmonic = harmonic
        cancelAutoMix(restoreVolume = true)
        AppLog.logAction(
            context,
            "automix: " + if (enabled) {
                "encendido, duración inteligente" +
                    if (harmonic) " armónica" else ""
            } else {
                "apagado, fundido manual de ${autoMixSeconds}s"
            }
        )
    }

    private fun analysisKey(track: PlayerTrack): String =
        track.videoId.ifBlank { "${track.title}|${track.channel}" }

    private fun nextIndexForAutoMix(): Int? {
        val state = _state.value
        if (state.repeatMode == RepeatMode.ONE) return null
        val next = state.currentIndex + 1
        if (next in state.queue.indices) return next
        if (state.repeatMode == RepeatMode.ALL && state.queue.size > 1) return 0
        return null
    }

    private fun maybeAutoMix() {
        if (autoMixActive || isCasting) return
        if (!player.isPlaying || player.playbackState != Player.STATE_READY) return
        val state = _state.value
        val current = state.current ?: return
        if (current.uri.isBlank() || current.isVideo) return
        val nextIndex = nextIndexForAutoMix() ?: return
        val next = state.queue[nextIndex]
        if (next.uri.isBlank() || next.isVideo) return
        val custom = customTransitions[
            analysisKey(current) + ">" + analysisKey(next)
        ]
        if (custom == null && !autoMixEnabled && autoMixSeconds <= 0) return
        val smart = autoMixEnabled || custom != null
        val duration = player.duration
        if (duration < 45_000L) return
        val position = player.currentPosition
        val remaining = duration - position

        // Análisis anticipado: solo AutoMix encendido y con colchón
        // de buffer amplio (o archivo local) para no robarle red a
        // la canción que suena. En fundido manual no se analiza nada.
        if (smart && remaining < 150_000L) {
            scheduleAnalysis(current, next)
        }

        val currentAnalysis = if (smart) {
            AutoMixAnalyzer.cached(analysisKey(current))
        } else {
            null
        }
        val nextAnalysis = if (smart) {
            AutoMixAnalyzer.cached(analysisKey(next))
        } else {
            null
        }
        var fadeMs = when {
            custom != null -> {
                val bpm = currentAnalysis?.bpm ?: 0.0
                if (bpm > 0) {
                    // Duración en compases como Spotify: 2/4/8.
                    (custom.bars * 4.0 * 60_000.0 / bpm).toLong()
                        .coerceIn(1_500L, 24_000L)
                } else {
                    (custom.seconds * 1000).toLong().coerceIn(1_000L, 24_000L)
                }
            }
            autoMixEnabled -> intelligentFadeMs(currentAnalysis, nextAnalysis)
            else -> autoMixSeconds * 1000L
        }
        val outroMs = if (smart) {
            currentAnalysis?.outroMs?.takeIf { it > 0L } ?: duration
        } else {
            duration
        }
        var mixStartMs = minOf(outroMs, duration) - fadeMs
        // Fade real detectado (primer casi silencio o patrón de
        // desvanecimiento): la mezcla arranca un poco ANTES de que
        // la canción se empiece a apagar y dura lo que dura ese
        // apagado, no una duración fija. Cada canción mezcla distinto.
        val fadeStart = currentAnalysis?.fadeStartMs ?: 0L
        val fadeEnd = currentAnalysis?.fadeEndMs ?: 0L
        if (smart && custom == null && fadeStart > 0L && fadeEnd > fadeStart) {
            val preLeadMs = (fadeMs / 3).coerceIn(2_000L, 4_500L)
            mixStartMs = fadeStart - preLeadMs
            fadeMs = (fadeEnd - mixStartMs).coerceIn(4_000L, 20_000L)
            mixStartMs = fadeEnd - fadeMs
        }
        if (smart && custom == null && fadeStart <= 0L) {
            // +131: entrar en frase (8 compases), no en cualquier beat.
            mixStartMs = AutoMixPlanner.phraseAlign(
                mixStartMs, currentAnalysis, position
            )
        }
        if (custom != null) mixStartMs += custom.exitOffsetMs
        // Análisis tardío: si el punto ya pasó, la mezcla se
        // comprime a lo que queda hasta el fin del fade/final.
        if (position > mixStartMs) {
            val mixEndMs = mixStartMs + fadeMs
            fadeMs = (mixEndMs - position).coerceIn(1_500L, fadeMs)
            mixStartMs = position
        }
        // Armar el segundo reproductor ANTES (como BitChord): la
        // entrante se carga en su cue y bufferiza en silencio; si
        // se prepara al empezar el fundido, el primer byte tarda
        // segundos y la mezcla entra muda. Esa era la causa de
        // "no sirve ese automix".
        if (position >= mixStartMs - ARM_LEAD_MS) {
            armIncoming(next, nextIndex, ((nextAnalysis?.cueMs ?: 0L) + (custom?.cueOffsetMs ?: 0L)).coerceAtLeast(0L))
        }
        if (position < mixStartMs || remaining < 1_500L) return
        if (autoMixForKey == analysisKey(current) + ">" + analysisKey(next)) return
        startAutoMix(next, nextIndex, fadeMs, currentAnalysis, nextAnalysis, custom)
    }

    /**
     * Duración inteligente de la mezcla según las dos canciones:
     * compatibles en tonalidad y BPM cercano = mezcla larga de DJ;
     * choque armónico o BPM lejano = mezcla corta y limpia. Se
     * redondea a frase musical (16 beats de la saliente) cuando hay
     * BPM fiable, entre 4 y 14 segundos.
     */
    private fun intelligentFadeMs(
        current: AutoMixAnalysis?,
        next: AutoMixAnalysis?
    ): Long {
        if (current == null || next == null) return 8_000L
        return AutoMixPlanner.fadeMs(current, next, autoMixHarmonic)
    }

    private fun scheduleAnalysis(current: PlayerTrack, next: PlayerTrack) {
        if (analysisJob?.isActive == true) return
        val bufferedAhead = runCatching {
            player.bufferedPosition - player.currentPosition
        }.getOrDefault(0L)
        val local = !current.uri.startsWith("http")
        if (!local && bufferedAhead < 40_000L) return
        val targets = listOf(current, next).filter {
            AutoMixAnalyzer.cached(analysisKey(it)) == null &&
                analysisKey(it) !in analysisAttempted
        }
        if (targets.isEmpty()) return
        targets.forEach { analysisAttempted.add(analysisKey(it)) }
        analysisJob = scope.launch(Dispatchers.IO) {
            for (track in targets) {
                if (!autoMixEnabled && customTransitions.isEmpty()) break
                runCatching {
                    AutoMixAnalyzer.analyze(
                        context, analysisKey(track), track.uri, track.title
                    )
                }
            }
        }
    }

    private fun mixPlayer(): ExoPlayer {
        mixPlayerInstance?.let { return it }
        // Deck standby idéntico al activo: al terminar la mezcla se
        // queda como principal, así que nace con la misma
        // configuración (buffer, noisy, caché). El foco de audio es
        // manual y único para la app (ver audioFocusListener).
        val processor = standbyDspProcessor ?: PocoyiAudioProcessor()
            .also { standbyDspProcessor = it }
        val created = buildDeck(processor)
        mixPlayerInstance = created
        return created
    }

    private fun armIncoming(next: PlayerTrack, nextIndex: Int, cueMs: Long) {
        val key = analysisKey(next)
        if (armedKey == key) return
        armedKey = key
        runCatching {
            val incoming = mixPlayer()
            standbyDspProcessor?.setTrackKey(key)
            incoming.stop()
            incoming.clearMediaItems()
            incoming.volume = 0f
            incoming.playWhenReady = false
            // Cola COMPLETA en el standby, parado en la entrante: al
            // terminar la mezcla este deck se queda como principal
            // (sin seek de entrega) y ya trae timeline, siguiente y
            // repeat para seguir como si nada.
            val queue = _state.value.queue
            incoming.setMediaItems(
                queue.mapIndexed { i, track -> track.toMediaItem(i.toString()) },
                nextIndex,
                cueMs
            )
            incoming.repeatMode = player.repeatMode
            incoming.prepare()
            AppLog.logAction(
                context,
                "automix: entrante armada en cue ${cueMs}ms (${next.title})"
            )
        }.onFailure {
            armedKey = null
            AppLog.logAction(
                context,
                "automix: no se pudo armar la entrante: ${it.message}"
            )
        }
    }

    private fun startAutoMix(
        next: PlayerTrack,
        nextIndex: Int,
        fadeMs: Long,
        currentAnalysis: AutoMixAnalysis?,
        nextAnalysis: AutoMixAnalysis?,
        custom: CustomTransition? = null
    ) {
        val state = _state.value
        val current = state.current ?: return
        autoMixForKey = analysisKey(current) + ">" + analysisKey(next)
        autoMixActive = true
        val userVolume = 1f // +132 manda volumen celular
        val userSpeed = state.playbackSpeed
        // Beatmatch: la entrante suena al BPM de la saliente, con
        // pitch corregido (sin ardilla) y tope ±8% como un DJ.
        var matchedSpeed = userSpeed
        if ((custom?.beatmatch ?: autoMixHarmonic) && currentAnalysis != null && nextAnalysis != null &&
            currentAnalysis.bpm > 0 && nextAnalysis.bpm > 0 &&
            currentAnalysis.confidence > 0.15 && nextAnalysis.confidence > 0.15
        ) {
            val ratio = AutoMixPlanner.tempoRatio(
                currentAnalysis.bpm, nextAnalysis.bpm
            )
            matchedSpeed = (userSpeed * ratio).toFloat()
        }
        if (custom != null && custom.tempoPercent != 0.0) {
            matchedSpeed = (matchedSpeed *
                (1.0 + custom.tempoPercent / 100.0)).toFloat()
        }
        val cueMs = ((nextAnalysis?.cueMs ?: 0L) +
            (custom?.cueOffsetMs ?: 0L)).coerceAtLeast(0L)
        AppLog.logAction(
            context,
            "automix: mezcla ${current.title} -> ${next.title} " +
                "(${fadeMs / 1000}s, cue ${cueMs}ms, tempo x" +
                "${"%.3f".format(matchedSpeed)}" +
                if (currentAnalysis != null && nextAnalysis != null) {
                    ", ${currentAnalysis.bpm.toInt()}->" +
                        "${nextAnalysis.bpm.toInt()} BPM, " +
                        "${currentAnalysis.camelotLabel}->${nextAnalysis.camelotLabel}"
                } else ", sin análisis (fundido limpio)" + ")"
        )
        val incoming = mixPlayer()
        runCatching {
            if (armedKey != analysisKey(next)) {
                standbyDspProcessor?.setTrackKey(analysisKey(next))
                incoming.stop()
                incoming.clearMediaItems()
                val queue = _state.value.queue
                incoming.setMediaItems(
                    queue.mapIndexed { i, track -> track.toMediaItem(i.toString()) },
                    nextIndex,
                    cueMs
                )
                incoming.repeatMode = player.repeatMode
                incoming.prepare()
            }
            // El saliente NO debe avanzar solo a la siguiente canción al
            // terminar la suya: sonaría la entrante desde 0 a volumen
            // casi cero encima de la mezcla (en el video del usuario
            // el principal cambió solo a Dale Bogueto en 0:00). Se
            // pausa al final de su canción y el fundido lo apaga.
            player.setPauseAtEndOfMediaItems(true)
            incoming.setPauseAtEndOfMediaItems(false)
            incoming.volume = 0f
            incoming.playbackParameters = PlaybackParameters(matchedSpeed, 1f)
            incoming.play()
        }.onFailure {
            AppLog.logAction(context, "automix: no arrancó la entrante: ${it.message}")
            autoMixActive = false
            autoMixForKey = null
            return
        }
        _state.update {
            it.copy(
                isMixing = true,
                mixingNextTitle = next.title,
                mixingNextThumbnailUrl = next.thumbnailUrl,
                mixingNextVideoId = next.videoId,
                mixProgress = 0f
            )
        }
        // Intercambio de bajos: la entrante entra sin graves y los
        // recupera; la saliente los pierde al final. Evita el
        // choque de dos líneas de bajo a la vez.
        mixEqualizerOut = attachBassEq(player.audioSessionId)
        mixEqualizerIn = attachBassEq(incoming.audioSessionId)
        autoMixJob = scope.launch {
            // Si la entrante aún bufferiza, la saliente se queda a
            // volumen completo hasta que la entrante suene de
            // verdad; el fundido se comprime a lo que quede.
            var waited = 0L
            while (incoming.playbackState != Player.STATE_READY &&
                waited < fadeMs
            ) {
                delay(50L)
                waited += 50L
            }
            val effectiveFadeMs = maxOf(1_500L, fadeMs - waited)
            if (custom != null && custom.preset == "alternado") {
                sessionOnIncoming = true
                onActiveDeckChanged?.invoke(incoming)
                runAlternado(
                    incoming, next, nextIndex, cueMs,
                    effectiveFadeMs, custom
                )
                promoteAutoMix(next, nextIndex, matchedSpeed)
                return@launch
            }
            // 1.0.9+100: fundido por reloj de pared con pasos de
            // 20 ms. Antes t salía de contar pasos de 50 ms en el
            // hilo principal: si un frame se atrasaba, los pasos
            // se acumulaban y el volumen/BPM avanzaba a tirones
            // ("se traba mucho" al cambiar el BPM).
            val fadeStartAt = android.os.SystemClock.elapsedRealtime()
            val loopStartPos = player.currentPosition
            var loopsDone = 0
            var lastProgressSent = -1f
            while (true) {
                val elapsed = android.os.SystemClock.elapsedRealtime() - fadeStartAt
                val t = (elapsed.toDouble() / effectiveFadeMs.toDouble())
                    .coerceIn(0.0, 1.0)
                // 1.0.8+93: a mitad del fundido la entrante ya es la
                // audible dominante: Samsung/notificación pasan a
                // ella ahí, no hasta el promote.
                if (t >= 0.5 && !sessionOnIncoming) {
                    sessionOnIncoming = true
                    onActiveDeckChanged?.invoke(incoming)
                }
                if (custom != null && custom.loopMs >= 500L &&
                    loopsDone < custom.loopCount &&
                    player.currentPosition >= loopStartPos + custom.loopMs
                ) {
                    runCatching { player.seekTo(loopStartPos) }
                    loopsDone++
                }
                val volume = 1f
                val (outGain, inGain) = if (custom != null) {
                    AutoMixCurves.gains(custom.curve, t)
                } else {
                    AutoMixCurves.outGain(t) to AutoMixCurves.inGain(t)
                }
                // Headroom: dos canciones a la vez no deben clipear.
                val trim = 1f / kotlin.math.sqrt(
                    maxOf(1f, outGain + inGain)
                )
                player.volume = volume * duckFactor * outGain * trim
                incoming.volume = volume * duckFactor * inGain * trim
                applyBassSwap(t, custom)
                // Crossfade de portada: solo cuando avanza de verdad
                // (cada update reconstruye UI en el hilo principal).
                val progress = t.toFloat()
                if (progress - lastProgressSent >= 0.02f || t >= 1.0) {
                    lastProgressSent = progress
                    _state.update { it.copy(mixProgress = progress) }
                }
                if (t >= 1.0) break
                delay(20L)
            }
            promoteAutoMix(next, nextIndex, matchedSpeed)
        }
    }


    /**
     * Preset Alternado manual (call & response), como lo pidió el
     * usuario: frase de la saliente, el MISMO segundo instrumental
     * de la entrante, frase, el mismo segundo… hasta que la
     * entrante entra completa. La entrante queda pausada en su cue
     * durante cada frase (ahí bufferiza el corte) y solo suena el
     * corte entre frases, con la saliente agachada; al final suena
     * una última frase y la entrante entra desde su cue sin seek
     * de entrega, así que no hay retroceso.
     */
    private suspend fun runAlternado(
        incoming: ExoPlayer,
        next: PlayerTrack,
        nextIndex: Int,
        cueMs: Long,
        fadeMs: Long,
        custom: CustomTransition
    ) {
        val sliceMs = (if (custom.loopMs >= 400L) custom.loopMs else 1_000L)
            .coerceIn(400L, 2_000L)
        val phraseMs = sliceMs * 3 / 2
        val cycleMs = phraseMs + sliceMs
        var cycles = ((fadeMs - 1_800L) / cycleMs).toInt().coerceAtLeast(1)
        if (custom.loopCount > 0) cycles = minOf(cycles, custom.loopCount)
        val finalMs = (fadeMs - cycles * cycleMs).coerceAtLeast(900L)
        val finalPhraseMs = if (finalMs > 1_800L) finalMs / 2 else 0L
        val entryMs = finalMs - finalPhraseMs
        AppLog.logAction(
            context,
            "transiciones: alternado ${next.title} frase ${phraseMs}ms / " +
                "instrumental ${sliceMs}ms x$cycles, cue ${cueMs}ms"
        )
        var elapsedMs = 0L
        var outGain = 1f
        var inGain = 0f
        suspend fun ramp(toOut: Float, toIn: Float, ms: Long) {
            val fromOut = outGain
            val fromIn = inGain
            val steps = maxOf(1L, ms / 25L)
            for (i in 1..steps) {
                val f = i.toFloat() / steps.toFloat()
                outGain = fromOut + (toOut - fromOut) * f
                inGain = fromIn + (toIn - fromIn) * f
                val volume = duckFactor
                player.volume = volume * outGain
                incoming.volume = volume * inGain
                elapsedMs += 25L
                val t = (elapsedMs.toDouble() / fadeMs).coerceIn(0.0, 1.0)
                applyBassSwap(t, custom)
                _state.update { it.copy(mixProgress = t.toFloat()) }
                delay(25L)
            }
        }
        suspend fun hold(ms: Long) {
            if (ms <= 0L) return
            elapsedMs += ms
            val t = (elapsedMs.toDouble() / fadeMs).coerceIn(0.0, 1.0)
            applyBassSwap(t, custom)
            _state.update { it.copy(mixProgress = t.toFloat()) }
            delay(ms)
        }
        // Entrante pausada en su cue: el corte bufferiza en silencio
        // mientras la saliente dice su frase.
        runCatching {
            incoming.pause()
            incoming.seekTo(nextIndex, cueMs)
            incoming.volume = 0f
        }
        for (cycle in 0 until cycles) {
            // Frase de la saliente a volumen completo.
            ramp(1f, 0f, 120L)
            hold(phraseMs - 120L)
            // El mismo segundo instrumental de la entrante.
            var waitedReady = 0L
            while (incoming.playbackState == Player.STATE_BUFFERING &&
                waitedReady < 800L
            ) {
                delay(50L)
                waitedReady += 50L
                elapsedMs += 50L
            }
            runCatching { incoming.play() }
            ramp(0.12f, 1f, 80L)
            hold(sliceMs - 160L)
            ramp(0.12f, 0f, 80L)
            // De vuelta al mismo cue para repetir el mismo segundo.
            runCatching {
                incoming.pause()
                incoming.seekTo(nextIndex, cueMs)
            }
        }
        // Última frase y entrada completa desde el cue, continua.
        if (finalPhraseMs > 0L) {
            ramp(1f, 0f, 120L)
            hold(finalPhraseMs - 120L)
        }
        runCatching { incoming.play() }
        ramp(0f, 1f, entryMs)
    }

    private fun attachBassEq(sessionId: Int): Equalizer? = runCatching {
        if (sessionId == 0) return null
        Equalizer(0, sessionId).apply { enabled = true }
    }.getOrNull()

    // 1.0.9+100: bandas/rango/último nivel cacheados por EQ. Antes
    // cada paso del fundido hacía IPC al AudioEffect
    // (numberOfBands, bandLevelRange, setBandLevel x2-8) en el
    // hilo principal aunque el nivel no hubiera cambiado.
    private val bassEqCache = mutableMapOf<Int, Triple<Int, Short, Short>>()
    private val bassEqLastLevel = mutableMapOf<Long, Short>()

    private fun applyBassSwap(t: Double, custom: CustomTransition? = null) {
        fun setBand(eq: Equalizer?, band: Int, fraction: Double) {
            if (eq == null) return
            runCatching {
                val info = bassEqCache.getOrPut(eq.id) {
                    Triple(
                        eq.numberOfBands.toInt(),
                        eq.bandLevelRange[0],
                        eq.bandLevelRange[1]
                    )
                }
                if (band < 0 || band >= info.first) return
                val level = (info.second + (0 - info.second) *
                    fraction.coerceIn(0.0, 1.0)).toInt().toShort()
                val key = (eq.id.toLong() shl 16) or band.toLong()
                if (bassEqLastLevel[key] == level) return
                bassEqLastLevel[key] = level
                eq.setBandLevel(band.toShort(), level)
            }
        }
        fun bands(eq: Equalizer?): Triple<Int, Int, Int> {
            if (eq == null) return Triple(0, 0, 0)
            val n = bassEqCache[eq.id]?.first
                ?: runCatching { eq.numberOfBands.toInt() }.getOrDefault(0)
            if (n <= 0) return Triple(0, 0, 0)
            return Triple(0, n / 2, n - 1)
        }
        val amount = custom?.bassSwap ?: 1.0
        val point = custom?.bassPoint ?: 0.5
        val span = 0.45
        val inLow = when {
            t < point - span / 2 -> 1.0 - amount
            t > point + span / 2 -> 1.0
            else -> (1.0 - amount) +
                amount * (t - (point - span / 2)) / span
        }
        val outLow = when {
            t < point - span / 2 -> 1.0
            t > point + span / 2 -> 1.0 - amount
            else -> 1.0 - amount * (t - (point - span / 2)) / span
        }
        val (outLowBand, outMidBand, outHighBand) = bands(mixEqualizerOut)
        val (inLowBand, inMidBand, inHighBand) = bands(mixEqualizerIn)
        setBand(mixEqualizerIn, inLowBand, inLow)
        setBand(mixEqualizerOut, outLowBand, outLow)
        // Filtro/EQ del preset con bandas del ecualizador: no es un
        // filtro analógico, pero ahoga/adelgaza de verdad.
        when (custom?.filter) {
            "rise" -> {
                // Entrante se abre (agudos/medios suben), saliente
                // pierde cuerpo.
                setBand(mixEqualizerIn, inMidBand, 0.25 + 0.75 * t)
                setBand(mixEqualizerIn, inHighBand, t)
                setBand(mixEqualizerOut, outMidBand, 1.0 - 0.6 * t)
            }
            "wave" -> {
                setBand(mixEqualizerIn, inHighBand, t)
                setBand(mixEqualizerIn, inMidBand, 0.4 + 0.6 * t)
                setBand(mixEqualizerOut, outHighBand, 1.0 - t)
                setBand(mixEqualizerOut, outMidBand, 1.0 - 0.6 * t)
            }
            "melt" -> {
                // Pasa-altos: entrante fina que gana cuerpo,
                // saliente se adelgaza.
                setBand(mixEqualizerIn, inMidBand, 0.3 + 0.7 * t)
                setBand(mixEqualizerOut, outMidBand, 1.0 - 0.7 * t)
                setBand(mixEqualizerOut, outHighBand, 1.0 - 0.4 * t)
            }
            "blend" -> {
                setBand(mixEqualizerIn, inMidBand, 0.4 + 0.6 * t)
                setBand(mixEqualizerIn, inHighBand, 0.4 + 0.6 * t)
                setBand(mixEqualizerOut, outMidBand, 1.0 - 0.6 * t)
                setBand(mixEqualizerOut, outHighBand, 1.0 - 0.6 * t)
            }
        }
    }

    private fun releaseBassEq() {
        runCatching { mixEqualizerOut?.release() }
        runCatching { mixEqualizerIn?.release() }
        mixEqualizerOut = null
        mixEqualizerIn = null
        bassEqCache.clear()
        bassEqLastLevel.clear()
    }

    /**
     * Entrega por INTERCAMBIO DE DECKS (1.0.6+52): el standby que
     * ya está sonando la entrante se queda como reproductor
     * principal y el saliente pasa a standby, apagado y limpio.
     *
     * La entrega anterior hacía seek del principal a la posición
     * del secundario (predictivo + resincronización medida) y al
     * apagar el secundario la canción se regresaba unos milisegundos:
     * las posiciones que reporta ExoPlayer no incluyen la latencia
     * real de cada AudioTrack, así que "alineado a ±60 ms" en
     * papel sonaba desfasado en el altavoz. Aquí no hay seek ni
     * segundo apagado: la entrante nunca deja de sonar, así que no
     * hay retroceso posible. El listener y la sesión multimedia se
     * mueven al nuevo deck en el mismo instante.
     */
    private fun promoteAutoMix(next: PlayerTrack, nextIndex: Int, matchedSpeed: Float) {
        val incoming = mixPlayerInstance
        releaseBassEq()
        _state.update { it.copy(mixProgress = 1f) }
        val queue = _state.value.queue
        val incomingReady = incoming != null &&
            incoming.playbackState == Player.STATE_READY &&
            incoming.isPlaying
        if (!incomingReady || incoming == null) {
            // La entrante no llegó a sonar (buffer/red): entrega
            // clásica en el deck activo, a la siguiente canción en su
            // cue, mejor que quedarse en silencio o en la saliente
            // pausada al final de su canción.
            AppLog.logAction(
                context,
                "automix: entrante no lista, entrega clásica (${next.title})"
            )
            runCatching {
                player.setPauseAtEndOfMediaItems(false)
                player.volume = duckFactor
                player.playbackParameters = PlaybackParameters(matchedSpeed, 1f)
                player.seekTo(nextIndex, 0L)
                player.prepare()
                player.play()
            }
            runCatching {
                incoming?.pause()
                incoming?.stop()
                incoming?.clearMediaItems()
            }
            sessionOnIncoming = false
            onActiveDeckChanged?.invoke(player)
            activeDspProcessor.setTrackKey(analysisKey(next))
            standbyDspProcessor?.setTrackKey(null)
            finishAutoMix(next, nextIndex, matchedSpeed, swapped = false)
            return
        }
        val outgoing = player
        // Índice real del entrante (si la canción era cortísima y ya
        // avanzó dentro de su timeline, el estado sigue al deck).
        val actualIndex = incoming.currentMediaItemIndex
            .takeIf { it in queue.indices } ?: nextIndex
        val actualTrack = queue.getOrNull(actualIndex) ?: next
        val position = runCatching { incoming.currentPosition }
            .getOrDefault(0L)
        // Volumen final exacto en el entrante; el saliente se apaga
        // ya fundido a cero por la curva, así que pararlo no corta
        // nada audible.
        runCatching {
            incoming.volume = duckFactor
            incoming.repeatMode = outgoing.repeatMode
        }
        // Intercambio: listener y sesión al nuevo principal ANTES
        // de limpiar el saliente (1.0.8+93): si la sesión aún
        // envolvía el deck que se vacía, Samsung se quedaba con el
        // deck viejo/vacío mientras la entrante sonaba.
        outgoing.removeListener(playerListener)
        player = incoming
        mixPlayerInstance = outgoing
        reattachVideoSurface()
        // El procesador viaja con su deck: el entrante sigue con
        // su perfil y el saliente queda standby limpio.
        val incomingProcessor = standbyDspProcessor
        standbyDspProcessor = activeDspProcessor
        if (incomingProcessor != null) {
            activeDspProcessor = incomingProcessor
        }
        activeDspProcessor.setTrackKey(analysisKey(actualTrack))
        standbyDspProcessor?.setTrackKey(null)
        incoming.addListener(playerListener)
        sessionOnIncoming = false
        onActiveDeckChanged?.invoke(incoming)
        runCatching {
            outgoing.pause()
            outgoing.stop()
            outgoing.clearMediaItems()
            outgoing.setPauseAtEndOfMediaItems(false)
            outgoing.volume = duckFactor
        }
        AppLog.logAction(
            context,
            "automix: mezcla completa, deck entrante queda como " +
                "principal sin seek (${actualTrack.title} en ${position}ms)"
        )
        finishAutoMix(actualTrack, actualIndex, matchedSpeed, swapped = true)
    }

    /** Cierre común de la mezcla: estado, autoplay y tempo. */
    private fun finishAutoMix(
        track: PlayerTrack,
        index: Int,
        matchedSpeed: Float,
        swapped: Boolean
    ) {
        autoMixActive = false
        autoMixForKey = null
        armedKey = null
        streamRefreshAttempts = 0
        streamRefreshInFlight = false
        val queue = _state.value.queue
        _state.update {
            it.copy(
                current = track,
                currentIndex = index,
                isLiked = isLiked(track),
                isMixing = false,
                mixingNextTitle = null,
                mixingNextThumbnailUrl = null,
                mixingNextVideoId = null,
                mixProgress = 0f,
                isPlaying = player.isPlaying,
                isBuffering = player.playbackState == Player.STATE_BUFFERING,
                durationMs = player.duration.coerceAtLeast(0L)
            )
        }
        updatePosition()
        // Lo que el listener habría hecho en una transición normal:
        // rellenar autoplay si quedan pocas y pre-bufferear la
        // siguiente. En el intercambio no hay transición que lo
        // dispare porque el deck ya venía sonando esta canción.
        if (swapped) {
            if (queue.size >= 2 && index >= queue.size - 7) {
                onQueueRunningLow?.invoke(track)
            }
            maybePrebufferNext()
        }
        // Regreso suave de tempo al original de la canción (10 s),
        // como soltar el pitch fader poco a poco. `player` ya es el
        // deck entrante tras el intercambio.
        val target = _state.value.playbackSpeed
        if (abs(matchedSpeed - target) > 0.005f) {
            tempoReturnJob?.cancel()
            // 1.0.9+100: regreso de BPM con curva coseno (arranca y
            // termina sin escalón), pasos finos cada 33 ms y el
            // deck capturado: antes 100 pasos lineales cada 100 ms
            // sobre `player` (que otra mezcla podía cambiar) y el
            // cambio de tempo se oía a trabones.
            val deck = player
            tempoReturnJob = scope.launch {
                val durationMs = 12_000L
                val startAt = android.os.SystemClock.elapsedRealtime()
                var lastSent = matchedSpeed
                while (true) {
                    if (player !== deck) break
                    val elapsed =
                        android.os.SystemClock.elapsedRealtime() - startAt
                    val t = (elapsed.toDouble() / durationMs).coerceIn(0.0, 1.0)
                    val eased = 0.5 - 0.5 * kotlin.math.cos(Math.PI * t)
                    val speed = (matchedSpeed +
                        (target - matchedSpeed) * eased).toFloat()
                    if (abs(speed - lastSent) >= 0.0004f || t >= 1.0) {
                        lastSent = speed
                        runCatching {
                            deck.playbackParameters =
                                PlaybackParameters(speed, 1f)
                        }
                    }
                    if (t >= 1.0) break
                    delay(33L)
                }
            }
        }
    }

    private fun cancelAutoMix(restoreVolume: Boolean) {
        if (sessionOnIncoming) {
            sessionOnIncoming = false
            onActiveDeckChanged?.invoke(player)
        }
        if (!autoMixActive && autoMixJob?.isActive != true) {
            // Solo armado (standby bufferizando en silencio): se
            // limpia igual, para que no quede un deck fantasma con
            // la cola vieja si el usuario saltó de canción.
            if (armedKey != null) {
                runCatching {
                    mixPlayerInstance?.pause()
                    mixPlayerInstance?.stop()
                    mixPlayerInstance?.clearMediaItems()
                }
                armedKey = null
            }
            standbyDspProcessor?.setTrackKey(null)
            autoMixForKey = null
            return
        }
        autoMixJob?.cancel()
        autoMixJob = null
        releaseBassEq()
        runCatching {
            mixPlayerInstance?.pause()
            mixPlayerInstance?.stop()
            mixPlayerInstance?.clearMediaItems()
        }
        runCatching { player.setPauseAtEndOfMediaItems(false) }
        if (restoreVolume) {
            runCatching { player.volume = duckFactor }
        }
        autoMixActive = false
        autoMixForKey = null
        armedKey = null
        standbyDspProcessor?.setTrackKey(null)
        _state.update {
                it.copy(
                    isMixing = false,
                    mixingNextTitle = null,
                    mixingNextThumbnailUrl = null,
                    mixingNextVideoId = null,
                    mixProgress = 0f
                )
            }
    }

    private fun startTicker() {
        tickerJob?.cancel()
        tickerJob = scope.launch {
            while (true) {
                updatePosition()
                delay(500)
            }
        }
        // Bucle a ritmo de frame para el barrido de la letra (v1.10.3,
        // punto 2): lee la posición real del player en cada vuelta, sin
        // acumular deriva (el valor se lee fresco; el delay solo marca
        // el ritmo). Solo lo consume la vista de letra.
        lyricsTickerJob?.cancel()
        lyricsTickerJob = scope.launch {
            while (true) {
                runCatching {
                    _lyricsPositionMs.value = player.currentPosition.coerceAtLeast(0L)
                }
                delay(16)
            }
        }
    }

    private fun stopTicker() {
        tickerJob?.cancel()
        tickerJob = null
        lyricsTickerJob?.cancel()
        lyricsTickerJob = null
    }

    private fun updatePosition() {
        // Mientras se castea, la posición/duración/estado vienen del
        // receptor, no del ExoPlayer (que está parado).
        val sink = remoteSink
        if (sink != null && sink.isCasting) {
            _positionMs.value = sink.positionMs.coerceAtLeast(0L)
            _lyricsPositionMs.value = _positionMs.value
            val duration = sink.durationMs.coerceAtLeast(0L)
            _state.update {
                it.copy(
                    durationMs = if (duration != it.durationMs) duration else it.durationMs,
                    isPlaying = sink.isPlaying
                )
            }
            return
        }
        // Tras release() el player ya no admite consultas: no dejar que un
        // ticker tardío tumbe la app con IllegalStateException. La
        // posición va a su propio flujo (el slider la lee solo); la
        // duración solo toca el estado si cambió, para no recomponer el
        // reproductor entero en cada tick.
        runCatching {
            _positionMs.value = player.currentPosition.coerceAtLeast(0L)
            // El seek / cambio de canción / pausa actualiza también la
            // posición de la letra al instante (el bucle de 16 ms solo
            // corre mientras suena).
            _lyricsPositionMs.value = _positionMs.value
            val duration = player.duration.coerceAtLeast(0L)
            if (duration != _state.value.durationMs) {
                _state.update { it.copy(durationMs = duration) }
            }
            if (streamRefreshAttempts > 0 && !streamRefreshInFlight &&
                player.bufferedPosition - player.currentPosition > 20_000L
            ) {
                // Recuperación sostenida: el presupuesto de
                // re-resolves vuelve a estar completo para el
                // próximo trabón, no se agota entre trabones.
                streamRefreshAttempts = 0
            }
            maybeUpgradeQuality()
            maybePrebufferNext()
            maybeAutoMix()
        }
    }

    private fun startPlaybackService() {
        if (_state.value.current == null) return
        runCatching {
            context.startForegroundService(Intent(context, PlaybackService::class.java))
        }
    }

    private fun PlayerTrack.toMediaItem(id: String): MediaItem {
        val metadata = MediaMetadata.Builder()
            .setTitle(title)
            .setDisplayTitle(title)
            .setArtist(channel)
            .setAlbumTitle(albumTitle)
            .setUserRating(HeartRating(isLiked(this)))
            .setArtworkUri(thumbnailUrl.takeIf { it.isNotBlank() }?.let { Uri.parse(it) })
            .build()
        return MediaItem.Builder()
            .setUri(uri)
            // 1.0.8+93: mediaId único por canción. Antes era solo el
            // índice ("0" en cada tap suelto): One UI podía quedarse
            // con título/portada de la canción anterior (DR. DOCTOR
            // sonando, Samsung diciendo B de Bellako).
            .setMediaId(
                "$id|" + videoId.ifBlank { "${uri.hashCode()}|$title" }
            )
            .setMediaMetadata(metadata)
            .build()
    }
}

/**
 * Factoría HTTP que viste cada petición con los headers del cliente que
 * creó la URL que se va a descargar (ver `streamClientHeaders`): el
 * delegado se crea en [ClientAwareHttpDataSource.open], cuando ya se
 * conoce la URI. Solo se usa para http(s); los archivos locales los
 * resuelve DefaultDataSource por otro camino y nunca llegan aquí.
 */
private class ClientAwareHttpDataSourceFactory(
    private val onBytesRead: (Int) -> Unit = {},
    private val onOpenMs: (Long) -> Unit = {},
    private val onFirstByte: () -> Unit = {},
) : DataSource.Factory {
    override fun createDataSource(): DataSource =
        ClientAwareHttpDataSource(onBytesRead, onOpenMs, onFirstByte)
}

private class ClientAwareHttpDataSource(
    private val onBytesRead: (Int) -> Unit = {},
    private val onOpenMs: (Long) -> Unit = {},
    private val onFirstByte: () -> Unit = {},
) : DataSource {

    private var delegate: HttpDataSource? = null
    private var openedUri: Uri? = null
    private val pendingListeners = mutableListOf<TransferListener>()
    // Fase 3.10: el primer byte se avisa una sola vez por open()
    // (cada re-resolve abre de nuevo y vuelve a medir).
    private var firstByteReported = false
    private var openReported = false

    // 1.0.8+84 (mecanismo de BitChord, ChunkedDataSource):
    // googlevideo estrangula un GET abierto hasta ~velocidad de
    // reproducción (BitChord midió 15.5 kB/s abierto contra
    // 5.7 MB/s por rangos acotados en la misma canción/red). Con la
    // lectura abierta, cualquier competencia de red (prefetch,
    // letra, portada) vaciaba el buffer a media canción. Aquí cada
    // lectura larga de googlevideo se parte en rangos acotados de
    // 1 MB: el servidor entrega a velocidad de red, el buffer se
    // llena por delante y un trabón de red se absorbe con colchón.
    // Rangos ya acotados (caché, pre-buffer, HLS) pasan tal cual.
    private var originalSpec: DataSpec? = null
    private var chunked = false
    private var specRemaining = C.LENGTH_UNSET.toLong()
    private var specOffset = 0L
    private var chunkRemaining = 0L
    private var chunkRead = 0L

    private fun createDelegate(): HttpDataSource {
        val spec = originalSpec ?: error("open sin spec")
        val headers = streamClientHeaders(spec.uri.toString())
        val factory = DefaultHttpDataSource.Factory()
            .setUserAgent(headers["User-Agent"] ?: VISIONOS_USER_AGENT)
            .setDefaultRequestProperties(headers.filterKeys { it != "User-Agent" })
            // Sin timeouts propios, un socket colgado dejaba el
            // buffer vacío sin error hasta que el watchdog
            // re-resolvía. 8 s para conectar y para leer.
            .setConnectTimeoutMs(8_000)
            .setReadTimeoutMs(8_000)
        val created = factory.createDataSource()
        pendingListeners.forEach { created.addTransferListener(it) }
        return created
    }

    /** Abre el rango actual. Devuelve bytes del rango o -1 si no se sabe. */
    private fun openChunk(): Long {
        val spec = originalSpec ?: return C.LENGTH_UNSET.toLong()
        val chunkLength = when {
            !chunked -> specRemaining
            specRemaining == C.LENGTH_UNSET.toLong() -> CHUNK_BYTES
            else -> minOf(CHUNK_BYTES, specRemaining)
        }
        val subSpec = DataSpec.Builder()
            .setUri(spec.uri)
            .setHttpRequestHeaders(spec.httpRequestHeaders)
            .setPosition(spec.position + specOffset)
            .setLength(chunkLength)
            .setKey(spec.key)
            .setFlags(spec.flags)
            .setCustomData(spec.customData)
            .build()
        val created = createDelegate()
        delegate = created
        val result = try {
            created.open(subSpec)
        } catch (e: HttpDataSource.InvalidResponseCodeException) {
            // Rango pasado el final tras leer algo: fin real del
            // archivo, no error (el último rango acotado puede
            // pedir de más si la longitud total no se conocía).
            if (specOffset > 0 && e.responseCode == 416) {
                chunkRemaining = 0L
                return 0L
            }
            throw e
        }
        chunkRead = 0L
        chunkRemaining = when {
            result != C.LENGTH_UNSET.toLong() -> result
            chunkLength != C.LENGTH_UNSET.toLong() -> chunkLength
            else -> Long.MAX_VALUE
        }
        return result
    }

    override fun open(dataSpec: DataSpec): Long {
        val openedAt = System.currentTimeMillis()
        originalSpec = dataSpec
        openedUri = dataSpec.uri
        firstByteReported = false
        openReported = false
        specOffset = 0L
        specRemaining = dataSpec.length
        val host = dataSpec.uri.host.orEmpty()
        chunked = host.endsWith("googlevideo.com") &&
            (dataSpec.length == C.LENGTH_UNSET.toLong() ||
                dataSpec.length > CHUNK_BYTES)
        val result = openChunk()
        if (!openReported) {
            openReported = true
            onOpenMs(System.currentTimeMillis() - openedAt)
        }
        if (!chunked) return result
        if (dataSpec.length != C.LENGTH_UNSET.toLong()) return dataSpec.length
        // Longitud total desde Content-Range del primer rango:
        // devolver -1 con total conocido rompe duración/seek.
        val contentRange = delegate?.responseHeaders
            ?.entries?.firstOrNull { it.key.equals("Content-Range", true) }
            ?.value?.firstOrNull()
        val total = contentRange?.substringAfterLast('/')?.toLongOrNull()
        return if (total != null && total > dataSpec.position) {
            total - dataSpec.position
        } else {
            C.LENGTH_UNSET.toLong()
        }
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        while (true) {
            if (chunkRemaining <= 0L) {
                if (specRemaining == 0L) return C.RESULT_END_OF_INPUT
                // Siguiente rango acotado.
                specOffset += chunkRead
                if (specRemaining != C.LENGTH_UNSET.toLong()) {
                    specRemaining -= chunkRead
                    if (specRemaining <= 0L) return C.RESULT_END_OF_INPUT
                }
                runCatching { delegate?.close() }
                delegate = null
                if (openChunk() == 0L) return C.RESULT_END_OF_INPUT
                continue
            }
            val toRead = minOf(length.toLong(), chunkRemaining)
                .coerceAtLeast(1L).toInt()
            val n = delegate?.read(buffer, offset, toRead) ?: -1
            if (n == C.RESULT_END_OF_INPUT) {
                // El servidor cerró el rango antes de llenarlo: se
                // avanza lo leído y se pide el siguiente rango. Si
                // era el fin real, el siguiente open da 416/0.
                chunkRemaining = 0L
                continue
            }
            if (n > 0) {
                chunkRemaining -= n
                chunkRead += n
                onBytesRead(n)
                if (!firstByteReported) {
                    firstByteReported = true
                    onFirstByte()
                }
            }
            return n
        }
    }

    override fun getUri(): Uri? = openedUri

    override fun getResponseHeaders(): Map<String, List<String>> =
        delegate?.responseHeaders ?: emptyMap()

    override fun close() {
        delegate?.close()
        delegate = null
        openedUri = null
        originalSpec = null
    }

    override fun addTransferListener(transferListener: TransferListener) {
        pendingListeners += transferListener
        delegate?.addTransferListener(transferListener)
    }

    companion object {
        private const val CHUNK_BYTES = 1024L * 1024L
    }
}
