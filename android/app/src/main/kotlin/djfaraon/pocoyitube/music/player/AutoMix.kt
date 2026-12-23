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
 * punto de entrada (cue) y punto de salida (outro) de cada canción,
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
 *  - Outro: último punto fuerte del final; si la canción se apaga
 *    antes de terminar, la mezcla arranca ahí y no sobre el fade
 *    ya muerto de la grabación.
 *
 * Todo corre en IO, de uno en uno, con caché en memoria y en
 * SharedPreferences por canción. Si algo falla (formato que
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
    val confidence: Double,
    // Desvanecimiento real del outro (1.0.6+49): dónde la canción
    // empieza a apagarse (primer casi silencio sostenido o patrón
    // de fade) y dónde ya quedó en silencio. 0 = no hay fade: la
    // canción termina fuerte y la mezcla va contra el final normal.
    val fadeStartMs: Long = 0L,
    val fadeEndMs: Long = 0L
) {
    val camelotLabel: String get() = "$camelot${if (major) "B" else "A"}"
}

object AutoMixAnalyzer {
    private const val PREFS = "automix_analysis_v2"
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
        if (parts.size != 9) return null
        val analysis = runCatching {
            AutoMixAnalysis(
                bpm = parts[0].toDouble(),
                camelot = parts[1].toInt(),
                major = parts[2] == "1",
                cueMs = parts[3].toLong(),
                outroMs = parts[4].toLong(),
                beatPhaseMs = parts[5].toLong(),
                confidence = parts[6].toDouble(),
                fadeStartMs = parts[7].toLong(),
                fadeEndMs = parts[8].toLong()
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
                        "${a.cueMs},${a.outroMs},${a.beatPhaseMs},${a.confidence}," +
                        "${a.fadeStartMs},${a.fadeEndMs}"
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
                    "outro ${result.outroMs}ms, fade " +
                    "${result.fadeStartMs}-${result.fadeEndMs}ms, conf " +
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
        val tail = if (durationMs > 110_000L) {
            decodeWindow(
                context, uri,
                startMs = durationMs - 45_000L,
                lengthMs = 45_000L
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
        val tailFrames = tail?.let { frames(it.samples) }
        val (fadeStartMs, fadeEndMs) = if (tailFrames != null) {
            fadePoint(tailFrames, durationMs - 45_000L, durationMs)
        } else {
            0L to 0L
        }
        val outroMs = when {
            fadeEndMs > 0L -> fadeEndMs
            tailFrames != null ->
                outroPoint(tailFrames, durationMs - 45_000L, durationMs)
            else -> 0L
        }
        return AutoMixAnalysis(
            bpm = bpm,
            camelot = camelot,
            major = major,
            cueMs = cueMs,
            outroMs = outroMs,
            beatPhaseMs = phaseMs,
            confidence = confidence,
            fadeStartMs = fadeStartMs,
            fadeEndMs = fadeEndMs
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
                // la octava equivocada sin prohibir canciones lentas.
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


    /**
     * Desvanecimiento real del outro: el primer casi silencio
     * sostenido del que la canción ya no se recupera, o el patrón de
     * fade (energía cayendo de forma sostenida hasta el final).
     * Devuelve (inicio del fade, fin en silencio) en ms absolutos,
     * o (0,0) si la canción termina fuerte. Un silencio de breakdown
     * con regreso fuerte NO cuenta: después del punto la energía
     * no puede volver a subir de verdad.
     */
    private fun fadePoint(
        frames: Frames,
        windowStartMs: Long,
        durationMs: Long
    ): Pair<Long, Long> {
        val energy = frames.energy
        if (energy.size < 100 || durationMs <= 0) return 0L to 0L
        val p90 = percentile(energy, 0.90)
        if (p90 <= 0.0) return 0L to 0L
        val frameMs = HOP * 1000.0 / TARGET_RATE
        // Suavizado ~0.5 s: el fade es una tendencia, no un bache
        // entre golpes.
        val smooth = DoubleArray(energy.size)
        val half = 5
        val prefix = DoubleArray(energy.size + 1)
        for (i in energy.indices) prefix[i + 1] = prefix[i] + energy[i]
        for (i in energy.indices) {
            val from = max(0, i - half)
            val to = min(energy.size - 1, i + half)
            smooth[i] = (prefix[to + 1] - prefix[from]) / (to - from + 1)
        }
        fun msAt(frame: Int): Long =
            windowStartMs + (frame * frameMs).toLong()
        val silenceThresh = max(p90 * 0.10, 0.0035)
        val sustain = max(1, (1_500 / frameMs).toInt())

        // 1) Primer casi silencio sostenido sin recuperación.
        var silenceFrame = -1
        for (f in 0 until energy.size - sustain) {
            var quiet = true
            for (j in f until f + sustain) {
                if (smooth[j] >= silenceThresh) {
                    quiet = false
                    break
                }
            }
            if (!quiet) continue
            // Sin regreso: nada fuerte después de este punto.
            var recovers = false
            for (j in f until energy.size) {
                if (smooth[j] >= p90 * 0.35) {
                    recovers = true
                    break
                }
            }
            if (!recovers) {
                silenceFrame = f
                break
            }
        }

        // 2) Patrón de fade aunque no llegue a silencio total: el
        // final suena bajo y la energía viene cayendo.
        val tailAvg = smooth.takeLast(sustain).average()
        val endsLow = tailAvg < p90 * 0.35
        val endFrame = if (silenceFrame >= 0) silenceFrame else energy.size - 1
        if (silenceFrame < 0 && !endsLow) return 0L to 0L

        // Inicio del fade: caminar hacia atrás desde el silencio /
        // final mientras la energía siga por debajo del nivel
        // fuerte; el borde es donde la canción aún sonaba normal.
        var startFrame = endFrame
        while (startFrame > 0 && smooth[startFrame - 1] < p90 * 0.60) {
            startFrame--
        }
        val fadeStartMs = msAt(startFrame)
        val fadeEndMs = if (silenceFrame >= 0) {
            msAt(silenceFrame)
        } else {
            durationMs
        }
        val fadeLengthMs = fadeEndMs - fadeStartMs
        val silenceTailMs = durationMs - fadeEndMs
        // Corte seco a silencio (padding): fade cortísimo pero
        // cola muerta larga; vale como punto de silencio.
        val abruptSilence = silenceFrame >= 0 && silenceTailMs >= 3_000L
        if (fadeLengthMs < 2_500L && !abruptSilence) return 0L to 0L
        // Tendencia real: el principio del fade suena más que el
        // final (si no, era una parte suave, no un fade).
        if (!abruptSilence) {
            val third = max(1, (endFrame - startFrame) / 3)
            val headAvg = smooth.slice(startFrame until startFrame + third)
                .average()
            val endAvg = smooth.slice(max(startFrame, endFrame - third) until endFrame + 1)
                .average()
            if (headAvg < endAvg * 1.6) return 0L to 0L
        }
        return fadeStartMs to min(durationMs, fadeEndMs)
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
        // Solo vale si la canción se apaga de verdad antes del final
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

    /**
     * Curvas del creador de transiciones (tipo Spotify Mix):
     * smooth equal-power, linear con bache al centro, overlap con
     * ambas a pleno, melt difusa, early/late y slam corte seco.
     * Espejo exacto de transitionGains en Dart (el gráfico).
     */
    fun gains(curve: String, t: Double): Pair<Float, Float> {
        val x = t.coerceIn(0.0, 1.0)
        return when (curve) {
            "linear" -> (1.0 - x).toFloat() to x.toFloat()
            "overlap" -> {
                val out = if (x < 0.8) 1.0
                    else cos((x - 0.8) / 0.2 * PI / 2.0)
                val inn = if (x > 0.2) 1.0
                    else sin(x / 0.2 * PI / 2.0)
                out.toFloat() to inn.toFloat()
            }
            "slam" -> if (x < 0.5) 1f to 0f else 0f to 1f
            "melt" -> Math.pow(1.0 - x, 1.6).toFloat() to
                Math.pow(x, 1.6).toFloat()
            "early" -> cos(min(1.0, x * 1.6) * PI / 2.0).toFloat() to
                sin(max(0.0, (x - 0.35) / 0.65) * PI / 2.0).toFloat()
            "late" -> cos(max(0.0, (x - 0.35) / 0.65) * PI / 2.0).toFloat() to
                sin(min(1.0, x * 1.6) * PI / 2.0).toFloat()
            else -> outGain(x) to inGain(x)
        }
    }
}

/**
 * Planificador DJ profesional (+131), inspirado en mezcla por
 * frases/downbeats, Camelot y half/double-time de la literatura
 * MIR/DJ: no mezcla en cualquier beat, mezcla en frase; no fuerza
 * tempo si la relación es mitad/doble; duración en compases según
 * compatibilidad. Puro y sin audio: si no hay confianza, no toca.
 */
object AutoMixPlanner {
    /** Ratio entrante->saliente con half/double-time, tope ±8%. */
    fun tempoRatio(currentBpm: Double, nextBpm: Double): Double {
        if (currentBpm <= 0 || nextBpm <= 0) return 1.0
        val candidates = listOf(
            currentBpm / nextBpm,
            currentBpm / (nextBpm * 2.0),
            currentBpm / (nextBpm / 2.0)
        )
        val best = candidates.minByOrNull { kotlin.math.abs(it - 1.0) } ?: 1.0
        return best.coerceIn(0.92, 1.08)
    }

    /** Diferencia efectiva de BPM tras half/double (0..1). */
    fun bpmDiff(currentBpm: Double, nextBpm: Double): Double {
        if (currentBpm <= 0 || nextBpm <= 0) return 0.1
        val folded = listOf(nextBpm, nextBpm * 2.0, nextBpm / 2.0)
            .minByOrNull { kotlin.math.abs(it - currentBpm) } ?: nextBpm
        return kotlin.math.abs(currentBpm - folded) /
            max(currentBpm, folded)
    }

    /**
     * Duración en compases: compatible = 8 compases (32 beats),
     * media = 4 compases, choque/lejos = 2 compases. Acotada
     * 4-16 s para no comerse la canción en BPM lentos.
     */
    fun fadeMs(current: AutoMixAnalysis, next: AutoMixAnalysis, harmonic: Boolean): Long {
        val distance = if (harmonic) {
            AutoMixAnalyzer.camelotDistance(current, next)
        } else 1
        val diff = bpmDiff(current.bpm, next.bpm)
        val beats = when {
            distance > 2 || diff > 0.12 -> 8.0
            distance <= 1 && diff <= 0.04 -> 32.0
            distance <= 1 && diff <= 0.08 -> 16.0
            else -> 12.0
        }
        if (current.bpm <= 0) return 8_000L
        return (beats * 60_000.0 / current.bpm).toLong()
            .coerceIn(4_000L, 16_000L)
    }

    /**
     * Alinea el inicio a frase de 8 compases (32 beats) sobre la
     * rejilla de la saliente, moviéndolo solo hacia atrás y como
     * máximo una frase; nunca lo deja antes de [earliestMs].
     */
    fun phraseAlign(
        desiredMs: Long,
        analysis: AutoMixAnalysis?,
        earliestMs: Long
    ): Long {
        if (analysis == null || analysis.bpm <= 0 ||
            analysis.confidence <= 0.15
        ) return desiredMs
        val phraseMs = (32.0 * 60_000.0 / analysis.bpm).toLong()
        if (phraseMs <= 0) return desiredMs
        val phase = ((analysis.beatPhaseMs % phraseMs) + phraseMs) % phraseMs
        val k = (desiredMs - phase) / phraseMs
        val aligned = phase + k * phraseMs
        return if (aligned >= earliestMs &&
            desiredMs - aligned <= phraseMs
        ) aligned else desiredMs
    }
}
