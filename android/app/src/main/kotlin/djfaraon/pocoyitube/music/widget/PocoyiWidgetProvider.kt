package djfaraon.pocoyitube.music.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.widget.RemoteViews
import djfaraon.pocoyitube.music.LiquidDropApp
import djfaraon.pocoyitube.music.MainActivity
import djfaraon.pocoyitube.music.R
import djfaraon.pocoyitube.music.player.PlayerState
import djfaraon.pocoyitube.music.util.AppLog
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * Widget de pantalla de inicio (1.0.13+126, prueba local):
 * portada, título, artista, reproducir/pausar y siguiente.
 * Tocar el cuerpo abre la app.
 *
 * Sin dependencias nuevas: AppWidgetProvider + RemoteViews a mano.
 * El estado visible se guarda en SharedPreferences para pintar el
 * widget aunque el proceso haya muerto; los botones hablan con el
 * PlayerManager del proceso si hay canción cargada y, si no hay
 * (proceso recreado, sesión aún sin restaurar), abren la app en
 * vez de fingir que reproducen.
 */
class PocoyiWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        // Solo pintar lo último conocido: crear el contenedor y el
        // reproductor aquí (arranque, reinicio del teléfono) sería
        // cargar el motor sin que nadie lo pida.
        PocoyiWidgetSync.renderAll(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_TOGGLE -> handleControl(context, next = false)
            ACTION_NEXT -> handleControl(context, next = true)
        }
    }

    private fun handleControl(context: Context, next: Boolean) {
        val manager = runCatching {
            (context.applicationContext as LiquidDropApp)
                .container.playerManager
        }.getOrNull()
        val current = manager?.state?.value?.current
        if (manager == null || current == null || current.uri.isBlank()) {
            // Sin canción lista en este proceso (muerto y recreado,
            // o sesión restaurada sin resolver): abrir la app es la
            // acción honesta; ahí play reanuda de verdad.
            openApp(context)
            return
        }
        if (next) manager.next() else manager.togglePlay()
        // El icono play/pausa se refresca cuando el estado cambia:
        // PlaybackService y MainActivity observan el mismo estado
        // y llaman a PocoyiWidgetSync.update.
    }

    private fun openApp(context: Context) {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        runCatching { context.startActivity(intent) }
            .onFailure {
                AppLog.logAction(
                    context,
                    "widget: no se pudo abrir la app (${it.message})"
                )
            }
    }

    companion object {
        const val ACTION_TOGGLE =
            "djfaraon.pocoyitube.music.widget.TOGGLE"
        const val ACTION_NEXT =
            "djfaraon.pocoyitube.music.widget.NEXT"
    }
}

/**
 * Puente estado del reproductor -> widget. Lo llaman el ticker de
 * MainActivity (con la app abierta) y PlaybackService (en segundo
 * plano mientras suena o está en pausa con canción cargada), así
 * el widget se actualiza al cambiar de canción o de estado sin
 * depender de que Flutter esté vivo.
 */
object PocoyiWidgetSync {

    private const val PREFS = "pocoyi_widget"
    private const val KEY_TITLE = "title"
    private const val KEY_ARTIST = "artist"
    private const val KEY_PLAYING = "isPlaying"
    private const val KEY_THUMBNAIL = "thumbnailUrl"
    private const val KEY_HAS_TRACK = "hasTrack"
    private const val KEY_SIGNATURE = "signature"
    private const val KEY_ARTWORK_SOURCE = "artworkSource"

    @Volatile
    private var lastSignature: String? = null

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    fun update(context: Context, state: PlayerState) {
        val track = state.current
        val title = track?.title.orEmpty()
        val artist = track?.artists
            ?.map { it.name }
            ?.filter { it.isNotBlank() }
            ?.joinToString(", ")
            ?.takeIf { it.isNotBlank() }
            ?: track?.channel.orEmpty()
        val thumbnail = track?.thumbnailUrl.orEmpty()
        val signature = listOf(
            track?.videoId.orEmpty(),
            title,
            artist,
            thumbnail,
            state.isPlaying.toString(),
            (track != null).toString()
        ).joinToString("|")
        if (signature == lastSignature) return
        lastSignature = signature

        val appContext = context.applicationContext
        appContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_TITLE, title)
            .putString(KEY_ARTIST, artist)
            .putBoolean(KEY_PLAYING, state.isPlaying)
            .putString(KEY_THUMBNAIL, thumbnail)
            .putBoolean(KEY_HAS_TRACK, track != null)
            .putString(KEY_SIGNATURE, signature)
            .apply()

