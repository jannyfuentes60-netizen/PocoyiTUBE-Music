package djfaraon.pocoyitube.music.player

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.net.Uri
import djfaraon.pocoyitube.music.data.ytdlp.streamClientHeaders
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.security.MessageDigest
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt
import org.apache.commons.compress.archivers.tar.TarArchiveInputStream
import org.apache.commons.compress.compressors.bzip2.BZip2CompressorInputStream

/**
 * Karaoke de verdad (1.0.8+76): separación de pistas con IA en el
 * teléfono, sin servidor. Modelo Spleeter 2-stems int8 de Deezer
 * (MIT) en el empaque de sherpa-onnx: dos redes (voz y
 * acompañamiento) de 26 MB cada una que se descargan UNA vez al
 * activar el karaoke y quedan en el teléfono. La separación DSP
 * centro/lados de la +74/+75 no separaba de verdad (la voz seguía
 * ahí); esto sí estima las dos pistas como Spleeter.
 *
 * Camino: se baja/copia la rola actual, ffmpeg (el que ya trae la
 * app) la decodifica a PCM 44.1 kHz estéreo y el modelo la separa
 * por pedazos de 512 frames STFT (~11.9 s) con progreso visible,
 * sin cargar la rola entera en RAM. Quedan dos pistas crudas
 * (voz.accomp) en caché y el control de voz mezcla
 * acompañamiento + nivel * voz en un WAV que el reproductor toca
 * en el mismo lugar. Con la voz al 100% no se procesa nada y el
 * audio normal es exactamente el de la 1.0.7.
 *
 * Parámetros del modelo (sherpa-onnx, scripts/spleeter): STFT
 * n_fft 4096, hop 1024, ventana Hann, sin centrar, magnitud de los
 * primeros 1024 bins, entrada [2, 1, 512, 1024], máscaras de
 * razón m²/(m1²+m2²) sobre el espectro completo (bins >= 1024 en
 * cero, como hace sherpa).
 */
class KaraokeSeparator(private val context: Context) {

    data class Stems(val vocals: File, val accompaniment: File, val key: String)

    private val modelDir = File(context.filesDir, "karaoke-model")
    private val stemsDir = File(context.cacheDir, "karaoke-stems")

    fun trackKey(uri: String, videoId: String, title: String): String {
        val base = videoId.ifBlank { "$title|$uri" }
        val digest = MessageDigest.getInstance("SHA-1")
            .digest(base.toByteArray())
        return digest.joinToString("") { "%02x".format(it) }.take(16)
    }

    private fun stemsFor(key: String): Stems {
        val dir = File(stemsDir, key)
        return Stems(
            File(dir, "vocals.pcm"),
            File(dir, "accompaniment.pcm"),
            key
        )
    }

    fun cachedStems(key: String): Stems? {
        val stems = stemsFor(key)
        return stems.takeIf {
            it.vocals.length() > 100_000 && it.accompaniment.length() > 100_000
        }
    }

    /**
     * Separa la rola de [uri] (o devuelve las pistas ya separadas).
     * [onProgress] recibe (fase, porcentaje 0..100) para la hoja.
     */
    fun separate(
        uri: String,
        key: String,
        onProgress: (String, Int) -> Unit
    ): Stems {
        cachedStems(key)?.let {
            onProgress("listo", 100)
            return it
        }
        ensureModel(onProgress)
        val stems = stemsFor(key)
        stems.vocals.parentFile?.mkdirs()
        val work = File(stemsDir, "$key-work").apply { mkdirs() }
        try {
            onProgress("descargando", 32)
            val source = fetchSource(uri, File(work, "source.bin"))
            onProgress("decodificando", 42)
            val pcm = decodeToPcm(source, File(work, "mix.f32"))
            onProgress("separando", 45)
            runModel(pcm, stems) { done, total ->
                val pct = 45 + (50f * done / total.coerceAtLeast(1)).toInt()
                onProgress("separando", pct.coerceAtMost(95))
            }
            onProgress("listo", 100)
            return stems
        } finally {
            work.deleteRecursively()
        }
    }

