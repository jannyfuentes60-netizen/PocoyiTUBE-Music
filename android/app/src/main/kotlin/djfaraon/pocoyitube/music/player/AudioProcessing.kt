package djfaraon.pocoyitube.music.player

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sign
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * 1.0.8+95: ecualizador Manual/Dinámico + mejora DSP por canción.
 *
 * Un procesador por deck de ExoPlayer (activo y standby de
 * AutoMix), con la misma configuración compartida: cada deck suena
 * con UN solo EQ/mejora, nunca cero ni doble, y al intercambiar
 * decks en la mezcla el procesador viaja con su deck.
 *
 * Apagado (EQ off + mejora off + balance al centro) y Plano manual
 * sin mejora copian los bytes tal cual: salida idéntica muestra a
 * muestra, sin matemáticas DSP. El procesador sigue en la cadena
 * de Media3 porque isActive() se decide al configurar el formato,
 * no por buffer; salir de la cadena exigiría reconstruir el sink
 * (seek/corte) para volver a entrar en vivo, y eso sí se oiría.
 * Formatos PCM no soportados devuelven NOT_SET y quedan fuera.
 */
data class AudioProcessingConfig(
    val equalizerEnabled: Boolean = true,
    val dynamicMode: Boolean = true,
    val bandsDb: List<Double> = List(7) { 0.0 },
    val preampDb: Double = 0.0,
    val toneX: Double = 0.25,
    val toneY: Double = 0.25,
    val focusedWidth: Boolean = false,
    val balance: Double = 0.0,
    val enhancementEnabled: Boolean = true,
    val enhancementIntensity: Double = 0.5,
    /** off | app (propio) | system (Dolby del celular, sin efecto propio). */
    val spatialMode: String = "off",
) {
    val isBypass: Boolean
        get() = !equalizerEnabled && !enhancementEnabled && balance == 0.0 &&
            spatialMode != "app"

    /** Plano manual sin mejora ni balance: tampoco se toca nada. */
    val isFlatManual: Boolean
        get() = equalizerEnabled && !dynamicMode && !enhancementEnabled &&
            balance == 0.0 && spatialMode != "app" && preampDb == 0.0 &&
            bandsDb.all { it == 0.0 }
}

data class EnhancementProfile(
    val normalizationDb: Double = 0.0,
    val bassDb: Double = 0.0,
    val trebleDb: Double = 0.0,
    val widthAmount: Double = 0.0,
    val exciterAmount: Double = 0.0,
)

object AudioProcessingController {
    @Volatile
    var config: AudioProcessingConfig = AudioProcessingConfig()
        private set

    private val profiles = ConcurrentHashMap<String, EnhancementProfile>()

    fun update(map: Map<String, Any?>): AudioProcessingConfig {
        fun bool(key: String, fallback: Boolean): Boolean =
            map[key] as? Boolean ?: fallback
        fun num(key: String, fallback: Double): Double =
            (map[key] as? Number)?.toDouble()?.takeIf { it.isFinite() }
                ?: fallback
        val bands = (map["bandsDb"] as? List<*>)
            ?.mapNotNull { (it as? Number)?.toDouble() }
            ?.takeIf { it.size == 7 }
            ?.map { it.coerceIn(-12.0, 12.0) }
            ?: List(7) { 0.0 }
        val next = AudioProcessingConfig(
            equalizerEnabled = bool("equalizerEnabled", true),
            dynamicMode = (map["mode"] as? String) != "manual",
            bandsDb = bands,
            preampDb = num("preampDb", 0.0).coerceIn(-12.0, 6.0),
            toneX = num("toneX", 0.25).coerceIn(-1.0, 1.0),
            toneY = num("toneY", 0.25).coerceIn(-1.0, 1.0),
            focusedWidth = (map["width"] as? String) == "focused",
            balance = num("balance", 0.0).coerceIn(-1.0, 1.0),
            enhancementEnabled = bool("enhancementEnabled", true),
            enhancementIntensity =
                num("enhancementIntensity", 0.5).coerceIn(0.0, 1.0),
            spatialMode = when (map["spatialMode"] as? String) {
                "app" -> "app"
                "system", "samsung" -> "system"
                else -> "off"
            },
        )
        config = next
        return next
    }

