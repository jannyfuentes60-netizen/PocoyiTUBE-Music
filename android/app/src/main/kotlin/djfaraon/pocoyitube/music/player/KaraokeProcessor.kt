package djfaraon.pocoyitube.music.player

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.exp

/**
 * Karaoke por chunks con colchón (1.0.8+79), como djay Neural Mix:
 * el worker separa ventanas de ~12 s POR DELANTE de la reproducción
 * (ver KaraokeSeparator) y este procesador mezcla en vivo
 * acompañamiento + nivel * voz desde el buffer de stems. El slider
 * responde al instante porque solo cambia [KaraokeState.vocalLevel].
 *
 * Mientras el colchón no está listo (o si la separación se atrasa y
 * el playhead alcanza lo separado) suena la rola original intacta y
 * entra lo separado con un crossfade corto cuando hay colchón otra
 * vez: nunca silencio ni cortes. Con karaoke apagado el procesador
 * se declara INACTIVO en onConfigure (NOT_SET) y el audio normal es
 * exactamente el de la 1.0.7; solo entra al pipeline al activar el
 * karaoke, cuando PlayerManager reconfigura la rola actual.
 *
 * La posición se sigue contando frames desde la base que arma
 * PlayerManager al activar/buscar (seek): el procesador recibe el
 * PCM en el orden de la línea de tiempo, así que base + frames
 * consumidos = posición real del stream aunque el AudioTrack lleve
 * su propio buffer por delante de lo que se oye.
 */
object KaraokeState {
    /** 1 = voz completa (original), 0 = instrumental. */
    @Volatile
    var vocalLevel: Float = 1f

    /** Karaoke encendido: el procesador del deck dueño entra al pipeline. */
    @Volatile
    var active: Boolean = false

    /** Deck (procesador) dueño del karaoke; el standby no toca nada. */
    @Volatile
    var owner: KaraokeProcessor? = null

    /** Lo separado se está oyendo (colchón suficiente). */
    @Volatile
    var audible: Boolean = false

    /** Sube cada vez que la separación se atrasa y vuelve la original. */
    @Volatile
    var lagEvents: Int = 0

    val stems = KaraokeStemBuffer()
}

/**
 * Buffer de stems en disco con rango listo contiguo [readyFrom,
 * readyUntil) en muestras a 44.1 kHz. El worker escribe ventanas por
 * delante y el procesador lee el pedazo que va a sonar; todo bajo el
 * mismo candado y en pedazos chicos para no frenar el hilo de audio.
 */
class KaraokeStemBuffer {
    private val lock = Any()
    private var vocals: RandomAccessFile? = null
    private var accompaniment: RandomAccessFile? = null

    @Volatile
    var readyFrom: Long = 0L
        private set

    @Volatile
    var readyUntil: Long = 0L
        private set

    @Volatile
    var complete: Boolean = false
        private set

    @Volatile
    var totalSamples: Long = 0L
        private set

    fun open(
        vocalsFile: File,
        accompanimentFile: File,
        from: Long,
        until: Long,
        total: Long,
        isComplete: Boolean
    ) = synchronized(lock) {
        closeLocked()
        vocals = RandomAccessFile(vocalsFile, "r")
        accompaniment = RandomAccessFile(accompanimentFile, "r")
        readyFrom = from
        readyUntil = until
        totalSamples = total
        complete = isComplete
    }

    fun setReady(from: Long, until: Long, isComplete: Boolean) =
        synchronized(lock) {
            readyFrom = from
            readyUntil = until
            complete = isComplete
        }

    fun close() = synchronized(lock) { closeLocked() }

    private fun closeLocked() {
        runCatching { vocals?.close() }
        runCatching { accompaniment?.close() }
        vocals = null
        accompaniment = null
        readyFrom = 0L
        readyUntil = 0L
        totalSamples = 0L
        complete = false
    }

