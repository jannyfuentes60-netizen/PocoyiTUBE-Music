import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/media.dart';
import '../../core/models/navigation_args.dart';
import '../../core/providers/providers.dart';
import '../../widgets/bottom_clearance.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../core/theme/mornye_tokens.dart';
import '../../widgets/collection_chrome.dart';
import '../../widgets/cover_hero.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/list_filter.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/material_shapes.dart';
import '../../widgets/song_actions.dart';
import '../../widgets/song_row.dart';
import '../downloads/download_sheet.dart';
import '../transitions/transition_editor.dart';
import '../../widgets/pocoyi_icon.dart';

export '../../core/models/navigation_args.dart' show AlbumPageArgs;

class AlbumPageNoArgs extends StatelessWidget {
  const AlbumPageNoArgs({super.key});

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: Text(context.s.couldNotOpenAlbum)));
}

/// Álbum/playlist (5.5): fondo teñido de la portada, botones liquid
/// glass arriba, portada grande centrada, título, artista, año,
/// favorito, **Escuchar**, **Descargar** todo y pistas numeradas
/// con E y tres puntos. También abre listas propias en vivo.
class AlbumPage extends ConsumerStatefulWidget {
  const AlbumPage({super.key, required this.args});

  final CollectionPageArgs args;

  @override
  ConsumerState<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends ConsumerState<AlbumPage> {
  late MediaItem _item;
  late List<MediaItem> _tracks;
  String? _description;
  bool _loading = false;
  bool _loadFailed = false;
  bool _mixMode = false;
  bool _filterOpen = false;
  String _filter = '';

  void _toggleFilter() => setState(() {
    _filterOpen = !_filterOpen;
    if (!_filterOpen) _filter = '';
  });

  bool get _isUserPlaylist => widget.args.userPlaylistId != null;

  @override
  void initState() {
    super.initState();
    _item = widget.args.item;
    _tracks = widget.args.tracks;
    if (!_isUserPlaylist && _item.browseId != null) unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    final page = await ref.read(hostChannelProvider).getCollection(_item);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (page == null) {
        _loadFailed = _tracks.isEmpty;
      } else {
        _item = page.item.copyWith(
          thumbnailUrl: page.item.thumbnailUrl ?? _item.thumbnailUrl,
          channel: page.item.channel.isEmpty
              ? _item.channel
              : page.item.channel,
        );
        if (page.tracks.isNotEmpty || _tracks.isEmpty) _tracks = page.tracks;
        _description = page.description;
      }
    });
  }

  void _playAll(List<MediaItem> tracks, {bool shuffle = false}) {
    if (tracks.isEmpty) return;
    final queue = shuffle
        ? (List<MediaItem>.of(tracks)..shuffle(math.Random()))
        : tracks;
    ref
        .read(hostChannelProvider)
        .playStream(
          queue.first,
          isVideo: queue.first.isVideo,
          queue: queue,
          orderedCollection: true,
        );
  }

  void _downloadAll(MediaItem item, List<MediaItem> tracks) {
    if (tracks.isEmpty) return;
    showDownloadSheet(
      context,
      ref,
      track: tracks.first,
      albumTracks: tracks,
      albumTitle: item.title,
      collectionExplicit: item.explicit,
    );
  }

  String _metaLine(MediaItem item, List<MediaItem> tracks) {
    return <String>[
      if (item.year != null) '${item.year}',
      if (_isUserPlaylist)
        context.s.playlist
      else if (item.isAlbum)
        item.kind == 'single' ? context.s.single : context.s.album
      else if (item.isPlaylist)
        context.s.playlist,
      if (tracks.isNotEmpty) context.s.trackCount(tracks.length),
    ].join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final library = ref.watch(userLibraryProvider);
    var item = _item;
    var tracks = _tracks;
    if (_isUserPlaylist) {
      final playlist = library.playlistById(widget.args.userPlaylistId!);
      if (playlist != null) {
        tracks = playlist.tracks;
        item = MediaItem(
          id: playlist.id,
          title: playlist.name,
          channel: context.s.myPlaylists,
          thumbnailUrl: playlist.coverTrack?.thumbnailUrl,
          kind: 'playlist',
        );
      }
    }
    // 1.0.8+92: el mapa de transiciones se lee UNA vez aquí; antes
    // cada fila visible hacía ref.watch(...notifier).forPair dentro
    // del itemBuilder (suscripción por fila al deslizar en modo Mix).
    final transitions = _mixMode
        ? ref.watch(customTransitionsProvider)
        : const <String, CustomTransition>{};
    final isFavorite = library.isFavorite(item);
    final coverUrl = item.thumbnailUrl ?? tracks.firstOrNull?.thumbnailUrl;
    final meta = _metaLine(item, tracks);
    // 1.0.9+103: filtrar como BitChord también en álbum/EP/
    // single/playlist. La lista visible se filtra; Escuchar,
    // Descargar y la cola al tocar siguen con la lista completa.
    final filtering = foldFilterText(_filter).isNotEmpty;
    // Índices originales calculados una vez por build (numeración
    // real al filtrar sin buscar por fila al deslizar).
    final visibleIndices = filtering
        ? <int>[
            for (var i = 0; i < tracks.length; i++)
              if (mediaMatchesFilter(tracks[i], _filter)) i,
          ]
        : List<int>.generate(tracks.length, (i) => i);
    final visibleTracks = <MediaItem>[
      for (final i in visibleIndices) tracks[i],
    ];
    final material = isMaterialExpressive(context);
    // +139 Material: estadísticas reales de la colección (solo se
    // pintan en Material; en vidrio la línea meta es la de siempre).
    final totalDurationMs = tracks.fold<int>(
      0,
      (sum, track) =>
          sum + ((track.durationMs ?? 0) > 0 ? track.durationMs! : 0),
    );
    final distinctArtists = tracks
        .map((track) => track.channel.trim().toLowerCase())
        .where((channel) => channel.isNotEmpty)
        .toSet()
        .length;
    final explicitCount = tracks.where((track) => track.explicit).length;
    final canMix = (_isUserPlaylist || item.isPlaylist) && tracks.length >= 2;
    void toggleFavorite() {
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
    }

    // En Material las pistas viven en una caja agrupada radio 28;
    // la lista sigue perezosa con extent fijo, sin medir filas.
    Widget groupedTracks(Widget sliver) => material
        ? SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: DecoratedSliver(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(20),
              ),
              sliver: SliverPadding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                sliver: sliver,
              ),
            ),
          )
        : sliver;

    return Scaffold(
      body: _AlbumBackground(
        material: material,
        imageUrl: coverUrl,
        child: CustomScrollView(
          slivers: <Widget>[
            CollectionTopBarSliver(
              onFilter: _toggleFilter,
              filterActive: _filterOpen,
              onShare: () => unawaited(shareMediaItem(context, ref, item)),
              onMenu: (anchor) => showCollectionContextMenu(
                context,
                ref,
                item,
                anchor: anchor,
                tracks: tracks,
                extraActions: _isUserPlaylist
                    ? <SongMenuExtraAction>[
                        SongMenuExtraAction(
                          icon: CupertinoIcons.pencil,
                          label: context.s.renamePlaylist,
                          onPressed: () async {
                            final name = await promptPlaylistName(
                              context,
                              initial: item.title,
                              rename: true,
                            );
                            if (name == null || !mounted) return;
                            ref
                                .read(userLibraryProvider.notifier)
                                .renamePlaylist(
                                  widget.args.userPlaylistId!,
                                  name,
                                );
                          },
                        ),
                        SongMenuExtraAction(
                          icon: CupertinoIcons.trash,
                          label: context.s.deletePlaylist,
                          destructive: true,
                          onPressed: () {
                            ref
                                .read(userLibraryProvider.notifier)
                                .deletePlaylist(widget.args.userPlaylistId!);
                            Navigator.of(context).maybePop();
                          },
                        ),
                      ]
                    : const <SongMenuExtraAction>[],
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  material ? 16 : 24,
                  material ? 4 : 8,
                  material ? 16 : 24,
                  0,
                ),
                child: _ExpressiveGroupedHeader(
                  material: material,
                  child: Column(
                    children: <Widget>[
                      RepaintBoundary(
                        // La sombra va DENTRO del Hero: fuera, el cuadro
                        // de sombra ya estaba pintado donde aterriza la
                        // portada mientras volaba y se veía doble.
                        child: CoverHero(
                          tag: widget.args.heroTag,
                          radius: material
                              ? 28
                              : PocoyiDesign.detailCoverRadius,
                          otherRadius: widget.args.heroFromRadius ?? 10,
                          imageUrl: coverUrl,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                material ? 24 : 16,
                              ),
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: material ? 0.28 : 0.38,
                                  ),
                                  blurRadius: material ? 32 : 28,
                                  offset: Offset(0, material ? 12 : 14),
                                ),
                              ],
                            ),
                            child: CoverImage(
                              url: coverUrl,
                              width: material ? 232 : 250,
                              height: material ? 232 : 250,
                              borderRadius: BorderRadius.circular(
                                material ? 24 : PocoyiDesign.detailCoverRadius,
                              ),
                              iconSize: 72,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      ExplicitTitle(
                        title: item.title,
                        explicit: item.explicit,
                        maxLines: 2,
                        style: material
                            ? theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              )
                            : theme.textTheme.titleLarge?.copyWith(
                                fontSize: 27,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                              ),
                      ),
                      if (item.channel.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 4),
                        GestureDetector(
                          onTap: _isUserPlaylist
                              ? null
                              : () => unawaited(
                                  openArtistForSong(context, ref, item),
                                ),
                          child: Text(
                            item.channel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: material ? 16 : 17,
                              fontWeight: FontWeight.w600,
                              color: material
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurface.withValues(
                                      alpha: 0.78,
                                    ),
                            ),
                          ),
                        ),
                      ],
                      if (meta.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 6),
                        if (material)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              meta,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.onSecondaryContainer,
                              ),
                            ),
                          )
                        else
                          Text(
                            meta,
                            style: TextStyle(
                              fontSize: 14,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                      if (material && tracks.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 16),
                        MaterialEntrance(
                          index: 1,
                          id: 'album-stats-${item.id}',
                          child: Row(
                            children: <Widget>[
                              _AlbumStat(
                                icon: Icons.queue_music,
                                value: '${tracks.length}',
                                label: context.s.songs,
                                tone: 0,
                              ),
                              if (totalDurationMs > 0)
                                _AlbumStat(
                                  icon: Icons.schedule,
                                  value:
                                      '${(totalDurationMs / 60000).round()} min',
                                  label:
                                      Localizations.localeOf(context)
                                              .languageCode ==
                                          'en'
                                      ? 'Duration'
                                      : 'Duración',
                                  tone: 1,
                                ),
                              if (distinctArtists > 1)
                                _AlbumStat(
                                  icon: Icons.people_outline,
                                  value: '$distinctArtists',
                                  label: context.s.artists,
                                  tone: 2,
                                )
                              else if (explicitCount > 0)
                                _AlbumStat(
                                  icon: Icons.explicit_outlined,
                                  value: '$explicitCount',
                                  label:
                                      Localizations.localeOf(context)
                                              .languageCode ==
                                          'en'
                                      ? 'Explicit'
                                      : 'Explícitas',
                                  tone: 2,
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      if (material)
                        MaterialEntrance(
                          index: 2,
                          id: 'album-actions-${item.id}',
                          child: _SquishRow(
                            material: true,
                            children: <Widget>[
                              Expanded(
                                child: _PillAction(
                                  icon: isFavorite
                                      ? Icons.star
                                      : Icons.star_border,
                                  label: context.s.favorite,
                                  selected: isFavorite,
                                  onPressed: toggleFavorite,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _PillAction(
                                  icon: Icons.shuffle,
                                  label: context.s.shuffle,
                                  onPressed: tracks.isEmpty
                                      ? null
                                      : () => _playAll(tracks, shuffle: true),
                                ),
                              ),
                              if (canMix) ...<Widget>[
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _PillAction(
                                    icon: Icons.graphic_eq,
                                    label: context.s.transitionMix,
                                    selected: _mixMode,
                                    onPressed: () =>
                                        setState(() => _mixMode = !_mixMode),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        )
                      else
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            GlassCircleButton(
                              icon: isFavorite
                                  ? CupertinoIcons.star_fill
                                  : CupertinoIcons.star,
                              tooltip: context.s.favorite,
                              selected: isFavorite,
                              onPressed: toggleFavorite,
                            ),
                            const SizedBox(width: 12),
                            GlassCircleButton(
                              icon: CupertinoIcons.shuffle,
                              tooltip: context.s.shuffle,
                              onPressed: tracks.isEmpty
                                  ? null
                                  : () => _playAll(tracks, shuffle: true),
                            ),
                            if (canMix) ...<Widget>[
                              const SizedBox(width: 12),
                              GlassCircleButton(
                                icon: CupertinoIcons.waveform,
                                tooltip: context.s.transitionMix,
                                selected: _mixMode,
                                onPressed: () =>
                                    setState(() => _mixMode = !_mixMode),
                              ),
                            ],
                          ],
                        ),
                      const SizedBox(height: 16),
                      _SquishRow(
                        material: material,
                        children: <Widget>[
                          Expanded(
                            flex: 58,
                            child: FilledButton.icon(
                              onPressed: tracks.isEmpty
                                  ? null
                                  : () => _playAll(tracks),
                              icon: material
                                  ? const Icon(Icons.play_arrow)
                                  : const PocoyiIcon(CupertinoIcons.play_fill),
                              label: Text(context.s.listen),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(56),
                                textStyle: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(28),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 42,
                            child: material
                                ? FilledButton.tonalIcon(
                                    onPressed: tracks.isEmpty
                                        ? null
                                        : () => _downloadAll(item, tracks),
                                    icon: const Icon(
                                      Icons.download_for_offline_outlined,
                                    ),
                                    label: Text(context.s.download),
                                    style: FilledButton.styleFrom(
                                      minimumSize: const Size.fromHeight(56),
                                      textStyle: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                      shape: const StadiumBorder(),
                                    ),
                                  )
                                : OutlinedButton.icon(
                                    onPressed: tracks.isEmpty
                                        ? null
                                        : () => _downloadAll(item, tracks),
                                    icon: const PocoyiIcon(
                                      CupertinoIcons.arrow_down_circle,
                                    ),
                                    label: Text(context.s.download),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size.fromHeight(56),
                                      textStyle: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(28),
                                      ),
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ],
                  ),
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
            const SliverToBoxAdapter(child: SizedBox(height: 18)),
            if (material && tracks.isNotEmpty && !(_loading && tracks.isEmpty))
              SliverToBoxAdapter(
                child: MaterialEntrance(
                  index: 3,
                  id: 'album-tracks-title-${item.id}',
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 16, 12),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            context.s.songs,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${visibleTracks.length}',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_loading && tracks.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Column(
                    children: <Widget>[
                      material
                          ? const CircularProgressIndicator()
                          : const CupertinoActivityIndicator(radius: 13),
                      const SizedBox(height: 12),
                      Text(context.s.loadingTracks),
                    ],
                  ),
                ),
              )
            else if (_loadFailed && tracks.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: <Widget>[
                      Text(
                        item.isPlaylist
                            ? context.s.couldNotOpenPlaylist
                            : context.s.couldNotOpenAlbum,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _load,
                        child: Text(context.s.retry),
                      ),
                    ],
                  ),
                ),
              )
            else if (tracks.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    context.s.noTracksHere,
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else if (filtering && visibleTracks.isEmpty)
              SliverToBoxAdapter(
                child: ListFilterEmpty(
                  query: _filter,
                  onClear: () => setState(() => _filter = ''),
                ),
              )
            else if (!_mixMode || filtering)
              // 1.0.8+92: sin Mix cada fila mide exactamente
              // SongRow.height: extent fijo, el viewport no mide
              // filas al deslizar.
              groupedTracks(
                SliverFixedExtentList.builder(
                  itemExtent: SongRow.height,
                  addAutomaticKeepAlives: false,
                  itemCount: visibleTracks.length,
                  itemBuilder: (context, index) {
                    final track = visibleTracks[index];
                    return SongRow(
                      key: ValueKey('collection-${track.id}-$index'),
                      item: track,
                      number: visibleIndices[index] + 1,
                      queue: tracks,
                      onTap: () => ref
                          .read(hostChannelProvider)
                          .playStream(
                            track,
                            isVideo: track.isVideo,
                            queue: tracks,
                            orderedCollection: true,
                          ),
                      extraActions: _isUserPlaylist
                          ? <SongMenuExtraAction>[
                              SongMenuExtraAction(
                                icon: CupertinoIcons.minus_circle,
                                label: context.s.removeFromPlaylist,
                                destructive: true,
                                onPressed: () => ref
                                    .read(userLibraryProvider.notifier)
                                    .removeFromPlaylist(
                                      widget.args.userPlaylistId!,
                                      track,
                                    ),
                              ),
                            ]
                          : const <SongMenuExtraAction>[],
                    );
                  },
                ),
              )
            else
              groupedTracks(
                SliverList.builder(
                  addAutomaticKeepAlives: false,
                  itemCount: tracks.length * 2 - 1,
                  itemBuilder: (context, rawIndex) {
                    if (_mixMode && rawIndex.isOdd) {
                      final pair = rawIndex ~/ 2;
                      final playlistId =
                          widget.args.userPlaylistId ??
                          item.browseId ??
                          item.id;
                      return TransitionRow(
                        key: ValueKey('transition-$pair'),
                        transition:
                            transitions['$playlistId|${tracks[pair].id}>${tracks[pair + 1].id}'],
                        onTap: () => openTransitionEditor(
                          context,
                          playlistId: playlistId,
                          from: tracks[pair],
                          to: tracks[pair + 1],
                        ),
                      );
                    }
                    final index = _mixMode ? rawIndex ~/ 2 : rawIndex;
                    final track = tracks[index];
                    return SongRow(
                      key: ValueKey('collection-${track.id}-$index'),
                      item: track,
                      number: index + 1,
                      queue: tracks,
                      onTap: () => ref
                          .read(hostChannelProvider)
                          .playStream(
                            track,
                            isVideo: track.isVideo,
                            queue: tracks,
                            orderedCollection: true,
                          ),
                      extraActions: _isUserPlaylist
                          ? <SongMenuExtraAction>[
                              SongMenuExtraAction(
                                icon: CupertinoIcons.minus_circle,
                                label: context.s.removeFromPlaylist,
                                destructive: true,
                                onPressed: () => ref
                                    .read(userLibraryProvider.notifier)
                                    .removeFromPlaylist(
                                      widget.args.userPlaylistId!,
                                      track,
                                    ),
                              ),
                            ]
                          : const <SongMenuExtraAction>[],
                    );
                  },
                ),
              ),
            if (_description != null && _description!.trim().isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    material ? 16 : 20,
                    20,
                    material ? 16 : 20,
                    0,
                  ),
                  child: material
                      ? MaterialEntrance(
                          index: 4,
                          id: 'album-about-${item.id}',
                          child: MaterialGroupedBox(
                            radius: 20,
                            margin: EdgeInsets.zero,
                            padding: const EdgeInsets.all(20),
                            child: Text(
                              _description!.trim(),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                height: 1.5,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        )
                      : Text(
                          _description!.trim(),
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.45,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                ),
              ),
            const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
          ],
        ),
      ),
    );
  }
}

/// Fondo de la página: en Material, superficie tranquila del tema
/// (la cabecera agrupada pone el color); en vidrio, el tinte de la
/// portada de siempre, intacto.
class _AlbumBackground extends StatelessWidget {
  const _AlbumBackground({
    required this.material,
    required this.imageUrl,
    required this.child,
  });

  final bool material;
  final String? imageUrl;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!material) {
      return CoverTintBackground(imageUrl: imageUrl, child: child);
    }
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: child,
    );
  }
}

