package djfaraon.pocoyitube.music.host

import djfaraon.pocoyitube.music.data.local.DownloadEntity
import djfaraon.pocoyitube.music.data.ytdlp.YoutubeDlRepository.HomeSection
import djfaraon.pocoyitube.music.model.DownloadStatus
import djfaraon.pocoyitube.music.model.MediaItem

// Inicio estilo Mornye (lib/screens/home_tab.dart, home_tab_intro.dart,
// home_tab_quick.dart): Top Picks for You / Recently Played / Quick play /
// Añadidos recientemente / Recommended for you en el orden de Edit Home,
// y después las secciones reales de YouTube Music en el orden del
// servidor. Solo datos reales; una sección sin contenido no deja hueco:
// desaparece. Sin Spotify ni Deezer.
//
// Copia EXACTA de la lógica de DiscoverScreen.kt (líneas 160-272) +
// MainViewModel.recentlyPlayed / parseHomeLayout, sin Compose: el host
// compone las secciones y Dart solo las pinta.

/** Una entrada del layout del inicio (Edit Home, Mornye §3.4). */
data class HomeLayoutEntry(val id: String, val visible: Boolean)

/** Ids de sección del inicio (orden de fábrica de Mornye, §3.2). */
object HomeSectionIds {
    const val TOP_PICKS = "topPicks"
    const val RECENTLY_PLAYED = "recentlyPlayed"
    const val QUICK_PLAY = "quickPlay"
    const val RECENTLY_ADDED = "recentlyAdded"
    const val RECOMMENDED = "recommended"

    val DEFAULT_ORDER = listOf(
        TOP_PICKS, RECENTLY_PLAYED, QUICK_PLAY, RECENTLY_ADDED, RECOMMENDED
    )
}

/**
 * Layout del inicio (v1.12.0, Edit Home de Mornye): orden + visibilidad
 * de las 5 secciones. Se guarda como ids separados por coma; los
 * ocultos llevan "-" delante. Ids desconocidos se ignoran; los que
 * faltan se añaden visibles al final.
 */
fun parseHomeLayout(raw: List<String>): List<HomeLayoutEntry> {
    val known = HomeSectionIds.DEFAULT_ORDER
    val parsed = raw.mapNotNull { token ->
        val hidden = token.startsWith("-")
        val id = token.removePrefix("-")
        if (id in known) HomeLayoutEntry(id, !hidden) else null
    }
    val missing = known.filter { id -> parsed.none { it.id == id } }
        .map { HomeLayoutEntry(it, true) }
    return parsed + missing
}

/** Una tarjeta del inicio: stream de YT Music o archivo local. */
sealed interface HomeCardItem {
    val title: String
    val channel: String
    val thumbnailUrl: String
    val key: String

    data class Stream(val media: MediaItem) : HomeCardItem {
        override val title get() = media.title
        override val channel get() = media.channel
        override val thumbnailUrl get() = media.thumbnailUrl
        override val key get() = "stream_${media.id}"
    }

    data class Local(val entity: DownloadEntity) : HomeCardItem {
        override val title get() = entity.title
        override val channel get() = entity.channel
        override val thumbnailUrl get() = entity.thumbnailUrl
        override val key get() = "local_${entity.id}"
    }
}

/** Una sección del inicio ya compuesta, lista para mandar a Dart. */
data class ComposedSection(
    val title: String,
    val items: List<HomeCardItem>,
    val source: String = "",
    val isList: Boolean = false,
    val kind: String
)

private const val LOCAL_ID_PREFIX = "local:"

private fun isVideoSection(title: String): Boolean {
    val lower = title.lowercase()
    return lower.contains("video") || lower.contains("vídeo")
}

/**
 * Compone las secciones del inicio Mornye a partir de las secciones
 * reales de YouTube Music, el historial de reproducidas, las descargas
 * y el layout guardado. Reglas (copia de DiscoverScreen.kt):
 *
 * - Top Picks: la sección de mixes de YT Music (si la hay; si no, la
 *   primera estantería de carrusel) intercalada con hasta 3 locales.
 * - Recently Played: historial real, máx. 10.
 * - Quick play: 9 canciones, rotación diaria sobre Biblioteca + feed.
 * - Añadidos recientemente: Biblioteca por fecha, máx. 10.
 * - Recommended: el feed reordenado por aprendizaje local (máx. 3 por
 *   artista; 12).
 * - Las secciones de YT Music que ya se usaron para Top Picks no se
 *   repiten como estantería aparte (los mixes viven DENTRO de Top
 *   Picks).
 */
