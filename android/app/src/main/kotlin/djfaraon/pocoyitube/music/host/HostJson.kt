package djfaraon.pocoyitube.music.host

import djfaraon.pocoyitube.music.data.local.DownloadEntity
import djfaraon.pocoyitube.music.data.ytdlp.YoutubeDlRepository.HomeSection
import djfaraon.pocoyitube.music.data.ytdlp.YoutubeDlRepository.LyricLine
import djfaraon.pocoyitube.music.data.ytdlp.YoutubeDlRepository.LyricsResult
import djfaraon.pocoyitube.music.data.ytdlp.YoutubeDlRepository.ArtistPage
import djfaraon.pocoyitube.music.data.ytdlp.YoutubeDlRepository.CollectionPage
import djfaraon.pocoyitube.music.data.ytdlp.YoutubeDlRepository.YtmSearchResult
import djfaraon.pocoyitube.music.model.ArtistRef
import djfaraon.pocoyitube.music.model.MediaItem
import djfaraon.pocoyitube.music.player.PlayerState
import djfaraon.pocoyitube.music.player.PlayerTrack
import djfaraon.pocoyitube.music.player.RepeatMode

// Mapeo a JSON (Map) para Dart: todo lo que cruza el MethodChannel
// va como tipos que el canal entiende (String, Number, Boolean, List,
// Map). Nada de clases Kotlin del otro lado.

fun artistsToList(artists: List<ArtistRef>): List<Map<String, Any?>> =
    artists.map { mapOf("name" to it.name, "browseId" to it.browseId) }

fun artistsFromJson(raw: Any?): List<ArtistRef> =
    (raw as? List<*>)?.mapNotNull { entry ->
        val map = entry as? Map<*, *> ?: return@mapNotNull null
        val name = (map["name"] as? String)?.trim().orEmpty()
        if (name.isEmpty()) null
        else ArtistRef(name, map["browseId"] as? String)
    }.orEmpty()

// MediaItem de stream: duración en ms para Dart.
fun mediaToMap(media: MediaItem): Map<String, Any?> = mapOf(
    "id" to media.id,
    "title" to media.title,
    "channel" to media.channel,
    "thumbnailUrl" to media.thumbnailUrl,
    "webpageUrl" to media.webpageUrl,
    "browseId" to media.browseId,
    "browseParams" to media.browseParams,
    "durationMs" to media.durationSeconds * 1000L,
    "isVideo" to (media.isVideo || media.kind == "video"),
    "isLocal" to false,
    "explicit" to media.explicit,
    "kind" to media.kind,
    "pageType" to media.pageType,
    "artistBrowseId" to media.artistBrowseId,
    "albumBrowseId" to media.albumBrowseId,
    "albumTitle" to media.albumTitle,
    "year" to media.year,
    "subtitle" to media.subtitle,
    "artists" to artistsToList(media.artists)
)

// Archivo local descargado: id "local:<entityId>", sin duración
// (la duración real la lee el reproductor del archivo).
fun localToMap(entity: DownloadEntity): Map<String, Any?> = mapOf(
    "id" to "local:${entity.id}",
    "title" to entity.title,
    "channel" to entity.channel,
    "thumbnailUrl" to entity.thumbnailUrl,
    "webpageUrl" to (entity.fileUri ?: entity.filePath ?: ""),
    "browseId" to null,
    "browseParams" to null,
    "durationMs" to 0L,
    "isVideo" to false,
    "isLocal" to true,
    "explicit" to entity.explicit,
    "kind" to "song",
    "pageType" to null,
    "artistBrowseId" to entity.artistBrowseId,
    "albumBrowseId" to entity.albumBrowseId,
    "albumTitle" to entity.albumTitle,
    "year" to entity.year,
    "subtitle" to null,
    "videoId" to entity.videoId
)

fun homeCardToMap(item: HomeCardItem): Map<String, Any?> = when (item) {
    is HomeCardItem.Stream -> mediaToMap(item.media)
    is HomeCardItem.Local -> localToMap(item.entity)
}

// Sección del inicio ya compuesta (ver HomeComposer.kt).
fun composedSectionToMap(section: ComposedSection): Map<String, Any?> = mapOf(
    "title" to section.title,
    "items" to section.items.map { homeCardToMap(it) },
    "source" to section.source,
    "isList" to section.isList,
    "kind" to section.kind
)

// Sección cruda de YouTube Music (sin componer): el kind sale de
// isList, igual que en el compositor.
fun homeSectionToMap(section: HomeSection): Map<String, Any?> = mapOf(
    "title" to section.title,
    "items" to section.items.map { mediaToMap(it) },
    "source" to section.source,
    "isList" to section.isList,
    "kind" to if (section.isList) "ytmList" else "ytmShelf"
)

