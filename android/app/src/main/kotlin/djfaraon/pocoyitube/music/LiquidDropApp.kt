package djfaraon.pocoyitube.music

import android.app.Application
import android.content.Context
import android.util.Log
import java.io.File
import djfaraon.pocoyitube.music.audio.AudioOutputManager
import djfaraon.pocoyitube.music.data.DownloadManager
import djfaraon.pocoyitube.music.data.local.AppDatabase
import djfaraon.pocoyitube.music.data.local.UserPreferencesRepository
import djfaraon.pocoyitube.music.data.ytdlp.YoutubeDlRepository
import djfaraon.pocoyitube.music.model.EngineInitState
import djfaraon.pocoyitube.music.player.PlayerManager
import djfaraon.pocoyitube.music.util.AppLog
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import io.flutter.app.FlutterApplication
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Contenedor del motor (fase 3): base de datos, preferencias,
 * repositorio yt-dlp y reproductor (PlayerManager, perezoso).
 * Fase 4: downloadManager (descargas yt-dlp) y audioOutputManager
 * (salida Bluetooth/teléfono + Cast), también perezosos: el Cast no
 * se toca hasta abrir la hoja de salida (CastContext en el arranque
 * tumbaba la app Kotlin).
 */
class AppContainer(val application: Application) {
    val database: AppDatabase = AppDatabase.getInstance(application)
    val preferencesRepository = UserPreferencesRepository(application)
    val youtubeDlRepository = YoutubeDlRepository(application, preferencesRepository)

    // Reproductor (fase 3): perezoso — crear el ExoPlayer no cuesta
    // hasta que se usa, y la app debe abrir sin cargar el motor de
    // audio. PlaybackService lo toca al arrancar el servicio.
    val playerManager: PlayerManager by lazy { PlayerManager(application) }

    // Descargas (fase 4): Room + yt-dlp + servicio en primer plano.
    val downloadManager: DownloadManager by lazy {
        DownloadManager(application, database.downloadDao(), youtubeDlRepository)
    }

    // Salida de audio (fase 4): teléfono/Bluetooth + Cast.
    val audioOutputManager: AudioOutputManager by lazy {
        AudioOutputManager(application)
    }
}

class LiquidDropApp : FlutterApplication() {

    lateinit var container: AppContainer
        private set

    private val appScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onCreate() {
        super.onCreate()
        // Registro de fallos global: escribe el stacktrace en
        // Descargas/"PocoyiTUBE Music"/crash.log antes de que el proceso muera.
        AppLog.installCrashHandler(this)
        appInstance = this
        // Breadcrumb de arranque (v1.12.0 fix3, helper en AppLog desde
        // fix4): no depende de MediaStore (los writes de AppLog pueden
        // fallar en silencio). Si la app muere al abrirla, este archivo
        // dice hasta dónde llegó: Android/data/<package>/files/startup.log
        AppLog.startupLog(this, "onCreate: antes de AppContainer")
        try {
            container = AppContainer(this)
            AppLog.startupLog(this, "onCreate: AppContainer OK")
        } catch (t: Throwable) {
            AppLog.startupLog(
                this,
                "onCreate: AppContainer FALLO: ${t::class.java.name}: ${t.message}\n" +
                    Log.getStackTraceString(t)
            )
            throw t
        }
        // El motor yt-dlp ya NO arranca aquí: se inicializa perezoso en el
        // primer uso real (buscar, analizar un enlace o descargar), para
        // que la app abra y reproduzca archivos locales sin cargar Python.
        AppLog.logAction(this, "app iniciada (motor yt-dlp en espera)")
        // 1.0.8+81: el karaoke se quitó; liberar el modelo y los
        // stems que las pruebas +76..+80 dejaron en el teléfono.
        appScope.launch {
            runCatching { File(filesDir, "karaoke-model").deleteRecursively() }
            runCatching { File(cacheDir, "karaoke-stems").deleteRecursively() }
        }
    }