suspend fun composeHomeSections(
    ytmSections: List<HomeSection>,
    history: List<MediaItem>,
    downloads: List<DownloadEntity>,
    layout: List<HomeLayoutEntry>
): List<ComposedSection> {
    // Biblioteca real: descargas completadas, las más nuevas primero.
    val completedDownloads = downloads
        .filter { DownloadStatus.fromValue(it.status) == DownloadStatus.COMPLETED }
        .sortedByDescending { it.createdAt }

    // Las locales del historial se abren como archivo local, no como
    // stream: el id "local:<entityId>" las delata.
    fun toHomeItem(item: MediaItem): HomeCardItem? {
        return if (item.id.startsWith(LOCAL_ID_PREFIX)) {
            downloads.firstOrNull { "$LOCAL_ID_PREFIX${it.id}" == item.id }
                ?.let { HomeCardItem.Local(it) }
        } else {
            HomeCardItem.Stream(item)
        }
    }

    // Top Picks for You (Mornye §3.3): la sección de mixes de YT
    // Music (si la hay; si no, la primera estantería de carrusel)
    // intercalada con hasta 3 de la Biblioteca.
    val mixesSection = ytmSections.firstOrNull {
        !it.isList && it.title.contains("mix", ignoreCase = true)
    } ?: ytmSections.firstOrNull { !it.isList }
    val topPicks = run {
        val streams = mixesSection?.items
            ?.filter { it.browseId == null }
            ?.take(8)
            ?.map { HomeCardItem.Stream(it) }
            .orEmpty()
        val library = completedDownloads.take(3).map { HomeCardItem.Local(it) }
        if (streams.isEmpty() && library.isEmpty()) return@run emptyList<HomeCardItem>()
        val out = mutableListOf<HomeCardItem>()
        var libIdx = 0
        streams.forEachIndexed { index, item ->
            out += item
            if ((index + 1) % 2 == 0 && libIdx < library.size) {
                out += library[libIdx++]
            }
        }
        while (libIdx < library.size) out += library[libIdx++]
        out
    }

    // Recently Played (Mornye §3.3): historial real, máx. 10.
    val recentlyPlayedItems = history.mapNotNull { toHomeItem(it) }.take(10)

    // Quick play (Mornye home_tab_quick.dart): 9 canciones, rotación
    // diaria sobre la Biblioteca + el feed.
    val quickPlayItems = run {
        val pool = mutableListOf<HomeCardItem>()
        pool += completedDownloads.map { HomeCardItem.Local(it) }
        ytmSections.firstOrNull { !it.isList }?.items
            ?.filter { it.browseId == null }
            ?.map { HomeCardItem.Stream(it) }
            ?.let { pool += it }
        if (pool.isEmpty()) return@run emptyList<HomeCardItem>()
        val day = System.currentTimeMillis() / 86_400_000L
        val start = ((day * 31) % pool.size).toInt()
        val picked = (0 until 9).map { pool[(start + it) % pool.size] }
        picked.distinctBy { it.key }
    }

    // Añadidos recientemente (Mornye §3.3): Biblioteca por fecha.
    val recentlyAddedItems = completedDownloads.take(10).map { HomeCardItem.Local(it) }

    // Recommended for you (Mornye §3.3): el feed de YT Music
    // reordenado por aprendizaje local — las canciones cuyo canal
    // aparece en el historial suben; máx. 3 por artista; 12.
    val recommendedItems = run {
        val channelScore = history.groupingBy { it.channel }.eachCount()
        val pool = ytmSections
            .filter { !isVideoSection(it.title) }
            .flatMap { it.items }
            .filter { it.browseId == null }
            .distinctBy { it.id }
        val perArtist = mutableMapOf<String, Int>()
        pool.sortedWith(
            compareByDescending<MediaItem> { channelScore[it.channel] ?: 0 }
                .thenBy { pool.indexOf(it) }
        ).filter { item ->
            val count = perArtist.getOrDefault(item.channel, 0)
            if (count >= 3) false else {
                perArtist[item.channel] = count + 1
                true
            }
        }.take(12).map { HomeCardItem.Stream(it) }
    }

    // Las secciones de YT Music que ya se usaron para Top Picks no
    // se repiten como estantería aparte (en Mornye los mixes viven
    // DENTRO de Top Picks).
    val ytmRest = ytmSections.filter { it !== mixesSection }

    // Las 5 secciones Mornye, solo las que tienen contenido.
    val mornyeSections = mapOf(
        HomeSectionIds.TOP_PICKS to ComposedSection(
            title = "Top Picks for You",
            items = topPicks,
            kind = "topPicks"
        ),
        HomeSectionIds.RECENTLY_PLAYED to ComposedSection(
            title = "Recently Played",
            items = recentlyPlayedItems,
            kind = "recentlyPlayed"
        ),
        HomeSectionIds.QUICK_PLAY to ComposedSection(
            title = "Quick play",
            items = quickPlayItems,
            kind = "quickPlay"
        ),
        HomeSectionIds.RECENTLY_ADDED to ComposedSection(
            title = "Añadidos recientemente",
            items = recentlyAddedItems,
            kind = "recentlyAdded"
        ),
        HomeSectionIds.RECOMMENDED to ComposedSection(
            title = "Recommended for you",
            items = recommendedItems,
            kind = "recommended"
        )
    )

    // Orden final: los ids visibles del layout en orden → las 5
    // secciones Mornye que tengan contenido → luego las secciones
    // de YT Music en el orden del servidor.
    val out = mutableListOf<ComposedSection>()
    val emitted = mutableSetOf<String>()
    layout.filter { it.visible }.forEach { entry ->
        val section = mornyeSections[entry.id]
        if (section != null && section.items.isNotEmpty()) {
            out += section
            emitted += entry.id
        }
    }
    // Por si el layout no trae algún id (no debería pasar:
    // parseHomeLayout completa los que faltan), las secciones con
    // contenido que no se emitieron van después, en orden de fábrica.
    HomeSectionIds.DEFAULT_ORDER.forEach { id ->
        if (id !in emitted) {
            val section = mornyeSections[id]
            if (section != null && section.items.isNotEmpty()) {
                out += section
                emitted += id
            }
        }
    }
    ytmRest.forEach { section ->
        out += ComposedSection(
            title = section.title,
            items = section.items.map { HomeCardItem.Stream(it) },
            source = section.source,
            isList = section.isList,
            kind = if (section.isList) "ytmList" else "ytmShelf"
        )
    }
    return out
}