/// Cabecera expresiva Material: caja agrupada radio 28 con formas
/// tonales (círculos primario/terciario recortados en las
/// esquinas) detrás de portada, título y acciones. En vidrio el
/// hijo va tal cual, sin caja.
class _ExpressiveGroupedHeader extends StatelessWidget {
  const _ExpressiveGroupedHeader({required this.material, required this.child});

  final bool material;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!material) return child;
    final scheme = Theme.of(context).colorScheme;
    return MaterialEntrance(
      index: 0,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: DecoratedBox(
          decoration: BoxDecoration(color: scheme.surfaceContainerLow),
          child: Stack(
            children: <Widget>[
              Positioned(
                top: -64,
                right: -44,
                child: MaterialShape(
                  kind: MaterialShapeKind.blob,
                  color: scheme.primaryContainer.withValues(alpha: 0.45),
                  size: 196,
                  rotation: 0.4,
                ),
              ),
              Positioned(
                bottom: -78,
                left: -52,
                child: MaterialShape(
                  kind: MaterialShapeKind.scallop,
                  color: scheme.tertiaryContainer.withValues(alpha: 0.35),
                  size: 204,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                child: child,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Acción pastilla Material con etiqueta (favorito, aleatorio,
/// mezcla): tonal en reposo, llena cuando está activa.
class _PillAction extends StatelessWidget {
  const _PillAction({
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
    final style = FilledButton.styleFrom(
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      shape: const StadiumBorder(),
    );
    if (selected) {
      return FilledButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        style: style,
      );
    }
    return FilledButton.tonalIcon(
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      style: style,
    );
  }
}

/// Estadística de la cabecera Material (+139), lenguaje de
/// Mornye 5.6.1: baldosa tranquila surfaceContainerHigh, valor
/// 16.5 w600 sobre etiqueta 13, esquinas conectadas (fuera 26,
/// dentro 6) y hueco de 3 entre baldosas. Solo en Material.
class _AlbumStat extends StatelessWidget {
  const _AlbumStat({
    required this.icon,
    required this.value,
    required this.label,
    required this.tone,
  });

  final IconData icon;
  final String value;
  final String label;

  /// Posición en la fila: 0 primera, 2 última.
  final int tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const outer = Radius.circular(26);
    const inner = Radius.circular(6);
    final radius = BorderRadius.only(
      topLeft: tone == 0 ? outer : inner,
      bottomLeft: tone == 0 ? outer : inner,
      topRight: tone == 2 ? outer : inner,
      bottomRight: tone == 2 ? outer : inner,
    );
    return Expanded(
      child: Container(
        margin: EdgeInsets.only(left: tone == 0 ? 0 : 3),
        constraints: const BoxConstraints(minHeight: 70),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: radius,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(icon, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16.5,
                height: 22 / 16.5,
                letterSpacing: -0.1,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 18 / 13,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grupo de botones expresivo (+139, lenguaje Mornye 5.6.1): al
/// presionar una acción se ensancha un 15 % y las vecinas ceden,
/// con resorte espacial corto. En vidrio o con movimiento
/// reducido es una fila normal, sin tocar el diseño de vidrio.
class _SquishRow extends StatefulWidget {
  const _SquishRow({required this.material, required this.children});

  final bool material;
  final List<Widget> children;

  @override
  State<_SquishRow> createState() => _SquishRowState();
}

class _SquishRowState extends State<_SquishRow> {
  int? _pressed;

  @override
  Widget build(BuildContext context) {
    if (!widget.material || MaterialMotion.reduced(context)) {
      return Row(children: widget.children);
    }
    final children = widget.children;
    // Índices de las acciones (los Expanded), en orden.
    final actionIndices = <int>[
      for (var i = 0; i < children.length; i++)
        if (children[i] is Expanded) i,
    ];
    return Row(
      children: <Widget>[
        for (var i = 0; i < children.length; i++)
          if (children[i] is Expanded)
            _slot(i, children[i] as Expanded, actionIndices)
          else
            children[i],
      ],
    );
  }

  Widget _slot(int index, Expanded child, List<int> actionIndices) {
    final order = actionIndices.indexOf(index);
    final pressedOrder = _pressed == null
        ? null
        : actionIndices.indexOf(_pressed!);
    final factor = pressedOrder == null
        ? 1.0
        : order == pressedOrder
        ? 1.15
        : (order - pressedOrder).abs() == 1
        ? 0.85
        : 1.0;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: child.flex * factor),
      duration: const Duration(milliseconds: 280),
      curve: const Cubic(0.34, 1.4, 0.64, 1),
      builder: (context, flex, inner) =>
          Expanded(flex: (flex * 100).round().clamp(1, 100000), child: inner!),
      child: Listener(
        onPointerDown: (_) => setState(() => _pressed = index),
        onPointerUp: (_) => setState(() => _pressed = null),
        onPointerCancel: (_) => setState(() => _pressed = null),
        child: child.child,
      ),
    );
  }
}