// Resultado de búsqueda de YouTube Music con tipos.
fun ytmSearchResultToMap(result: YtmSearchResult): Map<String, Any?> = mapOf(
    "songs" to result.songs.map { mediaToMap(it) },
    "videos" to result.videos.map { mediaToMap(it) },
    "albums" to result.albums.map { mediaToMap(it) },
    "playlists" to result.playlists.map { mediaToMap(it) },
    "artists" to result.artists.map { mediaToMap(it) },
    // Compatibilidad con lectores viejos de "lists".
    "lists" to (result.albums + result.playlists + result.artists)
        .map { mediaToMap(it) }
)

fun collectionPageToMap(page: CollectionPage): Map<String, Any?> = mapOf(
    "item" to mediaToMap(page.item),
    "tracks" to page.tracks.map { mediaToMap(it) },
    "description" to page.description,
    "metaText" to page.metaText
)

fun artistPageToMap(page: ArtistPage): Map<String, Any?> = mapOf(
    "item" to mediaToMap(page.item),
    "monthlyListeners" to page.monthlyListeners,
    "description" to page.description,
    "topSongs" to page.topSongs.map { mediaToMap(it) },
    "sections" to page.sections.map { homeSectionToMap(it) },
    "latestRelease" to page.latestRelease?.let { mediaToMap(it) }
)

// Fila de Room para Dart (Descargas): los campos que espera
// `DownloadEntity.fromJson` en Dart. El progreso en Room ya va de
// 0 a 100 (igual que en la app Kotlin: `record.progress.toInt()%`),
// así que se manda tal cual, sin multiplicar.
fun downloadEntityToMap(entity: DownloadEntity): Map<String, Any?> = mapOf(
    "id" to entity.id,
    "title" to entity.title,
    "channel" to entity.channel,
    "thumbnailUrl" to entity.thumbnailUrl,
    "status" to entity.status,
    "progress" to entity.progress.toInt(),
    // Fase 4.0: la content URI es la vía fiable para abrir el archivo
    // (el reproductor la prefiere a la ruta); la ruta queda para los
    // archivos importados de la Kotlin.
    "fileUri" to entity.fileUri,
    "filePath" to entity.filePath,
    "errorMessage" to entity.errorMessage,
    "videoId" to entity.videoId,
    "explicit" to entity.explicit,
    "artistBrowseId" to entity.artistBrowseId,
    "albumBrowseId" to entity.albumBrowseId,
    "albumTitle" to entity.albumTitle,
    "year" to entity.year
)

// MediaItem que viene de Dart (resolveStreamUrl): el mapa trae
// durationMs y el host lo guarda en segundos.
fun mediaFromJson(map: Map<String, Any?>): MediaItem {
    val durationMs = (map["durationMs"] as? Number)?.toLong() ?: 0L
    return MediaItem(
        id = (map["id"] as? String).orEmpty(),
        title = (map["title"] as? String).orEmpty(),
        channel = (map["channel"] as? String).orEmpty(),
        durationSeconds = durationMs / 1000L,
        thumbnailUrl = (map["thumbnailUrl"] as? String).orEmpty(),
        webpageUrl = (map["webpageUrl"] as? String).orEmpty(),
        browseId = map["browseId"] as? String,
        browseParams = map["browseParams"] as? String,
        explicit = map["explicit"] as? Boolean ?: false,
        kind = (map["kind"] as? String)?.takeIf { it.isNotBlank() } ?: "song",
        pageType = map["pageType"] as? String,
        artistBrowseId = map["artistBrowseId"] as? String,
        albumBrowseId = map["albumBrowseId"] as? String,
        albumTitle = map["albumTitle"] as? String,
        year = (map["year"] as? Number)?.toInt(),
        subtitle = map["subtitle"] as? String,
        isVideo = map["isVideo"] as? Boolean ?: false,
        artists = artistsFromJson(map["artists"])
    )
}

// Estado del reproductor para Dart (PlayerState.fromJson): la posición
// va aparte porque el ticker la actualiza cada ~250 ms, y la cola lleva
// los PlayerTrack completos para "Seguir escuchando".
fun playerTrackToMap(track: PlayerTrack): Map<String, Any?> = mapOf(
    "title" to track.title,
    "channel" to track.channel,
    "thumbnailUrl" to track.thumbnailUrl,
    "videoId" to track.videoId,
    "isVideo" to track.isVideo,
    "explicit" to track.explicit,
    "artistBrowseId" to track.artistBrowseId,
    "albumBrowseId" to track.albumBrowseId,
    "albumTitle" to track.albumTitle,
    "artists" to artistsToList(track.artists)
)