    /**
     * Lee [frames] frames estéreo desde [startSample] a los arreglos
     * interleaved L/R. Falso si ese pedazo no está separado todavía.
     */
    fun read(
        startSample: Long,
        frames: Int,
        outVocals: FloatArray,
        outAccompaniment: FloatArray
    ): Boolean = synchronized(lock) {
        val v = vocals ?: return false
        val a = accompaniment ?: return false
        if (startSample < readyFrom ||
            startSample + frames > readyUntil
        ) {
            return false
        }
        readInto(v, startSample, frames, outVocals) &&
            readInto(a, startSample, frames, outAccompaniment)
    }

    private fun readInto(
        file: RandomAccessFile,
        startSample: Long,
        frames: Int,
        out: FloatArray
    ): Boolean {
        val bytes = ByteArray(frames * 4)
        return try {
            file.seek(startSample * 4)
            file.readFully(bytes)
            val buffer = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
            for (i in 0 until frames * 2) {
                out[i] = buffer.getShort(i * 2) / 32768f
            }
            true
        } catch (t: Throwable) {
            false
        }
    }
}

@UnstableApi
class KaraokeProcessor : BaseAudioProcessor() {

    private var sampleRate = 44100
    private var channelCount = 2
    private var encoding = C.ENCODING_PCM_16BIT

    // Posición del stream: base en muestras 44.1 kHz + frames que ya
    // pasaron por aquí desde el último flush (seek/reconfiguración).
    @Volatile
    private var pendingBaseMs: Long = -1L
    private var baseSample = 0.0
    private var framesSinceBase = 0L

    // Crossfade original <-> separado y nivel suavizado por sample.
    private var fade = 0f
    private var currentLevel = 1f
    private var fadeCoeff = 0f
    private var levelCoeff = 0f

    // Buffers de stems reutilizados (sin asignar en el hilo de audio).
    private var stemVocals = FloatArray(0)
    private var stemAccompaniment = FloatArray(0)

    /** PlayerManager arma la base antes de un seek/reconfiguración. */
    fun armAt(positionMs: Long) {
        pendingBaseMs = positionMs.coerceAtLeast(0L)
    }

    /** Resincroniza tras una discontinuidad que no pasó por el manager. */
    fun resyncAt(positionMs: Long) {
        baseSample = positionMs.coerceAtLeast(0L) * 44.1
        framesSinceBase = 0L
        fade = 0f
        KaraokeState.audible = false
    }

    private fun isOwner(): Boolean =
        KaraokeState.active && KaraokeState.owner === this

