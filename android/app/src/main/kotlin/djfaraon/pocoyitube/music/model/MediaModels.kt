package djfaraon.pocoyitube.music.model

enum class DownloadMode(val label: String) {
    VIDEO("Video"),
    AUDIO("Audio")
}

enum class VideoFormatOption(val ext: String, val label: String, val badge: String) {
    MP4("mp4", "MP4", "H.264 / Universal"),
    MKV("mkv", "MKV", "Alta fidelidad"),
    WEBM("webm", "WEBM", "VP9 / AV1")
}

enum class AudioFormatOption(val ext: String, val label: String, val badge: String) {
    MP3("mp3", "MP3", "Compatible"),
    M4A("m4a", "M4A", "AAC Nativo"),
    OPUS("opus", "OPUS", "Alta eficiencia"),
    FLAC("flac", "FLAC", "Sin pérdida")
}

data class QualityOption(
    val id: String,
    val label: String,
    val shortBadge: String,
    val heightLimit: Int? = null,
    val audioBitrate: String? = null,
    val estimatedSizeLabel: String? = null
)

// Artista estructurado de YouTube Music (1.0.9+100): cada artista
// con su nombre y su browseId, para mostrarlos todos y que cada
// uno abra su perfil. Antes solo se guardaba el primero.
data class ArtistRef(
    val name: String,
    val browseId: String? = null
)

data class MediaItem(
    val id: String,
    val title: String,
    val channel: String,
    val durationSeconds: Long,
    val thumbnailUrl: String,
    val webpageUrl: String,
    val viewCount: Long? = null,
    val availableVideoQualities: List<QualityOption> = defaultVideoQualities(),
    val availableAudioQualities: List<QualityOption> = defaultAudioQualities(),
    val hasExactFormatMetadata: Boolean = false,
    // Solo para items de YouTube Music: playlist/álbum/artista. Si no es
    // null, el tap abre su lista (segundo browse) en vez de reproducir
    // directo; browseParams es el "params" del endpoint, si venía.
    val browseId: String? = null,
    val browseParams: String? = null,
    // 5.5: insignia E SOLO cuando YouTube Music marca este ítem
    // como explícito; tipo real (song/video/album/single/ep/
    // playlist/artist/profile) y enlaces de artista/álbum para el
    // menú de tres puntos. Nunca se deduce la E del título.
    val explicit: Boolean = false,
    val kind: String = "song",
    val pageType: String? = null,
    val artistBrowseId: String? = null,
    val albumBrowseId: String? = null,
    val albumTitle: String? = null,
    val year: Int? = null,
    val subtitle: String? = null,
    val isVideo: Boolean = false,
    val artists: List<ArtistRef> = emptyList()
)

data class DownloadConfig(
    val media: MediaItem,
    val mode: DownloadMode,
    val videoFormat: VideoFormatOption,
    val audioFormat: AudioFormatOption,
    val selectedQuality: QualityOption,
    val embedMetadata: Boolean,
    val includeSubtitles: Boolean,
    // Profundidad de bits para FLAC (v1.12.0): 16, 24 o 32.
    val flacBitDepth: Int = 16
)

enum class DownloadStatus(val value: String) {
    QUEUED("QUEUED"),
    DOWNLOADING("DOWNLOADING"),
    COMPLETED("COMPLETED"),
    FAILED("FAILED"),
    CANCELLED("CANCELLED");

    companion object {
        fun fromValue(raw: String): DownloadStatus =
            entries.firstOrNull { it.value == raw } ?: FAILED
    }
}

sealed class EngineInitState {
    // El motor todavía no se ha pedido: con el arranque perezoso solo se
    // inicializa al buscar, analizar un enlace o descargar.
    data object Idle : EngineInitState()
    data object Initializing : EngineInitState()
    // Init listo, descargando el yt-dlp nuevo (máx. 1 vez al día).
    data object UpdatingYtDlp : EngineInitState()
    data object Ready : EngineInitState()
    data class Error(val message: String) : EngineInitState()
}

fun defaultVideoQualities(): List<QualityOption> = listOf(
    QualityOption(id = "v_best", label = "Mejor disponible", shortBadge = "MAX", heightLimit = null),
    QualityOption(id = "v_2160", label = "2160p 4K UHD", shortBadge = "4K", heightLimit = 2160),
    QualityOption(id = "v_1440", label = "1440p 2K QHD", shortBadge = "2K", heightLimit = 1440),
    QualityOption(id = "v_1080", label = "1080p Full HD", shortBadge = "1080p", heightLimit = 1080),
    QualityOption(id = "v_720", label = "720p HD", shortBadge = "720p", heightLimit = 720),
    QualityOption(id = "v_480", label = "480p SD", shortBadge = "480p", heightLimit = 480),
    QualityOption(id = "v_360", label = "360p Ligero", shortBadge = "360p", heightLimit = 360)
)

fun defaultAudioQualities(): List<QualityOption> = listOf(
    QualityOption(id = "a_320", label = "320 kbps Máxima", shortBadge = "320k", audioBitrate = "320K"),
    QualityOption(id = "a_256", label = "256 kbps Alta", shortBadge = "256k", audioBitrate = "256K"),
    QualityOption(id = "a_192", label = "192 kbps Balanceada", shortBadge = "192k", audioBitrate = "192K"),
    QualityOption(id = "a_128", label = "128 kbps Ligera", shortBadge = "128k", audioBitrate = "128K")
)

fun formatDuration(seconds: Long): String {
    if (seconds <= 0L) return "En vivo"
    val hrs = seconds / 3600
    val mins = (seconds % 3600) / 60
    val secs = seconds % 60
    return if (hrs > 0) {
        String.format("%d:%02d:%02d", hrs, mins, secs)
    } else {
        String.format("%d:%02d", mins, secs)
    }
}

/**
 * Tamaño estimado de un FLAC (v1.12.0): FLAC comprime el PCM a ~60%.
 * El bitrate elegido NO aplica (sin pérdida); lo que manda es la
 * profundidad de bits y la duración. Estimación, no promesa: la
 * fuente de YouTube es con pérdida y el FLAC guarda eso tal cual.
 */
fun estimateFlacSizeBytes(durationSeconds: Long, bitDepth: Int): Long {
    if (durationSeconds <= 0L) return 0L
    val bytesPerSample = (bitDepth / 8).coerceIn(2, 4)
    val pcmBytesPerSec = 44100L * bytesPerSample * 2
    return (durationSeconds * pcmBytesPerSec * 0.6).toLong()
}

fun formatBytes(bytes: Long): String {
    if (bytes <= 0L) return ""
    val kb = bytes / 1024.0
    val mb = kb / 1024.0
    val gb = mb / 1024.0
    return when {
        gb >= 1.0 -> String.format("%.2f GB", gb)
        mb >= 1.0 -> String.format("%.1f MB", mb)
        else -> String.format("%.0f KB", kb)
    }
}