    fun profileFor(trackKey: String?): EnhancementProfile? =
        trackKey?.let { profiles[it] }

    fun storeProfile(trackKey: String?, profile: EnhancementProfile) {
        if (trackKey.isNullOrBlank()) return
        if (profiles.size > 128) profiles.clear()
        profiles[trackKey] = profile
    }
}

@UnstableApi
class PocoyiAudioProcessor : BaseAudioProcessor() {
    companion object {
        private val BAND_FREQUENCIES =
            doubleArrayOf(60.0, 150.0, 400.0, 1000.0, 2500.0, 6000.0, 14000.0)
        private const val CEILING = 0.92f
    }

    @Volatile
    private var pendingTrackKey: String? = null
    private var appliedTrackKey: String? = null

    private var sampleRate = 0
    private var channelCount = 0
    private var encoding = C.ENCODING_INVALID
    private var bytesPerSample = 2

    private var samples = FloatArray(0)
    private val currentGainsDb = FloatArray(7)
    private val coeffGainsDb = FloatArray(7) { Float.NaN }
    private var currentQ = 1.0f
    private var coeffQ = Float.NaN
    private val coefficients = Array(7) { FloatArray(5) }
    private var filterState = FloatArray(0)
    private val dcState = FloatArray(8)
    private val dcPrevInput = FloatArray(8)
    private val exciterLowState = FloatArray(8)

    // Perfil de mejora suavizado (sin clicks al cambiar de canción).
    private var normDb = 0.0
    private var bassDb = 0.0
    private var trebleDb = 0.0
    private var widthAmount = 0.0
    private var exciterAmount = 0.0
    private var masterGain = 1.0f
    private var balanceLeft = 1.0f
    private var balanceRight = 1.0f
    private var compressorGain = 1.0f
    private var limiterGain = 1.0f
    private var compressorEnvelope = 0.0f

    // Audio espacial propio (1.0.13+125): cantidad suavizada 0..1,
    // línea de retardo por deck para el cross-feed (no se comparte
    // entre decks) y estado del pasa-bajos del cross-feed.
    private var spatialAmount = 0.0f
    private var crossfeedDelayL = FloatArray(0)
    private var crossfeedDelayR = FloatArray(0)
    private var crossfeedIndex = 0
    private var crossfeedLowL = 0.0f
    private var crossfeedLowR = 0.0f

    // Análisis de la canción actual (primeros buffers y continuo).
    private var analyzedFrames = 0L
    private var sumSquares = 0.0
    private var peak = 0.0
    private var lowSquares = 0.0
    private var midSquares = 0.0
    private var highSquares = 0.0
    private var leftSquares = 0.0
    private var rightSquares = 0.0
    private var correlationSum = 0.0
    private var sideSquares = 0.0
    private var low180State = 0.0
    private var low300State = 0.0
    private var low2500State = 0.0
    private var low5000State = 0.0
    private var lastStoredFrame = 0L

    fun setTrackKey(trackKey: String?) {
        pendingTrackKey = trackKey
    }

    override fun onConfigure(
        inputAudioFormat: AudioProcessor.AudioFormat,
    ): AudioProcessor.AudioFormat {
        val bytes = when (inputAudioFormat.encoding) {
            C.ENCODING_PCM_8BIT -> 1
            C.ENCODING_PCM_16BIT -> 2
            C.ENCODING_PCM_24BIT -> 3
            C.ENCODING_PCM_32BIT, C.ENCODING_PCM_FLOAT -> 4
            else -> return AudioProcessor.AudioFormat.NOT_SET
        }
        if (inputAudioFormat.channelCount !in 1..8 ||
            inputAudioFormat.sampleRate < 8_000
        ) {
            return AudioProcessor.AudioFormat.NOT_SET
        }
        sampleRate = inputAudioFormat.sampleRate
        channelCount = inputAudioFormat.channelCount
        encoding = inputAudioFormat.encoding
        bytesPerSample = bytes
        filterState = FloatArray(channelCount * 7 * 4)
        dcState.fill(0f)
        dcPrevInput.fill(0f)
        exciterLowState.fill(0f)
        coeffGainsDb.fill(Float.NaN)
        coeffQ = Float.NaN
        return inputAudioFormat
    }