    override fun onConfigure(
        inputAudioFormat: AudioProcessor.AudioFormat
    ): AudioProcessor.AudioFormat {
        sampleRate = inputAudioFormat.sampleRate
        channelCount = inputAudioFormat.channelCount
        encoding = inputAudioFormat.encoding
        val supported = (encoding == C.ENCODING_PCM_16BIT ||
            encoding == C.ENCODING_PCM_FLOAT) &&
            (channelCount == 1 || channelCount == 2)
        // Apagado (o deck standby): inactivo, no entra al pipeline y
        // el audio normal no pasa por aquí ni un sample.
        if (!supported || !isOwner()) {
            return AudioProcessor.AudioFormat.NOT_SET
        }
        fadeCoeff = 1f - exp(-1f / (sampleRate * 0.08f))
        levelCoeff = 1f - exp(-1f / (sampleRate * 0.03f))
        currentLevel = KaraokeState.vocalLevel.coerceIn(0f, 1f)
        return inputAudioFormat
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val remaining = inputBuffer.remaining()
        val output = replaceOutputBuffer(remaining)
        val frameBytes = channelCount *
            if (encoding == C.ENCODING_PCM_FLOAT) 4 else 2
        if (!isOwner() || frameBytes <= 0) {
            // Bypass: original intacto (karaoke apagado, standby o
            // rola nueva tras el cambio de pista).
            output.put(inputBuffer)
            output.flip()
            return
        }
        inputBuffer.order(ByteOrder.LITTLE_ENDIAN)
        output.order(ByteOrder.LITTLE_ENDIAN)
        val frames = remaining / frameBytes
        if (frames == 0) {
            output.put(inputBuffer)
            output.flip()
            return
        }

        // Posición 44.1 kHz de este buffer y stems que le tocan.
        val startSample = baseSample +
            framesSinceBase * 44100.0 / sampleRate
        val stemFrames = (frames * 44100.0 / sampleRate).toInt() + 2
        if (stemVocals.size < stemFrames * 2) {
            stemVocals = FloatArray(stemFrames * 2)
            stemAccompaniment = FloatArray(stemFrames * 2)
        }
        val stems = KaraokeState.stems
        val haveStems = stems.read(
            startSample.toLong(), stemFrames, stemVocals, stemAccompaniment
        )

        // Histéresis del colchón: entra lo separado solo con ~2.5 s por
        // delante (o rola completa / cerca del final) y sale a la
        // original si el playhead alcanza lo separado. Sin esto el
        // sonido parpadearía entre original y separado.
        val aheadSamples = stems.readyUntil - startSample.toLong()
        val nearEnd = stems.totalSamples > 0 &&
            startSample >= stems.totalSamples - CUSHION_SAMPLES
        if (!KaraokeState.audible) {
            if (haveStems &&
                (stems.complete || nearEnd ||
                    aheadSamples >= CUSHION_SAMPLES)
            ) {
                KaraokeState.audible = true
            }
        } else if (!haveStems && !stems.complete && !nearEnd) {
            KaraokeState.audible = false
            KaraokeState.lagEvents++
        }
        val targetFade = if (KaraokeState.audible && haveStems) 1f else 0f
        val targetLevel = KaraokeState.vocalLevel.coerceIn(0f, 1f)
        val ratio = 44100.0 / sampleRate

        for (frame in 0 until frames) {
            fade += (targetFade - fade) * fadeCoeff
            currentLevel += (targetLevel - currentLevel) * levelCoeff
            val stemIndex = (frame * ratio).toInt().coerceAtMost(stemFrames - 1)
            for (channel in 0 until channelCount) {
                val original = if (encoding == C.ENCODING_PCM_FLOAT) {
                    inputBuffer.float
                } else {
                    inputBuffer.short / 32768f
                }
                val stemChannel = if (channelCount == 1) {
                    (stemVocals[stemIndex * 2] +
                        stemVocals[stemIndex * 2 + 1]) * 0.5f to
                        (stemAccompaniment[stemIndex * 2] +
                            stemAccompaniment[stemIndex * 2 + 1]) * 0.5f
                } else {
                    stemVocals[stemIndex * 2 + channel] to
                        stemAccompaniment[stemIndex * 2 + channel]
                }
                val separated = stemChannel.second +
                    currentLevel * stemChannel.first
                val mixed = original * (1f - fade) + separated * fade
                val clamped = mixed.coerceIn(-1f, 1f)
                if (encoding == C.ENCODING_PCM_FLOAT) {
                    output.putFloat(clamped)
                } else {
                    output.putShort((clamped * 32767f).toInt().toShort())
                }
            }
        }
        while (inputBuffer.hasRemaining()) output.put(inputBuffer.get())
        output.flip()
        framesSinceBase += frames
    }

    override fun onFlush() {
        val pending = pendingBaseMs
        if (pending >= 0L) {
            baseSample = pending * 44.1
            framesSinceBase = 0L
            pendingBaseMs = -1L
        }
        fade = 0f
        if (isOwner()) KaraokeState.audible = false
    }

    override fun onReset() {
        fade = 0f
        framesSinceBase = 0L
        currentLevel = KaraokeState.vocalLevel.coerceIn(0f, 1f)
    }

    companion object {
        /** Colchón mínimo para que entre lo separado: ~2.5 s. */
        private const val CUSHION_SAMPLES = 110250L // ~2.5 s
    }
}
