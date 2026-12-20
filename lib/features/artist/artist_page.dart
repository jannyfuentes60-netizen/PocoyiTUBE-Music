import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/media.dart';
import '../../core/models/navigation_args.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/mornye_motion.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/collection_chrome.dart';
import '../../widgets/cover_hero.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/list_filter.dart';
import '../../widgets/song_actions.dart';
import '../../widgets/song_row.dart';
import '../downloads/download_sheet.dart';
import '../../widgets/pocoyi_pressable.dart';
import '../../widgets/pocoyi_icon.dart';

/// Perfil de artista (5.5), como el video del usuario: foto grande
/// de cabecera, botones liquid glass arriba, nombre centrado,
/// oyentes mensuales si YouTube Music los da, aleatorio / descargar
/// / favorito, último lanzamiento, Populares y álbumes/sencillos
/// reales del browse del artista.
class ArtistPage extends ConsumerStatefulWidget {
  const ArtistPage({super.key, required this.args});

  final ArtistPageArgs args;

  @override
  ConsumerState<ArtistPage> createState() => _ArtistPageState();
}

class _ArtistPageState extends ConsumerState<ArtistPage> {
  ArtistPageData? _page;
  bool _loading = true;
  bool _failed = false;
  bool _filterOpen = false;
  String _filter = '';

  void _toggleFilter() => setState(() {
    _filterOpen = !_filterOpen;
    if (!_filterOpen) _filter = '';
  });

