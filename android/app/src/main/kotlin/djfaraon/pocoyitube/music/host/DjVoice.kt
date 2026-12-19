package djfaraon.pocoyitube.music.host

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale
import java.util.UUID

/**
 * Voz del DJ Pocoyin IA (1.0.11+111, prueba): TTS local del teléfono en
 * español, gratis y sin red. Solo se crea cuando el usuario entra
 * al DJ (nunca en el arranque) y [speak] responde al terminar la
 * frase para que Dart restaure el volumen de la música (ducking).
 * Si el equipo no tiene voz española, responde false y la música
 * sigue igual: nunca se inventa una voz ni se tapa la canción.
 */
class DjVoice(context: Context) {
    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var ready = false
    private var pendingText: String? = null
    private var pendingCallback: ((Boolean) -> Unit)? = null
    private var utteranceCallback: ((Boolean) -> Unit)? = null
    private var player: MediaPlayer? = null
    private var playerCallback: ((Boolean) -> Unit)? = null

    private fun ensureEngine() {
        if (tts != null) return
        tts = TextToSpeech(appContext) { status ->
            mainHandler.post {
                ready = status == TextToSpeech.SUCCESS && configure()
                val text = pendingText
                val callback = pendingCallback
                pendingText = null
                pendingCallback = null
                if (text != null && callback != null) {
                    if (ready) speakNow(text, callback) else callback(false)
                }
            }
        }
    }

    private fun configure(): Boolean {
        val engine = tts ?: return false
        val locales = listOf(
            Locale("es", "MX"),
            Locale("es", "US"),
            Locale("es"),
        )
        val chosen = locales.firstOrNull { locale ->
            val result = engine.setLanguage(locale)
            result != TextToSpeech.LANG_MISSING_DATA &&
                result != TextToSpeech.LANG_NOT_SUPPORTED
        } ?: return false
        engine.language = chosen
        engine.setSpeechRate(0.95f)
        engine.setPitch(1.0f)
        engine.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
        )
        engine.setOnUtteranceProgressListener(
            object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) = Unit
                override fun onDone(utteranceId: String?) = finish(true)
                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) = finish(false)
                override fun onError(utteranceId: String?, errorCode: Int) =
                    finish(false)
            }
        )
        return true
    }

    private fun finish(ok: Boolean) {
        mainHandler.post {
            val callback = utteranceCallback
            utteranceCallback = null
            callback?.invoke(ok)
        }
    }

    private fun speakNow(text: String, callback: (Boolean) -> Unit) {
        val engine = tts
        if (engine == null || !ready) {
            callback(false)
            return
        }
        utteranceCallback = callback
        val params = Bundle().apply {
            putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, 1.0f)
        }
        val result = engine.speak(
            text,
            TextToSpeech.QUEUE_FLUSH,
            params,
            "dj-${UUID.randomUUID()}",
        )
        if (result == TextToSpeech.ERROR) finish(false)
        // Red de seguridad: si el motor nunca avisa, Dart no se
        // queda con la música baja para siempre.
        mainHandler.postDelayed(
            { if (utteranceCallback === callback) finish(false) },
            30_000L,
        )
    }

    fun speak(text: String, callback: (Boolean) -> Unit) {
        val clean = text.trim()
        if (clean.isEmpty()) {
            callback(false)
            return
        }
        mainHandler.post {
            ensureEngine()
            if (ready) {
                speakNow(clean, callback)
            } else {
                pendingText = clean
                pendingCallback = callback
            }
        }
    }

    /** +112: MP3 grabado del asset Flutter (voz Jorge/Guy). */
    fun playAsset(asset: String, callback: (Boolean) -> Unit) {
        mainHandler.post {
            stopPlayer(false)
            try {
                val fd = appContext.assets.openFd("flutter_assets/$asset")
                val mp = MediaPlayer()
                player = mp
                playerCallback = callback
                mp.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                mp.setDataSource(fd.fileDescriptor, fd.startOffset, fd.length)
                fd.close()
                mp.setOnCompletionListener { stopPlayer(true) }
                mp.setOnErrorListener { _, _, _ -> stopPlayer(false); true }
                mp.prepare()
                mp.start()
            } catch (e: Exception) {
                stopPlayer(false)
            }
        }
    }

    private fun stopPlayer(ok: Boolean) {
        val mp = player
        player = null
        try { mp?.stop() } catch (_: Exception) {}
        mp?.release()
        val callback = playerCallback
        playerCallback = null
        callback?.invoke(ok)
    }

    fun stop() {
        mainHandler.post {
            pendingText = null
            pendingCallback?.invoke(false)
            pendingCallback = null
            tts?.stop()
            stopPlayer(false)
            finish(false)
        }
    }

    fun shutdown() {
        mainHandler.post {
            tts?.stop()
            tts?.shutdown()
            tts = null
            ready = false
        }
    }
}