fun playerStateToMap(
    state: PlayerState,
    positionMs: Long,
    formatInfo: Map<String, Any?>?,
    radioActive: Boolean = false,
    radioTitle: String? = null,
    radioLoading: Boolean = false,
    radioError: String? = null,
): Map<String, Any?> = mapOf(
    "title" to state.current?.title,
    "channel" to state.current?.channel,
    "thumbnailUrl" to state.current?.thumbnailUrl,
    "videoId" to (state.current?.videoId ?: ""),
    "isVideo" to (state.current?.isVideo ?: false),
    "explicit" to (state.current?.explicit ?: false),
    "artistBrowseId" to state.current?.artistBrowseId,
    "albumBrowseId" to state.current?.albumBrowseId,
    "albumTitle" to state.current?.albumTitle,
    "artists" to artistsToList(state.current?.artists.orEmpty()),
    "durationMs" to state.durationMs,
    "positionMs" to positionMs,
    "isPlaying" to state.isPlaying,
    "isBuffering" to state.isBuffering,
    "isLoadingStream" to state.isLoadingStream,
    "isMixing" to state.isMixing,
    "mixingNextTitle" to state.mixingNextTitle,
    "mixingNextThumbnailUrl" to state.mixingNextThumbnailUrl,
    "mixingNextVideoId" to state.mixingNextVideoId,
    "mixProgress" to state.mixProgress.toDouble(),
    "isSeeking" to state.isSeeking,
    "repeatMode" to when (state.repeatMode) {
        RepeatMode.OFF -> 0
        RepeatMode.ALL -> 1
        RepeatMode.ONE -> 2
    },
    "shuffle" to state.shuffle,
    "playbackSpeed" to state.playbackSpeed.toDouble(),
    "volume" to state.volume.toDouble(),
    "isLiked" to state.isLiked,
    "currentIndex" to state.currentIndex,
    "queue" to state.queue.map { playerTrackToMap(it) },
    "formatInfo" to formatInfo,
    "radioActive" to radioActive,
    "radioTitle" to radioTitle,
    "radioLoading" to radioLoading,
    "radioError" to radioError
)

// Letra para Dart (SyncedLyricsView): líneas con tiempos y palabras
// con tiempos (las 5 fuentes ya se pidieron en paralelo en el repo).
fun lyricsResultToMap(result: LyricsResult): Map<String, Any?> = mapOf(
    "source" to result.source,
    "lines" to result.lines.map { line: LyricLine ->
        mapOf<String, Any?>(
            "text" to line.text,
            "startMs" to line.startMs,
            "endMs" to line.endMs,
            // Fase 3.11: cantante por línea (TTML `ttm:agent`,
            // null en LRC/YTM) y voces traseras (x-bg o paréntesis).
            "singer" to line.singer,
            "background" to line.background,
            "backgroundWords" to line.backgroundWords.map { word ->
                mapOf<String, Any?>(
                    "text" to word.text,
                    "startMs" to word.startMs,
                    "endMs" to word.endMs,
                    "syllables" to word.syllables.map { syllable ->
                        mapOf<String, Any?>(
                            "text" to syllable.text,
                            "startMs" to syllable.startMs,
                            "endMs" to syllable.endMs
                        )
                    }
                )
            },
            "words" to line.words.map { word ->
                mapOf<String, Any?>(
                    "text" to word.text,
                    "startMs" to word.startMs,
                    "endMs" to word.endMs,
                    // Fase 4.0 (barrido por sílaba): timing por sílaba
                    // del TTML de Apple, tal cual lo da el proveedor.
                    // Vacío = barrido por palabra.
                    "syllables" to word.syllables.map { syllable ->
                        mapOf<String, Any?>(
                            "text" to syllable.text,
                            "startMs" to syllable.startMs,
                            "endMs" to syllable.endMs
                        )
                    }
                )
            }
        )
    }
)

// Historial de reproducidas (DataStore, máx. 10): cada línea es
// id, título, canal, portada, url y duración separados por \t
// (mismo formato que MainViewModel.recentlyPlayed).
fun parseRecentlyPlayed(raw: String): List<MediaItem> =
    raw.lines()
        .filter { it.isNotBlank() }
        .mapNotNull { line ->
            val parts = line.split("\t")
            if (parts.size < 6) null else MediaItem(
                id = parts[0],
                title = parts[1],
                channel = parts[2],
                thumbnailUrl = parts[3],
                webpageUrl = parts[4],
                durationSeconds = parts[5].toLongOrNull() ?: 0L
            )
        }.take(10)