  MediaItem get _seed => widget.args.item;
  MediaItem get _item => _page?.item ?? _seed;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    ArtistPageData? page;
    try {
      page = await ref.read(hostChannelProvider).getArtistPage(_seed);
    } catch (_) {
      page = null;
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = page == null;
      _page = page;
    });
  }

  void _shuffle() {
    final songs = _page?.topSongs ?? const <MediaItem>[];
    if (songs.isEmpty) return;
    final queue = List<MediaItem>.of(songs)..shuffle(math.Random());
    ref
        .read(hostChannelProvider)
        .playStream(
          queue.first,
          isVideo: queue.first.isVideo,
          queue: queue,
          orderedCollection: true,
        );
  }

  void _downloadPopular() {
    final songs = _page?.topSongs ?? const <MediaItem>[];
    if (songs.isEmpty) return;
    showDownloadSheet(
      context,
      ref,
      track: songs.first,
      albumTracks: songs,
      albumTitle: _item.title,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final library = ref.watch(userLibraryProvider);
    final item = _item;
    final isFavorite = library.isFavorite(item);
    final topSongs = _page?.topSongs ?? const <MediaItem>[];
    // 1.0.9+103: filtrar como BitChord también en el artista:
    // Populares y cada sección se filtran en vivo; al tocar, la
    // cola sigue siendo la completa de la sección.
    final filtering = foldFilterText(_filter).isNotEmpty;
    final visibleTopSongs = filterMediaItems(topSongs, _filter);
    final latest = _page?.latestRelease;
    final headerUrl = item.thumbnailUrl;
    final monthly = _page?.monthlyListeners.trim() ?? '';

    return Scaffold(
      body: Stack(
        children: <Widget>[
          CustomScrollView(
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: Stack(
                  children: <Widget>[
                    SizedBox(
                      height: 384,
                      width: double.infinity,
                      // La foto vuela desde la fila/tarjeta y se acomoda
                      // como cabecera ancha (radio -> 0). Si el browse
                      // trae otra foto, entra al cargar como antes.
                      child: CoverHero(
                        tag: widget.args.heroTag,
                        radius: 0,
                        otherRadius: widget.args.heroFromRadius ?? 26,
                        imageUrl: headerUrl,
                        // Nunca cabecera negra vacía: sin foto va
                        // degradado con personita.
                        child: headerUrl == null || headerUrl.isEmpty
                            ? DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: <Color>[
                                      theme.colorScheme.surfaceContainerHigh,
                                      theme.scaffoldBackgroundColor,
                                    ],
                                  ),
                                ),
                                child: PocoyiIcon(
                                  CupertinoIcons.person_crop_circle_fill,
                                  size: 120,
                                  color: theme.colorScheme.onSurfaceVariant
                                      .withValues(alpha: 0.6),
                                ),
                              )
                            : CoverImage(
                                url: headerUrl,
                                iconSize: 84,
                                fit: BoxFit.cover,
                              ),
                      ),
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: <Color>[
                              Colors.black.withValues(alpha: 0.28),
                              Colors.transparent,
                              theme.scaffoldBackgroundColor.withValues(
                                alpha: 0.72,
                              ),
                              theme.scaffoldBackgroundColor,
                            ],
                            stops: const <double>[0, 0.34, 0.78, 1],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 24,
                      right: 24,
                      bottom: 18,
                      child: Column(
                        children: <Widget>[
                          Text(
                            item.title.trim().isNotEmpty
                                ? item.title
                                : item.channel,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontSize: 35,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                            ),
                          ),
                          if (monthly.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 4),
                            Text(
                              monthly,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 15,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 6, 24, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      _ArtistAction(
                        icon: CupertinoIcons.shuffle,
                        label: context.s.shuffle,
                        onPressed: topSongs.isEmpty ? null : _shuffle,
                      ),
                      const SizedBox(width: 28),
                      _ArtistAction(
                        icon: CupertinoIcons.arrow_down_circle,
                        label: context.s.download,
                        onPressed: topSongs.isEmpty ? null : _downloadPopular,
                      ),
                      const SizedBox(width: 28),
                      _ArtistAction(
                        icon: isFavorite
                            ? CupertinoIcons.star_fill
                            : CupertinoIcons.star,
                        label: context.s.favorite,
                        selected: isFavorite,
                        onPressed: () {
                          final nowFavorite = ref
                              .read(userLibraryProvider.notifier)
                              .toggleFavorite(item);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                nowFavorite
                                    ? context.s.addedToFavorites
                                    : context.s.removedFromFavorites,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              if (_filterOpen)
                SliverToBoxAdapter(
                  child: ListFilterField(
                    query: _filter,
                    onChanged: (value) => setState(() => _filter = value),
                    onCancel: _toggleFilter,
                  ),
                ),
              if (_loading)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Column(
                      children: <Widget>[
                        const CupertinoActivityIndicator(radius: 13),
                        const SizedBox(height: 12),
                        Text(context.s.loadingArtist),
                      ],
                    ),
                  ),
                )
              else if (_failed)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: <Widget>[
                        PocoyiIcon(
                          CupertinoIcons.person_crop_circle_badge_exclam,
                          size: 44,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          context.s.couldNotOpenArtist,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            OutlinedButton(
                              onPressed: () => Navigator.of(context).maybePop(),
                              child: Text(context.s.back),
                            ),
                            const SizedBox(width: 12),
                            FilledButton(
                              onPressed: _load,
                              child: Text(context.s.retry),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                )
              else ...<Widget>[
                if (latest != null &&
                    (!filtering ||
                        mediaMatchesFilter(latest, _filter))) ...<Widget>[
                  SliverToBoxAdapter(
                    child: _SectionTitle(context.s.latestRelease),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Material(
                        color: theme.colorScheme.surfaceContainerHigh
                            .withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(18),
                        child: PocoyiPressable(
                          visualOnly: true,
                          pressedScale: 0.99,
                          highlightAlpha: 0.04,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => openMediaItem(
                              context,
                              ref,
                              latest,
                              heroTag: coverHeroTag('artist-latest', latest),
                              heroFromRadius: 12,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: <Widget>[
                                  CoverHero(
                                    tag: latest.browseId == null
                                        ? null
                                        : coverHeroTag('artist-latest', latest),
                                    radius: 12,
                                    otherRadius: 16,
                                    imageUrl: latest.thumbnailUrl,
                                    child: CoverImage.forItem(
                                      latest,
                                      width: 82,
                                      height: 82,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        ExplicitTitle(
                                          title: latest.title,
                                          explicit: latest.explicit,
                                          maxLines: 2,
                                          style: const TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          <String>[
                                            if (latest.year != null)
                                              '${latest.year}',
                                            if (latest.kind == 'single')
                                              context.s.single
                                            else if (latest.isAlbum)
                                              context.s.album,
                                            if (latest.channel.isNotEmpty)
                                              latest.channel,
                                          ].join(' • '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (latest.browseId == null)
                                    SongMenuButton(
                                      item: latest,
                                      onDownload: (item) => showDownloadSheet(
                                        context,
                                        ref,
                                        track: item,
                                      ),
                                    )
                                  else
                                    Builder(
                                      builder: (buttonContext) => IconButton(
                                        icon: const PocoyiIcon(
                                          CupertinoIcons.ellipsis,
                                        ),
                                        tooltip: context.s.moreOptions,
                                        onPressed: () {
                                          final box = buttonContext
                                              .findRenderObject();
                                          final anchor = box is RenderBox
                                              ? box.localToGlobal(
                                                  box.size.center(Offset.zero),
                                                )
                                              : const Offset(320, 300);
                                          showCollectionContextMenu(
                                            context,
                                            ref,
                                            latest,
                                            anchor: anchor,
                                          );
                                        },
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                if (visibleTopSongs.isNotEmpty) ...<Widget>[
                  SliverToBoxAdapter(
                    child: _SectionTitle(
                      context.s.popular,
                      onSeeAll: !filtering && topSongs.length > 5
                          ? () => _openSectionAll(
                              context.s.popular,
                              topSongs,
                              isList: true,
                            )
                          : null,
                    ),
                  ),
                  SliverFixedExtentList.builder(
                    itemExtent: SongRow.height,
                    addAutomaticKeepAlives: false,
                    itemCount: filtering
                        ? visibleTopSongs.length
                        : (visibleTopSongs.length > 5
                              ? 5
                              : visibleTopSongs.length),
                    itemBuilder: (context, index) {
                      final song = visibleTopSongs[index];
                      return SongRow(
                        key: ValueKey('artist-top-${song.id}-$index'),
                        item: song,
                        number: topSongs.indexOf(song) + 1,
                        queue: topSongs,
                        onTap: () => ref
                            .read(hostChannelProvider)
                            .playStream(
                              song,
                              isVideo: song.isVideo,
                              queue: topSongs,
                              orderedCollection: true,
                            ),
                      );
                    },
                  ),
                ],
                for (final section in _page?.sections ?? const <HomeSection>[])
                  if (!_isTopSongsSection(section.title) &&
                      (!filtering ||
                          filterMediaItems(
                            section.items,
                            _filter,
                          ).isNotEmpty)) ...<Widget>[
                    SliverToBoxAdapter(
                      child: _SectionTitle(
                        section.title,
                        onSeeAll:
                            !filtering &&
                                section.items.length > (section.isList ? 5 : 6)
                            ? () => _openSectionAll(
                                section.title,
                                section.items,
                                isList: section.isList,
                              )
                            : null,
                      ),
                    ),
                    if (section.isList)
                      // 1.0.8+92: sección lista como sliver perezoso de
                      // extent fijo (antes Column ansiosa de 5 SongRow
                      // dentro de SliverToBoxAdapter, sin keys y con la
                      // cola recalculada por fila: where+toList ×2).
                      SliverFixedExtentList.builder(
                        itemExtent: SongRow.height,
                        addAutomaticKeepAlives: false,
                        itemCount: () {
                          final visible = filterMediaItems(
                            section.items,
                            _filter,
                          ).length;
                          return filtering
                              ? visible
                              : (visible > 5 ? 5 : visible);
                        }(),
                        itemBuilder: (context, entryIndex) {
                          final entry = filterMediaItems(
                            section.items,
                            _filter,
                          )[entryIndex];
                          final heroTag = entry.browseId == null
                              ? null
                              : coverHeroTag(
                                  'artist-section-${identityHashCode(section)}:$entryIndex',
                                  entry,
                                );
                          return SongRow(
                            key: ValueKey(
                              'artist-section-${entry.browseId ?? entry.id}-$entryIndex',
                            ),
                            item: entry,
                            heroTag: heroTag,
                            queue: section.songQueue,
                            onTap: () => openMediaItem(
                              context,
                              ref,
                              entry,
                              queue: section.songQueue,
                              orderedCollection: true,
                              heroTag: heroTag,
                              heroFromRadius: entry.isArtist ? 26 : 8,
                            ),
                          );
                        },
                      )
                    else
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: 176,
                          child: ListView.builder(
                            addAutomaticKeepAlives: false,
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            itemExtent: 146,
                            itemCount: () {
                              final visible = filterMediaItems(
                                section.items,
                                _filter,
                              ).length;
                              return filtering
                                  ? visible
                                  : (visible > 6 ? 6 : visible);
                            }(),
                            itemBuilder: (context, index) {
                              final entry = filterMediaItems(
                                section.items,
                                _filter,
                              )[index];
                              return Padding(
                                padding: const EdgeInsets.only(right: 14),
                                child: _ArtistShelfCard(
                                  key: ValueKey(
                                    'artist-shelf-${entry.browseId ?? entry.id}-$index',
                                  ),
                                  item: entry,
                                  origin:
                                      'artist-shelf-${identityHashCode(section)}:$index',
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                  ],
                if (filtering &&
                    visibleTopSongs.isEmpty &&
                    (_page?.sections ?? const <HomeSection>[]).every(
                      (section) =>
                          _isTopSongsSection(section.title) ||
                          filterMediaItems(section.items, _filter).isEmpty,
                    ) &&
                    (latest == null || !mediaMatchesFilter(latest, _filter)))
                  SliverToBoxAdapter(
                    child: ListFilterEmpty(
                      query: _filter,
                      onClear: () => setState(() => _filter = ''),
                    ),
                  ),
                if (!filtering &&
                    (_page?.description.trim().isNotEmpty ??
                        false)) ...<Widget>[
                  SliverToBoxAdapter(
                    child: _SectionTitle(context.s.aboutArtist),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                      child: Text(
                        _page!.description.trim(),
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.45,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
              const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
            ],
          ),
          // Regresar + compartir/••• pegados arriba acompañando el
          // scroll del artista, sobre la foto y el contenido.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: CollectionTopBar(
              onFilter: _toggleFilter,
              filterActive: _filterOpen,
              onShare: () => unawaited(shareMediaItem(context, ref, item)),
              onMenu: (anchor) => showCollectionContextMenu(
                context,
                ref,
                item,
                anchor: anchor,
                tracks: topSongs,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openSectionAll(
    String title,
    List<MediaItem> items, {
    required bool isList,
  }) {
    // 1.0.8+92: fijar el cromo DESPUÉS del primer frame de la
    // ruta; hacerlo antes reconstruía la barra en el mismo frame
    // del toque que construye Ver todo.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(chromePinnedProvider.notifier).set(true);
      ref.read(chromeCollapsedProvider.notifier).set(false);
    });
    Navigator.of(context)
        .push<void>(
          SteadyPageRoute<void>(
            opaque: true,
            transitionDuration: const Duration(milliseconds: 340),
            reverseTransitionDuration: const Duration(milliseconds: 300),
            pageBuilder: (context, animation, secondaryAnimation) =>
                _ArtistSectionAllPage(
                  title: title,
                  items: items,
                  isList: isList,
                ),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
                  // 1.0.8+92: sin fundido de página entera; curva
                  // creada una vez, no por tick.
                  return MornyeSlideTransition(
                    animation: animation,
                    begin: const Offset(0.08, 0),
                    child: ColoredBox(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      child: child,
                    ),
                  );
                },
          ),
        )
        .then((_) {
          if (mounted) {
            ref.read(chromePinnedProvider.notifier).set(false);
          }
        });
  }

  bool _isTopSongsSection(String title) {
    final lower = title.toLowerCase();
    return lower.contains('escuchadas') || lower.contains('top songs');
  }
}

class _ArtistAction extends StatelessWidget {
  const _ArtistAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        GlassCircleButton(
          icon: icon,
          tooltip: label,
          selected: selected,
          onPressed: onPressed,
        ),
        const SizedBox(height: 5),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.onSeeAll});

  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 12, 10),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
          ),
          if (onSeeAll != null)
            TextButton(
              onPressed: onSeeAll,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(context.s.viewAll),
                  const SizedBox(width: 2),
                  const PocoyiIcon(CupertinoIcons.chevron_right, size: 14),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Ventana "Ver todo" de una sección del artista: todos los
/// elementos que la fuente entregó, en su orden, con scroll completo.
class _ArtistSectionAllPage extends ConsumerStatefulWidget {
  const _ArtistSectionAllPage({
    required this.title,
    required this.items,
    required this.isList,
  });

  final String title;
  final List<MediaItem> items;
  final bool isList;

  @override
  ConsumerState<_ArtistSectionAllPage> createState() =>
      _ArtistSectionAllPageState();
}

class _ArtistSectionAllPageState extends ConsumerState<_ArtistSectionAllPage> {
  bool _filterOpen = false;
  String _filter = '';

  void _toggleFilter() => setState(() {
    _filterOpen = !_filterOpen;
    if (!_filterOpen) _filter = '';
  });

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final items = widget.items;
    final isList = widget.isList;
    final songs = items.where((e) => e.browseId == null).toList();
    // 1.0.9+103: Ver todo también filtra (lista o cuadrícula);
    // la cola al tocar sigue siendo la completa.
    final visible = filterMediaItems(items, _filter);
    return Scaffold(
      body: Stack(
        children: <Widget>[
          CustomScrollView(
            slivers: <Widget>[
              DetailTopBarSliver(
                title: title,
                onFilter: _toggleFilter,
                filterActive: _filterOpen,
              ),
              if (_filterOpen)
                SliverToBoxAdapter(
                  child: ListFilterField(
                    query: _filter,
                    onChanged: (value) => setState(() => _filter = value),
                    onCancel: _toggleFilter,
                  ),
                ),
              if (visible.isEmpty)
                SliverToBoxAdapter(
                  child: ListFilterEmpty(
                    query: _filter,
                    onClear: () => setState(() => _filter = ''),
                  ),
                )
              else if (isList)
                SliverFixedExtentList.builder(
                  itemExtent: SongRow.height,
                  addAutomaticKeepAlives: false,
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final item = visible[index];
                    return SongRow(
                      key: ValueKey('artist-all-${item.id}-$index'),
                      item: item,
                      number: items.indexOf(item) + 1,
                      queue: songs,
                      onTap: () => openMediaItem(
                        context,
                        ref,
                        item,
                        queue: songs,
                        orderedCollection: true,
                      ),
                    );
                  },
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverLayoutBuilder(
                    builder: (context, constraints) {
                      final width = constraints.crossAxisExtent;
                      final columns = width >= 760
                          ? 4
                          : width >= 540
                          ? 3
                          : 2;
                      final cellWidth = (width - (columns - 1) * 14) / columns;
                      return SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisSpacing: 20,
                          crossAxisSpacing: 14,
                          mainAxisExtent: cellWidth + 54,
                        ),
                        addAutomaticKeepAlives: false,
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final item = visible[index];
                          return _ArtistShelfCard(
                            key: ValueKey(
                              'artist-all-${item.browseId ?? item.id}-$index',
                            ),
                            item: item,
                            origin: 'artist-all-$title:$index',
                            coverSize: cellWidth,
                          );
                        },
                      );
                    },
                  ),
                ),
              const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
            ],
          ),
        ],
      ),
    );
  }
}

class _ArtistShelfCard extends ConsumerWidget {
  const _ArtistShelfCard({
    super.key,
    required this.item,
    required this.origin,
    this.coverSize = 132,
  });

  final MediaItem item;
  final String origin;
  final double coverSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return SizedBox(
      width: coverSize,
      child: PocoyiPressable(
        visualOnly: true,
        pressedScale: 0.99,
        highlightAlpha: 0.04,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => openMediaItem(
            context,
            ref,
            item,
            heroTag: coverHeroTag(origin, item),
            heroFromRadius: item.isArtist ? coverSize / 2 : 14,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Stack(
                children: <Widget>[
                  CoverHero(
                    tag: item.browseId == null
                        ? null
                        : coverHeroTag(origin, item),
                    radius: item.isArtist ? coverSize / 2 : 14,
                    otherRadius: item.isArtist ? 0 : 16,
                    imageUrl: item.thumbnailUrl,
                    child: CoverImage.forItem(
                      item,
                      width: coverSize,
                      height: coverSize,
                      borderRadius: BorderRadius.circular(
                        item.isArtist ? coverSize / 2 : 14,
                      ),
                    ),
                  ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: item.browseId == null
                        ? SongMenuButton(item: item, glass: true, glassSize: 38)
                        : Builder(
                            builder: (buttonContext) => GlassCircleButton(
                              icon: CupertinoIcons.ellipsis,
                              tooltip: context.s.moreOptions,
                              size: 38,
                              samplesBackdrop: false,
                              onPressed: () {
                                final box = buttonContext.findRenderObject();
                                final anchor = box is RenderBox
                                    ? box.localToGlobal(
                                        box.size.center(Offset.zero),
                                      )
                                    : const Offset(320, 300);
                                showCollectionContextMenu(
                                  context,
                                  ref,
                                  item,
                                  anchor: anchor,
                                );
                              },
                            ),
                          ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              ExplicitTitle(
                title: item.title,
                explicit: item.explicit,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                item.subtitle ??
                    (item.year != null ? '${item.year}' : item.channel),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