    override fun onFlush() {
        // Seek / nueva canción en el mismo deck: estados a cero para
        // no arrastrar la cola del filtro anterior. El perfil y la
        // clave de canción se conservan (un seek no cambia de canción).
        resetFilterState()
    }

    private fun resetFilterState() {
        filterState.fill(0f)
        dcState.fill(0f)
        dcPrevInput.fill(0f)
        exciterLowState.fill(0f)
        compressorGain = 1.0f
        limiterGain = 1.0f
        compressorEnvelope = 0.0f
        crossfeedDelayL.fill(0f)
        crossfeedDelayR.fill(0f)
        crossfeedLowL = 0.0f
        crossfeedLowR = 0.0f
        low180State = 0.0
        low300State = 0.0
        low2500State = 0.0
        low5000State = 0.0
    }

    override fun onReset() {
        resetFilterState()
        appliedTrackKey = null
        pendingTrackKey = null
        resetAnalysis()
    }

    private fun resetAnalysis() {
        analyzedFrames = 0L
        sumSquares = 0.0
        peak = 0.0
        lowSquares = 0.0
        midSquares = 0.0
        highSquares = 0.0
        leftSquares = 0.0
        rightSquares = 0.0
        correlationSum = 0.0
        sideSquares = 0.0
        lastStoredFrame = 0L
    }

    private fun applyPendingTrackIfNeeded() {
        val pending = pendingTrackKey
        if (pending == appliedTrackKey) return
        appliedTrackKey = pending
        resetAnalysis()
        // Perfil cacheado: la canción repetida/siguiente preparada
        // arranca ya adaptada. Sin caché, el objetivo parte de
        // neutro y se adapta con los primeros buffers; los valores
        // suavizados actuales no saltan (sin click).
        val cached = AudioProcessingController.profileFor(pending)
        if (cached == null) {
            // Objetivos neutros vía análisis vacío; el suavizado
            // lleva los valores actuales hacia ahí poco a poco.
            analyzedFrames = 0L
        }
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val remaining = inputBuffer.remaining()
        if (remaining == 0) return
        val outputBuffer = replaceOutputBuffer(remaining)
        val config = AudioProcessingController.config
        val frameSize = channelCount * bytesPerSample
        if (config.isBypass || config.isFlatManual ||
            frameSize <= 0 || remaining % frameSize != 0
        ) {
            // Bypass exacto: bytes idénticos, cero DSP.
            outputBuffer.put(inputBuffer)
            outputBuffer.flip()
            return
        }
        applyPendingTrackIfNeeded()
        val frames = remaining / frameSize
        if (samples.size < frames * channelCount) {
            samples = FloatArray(frames * channelCount)
        }
        inputBuffer.order(ByteOrder.LITTLE_ENDIAN)
        decode(inputBuffer, frames)
        analyze(frames)
        process(frames, config)
        outputBuffer.order(ByteOrder.LITTLE_ENDIAN)
        encode(outputBuffer, frames)
        outputBuffer.flip()
    }

    private fun decode(input: ByteBuffer, frames: Int) {
        val total = frames * channelCount
        when (encoding) {
            C.ENCODING_PCM_8BIT -> for (i in 0 until total) {
                samples[i] = ((input.get().toInt() and 0xFF) - 128) / 128.0f
            }
            C.ENCODING_PCM_16BIT -> for (i in 0 until total) {
                samples[i] = input.short / 32768.0f
            }
            C.ENCODING_PCM_24BIT -> for (i in 0 until total) {
                val b0 = input.get().toInt() and 0xFF
                val b1 = input.get().toInt() and 0xFF
                val b2 = input.get().toInt()
                val value = (b2 shl 16) or (b1 shl 8) or b0
                samples[i] = value / 8388608.0f
            }
            C.ENCODING_PCM_32BIT -> for (i in 0 until total) {
                samples[i] = (input.int / 2147483648.0).toFloat()
            }
            else -> for (i in 0 until total) {
                samples[i] = input.float
            }
        }
    }

