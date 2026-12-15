package djfaraon.pocoyitube.music.player

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import djfaraon.pocoyitube.music.data.ytdlp.streamClientHeaders
import djfaraon.pocoyitube.music.util.AppLog
import java.nio.ByteOrder
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Análisis musical para AutoMix (1.0.6): BPM, tonalidad (Camelot),
 * punto de entrada (cue) y punto de salida (outro) de cada rola,
 * calculado EN el teléfono decodificando con MediaCodec dos
 * ventanas cortas (inicio y final). Sin API en la nube, sin cuenta.
 *
 * Método, el clásico de DJ software:
 *  - Envolvente de onsets (flujo espectral simplificado: energía +
 *    cambio de croma) y autocorrelación para el BPM, con corrección
 *    de octava (doble/mitad) ponderando 70-160 BPM.
 *  - Cromagrama (FFT 2048 a ~11 kHz, clases de altura 50-2000 Hz)
 *    y perfiles de Krumhansl-Schmuckler para la tonalidad, mapeada
 *    a la rueda Camelot para decidir compatibilidad armónica.
 *  - Cue: primer punto donde la energía se sostiene (salta intros
 *    de silencio/ruido), alineado a la rejilla de beats.
 *  - Outro: último punto fuerte del final; si la rola se apaga
 *    antes de terminar, la mezcla arranca ahí y no sobre el fade
 *    ya muerto de la grabación.
 *
 * Todo corre en IO, de uno en uno, con caché en memoria y en
 * SharedPreferences por rola. Si algo falla (formato que
 * MediaExtractor no abre, red lenta), devuelve null y AutoMix cae
 * a fundido equal-power sin beatmatch: nunca bloquea la música.
 */
data class AutoMixAnalysis(
    val bpm: Double,
    val camelot: Int, // 1-12
    val major: Boolean,
    val cueMs: Long,
    val outroMs: Long, // 0 = usar el final real
    val beatPhaseMs: Long,
    val confidence: Double
) {
    val camelotLabel: String get() = "$camelot${if (major) "B" else "A"}"
}

object AutoMixAnalyzer {
    private const val PREFS = "automix_analysis_v1"
    private const val TARGET_RATE = 11025
    private const val FFT_SIZE = 2048
    private const val HOP = 512 // ~46 ms a 11025 Hz
    private val cache = ConcurrentHashMap<String, AutoMixAnalysis>()
    private val decodeLock = Any()

    fun cached(key: String): AutoMixAnalysis? = cache[key]

    fun loadPersisted(context: Context, key: String): AutoMixAnalysis? {
        cache[key]?.let { return it }
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(key, null) ?: return null
        val parts = raw.split(",")
        if (parts.size != 7) return null
        val analysis = runCatching {
            AutoMixAnalysis(
                bpm = parts[0].toDouble(),
                camelot = parts[1].toInt(),
                major = parts[2] == "1",
                cueMs = parts[3].toLong(),
                outroMs = parts[4].toLong(),
                beatPhaseMs = parts[5].toLong(),
                confidence = parts[6].toDouble()
            )
        }.getOrNull() ?: return null
        cache[key] = analysis
        return analysis
    }

    private fun persist(context: Context, key: String, a: AutoMixAnalysis) {
        cache[key] = a
        runCatching {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString(
                    key,
                    "${a.bpm},${a.camelot},${if (a.major) 1 else 0}," +
                        "${a.cueMs},${a.outroMs},${a.beatPhaseMs},${a.confidence}"
                )
                .apply()
        }
    }

    /**
     * Analiza [uri] (stream http con headers del cliente que creó la
     * URL, o archivo local content/file). Bloqueante: llamar en IO.
     */
    fun analyze(context: Context, key: String, uri: String, title: String): AutoMixAnalysis? {
        loadPersisted(context, key)?.let { return it }
        synchronized(decodeLock) {
            loadPersisted(context, key)?.let { return it }
            val startedAt = System.currentTimeMillis()
            val result = runCatching { analyzeLocked(context, uri) }
                .onFailure {
                    AppLog.logAction(
                        context,
                        "automix: análisis FALLO ($title): ${it.message}"
                    )
                }
                .getOrNull() ?: return null
            persist(context, key, result)
            AppLog.logAction(
                context,
                "automix: $title = ${result.bpm.toInt()} BPM, " +
                    "${result.camelotLabel}, cue ${result.cueMs}ms, " +
                    "outro ${result.outroMs}ms, conf " +
                    "${(result.confidence * 100).toInt()}% en " +
                    "${System.currentTimeMillis() - startedAt}ms"
            )
            return result
        }
    }

