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
import '../../core/theme/mornye_tokens.dart';
import '../../widgets/collection_chrome.dart';
import '../../widgets/cover_hero.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/list_filter.dart';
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

    return Scaffold(
      body: CoverTintBackground(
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
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Column(
                  children: <Widget>[
                    RepaintBoundary(
                      // La sombra va DENTRO del Hero: fuera, el cuadro
                      // de sombra ya estaba pintado donde aterriza la
                      // portada mientras volaba y se veía doble.
                      child: CoverHero(
                        tag: widget.args.heroTag,
                        radius: PocoyiDesign.detailCoverRadius,
                        otherRadius: widget.args.heroFromRadius ?? 10,
                        imageUrl: coverUrl,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.38),
                                blurRadius: 28,
                                offset: const Offset(0, 14),
                              ),
                            ],
                          ),
                          child: CoverImage(
                            url: coverUrl,
                            width: 250,
                            height: 250,
                            borderRadius: BorderRadius.circular(
                              PocoyiDesign.detailCoverRadius,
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
                      style: theme.textTheme.titleLarge?.copyWith(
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
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.78,
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (meta.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        meta,
                        style: TextStyle(
                          fontSize: 14,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        GlassCircleButton(
                          icon: isFavorite
                              ? CupertinoIcons.star_fill
                              : CupertinoIcons.star,
                          tooltip: context.s.favorite,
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
                        const SizedBox(width: 12),
                        GlassCircleButton(
                          icon: CupertinoIcons.shuffle,
                          tooltip: context.s.shuffle,
                          onPressed: tracks.isEmpty
                              ? null
                              : () => _playAll(tracks, shuffle: true),
                        ),
                        if ((_isUserPlaylist || item.isPlaylist) &&
                            tracks.length >= 2) ...<Widget>[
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
                    Row(
                      children: <Widget>[
                        Expanded(
                          flex: 58,
                          child: FilledButton.icon(
                            onPressed: tracks.isEmpty
                                ? null
                                : () => _playAll(tracks),
                            icon: const PocoyiIcon(CupertinoIcons.play_fill),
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
                          child: OutlinedButton.icon(
                            onPressed: tracks.isEmpty
                                ? null
                                : () => _downloadAll(item, tracks),
                            icon: const PocoyiIcon(CupertinoIcons.arrow_down_circle),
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
            if (_filterOpen)
              SliverToBoxAdapter(
                child: ListFilterField(
                  query: _filter,
                  onChanged: (value) => setState(() => _filter = value),
                  onCancel: _toggleFilter,
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 18)),
            if (_loading && tracks.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Column(
                    children: <Widget>[
                      const CupertinoActivityIndicator(radius: 13),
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
              )
            else
              SliverList.builder(
                addAutomaticKeepAlives: false,
                itemCount: tracks.length * 2 - 1,
                itemBuilder: (context, rawIndex) {
                  if (_mixMode && rawIndex.isOdd) {
                    final pair = rawIndex ~/ 2;
                    final playlistId =
                        widget.args.userPlaylistId ?? item.browseId ?? item.id;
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
            if (_description != null && _description!.trim().isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                  child: Text(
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