    private fun encode(output: ByteBuffer, frames: Int) {
        val total = frames * channelCount
        when (encoding) {
            C.ENCODING_PCM_8BIT -> for (i in 0 until total) {
                val value = (samples[i].coerceIn(-1f, 1f) * 127f)
                    .roundToInt() + 128
                output.put(value.coerceIn(0, 255).toByte())
            }
            C.ENCODING_PCM_16BIT -> for (i in 0 until total) {
                val value = (samples[i].coerceIn(-1f, 1f) * 32767f)
                    .roundToInt()
                output.putShort(value.coerceIn(-32768, 32767).toShort())
            }
            C.ENCODING_PCM_24BIT -> for (i in 0 until total) {
                val value = (samples[i].coerceIn(-1f, 1f) * 8388607f)
                    .roundToInt()
                output.put((value and 0xFF).toByte())
                output.put(((value shr 8) and 0xFF).toByte())
                output.put(((value shr 16) and 0xFF).toByte())
            }
            C.ENCODING_PCM_32BIT -> for (i in 0 until total) {
                val value = (samples[i].coerceIn(-1f, 1f).toDouble() *
                    2147483647.0).toLong()
                output.putInt(
                    value.coerceIn(-2147483648L, 2147483647L).toInt()
                )
            }
            else -> for (i in 0 until total) {
                output.putFloat(samples[i].coerceIn(-1f, 1f))
            }
        }
    }

    /** Análisis rápido sobre la señal original, sin esperar nada. */
    private fun analyze(frames: Int) {
        val sr = sampleRate.toDouble()
        val a180 = 1.0 - exp(-2.0 * PI * 180.0 / sr)
        val a300 = 1.0 - exp(-2.0 * PI * 300.0 / sr)
        val a2500 = 1.0 - exp(-2.0 * PI * 2500.0 / sr)
        val a5000 = 1.0 - exp(-2.0 * PI * 5000.0 / sr)
        var index = 0
        for (frame in 0 until frames) {
            var mono = 0.0
            for (channel in 0 until channelCount) {
                mono += samples[index + channel].toDouble()
            }
            mono /= channelCount
            val framePeak = abs(mono)
            if (framePeak > peak) peak = framePeak
            sumSquares += mono * mono
            low180State += a180 * (mono - low180State)
            low300State += a300 * (mono - low300State)
            low2500State += a2500 * (mono - low2500State)
            low5000State += a5000 * (mono - low5000State)
            val mid = low2500State - low300State
            val high = mono - low5000State
            lowSquares += low180State * low180State
            midSquares += mid * mid
            highSquares += high * high
            if (channelCount >= 2) {
                val left = samples[index].toDouble()
                val right = samples[index + 1].toDouble()
                leftSquares += left * left
                rightSquares += right * right
                correlationSum += left * right
                val side = (left - right) * 0.5
                sideSquares += side * side
            }
            index += channelCount
        }
        analyzedFrames += frames
    }

    private fun ratioDb(partSquares: Double): Double {
        if (analyzedFrames <= 0L || sumSquares <= 1e-12) return -60.0
        val ratio = sqrt(max(partSquares, 1e-12) / sumSquares)
        return (20.0 * log10(max(ratio, 1e-6))).coerceIn(-60.0, 6.0)
    }

    private fun targetProfile(config: AudioProcessingConfig): EnhancementProfile {
        if (!config.enhancementEnabled) return EnhancementProfile()
        val cached = AudioProcessingController.profileFor(appliedTrackKey)
        // Con menos de ~250 ms analizados manda la caché (si hay);
        // después manda lo que suena de verdad en esta canción.
        if (analyzedFrames < sampleRate / 4 && cached != null) return cached
        if (analyzedFrames < sampleRate / 20 || sumSquares <= 1e-12) {
            return cached ?: EnhancementProfile()
        }
        val intensity = config.enhancementIntensity
        val scale = 0.35 + 0.65 * intensity
        val rms = sqrt(sumSquares / analyzedFrames)
        val rmsDb = 20.0 * log10(max(rms, 1e-6))
        val peakDb = 20.0 * log10(max(peak, 1e-6))
        var normalization = (-15.5 - rmsDb).coerceIn(-4.0, 5.0)
        // Nunca empujar contra el techo: si ya hay picos altos, la
        // normalización se queda corta a propósito.
        val peakHeadroom = -1.2 - peakDb
        if (normalization > peakHeadroom) {
            normalization = max(-4.0, peakHeadroom)
        }
        normalization *= scale
        val lowRel = ratioDb(lowSquares)
        val highRel = ratioDb(highSquares)
        val bass = ((-7.0 - lowRel) * 0.22).coerceIn(-1.4, 2.4) * scale
        val treble = ((-17.0 - highRel) * 0.18).coerceIn(-1.6, 2.6) * scale
        val correlation = if (leftSquares > 1e-12 && rightSquares > 1e-12) {
            correlationSum / sqrt(leftSquares * rightSquares)
        } else {
            1.0
        }
        val sideRatio = if (sumSquares > 1e-12) {
            sqrt(sideSquares / sumSquares)
        } else {
            0.0
        }
        val width = when {
            channelCount < 2 -> 0.0
            correlation < 0.0 -> -0.08 * scale
            correlation > 0.25 && sideRatio < 0.45 -> 0.16 * scale
            else -> 0.04 * scale
        }
        val exciter = when {
            highRel < -24.0 -> 0.10
            highRel > -12.0 -> 0.015
            else -> 0.05
        } * scale
        return EnhancementProfile(
            normalizationDb = normalization,
            bassDb = bass,
            trebleDb = treble,
            widthAmount = width,
            exciterAmount = exciter,
        )
    }

