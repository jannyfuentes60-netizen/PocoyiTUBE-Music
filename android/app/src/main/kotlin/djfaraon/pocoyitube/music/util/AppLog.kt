package djfaraon.pocoyitube.music.util

import android.app.ActivityManager
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Process
import android.provider.MediaStore
import android.util.Log
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Registro de acciones y de fallos en texto plano, en la carpeta pública
 * Descargas/"PocoyiTUBE Music" del teléfono (visible en la app Archivos):
 *
 * - Descargas/"PocoyiTUBE Music"/last_action.log — última acción antes de cada
 *   llamada nativa (yt-dlp, ExoPlayer). Se escribe de forma síncrona
 *   (append + flush) ANTES de la llamada, así que si la app se cierra
 *   la última línea dice qué estaba haciendo.
 * - Descargas/"PocoyiTUBE Music"/crash.log — fecha/hora + stacktrace completo
 *   de cada cierre no contcancióndo (uncaught exception).
 *
 * El registro nunca debe tumbar la app: todo va dentro de runCatching.
 * En Android 10+ se escribe por MediaStore (el acceso directo a la
 * carpeta pública está restringido); en Android 9 o menos, por File.
 *
 * Espejos a archivo plano (v1.12.0 fix4): los writes por MediaStore
 * FALLAN EN SILENCIO en el build nuevo (todo va en runCatching y el
 * crash.log/last_action.log de Descargas no recibieron ni una entrada
 * el día del cierre al abrir, aunque el handler sí está instalado).
 * Por eso logAction y logCrash escriben ADEMÁS a archivos planos en
 * getExternalFilesDir(null) (Android/data/<package>/files/), que es
 * FileOutputStream directo y siempre funciona: action_plain.log,
 * crash_plain.log y startup.log. Esos son el canal confiable ahora;
 * las rutas de Descargas se mantienen intactas por compatibilidad.
 */
object AppLog {

    const val LOG_DIR_NAME = "PocoyiTUBE Music"
    const val ACTION_LOG_NAME = "last_action.log"
    const val CRASH_LOG_NAME = "crash.log"

    /** Rutas exactas para el usuario (carpeta pública Descargas). */
    const val ACTION_LOG_PATH = "Descargas/PocoyiTUBE Music/last_action.log"
    const val CRASH_LOG_PATH = "Descargas/PocoyiTUBE Music/crash.log"

    /** Espejos a archivo plano (v1.12.0 fix4): Android/data/<package>/files/. */
    const val PLAIN_ACTION_LOG_NAME = "action_plain.log"
    const val PLAIN_CRASH_LOG_NAME = "crash_plain.log"
    const val STARTUP_LOG_NAME = "startup.log"

    /** Rutas exactas en el teléfono de los archivos planos (fix4). */
    const val PLAIN_ACTION_LOG_PATH =
        "Android/data/djfaraon.pocoyitube.music/files/action_plain.log"
    const val PLAIN_CRASH_LOG_PATH =
        "Android/data/djfaraon.pocoyitube.music/files/crash_plain.log"
    const val STARTUP_LOG_PATH =
        "Android/data/djfaraon.pocoyitube.music/files/startup.log"

    private const val RELATIVE_PATH = "Download/$LOG_DIR_NAME"

    private val lock = Any()

    @Volatile
    private var actionUri: Uri? = null

    @Volatile
    private var crashUri: Uri? = null

    /** Una línea con fecha/hora en last_action.log. Llamar ANTES de la acción. */
    fun logAction(context: Context, message: String) {
        val text = "${timestamp()} $message\n"
        append(context, ACTION_LOG_NAME, text)
        // Espejo a archivo plano (fix4): el write por MediaStore puede
        // fallar en silencio y entonces la acción se pierde.
        appendPlain(context, PLAIN_ACTION_LOG_NAME, text)
    }

    /** Stacktrace completo en crash.log. */
    fun logCrash(context: Context, throwable: Throwable) {
        val text = "=== CRASH ${timestamp()} ===\n" +
            Log.getStackTraceString(throwable) + "\n"
        append(context, CRASH_LOG_NAME, text)
        // Espejo a archivo plano (fix4): si el write por MediaStore
        // falla, el stacktrace se pierde; aquí sí queda.
        appendPlain(context, PLAIN_CRASH_LOG_NAME, text)
    }

    /**
     * Breadcrumb de arranque en Android/data/<package>/files/startup.log
     * con FileOutputStream (siempre escribible, sin permisos, sin
     * MediaStore). Nunca tumba la app: todo va en runCatching.
     * Lo usan LiquidDropApp (antes/después de AppContainer) y
     * MainActivity (antes/después de setContent, primera composición).
     */
    fun startupLog(context: Context, line: String) {
        appendPlain(context, STARTUP_LOG_NAME, "${timestamp()} $line\n")
    }

    /**
     * Append a un archivo plano en getExternalFilesDir(null) con
     * FileOutputStream (append + flush). Nunca lanza: todo va en
     * runCatching y se sincroniza con el mismo lock que append().
     */
    private fun appendPlain(context: Context, fileName: String, text: String) {
        synchronized(lock) {
            runCatching {
                val dir = context.getExternalFilesDir(null) ?: return
                FileOutputStream(File(dir, fileName), true).use { out ->
                    out.write(text.toByteArray(Charsets.UTF_8))
                    out.flush()
                }
            }
        }
    }