    /** Mezcla acompañamiento + nivel*voz en un WAV tocable. */
    fun mix(stems: Stems, vocalLevel: Float): File {
        val out = File(stems.vocals.parentFile, "mix.wav")
        val tmp = File(stems.vocals.parentFile, "mix.tmp.wav")
        val level = vocalLevel.coerceIn(0f, 1f)
        FileInputStream(stems.vocals).buffered().use { vocalsIn ->
            FileInputStream(stems.accompaniment).buffered().use { accompIn ->
                BufferedOutputStream(FileOutputStream(tmp)).use { output ->
                    val dataBytes = minOf(
                        stems.vocals.length(),
                        stems.accompaniment.length()
                    )
                    writeWavHeader(output, dataBytes)
                    val vBuf = ByteArray(64 * 1024)
                    val aBuf = ByteArray(64 * 1024)
                    val oBuf = ByteArray(64 * 1024)
                    var remaining = dataBytes
                    while (remaining > 0) {
                        val want = minOf(remaining, vBuf.size.toLong()).toInt()
                        val vRead = readFully(vocalsIn, vBuf, want)
                        val aRead = readFully(accompIn, aBuf, want)
                        val n = minOf(vRead, aRead)
                        if (n <= 0) break
                        var i = 0
                        while (i + 1 < n) {
                            val v = (vBuf[i].toInt() and 0xFF) or
                                (vBuf[i + 1].toInt() shl 8)
                            val a = (aBuf[i].toInt() and 0xFF) or
                                (aBuf[i + 1].toInt() shl 8)
                            val mixed = (a + level * v)
                                .coerceIn(-32768f, 32767f).toInt()
                            oBuf[i] = (mixed and 0xFF).toByte()
                            oBuf[i + 1] = ((mixed shr 8) and 0xFF).toByte()
                            i += 2
                        }
                        output.write(oBuf, 0, n)
                        remaining -= n
                    }
                }
            }
        }
        if (out.exists()) out.delete()
        tmp.renameTo(out)
        return out
    }

    private fun readFully(
        input: java.io.InputStream,
        buffer: ByteArray,
        want: Int
    ): Int {
        var total = 0
        while (total < want) {
            val read = input.read(buffer, total, want - total)
            if (read < 0) break
            total += read
        }
        return total
    }

    private fun writeWavHeader(output: BufferedOutputStream, dataBytes: Long) {
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        header.put("RIFF".toByteArray())
        header.putInt((36 + dataBytes).toInt())
        header.put("WAVE".toByteArray())
        header.put("fmt ".toByteArray())
        header.putInt(16)
        header.putShort(1) // PCM
        header.putShort(2) // estéreo
        header.putInt(SAMPLE_RATE)
        header.putInt(SAMPLE_RATE * 4)
        header.putShort(4)
        header.putShort(16)
        header.put("data".toByteArray())
        header.putInt(dataBytes.toInt())
        output.write(header.array())
    }

    // ---- Modelo: descarga única ----

    private fun ensureModel(onProgress: (String, Int) -> Unit) {
        val vocals = File(modelDir, "vocals.int8.onnx")
        val accompaniment = File(modelDir, "accompaniment.int8.onnx")
        if (vocals.length() > 20_000_000 && accompaniment.length() > 20_000_000) {
            return
        }
        modelDir.mkdirs()
        onProgress("modelo", 2)
        val tarFile = File(modelDir, "spleeter.tar.bz2")
        downloadFile(MODEL_URL, tarFile) { done, total ->
            if (total > 0) {
                onProgress("modelo", (2 + 26f * done / total).toInt())
            }
        }
        onProgress("modelo", 29)
        TarArchiveInputStream(
            BZip2CompressorInputStream(
                BufferedInputStream(FileInputStream(tarFile))
            )
        ).use { tar ->
            var entry = tar.nextEntry
            while (entry != null) {
                val name = entry.name.substringAfterLast('/')
                if (name == "vocals.int8.onnx" ||
                    name == "accompaniment.int8.onnx"
                ) {
                    BufferedOutputStream(
                        FileOutputStream(File(modelDir, name))
                    ).use { out -> tar.copyTo(out) }
                }
                entry = tar.nextEntry
            }
        }
        tarFile.delete()
        check(
            vocals.length() > 20_000_000 &&
                accompaniment.length() > 20_000_000
        ) { "El modelo de karaoke no se descargó completo" }
        onProgress("modelo", 30)
    }