        if (widgetIds(appContext).isEmpty()) return
        renderAll(appContext)
        if (thumbnail.isNotBlank()) {
            scope.launch {
                val bitmap = loadArtwork(appContext, thumbnail)
                // Si la canción ya cambió, esta portada llegó tarde.
                if (bitmap != null && signature == lastSignature) {
                    renderAll(appContext, bitmap)
                }
            }
        }
    }

    fun renderAll(context: Context, artwork: Bitmap? = null) {
        val appContext = context.applicationContext
        val ids = widgetIds(appContext)
        if (ids.isEmpty()) return
        val prefs = appContext.getSharedPreferences(
            PREFS,
            Context.MODE_PRIVATE
        )
        val hasTrack = prefs.getBoolean(KEY_HAS_TRACK, false)
        val title = prefs.getString(KEY_TITLE, "").orEmpty()
        val artist = prefs.getString(KEY_ARTIST, "").orEmpty()
        val isPlaying = prefs.getBoolean(KEY_PLAYING, false)
        // La portada en caché solo se usa si es de ESTA canción:
        // si la nueva no bajó, mejor el icono que la portada de la
        // canción anterior con el título nuevo.
        val thumbnail = prefs.getString(KEY_THUMBNAIL, "").orEmpty()
        val bitmap = artwork ?: if (
            thumbnail.isNotBlank() &&
            prefs.getString(KEY_ARTWORK_SOURCE, "") == thumbnail
        ) {
            cachedArtwork(appContext)
        } else {
            null
        }
        val manager = AppWidgetManager.getInstance(appContext)
        for (id in ids) {
            val views = RemoteViews(
                appContext.packageName,
                R.layout.widget_pocoyi
            )
            views.setTextViewText(
                R.id.widget_title,
                if (hasTrack && title.isNotBlank()) title
                else appContext.getString(R.string.widget_app_name)
            )
            views.setTextViewText(
                R.id.widget_artist,
                if (hasTrack) artist
                else appContext.getString(R.string.widget_tap_to_open)
            )
            if (bitmap != null && hasTrack) {
                views.setImageViewBitmap(R.id.widget_artwork, bitmap)
            } else {
                views.setImageViewResource(
                    R.id.widget_artwork,
                    R.drawable.ic_widget_music_note
                )
            }
            views.setImageViewResource(
                R.id.widget_toggle,
                if (isPlaying) R.drawable.ic_widget_pause
                else R.drawable.ic_widget_play
            )
            views.setContentDescription(
                R.id.widget_toggle,
                appContext.getString(
                    if (isPlaying) R.string.widget_pause
                    else R.string.widget_play
                )
            )
            views.setOnClickPendingIntent(
                R.id.widget_root,
                activityIntent(appContext)
            )
            views.setOnClickPendingIntent(
                R.id.widget_toggle,
                broadcastIntent(
                    appContext,
                    PocoyiWidgetProvider.ACTION_TOGGLE,
                    requestCode = 1
                )
            )
            views.setOnClickPendingIntent(
                R.id.widget_next,
                broadcastIntent(
                    appContext,
                    PocoyiWidgetProvider.ACTION_NEXT,
                    requestCode = 2
                )
            )
            runCatching { manager.updateAppWidget(id, views) }
        }
    }

    private fun widgetIds(context: Context): IntArray =
        runCatching {
            AppWidgetManager.getInstance(context).getAppWidgetIds(
                ComponentName(context, PocoyiWidgetProvider::class.java)
            )
        }.getOrDefault(IntArray(0))

    private fun activityIntent(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or
                PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun broadcastIntent(
        context: Context,
        action: String,
        requestCode: Int
    ): PendingIntent {
        val intent = Intent(context, PocoyiWidgetProvider::class.java)
            .setAction(action)
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or
                PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun artworkFile(context: Context): File =
        File(context.cacheDir, "widget_artwork.jpg")

    private fun cachedArtwork(context: Context): Bitmap? {
        val file = artworkFile(context)
        if (!file.exists()) return null
        return runCatching {
            BitmapFactory.decodeFile(file.absolutePath)
        }.getOrNull()
    }

    /**
     * Portada en tamaño widget (máx. 192 px: RemoteViews viaja por
     * Binder y un bitmap grande puede rebasar el límite). Acepta
     * http(s) de YouTube Music y file/content de descargas locales.
     */
    private fun loadArtwork(context: Context, source: String): Bitmap? {
        val bytes = runCatching {
            when {
                source.startsWith("http://") ||
                    source.startsWith("https://") -> {
                    val connection =
                        URL(source).openConnection() as HttpURLConnection
                    connection.connectTimeout = 5000
                    connection.readTimeout = 5000
                    connection.inputStream.use { it.readBytes() }
                }
                source.startsWith("content://") ->
                    context.contentResolver
                        .openInputStream(Uri.parse(source))
                        ?.use { it.readBytes() }
                source.startsWith("file://") ->
                    File(Uri.parse(source).path ?: return null)
                        .readBytes()
                else -> File(source).readBytes()
            }
        }.getOrNull() ?: return null

        val bounds = BitmapFactory.Options().apply {
            inJustDecodeBounds = true
        }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= 192 &&
            bounds.outHeight / (sample * 2) >= 192
        ) {
            sample *= 2
        }
        val decoded = BitmapFactory.decodeByteArray(
            bytes,
            0,
            bytes.size,
            BitmapFactory.Options().apply { inSampleSize = sample }
        ) ?: return null
        val scaled = if (decoded.width > 192 || decoded.height > 192) {
            val scale = 192f / maxOf(decoded.width, decoded.height)
            Bitmap.createScaledBitmap(
                decoded,
                (decoded.width * scale).toInt().coerceAtLeast(1),
                (decoded.height * scale).toInt().coerceAtLeast(1),
                true
            )
        } else {
            decoded
        }
        runCatching {
            artworkFile(context).outputStream().use { out ->
                scaled.compress(Bitmap.CompressFormat.JPEG, 85, out)
            }
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_ARTWORK_SOURCE, source)
                .apply()
        }
        return scaled
    }
}