    private fun analyzeLocked(context: Context, uri: String): AutoMixAnalysis? {
        val head = decodeWindow(context, uri, startMs = 0L, lengthMs = 55_000L)
            ?: return null
        if (head.samples.size < TARGET_RATE * 8) return null
        val durationMs = head.durationMs
        val tail = if (durationMs > 100_000L) {
            decodeWindow(
                context, uri,
                startMs = durationMs - 35_000L,
                lengthMs = 35_000L
            )
        } else {
            null
        }

        val headFrames = frames(head.samples)
        // BPM y tonalidad sobre la zona con música (saltar 3 s).
        val fromFrame = min(headFrames.energy.size / 4, (3_000L * TARGET_RATE / 1000 / HOP).toInt())
        val onset = onsetEnvelope(headFrames, fromFrame)
        val (bpm, confidence, phaseFrames) = estimateBpm(onset)
        val (camelot, major) = estimateKey(headFrames, fromFrame)
        val beatMs = if (bpm > 0) (60_000.0 / bpm).toLong() else 500L
        val phaseMs = (phaseFrames * HOP * 1000L / TARGET_RATE) % max(1L, beatMs)

        val cueMs = cuePoint(headFrames, beatMs, phaseMs)
        val outroMs = if (tail != null) {
            outroPoint(frames(tail.samples), durationMs - 35_000L, durationMs)
        } else {
            0L
        }
        return AutoMixAnalysis(
            bpm = bpm,
            camelot = camelot,
            major = major,
            cueMs = cueMs,
            outroMs = outroMs,
            beatPhaseMs = phaseMs,
            confidence = confidence
        )
    }

    // ---------- Decodificación ----------

    private class Decoded(val samples: FloatArray, val durationMs: Long)