    /**
     * Instala el handler global de excepciones no contcancióndas. Escribe el
     * fallo en crash.log (y una línea en last_action.log) y después:
     *
     * - App en PRIMER PLANO o visible: deja que el handler anterior haga
     *   lo normal (mostrar el diálogo de cierre) — el usuario está
     *   mirando y tiene que enterarse.
     * - App en SEGUNDO PLANO (v1.12.0): mata el proceso en silencio con
     *   killProcess, SIN delegar al handler anterior. Sin esto, un crash
     *   al restaurar el proceso tras una muerte por falta de RAM (el
     *   sistema reinicia el servicio de reproducción y algo falla al
     *   arrancar) se convierte en el diálogo "PocoyiTUBE Music continúa
     *   fallando": el sistema lo muestra cuando la app muere y vuelve a
     *   fallar al reiniciarse. Matar el proceso directamente NO es un
     *   crash para el sistema (no hay diálogo, no hay "keeps stopping"),
     *   así que el cierre por RAM es limpio: solo se cierra y ya. El
     *   fallo queda igual registrado en crash.log para diagnosticarlo.
     */
    fun installCrashHandler(context: Context) {
        val appContext = context.applicationContext
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            runCatching {
                logCrash(appContext, throwable)
                logAction(
                    appContext,
                    "CRASH en hilo ${thread.name}: " +
                        "${throwable::class.java.simpleName}: ${throwable.message}"
                )
            }
            if (isAppInForeground(appContext)) {
                previous?.uncaughtException(thread, throwable)
                    ?: Process.killProcess(Process.myPid())
            } else {
                Process.killProcess(Process.myPid())
            }
        }
    }

    /** ¿La app está en primer plano o visible ahora mismo? */
    private fun isAppInForeground(context: Context): Boolean {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE)
            as? ActivityManager ?: return false
        val pid = Process.myPid()
        return am.runningAppProcesses?.any {
            it.pid == pid && (
                it.importance ==
                    ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND ||
                    it.importance ==
                        ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE
                )
        } ?: false
    }

    // SimpleDateFormat no es thread-safe, pero todo pasa por `lock`.
    private fun timestamp(): String =
        SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(Date())

    private fun append(context: Context, fileName: String, text: String) {
        synchronized(lock) {
            runCatching {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    appendViaMediaStore(context, fileName, text)
                } else {
                    appendViaFile(fileName, text)
                }
            }
        }
    }

    private fun appendViaMediaStore(context: Context, fileName: String, text: String) {
        val resolver = context.contentResolver
        var uri = cachedUri(fileName)
        if (uri == null) {
            uri = findDownloadUri(context, fileName) ?: insertDownloadUri(context, fileName)
            setCachedUri(fileName, uri)
        }
        val target = uri ?: return
        try {
            resolver.openOutputStream(target, "wa")?.use { out ->
                out.write(text.toByteArray(Charsets.UTF_8))
                out.flush()
            }
        } catch (e: Exception) {
            // El archivo pudo borrarse desde Archivos: crear uno nuevo y reintentar.
            val fresh = insertDownloadUri(context, fileName) ?: return
            setCachedUri(fileName, fresh)
            runCatching {
                resolver.openOutputStream(fresh, "wa")?.use { out ->
                    out.write(text.toByteArray(Charsets.UTF_8))
                    out.flush()
                }
            }
        }
    }

    private fun cachedUri(fileName: String): Uri? =
        if (fileName == ACTION_LOG_NAME) actionUri else crashUri

    private fun setCachedUri(fileName: String, uri: Uri?) {
        if (fileName == ACTION_LOG_NAME) actionUri = uri else crashUri = uri
    }

    private fun findDownloadUri(context: Context, fileName: String): Uri? {
        val projection = arrayOf(MediaStore.Downloads._ID)
        val selection =
            "${MediaStore.Downloads.DISPLAY_NAME}=? AND ${MediaStore.Downloads.RELATIVE_PATH}=?"
        val args = arrayOf(fileName, "$RELATIVE_PATH/")
        context.contentResolver.query(
            MediaStore.Downloads.EXTERNAL_CONTENT_URI,
            projection,
            selection,
            args,
            null
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                val id = cursor.getLong(0)
                return Uri.withAppendedPath(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    id.toString()
                )
            }
        }
        return null
    }

    private fun insertDownloadUri(context: Context, fileName: String): Uri? {
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, fileName)
            put(MediaStore.Downloads.MIME_TYPE, "text/plain")
            put(MediaStore.Downloads.RELATIVE_PATH, RELATIVE_PATH)
        }
        return context.contentResolver.insert(
            MediaStore.Downloads.EXTERNAL_CONTENT_URI,
            values
        )
    }

    @Suppress("DEPRECATION")
    private fun appendViaFile(fileName: String, text: String) {
        val dir = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            LOG_DIR_NAME
        )
        if (!dir.exists()) dir.mkdirs()
        FileOutputStream(File(dir, fileName), true).use { out ->
            out.write(text.toByteArray(Charsets.UTF_8))
            out.flush()
        }
    }
}