    companion object {
        @Volatile
        private var appInstance: LiquidDropApp? = null

        private val initLock = Any()

        @Volatile
        private var initStarted = false

        private val initDeferred = CompletableDeferred<Unit>()

        private val _engineState = MutableStateFlow<EngineInitState>(EngineInitState.Idle)
        val engineState: StateFlow<EngineInitState> = _engineState.asStateFlow()

        /**
         * Arranca el motor yt-dlp una sola vez, solo cuando se necesita.
         * Seguro ante llamadas concurrentes: la guarda con doble chequeo
         * garantiza un único arranque aunque lleguen varias a la vez.
         */
        private fun ensureEngineStarted() {
            val app = appInstance ?: return
            if (initStarted) return
            synchronized(initLock) {
                if (initStarted) return
                initStarted = true
                _engineState.value = EngineInitState.Initializing
                AppLog.logAction(app, "motor yt-dlp: iniciando (primer uso)")
                app.appScope.launch {
                    runCatching {
                        YoutubeDL.getInstance().init(app)
                        FFmpeg.getInstance().init(app)
                    }.onSuccess {
                        // yt-dlp nuevo ANTES de marcar Ready: el incluido
                        // (2025.11.12) ya no saca URLs de stream con ningún
                        // cliente (YouTube sirve los formatos SABR sin URL).
                        // Si la actualización falla, se sigue con el incluido
                        // sin romper nada.
                        updateYtDlpIfDue(app)
                        _engineState.value = EngineInitState.Ready
                        AppLog.logAction(app, "motor yt-dlp: listo")
                        initDeferred.complete(Unit)
                    }.onFailure { error ->
                        _engineState.value = EngineInitState.Error(
                            error.message ?: "No se pudo inicializar yt-dlp"
                        )
                        // Fase 3.6: el log decía solo "ERROR null" (el
                        // mensaje de la excepción es null) en CADA
                        // arranque, sin decir QUÉ falló: sin la clase
                        // ni el stack no se puede arreglar el motor.
                        // El motor roto no afecta la reproducción (la
                        // ruta rápida nunca lo usa), pero es el plan B
                        // del resolve y lo usan buscar/descargar.
                        AppLog.logAction(
                            app,
                            "motor yt-dlp: ERROR " +
                                "${error::class.java.simpleName}: ${error.message}\n" +
                                Log.getStackTraceString(error)
                        )
                        initDeferred.completeExceptionally(error)
                    }
                }
            }
        }

        suspend fun awaitEngineReady() {
            ensureEngineStarted()
            initDeferred.await()
        }

        // Actualización de yt-dlp, máx. 1 vez cada 24 h.
        private const val YTDLP_UPDATE_INTERVAL_MS = 24 * 60 * 60 * 1000L
        private const val YTDLP_UPDATE_TIMEOUT_MS = 60_000L
        private const val YTDLP_LAST_UPDATE_KEY = "ytdlp_last_update_ms"

        /**
         * Actualiza el binario de yt-dlp al canal STABLE (releases de
         * GitHub) si hace más de 24 h de la última vez. Best-effort:
         * con timeout de 60 s y dentro de runCatching; si falla (sin red,
         * GitHub bloqueado), se sigue con el yt-dlp incluido sin romper nada.
         */
        private suspend fun updateYtDlpIfDue(app: Application) {
            val prefs = app.getSharedPreferences("liquiddrop", Context.MODE_PRIVATE)
            val last = prefs.getLong(YTDLP_LAST_UPDATE_KEY, 0L)
            val now = System.currentTimeMillis()
            if (now - last < YTDLP_UPDATE_INTERVAL_MS) return
            _engineState.value = EngineInitState.UpdatingYtDlp
            AppLog.logAction(app, "yt-dlp actualizando…")
            val outcome = runCatching {
                withTimeoutOrNull(YTDLP_UPDATE_TIMEOUT_MS) {
                    YoutubeDL.getInstance().updateYoutubeDL(app, YoutubeDL.UpdateChannel.STABLE)
                } ?: error("timeout de 60 s")
            }
            outcome.onSuccess { status ->
                AppLog.logAction(app, "yt-dlp actualizado ($status)")
                prefs.edit().putLong(YTDLP_LAST_UPDATE_KEY, now).apply()
            }.onFailure { error ->
                AppLog.logAction(
                    app,
                    "yt-dlp update FALLO (${error.message}), sigo con el incluido"
                )
            }
        }
    }
}