    private fun targetGainsDb(
        config: AudioProcessingConfig,
        profile: EnhancementProfile,
    ): DoubleArray {
        val gains = DoubleArray(7)
        if (config.equalizerEnabled) {
            if (config.dynamicMode) {
                val x = config.toneX
                val y = config.toneY
                // Izquierda cálido / derecha brillante; arriba
                // medios al frente / abajo medios atrás.
                val warmth = doubleArrayOf(-2.5, -1.8, -0.7, 0.2, 1.2, 2.6, 3.6)
                val mids = doubleArrayOf(-0.3, -0.2, 0.8, 2.8, 2.2, 0.7, 0.0)
                for (band in 0 until 7) {
                    gains[band] = x * warmth[band] + y * mids[band]
                }
                // Dinámico de verdad: la curva objetivo se corrige
                // según el contenido real. Si la zona ya viene
                // cargada, el realce se frena y el recorte aprieta
                // un poco más; si viene vacía, el realce entra
                // completo. Amplio corrige más zonas vecinas;
                // Enfocado, menos y con Q más estrecha.
                if (analyzedFrames >= sampleRate / 4) {
                    val lowRel = ratioDb(lowSquares)
                    val midRel = ratioDb(midSquares)
                    val highRel = ratioDb(highSquares)
                    val excess = doubleArrayOf(
                        lowRel + 7.0, lowRel + 7.0,
                        midRel + 9.0, midRel + 9.0, midRel + 9.0,
                        highRel + 17.0, highRel + 17.0,
                    )
                    val reach = if (config.focusedWidth) 0.65 else 1.0
                    for (band in 0 until 7) {
                        val gain = gains[band]
                        if (gain == 0.0) continue
                        val adjust = -sign(gain) *
                            min(abs(gain), 4.0) *
                            excess[band].coerceIn(-6.0, 10.0) *
                            0.018 * reach
                        gains[band] += adjust.coerceIn(-1.2, 1.2)
                    }
                }
            } else {
                for (band in 0 until 7) gains[band] = config.bandsDb[band]
            }
        }
        if (config.enhancementEnabled) {
            // Corrección suave de la mejora, en la MISMA cadena de
            // filtros: no hay un segundo EQ escondido.
            gains[0] += profile.bassDb
            gains[1] += profile.bassDb * 0.55
            gains[5] += profile.trebleDb * 0.45
            gains[6] += profile.trebleDb
        }
        for (band in 0 until 7) {
            gains[band] = gains[band].coerceIn(-12.0, 12.0)
        }
        return gains
    }

    private fun updateCoefficientsIfNeeded() {
        var dirty = coeffQ.isNaN() || abs(currentQ - coeffQ) > 0.02f
        if (!dirty) {
            for (band in 0 until 7) {
                if (coeffGainsDb[band].isNaN() ||
                    abs(currentGainsDb[band] - coeffGainsDb[band]) > 0.02f
                ) {
                    dirty = true
                    break
                }
            }
        }
        if (!dirty) return
        for (band in 0 until 7) {
            computeBiquad(
                band = band,
                gainDb = currentGainsDb[band].toDouble(),
                q = currentQ.toDouble(),
                out = coefficients[band],
            )
            coeffGainsDb[band] = currentGainsDb[band]
        }
        coeffQ = currentQ
    }

