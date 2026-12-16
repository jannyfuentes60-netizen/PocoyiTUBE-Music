package djfaraon.pocoyitube.music.player

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.tanh

/**
 * Karaoke en tiempo real (1.0.8 de prueba).
 *
 * Vía elegida para el Galaxy A07 (Helio G81): separación DSP
 * centro/lados por bandas, sin modelo IA. Un MDX-Net/Demucs
 * completo (30-67 MB + ONNX Runtime) no corre en vivo en ese CPU:
 * en teléfonos modestos tarda minutos por rola y calienta. Esto
 * separa al instante, sin descarga, sin servidor y sin latencia
 * añadida: la voz principal suele venir al centro del estéreo
 * (mid) y la música abierta a los lados (side).
 *
 * - mid se parte en graves (<180 Hz, se quedan siempre: bajo y
 *   bombo no se pierden), banda de voz (180 Hz-3.4 kHz, la que
 *   baja con el control) y agudos (bajan menos: aire y reverb).
 * - side se refuerza un poco al quitar la voz para que el
 *   instrumental no suene flaco.
 * - Con la voz al 100% el procesador se declara INACTIVO en
 *   onConfigure (NOT_SET): no entra al pipeline y el camino de
 *   audio normal (congelado) es exactamente el de la 1.0.7.
 *   En la +74 estaba siempre activo copiando en bypass y en el
 *   A07 eso dejó todas las rolas en silencio sin activar nada.
 *   Al bajar la voz, PlayerManager reconfigura la rola actual
 *   para que el procesador entre al pipeline.
 *
 * El nivel es compartido entre los dos decks (AutoMix): cada deck
 * tiene su procesador con su estado, pero leen el mismo nivel.
 */
object KaraokeState {
    /** 1 = voz completa (original), 0 = instrumental. */
    @Volatile
    var vocalLevel: Float = 1f
}

@UnstableApi
class KaraokeProcessor : BaseAudioProcessor() {

    private var sampleRate = 44100
    private var channelCount = 2
    private var encoding = C.ENCODING_PCM_16BIT

    // Estado de los filtros one-pole sobre el mid.
    private var lpLow = 0f
    private var lpBand = 0f
    private var alphaLow = 0f
    private var alphaBand = 0f

    // Nivel suavizado por sample: mover el control no truena.
    private var currentLevel = 1f
    private var levelCoeff = 0f

    override fun onConfigure(
        inputAudioFormat: AudioProcessor.AudioFormat
    ): AudioProcessor.AudioFormat {
        sampleRate = inputAudioFormat.sampleRate
        channelCount = inputAudioFormat.channelCount
        encoding = inputAudioFormat.encoding
        // Voz al 100% (o formato que no procesamos): inactivo.
        // El pipeline queda como en la 1.0.7 y el audio normal
        // no pasa por aquí ni un sample.
        val supported = encoding == C.ENCODING_PCM_16BIT &&
            (channelCount == 1 || channelCount == 2)
        if (!supported || KaraokeState.vocalLevel >= 0.999f) {
            return AudioProcessor.AudioFormat.NOT_SET
        }
        alphaLow = onePoleAlpha(180f, sampleRate)
        alphaBand = onePoleAlpha(3400f, sampleRate)
        levelCoeff = 1f - exp(-1f / (sampleRate * 0.05f))
        return inputAudioFormat
    }

    private fun onePoleAlpha(cutoffHz: Float, rate: Int): Float =
        1f - exp(-2f * Math.PI.toFloat() * cutoffHz / rate)

    override fun queueInput(inputBuffer: ByteBuffer) {
        val remaining = inputBuffer.remaining()
        val output = replaceOutputBuffer(remaining)
        val target = KaraokeState.vocalLevel.coerceIn(0f, 1f)
        val supported = encoding == C.ENCODING_PCM_16BIT &&
            (channelCount == 1 || channelCount == 2)
        if (!supported || (target >= 0.999f && currentLevel >= 0.999f)) {
            // Bypass: original intacto.
            output.put(inputBuffer)
            output.flip()
            return
        }
        inputBuffer.order(ByteOrder.LITTLE_ENDIAN)
        output.order(ByteOrder.LITTLE_ENDIAN)
        if (channelCount == 2) {
            while (inputBuffer.remaining() >= 4) {
                val left = inputBuffer.short / 32768f
                val right = inputBuffer.short / 32768f
                currentLevel += (target - currentLevel) * levelCoeff
                val vocal = currentLevel
                val mid = (left + right) * 0.5f
                val side = (left - right) * 0.5f
                lpLow += alphaLow * (mid - lpLow)
                val rest = mid - lpLow
                lpBand += alphaBand * (rest - lpBand)
                val high = rest - lpBand
                val outMid = lpLow +
                    vocal * lpBand +
                    (0.35f + 0.65f * vocal) * high
                val sideGain = 1f + 0.35f * (1f - vocal)
                val outLeft = softClip(outMid + sideGain * side)
                val outRight = softClip(outMid - sideGain * side)
                output.putShort((outLeft * 32767f).toInt().toShort())
                output.putShort((outRight * 32767f).toInt().toShort())
            }
        } else {
            // Mono: no hay centro/lados; se baja la banda de voz.
            while (inputBuffer.remaining() >= 2) {
                val sample = inputBuffer.short / 32768f
                currentLevel += (target - currentLevel) * levelCoeff
                val vocal = currentLevel
                lpLow += alphaLow * (sample - lpLow)
                val rest = sample - lpLow
                lpBand += alphaBand * (rest - lpBand)
                val high = rest - lpBand
                val out = softClip(
                    lpLow + vocal * lpBand + (0.35f + 0.65f * vocal) * high
                )
                output.putShort((out * 32767f).toInt().toShort())
            }
        }
        // Bytes sueltos al final (no debería pasar en PCM16): intactos.
        while (inputBuffer.hasRemaining()) output.put(inputBuffer.get())
        output.flip()
    }

    private fun softClip(value: Float): Float {
        val magnitude = abs(value)
        if (magnitude <= 0.95f) return value
        val sign = if (value < 0f) -1f else 1f
        return sign * (0.95f + 0.05f * tanh((magnitude - 0.95f) / 0.05f))
    }

    override fun onFlush() {
        lpLow = 0f
        lpBand = 0f
    }

    override fun onReset() {
        lpLow = 0f
        lpBand = 0f
        currentLevel = KaraokeState.vocalLevel.coerceIn(0f, 1f)
    }
}