    private fun decodeWindow(
        context: Context,
        uri: String,
        startMs: Long,
        lengthMs: Long
    ): Decoded? {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            if (uri.startsWith("http")) {
                extractor.setDataSource(uri, streamClientHeaders(uri))
            } else {
                extractor.setDataSource(context, Uri.parse(uri), null)
            }
            var trackIndex = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    trackIndex = i
                    format = f
                    break
                }
            }
            if (trackIndex < 0 || format == null) return null
            extractor.selectTrack(trackIndex)
            val mime = format.getString(MediaFormat.KEY_MIME) ?: return null
            val sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            val channels = if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            } else {
                2
            }
            val durationMs = if (format.containsKey(MediaFormat.KEY_DURATION)) {
                format.getLong(MediaFormat.KEY_DURATION) / 1000L
            } else {
                0L
            }
            if (startMs > 0) {
                extractor.seekTo(startMs * 1000L, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
            }
            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(format, null, null, 0)
            codec.start()

            val decimate = max(1, sampleRate / TARGET_RATE)
            val out = ArrayList<Float>(TARGET_RATE * 60)
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var decodedMs = 0L
            val deadline = System.currentTimeMillis() + 30_000L
            while (!outputDone && decodedMs < lengthMs &&
                System.currentTimeMillis() < deadline
            ) {
                if (!inputDone) {
                    val inIndex = codec.dequeueInputBuffer(10_000L)
                    if (inIndex >= 0) {
                        val buffer = codec.getInputBuffer(inIndex)
                        val size = if (buffer != null) {
                            extractor.readSampleData(buffer, 0)
                        } else {
                            -1
                        }
                        if (size < 0) {
                            codec.queueInputBuffer(
                                inIndex, 0, 0, 0L,
                                MediaCodec.BUFFER_FLAG_END_OF_STREAM
                            )
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(
                                inIndex, 0, size,
                                extractor.sampleTime, 0
                            )
                            extractor.advance()
                        }
                    }
                }
                val outIndex = codec.dequeueOutputBuffer(info, 10_000L)
                if (outIndex >= 0) {
                    val buffer = codec.getOutputBuffer(outIndex)
                    if (buffer != null && info.size > 0) {
                        buffer.position(info.offset)
                        buffer.limit(info.offset + info.size)
                        buffer.order(ByteOrder.nativeOrder())
                        val shorts = buffer.asShortBuffer()
                        val frameCount = shorts.remaining() / max(1, channels)
                        var i = 0
                        while (i < frameCount) {
                            if (i % decimate == 0) {
                                var sum = 0f
                                for (c in 0 until channels) {
                                    sum += shorts.get(i * channels + c) / 32768f
                                }
                                out.add(sum / max(1, channels))
                            }
                            i++
                        }
                        decodedMs += frameCount * 1000L / max(1, sampleRate)
                    }
                    codec.releaseOutputBuffer(outIndex, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                        outputDone = true
                    }
                }
            }
            if (out.isEmpty()) return null
            return Decoded(out.toFloatArray(), durationMs)
        } finally {
            runCatching { codec?.stop() }
            runCatching { codec?.release() }
            runCatching { extractor.release() }
        }
    }

    // ---------- Análisis ----------

    private class Frames(
        val energy: DoubleArray,
        val chroma: Array<DoubleArray> // por frame, 12 clases
    )

    private fun frames(samples: FloatArray): Frames {
        val count = max(0, (samples.size - FFT_SIZE) / HOP)
        val energy = DoubleArray(count)
        val chroma = Array(count) { DoubleArray(12) }
        val re = DoubleArray(FFT_SIZE)
        val im = DoubleArray(FFT_SIZE)
        val window = DoubleArray(FFT_SIZE) {
            0.5 - 0.5 * cos(2.0 * PI * it / (FFT_SIZE - 1))
        }
        for (f in 0 until count) {
            val base = f * HOP
            var sumSq = 0.0
            for (i in 0 until FFT_SIZE) {
                val s = samples[base + i].toDouble()
                sumSq += s * s
                re[i] = s * window[i]
                im[i] = 0.0
            }
            energy[f] = sqrt(sumSq / FFT_SIZE)
            fft(re, im)
            val chromaFrame = chroma[f]
            // Bins de 50 a 2000 Hz -> clase de altura.
            val minBin = max(1, (50.0 * FFT_SIZE / TARGET_RATE).toInt())
            val maxBin = min(FFT_SIZE / 2 - 1, (2000.0 * FFT_SIZE / TARGET_RATE).toInt())
            for (bin in minBin..maxBin) {
                val mag = sqrt(re[bin] * re[bin] + im[bin] * im[bin])
                if (mag <= 0.0) continue
                val freq = bin.toDouble() * TARGET_RATE / FFT_SIZE
                val midi = 69.0 + 12.0 * (log10(freq / 440.0) / log10(2.0))
                val pc = ((midi.toInt() % 12) + 12) % 12
                chromaFrame[pc] += mag
            }
        }
        return Frames(energy, chroma)
    }

    private fun onsetEnvelope(frames: Frames, fromFrame: Int): DoubleArray {
        val n = max(0, frames.energy.size - fromFrame)
        val onset = DoubleArray(n)
        var prevLog = 0.0
        var prevChroma: DoubleArray? = null
        for (i in 0 until n) {
            val f = fromFrame + i
            val logE = log10(frames.energy[f] + 1e-6)
            var flux = max(0.0, logE - prevLog)
            val chroma = frames.chroma[f]
            val prev = prevChroma
            if (prev != null) {
                var diff = 0.0
                for (pc in 0 until 12) diff += max(0.0, chroma[pc] - prev[pc])
                flux += diff * 0.002
            }
            onset[i] = flux
            prevLog = logE
            prevChroma = chroma
        }
        // Media móvil corta: suaviza el jitter sin borrar el beat.
        val smooth = DoubleArray(n)
        for (i in 0 until n) {
            var sum = 0.0
            var c = 0
            for (j in max(0, i - 1)..min(n - 1, i + 1)) {
                sum += onset[j]
                c++
            }
            smooth[i] = sum / max(1, c)
        }
        return smooth
    }

    /** BPM por autocorrelación + fase del beat. */
    private fun estimateBpm(onset: DoubleArray): Triple<Double, Double, Int> {
        if (onset.size < 100) return Triple(0.0, 0.0, 0)
        val mean = onset.average()
        val centered = DoubleArray(onset.size) { onset[it] - mean }
        val zeroLag = centered.sumOf { it * it }
        if (zeroLag <= 0.0) return Triple(0.0, 0.0, 0)
        val framesPerSecond = TARGET_RATE.toDouble() / HOP
        var bestBpm = 0.0
        var bestScore = -1.0
        var bpm = 55.0
        while (bpm <= 185.0) {
            val lag = (framesPerSecond * 60.0 / bpm).toInt()
            if (lag in 4 until centered.size / 2) {
                var corr = 0.0
                for (i in 0 until centered.size - lag) {
                    corr += centered[i] * centered[i + lag]
                }
                corr /= zeroLag
                // Preferencia suave por el rango DJ habitual: mata
                // la octava equivocada sin prohibir rolas lentas.
                val weight = when {
                    bpm in 70.0..160.0 -> 1.0
                    bpm < 70.0 -> 0.82
                    else -> 0.78
                }
                val score = corr * weight
                if (score > bestScore) {
                    bestScore = score
                    bestBpm = bpm
                }
            }
            bpm += 0.5
        }
        if (bestBpm <= 0.0) return Triple(0.0, 0.0, 0)
        // Fase: plegar el onset en un beat y buscar el pico.
        val period = max(1, (framesPerSecond * 60.0 / bestBpm).toInt())
        val folded = DoubleArray(period)
        for (i in onset.indices) folded[i % period] += onset[i]
        var phase = 0
        for (i in folded.indices) if (folded[i] > folded[phase]) phase = i
        return Triple(bestBpm, min(1.0, max(0.0, bestScore)), phase)
    }

    private val majorProfile = doubleArrayOf(
        6.35, 2.23, 3.48, 2.33, 4.38, 4.09,
        2.52, 5.19, 2.39, 3.66, 2.29, 2.88
    )
    private val minorProfile = doubleArrayOf(
        6.33, 2.68, 3.52, 5.38, 2.60, 3.53,
        2.54, 4.75, 3.98, 2.69, 3.34, 3.17
    )
    // Clase de altura (C=0) -> número Camelot mayor / menor.
    private val camelotMajor = intArrayOf(8, 3, 10, 5, 12, 7, 2, 9, 4, 11, 6, 1)
    private val camelotMinor = intArrayOf(5, 12, 7, 2, 9, 4, 11, 6, 1, 8, 3, 10)

    private fun estimateKey(frames: Frames, fromFrame: Int): Pair<Int, Boolean> {
        val total = DoubleArray(12)
        for (f in fromFrame until frames.chroma.size) {
            for (pc in 0 until 12) total[pc] += frames.chroma[f][pc]
        }
        var bestScore = Double.NEGATIVE_INFINITY
        var bestPc = 0
        var bestMajor = true
        for (pc in 0 until 12) {
            for (major in booleanArrayOf(true, false)) {
                val profile = if (major) majorProfile else minorProfile
                var score = 0.0
                for (i in 0 until 12) {
                    score += total[(pc + i) % 12] * profile[i]
                }
                if (score > bestScore) {
                    bestScore = score
                    bestPc = pc
                    bestMajor = major
                }
            }
        }
        val camelot = if (bestMajor) camelotMajor[bestPc] else camelotMinor[bestPc]
        return camelot to bestMajor
    }

    /** Distancia Camelot: 0 misma, 1 vecina/relativa, >2 choque. */
    fun camelotDistance(a: AutoMixAnalysis, b: AutoMixAnalysis): Int {
        if (a.camelot == b.camelot) return if (a.major == b.major) 0 else 1
        val diff = abs(a.camelot - b.camelot)
        val ring = min(diff, 12 - diff)
        return if (a.major == b.major) ring else ring + 1
    }

    private fun percentile(values: DoubleArray, p: Double): Double {
        if (values.isEmpty()) return 0.0
        val sorted = values.sortedArray()
        val index = min(sorted.size - 1, max(0, (p * sorted.size).toInt()))
        return sorted[index]
    }

    private fun cuePoint(frames: Frames, beatMs: Long, phaseMs: Long): Long {
        val p90 = percentile(frames.energy, 0.90)
        if (p90 <= 0.0) return 0L
        val sustainFrames = max(1, (1000 * TARGET_RATE / 1000 / HOP))
        var cueFrame = 0
        for (f in frames.energy.indices) {
            var ok = true
            for (j in f until min(frames.energy.size, f + sustainFrames)) {
                if (frames.energy[j] < p90 * 0.30) {
                    ok = false
                    break
                }
            }
            if (ok && frames.energy[f] >= p90 * 0.35) {
                cueFrame = f
                break
            }
        }
        var cueMs = cueFrame.toLong() * HOP * 1000L / TARGET_RATE
        // No saltarse media intro: máximo 16 s de cue.
        cueMs = min(cueMs, 16_000L)
        // Alinear a la rejilla de beats (frase) si hay BPM fiable.
        if (beatMs > 0 && cueMs > 0) {
            val beats = max(0L, (cueMs - phaseMs) / beatMs)
            cueMs = phaseMs + beats * beatMs
        }
        return max(0L, cueMs)
    }

    private fun outroPoint(
        frames: Frames,
        windowStartMs: Long,
        durationMs: Long
    ): Long {
        val p90 = percentile(frames.energy, 0.90)
        if (p90 <= 0.0 || durationMs <= 0) return 0L
        var lastStrong = -1
        for (f in frames.energy.indices) {
            if (frames.energy[f] >= p90 * 0.45) lastStrong = f
        }
        if (lastStrong < 0) return 0L
        val lastStrongMs = windowStartMs +
            lastStrong.toLong() * HOP * 1000L / TARGET_RATE
        // Solo vale si la rola se apaga de verdad antes del final
        // (al menos 4 s de cola muerta); si no, final normal.
        return if (durationMs - lastStrongMs >= 4_000L) {
            min(durationMs, lastStrongMs + 2_000L)
        } else {
            0L
        }
    }

    /** FFT iterativa radix-2 in situ. */
    private fun fft(re: DoubleArray, im: DoubleArray) {
        val n = re.size
        var j = 0
        for (i in 1 until n) {
            var bit = n shr 1
            while (j and bit != 0) {
                j = j xor bit
                bit = bit shr 1
            }
            j = j or bit
            if (i < j) {
                var tmp = re[i]; re[i] = re[j]; re[j] = tmp
                tmp = im[i]; im[i] = im[j]; im[j] = tmp
            }
        }
        var len = 2
        while (len <= n) {
            val ang = -2.0 * PI / len
            val wRe = cos(ang)
            val wIm = sin(ang)
            var i = 0
            while (i < n) {
                var curRe = 1.0
                var curIm = 0.0
                for (k in 0 until len / 2) {
                    val uRe = re[i + k]
                    val uIm = im[i + k]
                    val vRe = re[i + k + len / 2] * curRe - im[i + k + len / 2] * curIm
                    val vIm = re[i + k + len / 2] * curIm + im[i + k + len / 2] * curRe
                    re[i + k] = uRe + vRe
                    im[i + k] = uIm + vIm
                    re[i + k + len / 2] = uRe - vRe
                    im[i + k + len / 2] = uIm - vIm
                    val nextRe = curRe * wRe - curIm * wIm
                    curIm = curRe * wIm + curIm * wRe
                    curRe = nextRe
                }
                i += len
            }
            len = len shl 1
        }
    }
}

/** Curva equal-power: la suma de potencias se mantiene constante. */
object AutoMixCurves {
    fun outGain(t: Double): Float = cos(t.coerceIn(0.0, 1.0) * PI / 2.0).toFloat()
    fun inGain(t: Double): Float = sin(t.coerceIn(0.0, 1.0) * PI / 2.0).toFloat()
}