    private fun downloadFile(
        url: String,
        target: File,
        onBytes: (Long, Long) -> Unit
    ) {
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.instanceFollowRedirects = true
        connection.connectTimeout = 20_000
        connection.readTimeout = 60_000
        connection.setRequestProperty("User-Agent", "PocoyiTUBE Music")
        try {
            check(connection.responseCode in 200..299) {
                "Descarga del modelo: HTTP ${connection.responseCode}"
            }
            val total = connection.contentLengthLong
            var done = 0L
            BufferedInputStream(connection.inputStream).use { input ->
                BufferedOutputStream(FileOutputStream(target)).use { out ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        out.write(buffer, 0, read)
                        done += read
                        onBytes(done, total)
                    }
                }
            }
        } finally {
            connection.disconnect()
        }
    }

    // ---- Fuente de la rola ----

    private fun fetchSource(uri: String, target: File): File {
        when {
            uri.startsWith("http") -> downloadStreamRanges(uri, target)
            uri.startsWith("content://") -> {
                val input = context.contentResolver
                    .openInputStream(Uri.parse(uri))
                    ?: error("No se pudo abrir el archivo local")
                input.use { stream ->
                    BufferedOutputStream(FileOutputStream(target)).use {
                        stream.copyTo(it)
                    }
                }
            }
            uri.startsWith("file://") -> {
                val path = Uri.parse(uri).path ?: error("Ruta local inválida")
                File(path).inputStream().use { stream ->
                    BufferedOutputStream(FileOutputStream(target)).use {
                        stream.copyTo(it)
                    }
                }
            }
            else -> File(uri).inputStream().use { stream ->
                BufferedOutputStream(FileOutputStream(target)).use {
                    stream.copyTo(it)
                }
            }
        }
        check(target.length() > 10_000) { "La rola no se pudo bajar para separar" }
        return target
    }

    /** googlevideo estrangula la descarga completa: por rangos de 1 MB. */
    private fun downloadStreamRanges(url: String, target: File) {
        val headers = streamClientHeaders(url)
        BufferedOutputStream(FileOutputStream(target)).use { out ->
            var offset = 0L
            val chunk = 1024L * 1024L
            while (true) {
                val connection = URL(url).openConnection() as HttpURLConnection
                connection.instanceFollowRedirects = true
                connection.connectTimeout = 20_000
                connection.readTimeout = 60_000
                headers.forEach { (name, value) ->
                    connection.setRequestProperty(name, value)
                }
                connection.setRequestProperty(
                    "Range",
                    "bytes=$offset-${offset + chunk - 1}"
                )
                try {
                    val code = connection.responseCode
                    if (code == 416) break
                    check(code in 200..299) {
                        "Descarga de la rola: HTTP $code"
                    }
                    var readTotal = 0L
                    BufferedInputStream(connection.inputStream).use { input ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            out.write(buffer, 0, read)
                            readTotal += read
                        }
                    }
                    if (readTotal == 0L) break
                    offset += readTotal
                    if (code == 200 || readTotal < chunk) break
                } finally {
                    connection.disconnect()
                }
            }
        }
    }

    private fun decodeToPcm(source: File, target: File): File {
        val ffmpeg = findFfmpeg() ?: error("ffmpeg no localizado")
        val command = listOf(
            ffmpeg.absolutePath, "-y", "-v", "error",
            "-i", source.absolutePath,
            "-vn", "-ac", "2", "-ar", SAMPLE_RATE.toString(),
            "-f", "f32le", target.absolutePath
        )
        val process = ProcessBuilder(command)
            .redirectErrorStream(true)
            .start()
        val output = process.inputStream.bufferedReader().readText()
        val exit = process.waitFor()
        check(exit == 0 && target.length() > 100_000) {
            "ffmpeg no decodificó la rola: ${output.takeLast(300)}"
        }
        return target
    }

    private fun findFfmpeg(): File? {
        val candidates = mutableListOf<File>()
        context.applicationInfo.nativeLibraryDir?.let {
            candidates += File(it, "libffmpeg.so")
        }
        listOf(context.filesDir, context.cacheDir).forEach { root ->
            root.walkTopDown().maxDepth(4)
                .filter { it.isFile && (it.name == "ffmpeg" || it.name == "libffmpeg.so") }
                .forEach { candidates += it }
        }
        return candidates.firstOrNull { it.isFile && it.length() > 0 }
    }

    // ---- Inferencia por pedazos ----

    private fun runModel(
        pcmFile: File,
        stems: Stems,
        onChunk: (Int, Int) -> Unit
    ) {
        val totalSamples = (pcmFile.length() / 8).toInt() // f32 estéreo
        check(totalSamples > SAMPLE_RATE) { "La rola es demasiado corta" }
        val totalFrames = 1 + (totalSamples - FFT_SIZE) / HOP
        val totalChunks = (totalFrames + CHUNK_FRAMES - 1) / CHUNK_FRAMES

        val env = OrtEnvironment.getEnvironment()
        val options = OrtSession.SessionOptions().apply {
            setIntraOpNumThreads(4)
            setInterOpNumThreads(1)
        }
        val vocalsSession = env.createSession(
            File(modelDir, "vocals.int8.onnx").absolutePath, options
        )
        val accompanimentSession = env.createSession(
            File(modelDir, "accompaniment.int8.onnx").absolutePath, options
        )
        try {
            BufferedOutputStream(FileOutputStream(stems.vocals)).use { vOut ->
                BufferedOutputStream(
                    FileOutputStream(stems.accompaniment)
                ).use { aOut ->
                    separateChunks(
                        pcmFile, totalSamples, totalFrames, totalChunks,
                        vocalsSession, accompanimentSession, vOut, aOut,
                        onChunk
                    )
                }
            }
        } finally {
            vocalsSession.close()
            accompanimentSession.close()
        }
    }

    private fun separateChunks(
        pcmFile: File,
        totalSamples: Int,
        totalFrames: Int,
        totalChunks: Int,
        vocalsSession: OrtSession,
        accompanimentSession: OrtSession,
        vocalsOut: BufferedOutputStream,
        accompanimentOut: BufferedOutputStream,
        onChunk: (Int, Int) -> Unit
    ) {
        val window = FloatArray(FFT_SIZE) { i ->
            (0.5 - 0.5 * cos(2.0 * PI * i / FFT_SIZE)).toFloat()
        }
        // Espectro del pedazo: [canal][frame][bin] real/imag.
        val specReal = FloatArray(2 * CHUNK_FRAMES * BINS)
        val specImag = FloatArray(2 * CHUNK_FRAMES * BINS)
        val magnitude = FloatArray(2 * CHUNK_FRAMES * MODEL_BINS)
        val fftReal = FloatArray(FFT_SIZE)
        val fftImag = FloatArray(FFT_SIZE)
        // Overlap-add por pista y canal, con su suma de ventana.
        val chunkSamples = CHUNK_FRAMES * HOP
        val tail = FFT_SIZE - HOP
        val vocalAcc = Array(2) { FloatArray(chunkSamples + tail) }
        val accompAcc = Array(2) { FloatArray(chunkSamples + tail) }
        val windowSum = FloatArray(chunkSamples + tail)

        val reader = PcmReader(pcmFile)
        var flushed = 0
        for (chunk in 0 until totalChunks) {
            val framesHere = minOf(
                CHUNK_FRAMES, totalFrames - chunk * CHUNK_FRAMES
            )
            // STFT del pedazo.
            specReal.fill(0f)
            specImag.fill(0f)
            magnitude.fill(0f)
            for (frame in 0 until framesHere) {
                val start = (chunk * CHUNK_FRAMES + frame) * HOP
                for (channel in 0..1) {
                    for (i in 0 until FFT_SIZE) {
                        fftReal[i] = reader.sample(start + i, channel) *
                            window[i]
                        fftImag[i] = 0f
                    }
                    fft(fftReal, fftImag, inverse = false)
                    val base = (channel * CHUNK_FRAMES + frame) * BINS
                    for (bin in 0 until BINS) {
                        specReal[base + bin] = fftReal[bin]
                        specImag[base + bin] = fftImag[bin]
                    }
                    val magBase = (channel * CHUNK_FRAMES + frame) * MODEL_BINS
                    for (bin in 0 until MODEL_BINS) {
                        val re = fftReal[bin]
                        val im = fftImag[bin]
                        magnitude[magBase + bin] = sqrt(re * re + im * im)
                    }
                }
            }
            // Modelo: máscaras de voz y acompañamiento.
            val vocalSpec = runSession(vocalsSession, magnitude)
            val accompSpec = runSession(accompanimentSession, magnitude)
            // ISTFT con máscara de razón, por pista.
            for (channel in 0..1) {
                for (frame in 0 until framesHere) {
                    val magBase = (channel * CHUNK_FRAMES + frame) * MODEL_BINS
                    val specBase = (channel * CHUNK_FRAMES + frame) * BINS
                    for (stem in 0..1) {
                        fftReal.fill(0f)
                        fftImag.fill(0f)
                        for (bin in 0 until MODEL_BINS) {
                            val v = vocalSpec[magBase + bin]
                            val a = accompSpec[magBase + bin]
                            val denom = v * v + a * a + 1e-10f
                            val mask = if (stem == 0) {
                                (v * v + 5e-11f) / denom
                            } else {
                                (a * a + 5e-11f) / denom
                            }
                            fftReal[bin] = mask * specReal[specBase + bin]
                            fftImag[bin] = mask * specImag[specBase + bin]
                        }
                        // Espejo conjugado para señal real.
                        for (bin in 1 until FFT_SIZE / 2) {
                            fftReal[FFT_SIZE - bin] = fftReal[bin]
                            fftImag[FFT_SIZE - bin] = -fftImag[bin]
                        }
                        fft(fftReal, fftImag, inverse = true)
                        val acc = if (stem == 0) vocalAcc[channel]
                        else accompAcc[channel]
                        val offset = frame * HOP
                        for (i in 0 until FFT_SIZE) {
                            acc[offset + i] += fftReal[i] * window[i]
                        }
                    }
                    val offset = frame * HOP
                    for (i in 0 until FFT_SIZE) {
                        windowSum[offset + i] += window[i] * window[i]
                    }
                }
            }
            // Vaciar lo ya completo y correr la cola.
            val isLast = chunk == totalChunks - 1
            val flushCount = if (isLast) {
                (totalSamples - flushed).coerceAtMost(chunkSamples + tail)
            } else {
                chunkSamples
            }
            writeStem(vocalsOut, vocalAcc, windowSum, flushCount)
            writeStem(accompanimentOut, accompAcc, windowSum, flushCount)
            flushed += flushCount
            if (!isLast) {
                for (channel in 0..1) {
                    vocalAcc[channel].copyInto(
                        vocalAcc[channel], 0, chunkSamples,
                        chunkSamples + tail
                    )
                    vocalAcc[channel].fill(0f, tail)
                    accompAcc[channel].copyInto(
                        accompAcc[channel], 0, chunkSamples,
                        chunkSamples + tail
                    )
                    accompAcc[channel].fill(0f, tail)
                }
                windowSum.copyInto(windowSum, 0, chunkSamples, chunkSamples + tail)
                windowSum.fill(0f, tail)
            }
            onChunk(chunk + 1, totalChunks)
        }
        reader.close()
    }

    private fun writeStem(
        out: BufferedOutputStream,
        acc: Array<FloatArray>,
        windowSum: FloatArray,
        count: Int
    ) {
        val bytes = ByteArray(count * 4)
        var pos = 0
        for (i in 0 until count) {
            val norm = if (windowSum[i] > 1e-8f) windowSum[i] else 1f
            for (channel in 0..1) {
                val sample = (acc[channel][i] / norm)
                    .coerceIn(-1f, 1f)
                val value = (sample * 32767f).toInt()
                bytes[pos++] = (value and 0xFF).toByte()
                bytes[pos++] = ((value shr 8) and 0xFF).toByte()
            }
        }
        out.write(bytes)
    }

    private fun runSession(
        session: OrtSession,
        magnitude: FloatArray
    ): FloatArray {
        val env = OrtEnvironment.getEnvironment()
        val shape = longArrayOf(2, 1, CHUNK_FRAMES.toLong(), MODEL_BINS.toLong())
        OnnxTensor.createTensor(env, FloatBuffer.wrap(magnitude), shape)
            .use { tensor ->
                session.run(mapOf("x" to tensor)).use { result ->
                    val output = result.get(0) as OnnxTensor
                    val buffer = output.floatBuffer
                    val values = FloatArray(buffer.remaining())
                    buffer.get(values)
                    return values
                }
            }
    }

    /** Lee muestras f32 estéreo por índice sin cargar todo en RAM. */
    private class PcmReader(file: File) {
        private val raf = java.io.RandomAccessFile(file, "r")
        private val totalSamples = (file.length() / 8).toInt()
        private var cacheStart = -1
        private val cache = FloatArray(CACHE_SAMPLES * 2)

        fun sample(index: Int, channel: Int): Float {
            if (index < 0 || index >= totalSamples) return 0f
            if (index < cacheStart || index >= cacheStart + CACHE_SAMPLES) {
                cacheStart = index
                raf.seek(index.toLong() * 8)
                val bytes = ByteArray(CACHE_SAMPLES * 8)
                val read = raf.read(bytes)
                val buffer = ByteBuffer.wrap(bytes)
                    .order(ByteOrder.LITTLE_ENDIAN)
                val floats = if (read > 0) read / 4 else 0
                for (i in cache.indices) {
                    cache[i] = if (i < floats) buffer.getFloat(i * 4) else 0f
                }
            }
            return cache[(index - cacheStart) * 2 + channel]
        }

        fun close() = raf.close()

        companion object {
            private const val CACHE_SAMPLES = 65536
        }
    }

    companion object {
        private const val SAMPLE_RATE = 44100
        private const val FFT_SIZE = 4096
        private const val HOP = 1024
        private const val BINS = FFT_SIZE / 2 + 1
        private const val MODEL_BINS = 1024
        private const val CHUNK_FRAMES = 512
        private const val MODEL_URL =
            "https://github.com/k2-fsa/sherpa-onnx/releases/download/" +
                "source-separation-models/" +
                "sherpa-onnx-spleeter-2stems-int8.tar.bz2"

        /** FFT iterativa radix-2 en el sitio. */
        internal fun fft(real: FloatArray, imag: FloatArray, inverse: Boolean) {
            val n = real.size
            var j = 0
            for (i in 1 until n) {
                var bit = n shr 1
                while (j and bit != 0) {
                    j = j xor bit
                    bit = bit shr 1
                }
                j = j or bit
                if (i < j) {
                    var tmp = real[i]; real[i] = real[j]; real[j] = tmp
                    tmp = imag[i]; imag[i] = imag[j]; imag[j] = tmp
                }
            }
            var length = 2
            while (length <= n) {
                val angle = (if (inverse) 2.0 else -2.0) * PI / length
                val wReal = cos(angle).toFloat()
                val wImag = sin(angle).toFloat()
                var i = 0
                while (i < n) {
                    var curReal = 1f
                    var curImag = 0f
                    for (k in 0 until length / 2) {
                        val even = i + k
                        val odd = i + k + length / 2
                        val oddReal = real[odd] * curReal -
                            imag[odd] * curImag
                        val oddImag = real[odd] * curImag +
                            imag[odd] * curReal
                        real[odd] = real[even] - oddReal
                        imag[odd] = imag[even] - oddImag
                        real[even] += oddReal
                        imag[even] += oddImag
                        val nextReal = curReal * wReal - curImag * wImag
                        curImag = curReal * wImag + curImag * wReal
                        curReal = nextReal
                    }
                    i += length
                }
                length = length shl 1
            }
            if (inverse) {
                for (i in 0 until n) {
                    real[i] /= n
                    imag[i] /= n
                }
            }
        }
    }
}