    private fun computeBiquad(band: Int, gainDb: Double, q: Double, out: FloatArray) {
        val frequency = min(
            BAND_FREQUENCIES[band],
            sampleRate * 0.45,
        ).coerceAtLeast(20.0)
        val a = 10.0.pow(gainDb / 40.0)
        val omega = 2.0 * PI * frequency / sampleRate
        val cosOmega = cos(omega)
        val alpha = sin(omega) / (2.0 * q.coerceIn(0.4, 4.0))
        val sqrtA = sqrt(a)
        val b0: Double
        val b1: Double
        val b2: Double
        val a0: Double
        val a1: Double
        val a2: Double
        when (band) {
            0 -> { // Low shelf 60 Hz
                b0 = a * ((a + 1) - (a - 1) * cosOmega + 2 * sqrtA * alpha)
                b1 = 2 * a * ((a - 1) - (a + 1) * cosOmega)
                b2 = a * ((a + 1) - (a - 1) * cosOmega - 2 * sqrtA * alpha)
                a0 = (a + 1) + (a - 1) * cosOmega + 2 * sqrtA * alpha
                a1 = -2 * ((a - 1) + (a + 1) * cosOmega)
                a2 = (a + 1) + (a - 1) * cosOmega - 2 * sqrtA * alpha
            }
            6 -> { // High shelf 14 kHz
                b0 = a * ((a + 1) + (a - 1) * cosOmega + 2 * sqrtA * alpha)
                b1 = -2 * a * ((a - 1) + (a + 1) * cosOmega)
                b2 = a * ((a + 1) + (a - 1) * cosOmega - 2 * sqrtA * alpha)
                a0 = (a + 1) - (a - 1) * cosOmega + 2 * sqrtA * alpha
                a1 = 2 * ((a - 1) - (a + 1) * cosOmega)
                a2 = (a + 1) - (a - 1) * cosOmega - 2 * sqrtA * alpha
            }
            else -> { // Peaking
                b0 = 1 + alpha * a
                b1 = -2 * cosOmega
                b2 = 1 - alpha * a
                a0 = 1 + alpha / a
                a1 = -2 * cosOmega
                a2 = 1 - alpha / a
            }
        }
        out[0] = (b0 / a0).toFloat()
        out[1] = (b1 / a0).toFloat()
        out[2] = (b2 / a0).toFloat()
        out[3] = (a1 / a0).toFloat()
        out[4] = (a2 / a0).toFloat()
    }

