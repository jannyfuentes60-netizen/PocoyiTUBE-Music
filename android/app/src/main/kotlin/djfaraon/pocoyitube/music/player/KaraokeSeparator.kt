package djfaraon.pocoyitube.music.player

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import djfaraon.pocoyitube.music.data.ytdlp.streamClientHeaders
import djfaraon.pocoyitube.music.util.AppLog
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
 * Camino: se baja/copia la rola actual, MediaExtractor/MediaCodec
 * de Android la decodifican a PCM 44.1 kHz estéreo (el ejecutable
 * libffmpeg.so de la app no enlaza en el A07: le falta
 * libavdevice.so.61) y el modelo la separa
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

    // Una mezcla a la vez: el control puede disparar varias seguidas
    // y cancelar el Job no para el trabajo bloqueante de archivos;
    // sin este candado dos mezclas escribían el mismo temporal y el
    // rename/borrado de una pisaba a la otra.
    private val mixLock = Any()

    /**
     * Mezcla acompañamiento + nivel*voz en un WAV tocable.
     *
     * Nombre ÚNICO por mezcla (1.0.8+78): antes siempre era
     * "mix.wav" y el CacheDataSource del reproductor cachea por
     * URI, así que al cambiar el nivel (o picar Instrumental otra
     * vez) ExoPlayer servía la mezcla ANTERIOR desde el caché de
     * stream y no se oía separado aunque el archivo en disco ya
     * fuera el nuevo. Con URI nueva no hay caché que valga.
     */
    fun mix(stems: Stems, vocalLevel: Float): File = synchronized(mixLock) {
        val level = vocalLevel.coerceIn(0f, 1f)
        val stamp = System.currentTimeMillis()
        val dir = stems.vocals.parentFile
        val out = File(dir, "mix-${(level * 100).toInt()}-$stamp.wav")
        val tmp = File(dir, "mix-$stamp.tmp.wav")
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
        check(tmp.renameTo(out)) { "No se pudo guardar la mezcla de karaoke" }
        // Limpieza: quedarse con las 2 mezclas más nuevas (la que
        // suena y la que se va a tocar); las demás son ~30 MB cada
        // una en un teléfono con poco espacio.
        dir?.listFiles { file ->
            file.name.startsWith("mix-") && file.name.endsWith(".wav")
        }?.sortedByDescending { it.lastModified() }
            ?.drop(2)
            ?.forEach { runCatching { it.delete() } }
        out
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

    /**
     * Decodifica con MediaExtractor/MediaCodec de Android a f32le
     * estéreo 44.1 kHz. NO usar el libffmpeg.so de la app: en el
     * A07 no enlaza (library "libavdevice.so.61" not found).
     * La misma vía MediaCodec que ya usa AutoMix en el A07.
     */
    private fun decodeToPcm(source: File, target: File): File {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(source.absolutePath)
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
            check(trackIndex >= 0 && format != null) {
                "La rola no trae pista de audio que Android pueda leer"
            }
            extractor.selectTrack(trackIndex)
            val trackFormat = format
                ?: error("La rola no trae pista de audio")
            val mime = trackFormat.getString(MediaFormat.KEY_MIME)
                ?: error("La rola no trae formato de audio")
            var sampleRate = if (trackFormat.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                trackFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } else {
                SAMPLE_RATE
            }
            var channels = if (trackFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                trackFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            } else {
                2
            }
            var pcmEncoding = if (trackFormat.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                trackFormat.getInteger(MediaFormat.KEY_PCM_ENCODING)
            } else {
                AudioFormat.ENCODING_PCM_16BIT
            }

            BufferedOutputStream(FileOutputStream(target)).use { out ->
                val resampler = StereoResampler(out)
                fun emit(buffer: ByteBuffer, offset: Int, size: Int) {
                    if (size <= 0) return
                    val view = buffer.duplicate()
                    view.position(offset)
                    view.limit(offset + size)
                    view.order(ByteOrder.nativeOrder())
                    val frameBytes = bytesPerSample(pcmEncoding) *
                        channels.coerceAtLeast(1)
                    if (frameBytes <= 0) return
                    val frames = size / frameBytes
                    val stereo = FloatArray(frames * 2)
                    for (frame in 0 until frames) {
                        var left = 0f
                        var right = 0f
                        for (channel in 0 until channels) {
                            val value = readSample(
                                view,
                                offset + frame * frameBytes +
                                    channel * bytesPerSample(pcmEncoding),
                                pcmEncoding
                            )
                            if (channel == 0) left = value
                            if (channel == 1) right = value
                        }
                        if (channels == 1) right = left
                        stereo[frame * 2] = left
                        stereo[frame * 2 + 1] = right
                    }
                    resampler.push(stereo, sampleRate)
                }

                if (mime == MediaFormat.MIMETYPE_AUDIO_RAW) {
                    val buffer = ByteBuffer.allocate(256 * 1024)
                    while (true) {
                        val size = extractor.readSampleData(buffer, 0)
                        if (size < 0) break
                        emit(buffer, 0, size)
                        if (!extractor.advance()) break
                    }
                } else {
                    val decoder = MediaCodec.createDecoderByType(mime)
                    codec = decoder
                    decoder.configure(trackFormat, null, null, 0)
                    decoder.start()
                    val info = MediaCodec.BufferInfo()
                    var inputDone = false
                    var outputDone = false
                    val deadline = System.currentTimeMillis() + 300_000L
                    while (!outputDone) {
                        check(System.currentTimeMillis() < deadline) {
                            "Android tardó demasiado decodificando la rola"
                        }
                        if (!inputDone) {
                            val inIndex = decoder.dequeueInputBuffer(10_000L)
                            if (inIndex >= 0) {
                                val buffer = decoder.getInputBuffer(inIndex)
                                val size = if (buffer != null) {
                                    extractor.readSampleData(buffer, 0)
                                } else {
                                    -1
                                }
                                if (size < 0) {
                                    decoder.queueInputBuffer(
                                        inIndex, 0, 0, 0L,
                                        MediaCodec.BUFFER_FLAG_END_OF_STREAM
                                    )
                                    inputDone = true
                                } else {
                                    decoder.queueInputBuffer(
                                        inIndex, 0, size,
                                        extractor.sampleTime.coerceAtLeast(0L),
                                        0
                                    )
                                    extractor.advance()
                                }
                            }
                        }
                        when (val outIndex =
                            decoder.dequeueOutputBuffer(info, 10_000L)) {
                            MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                                val outFormat = decoder.outputFormat
                                if (outFormat.containsKey(
                                        MediaFormat.KEY_SAMPLE_RATE
                                    )
                                ) {
                                    sampleRate = outFormat.getInteger(
                                        MediaFormat.KEY_SAMPLE_RATE
                                    )
                                }
                                if (outFormat.containsKey(
                                        MediaFormat.KEY_CHANNEL_COUNT
                                    )
                                ) {
                                    channels = outFormat.getInteger(
                                        MediaFormat.KEY_CHANNEL_COUNT
                                    )
                                }
                                if (outFormat.containsKey(
                                        MediaFormat.KEY_PCM_ENCODING
                                    )
                                ) {
                                    pcmEncoding = outFormat.getInteger(
                                        MediaFormat.KEY_PCM_ENCODING
                                    )
                                }
                            }
                            else -> if (outIndex >= 0) {
                                val buffer = decoder.getOutputBuffer(outIndex)
                                if (buffer != null && info.size > 0) {
                                    emit(buffer, info.offset, info.size)
                                }
                                decoder.releaseOutputBuffer(outIndex, false)
                                if (info.flags and
                                    MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                                ) {
                                    outputDone = true
                                }
                            }
                        }
                    }
                }
                resampler.finish()
            }
        } catch (t: Throwable) {
            if (t is IllegalStateException || t is IllegalArgumentException) {
                throw IllegalStateException(
                    t.message ?: "Android no pudo decodificar la rola", t
                )
            }
            throw IllegalStateException(
                "Android no pudo decodificar la rola: ${t.message}", t
            )
        } finally {
            runCatching { codec?.stop() }
            runCatching { codec?.release() }
            runCatching { extractor.release() }
        }
        check(target.length() > 100_000) {
            "Android no decodificó la rola completa"
        }
        return target
    }

    private fun bytesPerSample(encoding: Int): Int = when (encoding) {
        AudioFormat.ENCODING_PCM_8BIT -> 1
        AudioFormat.ENCODING_PCM_16BIT -> 2
        AudioFormat.ENCODING_PCM_FLOAT -> 4
        21 -> 3 // ENCODING_PCM_24BIT_PACKED (API 31)
        22 -> 4 // ENCODING_PCM_32BIT (API 31)
        else -> 2
    }

    private fun readSample(
        buffer: ByteBuffer,
        index: Int,
        encoding: Int
    ): Float = when (encoding) {
        AudioFormat.ENCODING_PCM_8BIT ->
            ((buffer.get(index).toInt() and 0xFF) - 128) / 128f
        AudioFormat.ENCODING_PCM_FLOAT -> buffer.getFloat(index)
        21 -> { // ENCODING_PCM_24BIT_PACKED
            val value = (buffer.get(index).toInt() and 0xFF) or
                ((buffer.get(index + 1).toInt() and 0xFF) shl 8) or
                (buffer.get(index + 2).toInt() shl 16)
            value / 8388608f
        }
        22 -> buffer.getInt(index) / 2147483648f
        else -> buffer.getShort(index) / 32768f
    }

    /** Remuestreo lineal en flujo a 44.1 kHz estéreo f32le. */
    private class StereoResampler(
        private val out: BufferedOutputStream
    ) {
        private var inputIndex = -1L
        private var outputIndex = 0L
        private var prevLeft = 0f
        private var prevRight = 0f
        private var lastLeft = 0f
        private var lastRight = 0f
        private var inputRate = SAMPLE_RATE
        private val bytes = ByteBuffer.allocate(64 * 1024)
            .order(ByteOrder.LITTLE_ENDIAN)

        fun push(stereo: FloatArray, sampleRate: Int) {
            inputRate = sampleRate.coerceAtLeast(1)
            var i = 0
            while (i + 1 < stereo.size) {
                prevLeft = lastLeft
                prevRight = lastRight
                lastLeft = stereo[i]
                lastRight = stereo[i + 1]
                inputIndex++
                emitReady(final = false)
                i += 2
            }
        }

        fun finish() {
            emitReady(final = true)
            flushBytes()
        }

        private fun emitReady(final: Boolean) {
            if (inputIndex < 0) return
            while (true) {
                val position = outputIndex.toDouble() * inputRate /
                    SAMPLE_RATE
                if (position > inputIndex) break
                if (!final && position > inputIndex - 1) break
                val floor = position.toLong().coerceAtMost(inputIndex)
                val fraction = (position - floor).toFloat()
                val left: Float
                val right: Float
                when {
                    floor >= inputIndex -> {
                        left = lastLeft
                        right = lastRight
                    }
                    floor == inputIndex - 1 -> {
                        left = prevLeft + (lastLeft - prevLeft) * fraction
                        right = prevRight + (lastRight - prevRight) * fraction
                    }
                    else -> {
                        // No debería pasar: se emite en cuanto hay par.
                        left = prevLeft
                        right = prevRight
                    }
                }
                if (bytes.remaining() < 8) flushBytes()
                bytes.putFloat(left.coerceIn(-1f, 1f))
                bytes.putFloat(right.coerceIn(-1f, 1f))
                outputIndex++
            }
        }

        private fun flushBytes() {
            if (bytes.position() == 0) return
            out.write(bytes.array(), 0, bytes.position())
            bytes.clear()
        }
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

        // Registro síncrono antes de la llamada nativa: si el
        // proceso muere separando (memoria), la última línea del
        // log dice en qué paso iba.
        AppLog.logAction(
            context,
            "karaoke: separando con Spleeter ($totalChunks pedazos)"
        )
        val env = OrtEnvironment.getEnvironment()
        // 2 hilos por sesión, no 4: hay DOS sesiones vivas a la vez
        // y en el A07 8 hilos de inferencia compiten con el
        // reproductor y disparan la memoria; con 2 separa igual y
        // la app no se sale al picarle otra vez.
        val options = OrtSession.SessionOptions().apply {
            setIntraOpNumThreads(2)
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