    private fun process(frames: Int, config: AudioProcessingConfig) {
        val profile = targetProfile(config)
        val gains = targetGainsDb(config, profile)
        val targetQ = when {
            !config.equalizerEnabled -> 1.0
            !config.dynamicMode -> 1.0
            config.focusedWidth -> 1.65
            else -> 0.72
        }
        // Suavizado por bloque (~80 ms): mover sliders, cambiar de
        // modo o de canción no produce clicks ni zipper noise.
        val blockAlpha = (1.0 - exp(
            -frames.toDouble() / (sampleRate * 0.08)
        )).toFloat()
        for (band in 0 until 7) {
            currentGainsDb[band] +=
                (gains[band].toFloat() - currentGainsDb[band]) * blockAlpha
        }
        currentQ += (targetQ.toFloat() - currentQ) * blockAlpha
        val profileAlpha = (1.0 - exp(
            -frames.toDouble() / (sampleRate * 0.30)
        ))
        normDb += (profile.normalizationDb - normDb) * profileAlpha
        bassDb += (profile.bassDb - bassDb) * profileAlpha
        trebleDb += (profile.trebleDb - trebleDb) * profileAlpha
        widthAmount += (profile.widthAmount - widthAmount) * profileAlpha
        exciterAmount +=
            (profile.exciterAmount - exciterAmount) * profileAlpha
        updateCoefficientsIfNeeded()

        // Guardar perfil para repetir/siguiente al instante.
        if (config.enhancementEnabled &&
            analyzedFrames >= sampleRate * 3L / 2 &&
            analyzedFrames - lastStoredFrame >= sampleRate
        ) {
            lastStoredFrame = analyzedFrames
            AudioProcessingController.storeProfile(
                appliedTrackKey,
                EnhancementProfile(normDb, bassDb, trebleDb, widthAmount, exciterAmount),
            )
        }

        val maxPositiveGain = gains.maxOrNull()?.coerceAtLeast(0.0) ?: 0.0
        val headroomDb = when {
            config.equalizerEnabled && config.dynamicMode ->
                min(maxPositiveGain * 0.45, 3.5)
            config.enhancementEnabled ->
                min(maxPositiveGain * 0.35, 1.5)
            else -> 0.0
        }
        val preampDb = if (config.equalizerEnabled && !config.dynamicMode) {
            config.preampDb
        } else {
            0.0
        }
        val masterDb = preampDb +
            (if (config.enhancementEnabled) normDb else 0.0) -
            headroomDb
        val targetMaster = 10.0.pow(masterDb / 20.0).toFloat()
        val targetBalanceLeft =
            (1.0 - max(config.balance, 0.0)).toFloat()
        val targetBalanceRight =
            (1.0 + min(config.balance, 0.0)).toFloat()

        val spatialTarget = if (config.spatialMode == "app") 1.0f else 0.0f
        spatialAmount += (spatialTarget - spatialAmount) * blockAlpha
        if (spatialAmount < 0.001f && spatialTarget == 0.0f) {
            spatialAmount = 0.0f
        }
        // Cross-feed: ~0.35 ms de retardo, como el de BitChord.
        val delayFrames = max(1, (sampleRate * 0.00035).roundToInt())
        if (crossfeedDelayL.size != delayFrames) {
            crossfeedDelayL = FloatArray(delayFrames)
            crossfeedDelayR = FloatArray(delayFrames)
            crossfeedIndex = 0
        }
        val crossfeedAlpha =
            (1.0 - exp(-2.0 * PI * 700.0 / sampleRate)).toFloat()
        val filtersActive = currentGainsDb.any { abs(it) > 0.01f }
        val dcCoefficient = exp(-2.0 * PI * 18.0 / sampleRate).toFloat()
        val exciterAlpha =
            (1.0 - exp(-2.0 * PI * 5000.0 / sampleRate)).toFloat()
        val gainSmoothing =
            (1.0 - exp(-1.0 / (sampleRate * 0.05))).toFloat()
        val compressorAttack =
            (1.0 - exp(-1.0 / (sampleRate * 0.003))).toFloat()
        val compressorRelease =
            (1.0 - exp(-1.0 / (sampleRate * 0.12))).toFloat()
        val limiterRelease =
            (1.0 - exp(-1.0 / (sampleRate * 0.08))).toFloat()
        val threshold = 0.25f
        val ratio = 1.6 + 1.2 * config.enhancementIntensity
        val compressorExponent = (1.0 - 1.0 / ratio).toFloat()

        var index = 0
        for (frame in 0 until frames) {
            masterGain += (targetMaster - masterGain) * gainSmoothing
            balanceLeft +=
                (targetBalanceLeft - balanceLeft) * gainSmoothing
            balanceRight +=
                (targetBalanceRight - balanceRight) * gainSmoothing

            for (channel in 0 until channelCount) {
                var value = samples[index + channel]
                if (config.equalizerEnabled || config.enhancementEnabled) {
                    // Bloqueador DC / pasa-altos suave 18 Hz.
                    val dcOut = value - dcPrevInput[channel] +
                        dcCoefficient * dcState[channel]
                    dcPrevInput[channel] = value
                    dcState[channel] = dcOut
                    value = dcOut
                }
                if (filtersActive) {
                    val stateBase = channel * 7 * 4
                    for (band in 0 until 7) {
                        if (abs(currentGainsDb[band]) <= 0.01f) continue
                        val coeff = coefficients[band]
                        val stateIndex = stateBase + band * 4
                        val x1 = filterState[stateIndex]
                        val x2 = filterState[stateIndex + 1]
                        val y1 = filterState[stateIndex + 2]
                        val y2 = filterState[stateIndex + 3]
                        val out = coeff[0] * value + coeff[1] * x1 +
                            coeff[2] * x2 - coeff[3] * y1 - coeff[4] * y2
                        filterState[stateIndex] = value
                        filterState[stateIndex + 1] = x1
                        filterState[stateIndex + 2] = out
                        filterState[stateIndex + 3] = y1
                        value = out
                    }
                }
                if (config.enhancementEnabled && exciterAmount > 0.001) {
                    // Exciter de agudos muy bajo y saturado suave:
                    // brillo sin siseo ni inventar detalle perdido.
                    exciterLowState[channel] += exciterAlpha *
                        (value - exciterLowState[channel])
                    val high = value - exciterLowState[channel]
                    val shaped = high / (1.0f + abs(high) * 2.5f)
                    value += shaped * exciterAmount.toFloat()
                }
                samples[index + channel] = value
            }

            if (channelCount >= 2) {
                var left = samples[index]
                var right = samples[index + 1]
                if (config.enhancementEnabled && abs(widthAmount) > 0.001) {
                    val mid = (left + right) * 0.5f
                    val side = (left - right) * 0.5f *
                        (1.0f + widthAmount.toFloat())
                    left = mid + side
                    right = mid - side
                }
                if (spatialAmount > 0.0f) {
                    // Propio: ensanchado mid/side + cross-feed
                    // retardado y pasa-bajos del canal contrario.
                    // Con cantidad 0 no se toca nada.
                    val mid = (left + right) * 0.5f
                    val side = (left - right) * 0.5f *
                        (1.0f + 0.45f * spatialAmount)
                    var wideL = mid + side
                    var wideR = mid - side
                    crossfeedLowL += crossfeedAlpha * (wideL - crossfeedLowL)
                    crossfeedLowR += crossfeedAlpha * (wideR - crossfeedLowR)
                    val delayedL = crossfeedDelayL[crossfeedIndex]
                    val delayedR = crossfeedDelayR[crossfeedIndex]
                    crossfeedDelayL[crossfeedIndex] = crossfeedLowL
                    crossfeedDelayR[crossfeedIndex] = crossfeedLowR
                    crossfeedIndex =
                        (crossfeedIndex + 1) % crossfeedDelayL.size
                    val feed = 0.18f * spatialAmount
                    wideL += delayedR * feed
                    wideR += delayedL * feed
                    // Compensa el nivel que suma el efecto.
                    val trim = 1.0f - 0.12f * spatialAmount
                    left = wideL * trim
                    right = wideR * trim
                }
                samples[index] = left * balanceLeft
                samples[index + 1] = right * balanceRight
            }

            var framePeak = 0.0f
            for (channel in 0 until channelCount) {
                val value = samples[index + channel] * masterGain
                samples[index + channel] = value
                val magnitude = abs(value)
                if (magnitude > framePeak) framePeak = magnitude
            }

            var dynamicsGain = 1.0f
            if (config.enhancementEnabled) {
                val envelopeAlpha = if (framePeak > compressorEnvelope) {
                    compressorAttack
                } else {
                    compressorRelease
                }
                compressorEnvelope +=
                    (framePeak - compressorEnvelope) * envelopeAlpha
                val desired = if (compressorEnvelope > threshold) {
                    (threshold / compressorEnvelope)
                        .pow(compressorExponent)
                } else {
                    1.0f
                }
                val gainAlpha = if (desired < compressorGain) {
                    compressorAttack
                } else {
                    compressorRelease
                }
                compressorGain += (desired - compressorGain) * gainAlpha
                dynamicsGain *= compressorGain
            }
            // Limitador de techo siempre que hay proceso: boosts
            // extremos no saturan la salida.
            val limitedPeak = framePeak * dynamicsGain
            val desiredLimiter = if (limitedPeak > CEILING) {
                CEILING / limitedPeak
            } else {
                1.0f
            }
            limiterGain = if (desiredLimiter < limiterGain) {
                desiredLimiter
            } else {
                limiterGain +
                    (desiredLimiter - limiterGain) * limiterRelease
            }
            dynamicsGain *= limiterGain

            for (channel in 0 until channelCount) {
                var value = samples[index + channel] * dynamicsGain
                if (abs(value) > 0.98f) {
                    val excess = abs(value) - 0.98f
                    value = sign(value) *
                        (0.98f + 0.02f * (excess / (excess + 0.02f)))
                }
                samples[index + channel] = value
            }
            index += channelCount
        }
    }
}
