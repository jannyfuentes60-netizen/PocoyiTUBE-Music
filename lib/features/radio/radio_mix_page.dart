import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/media.dart';
import '../../core/providers/providers.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/collection_chrome.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/song_actions.dart';
import '../../widgets/song_row.dart';

/// Página de un mix de Radio (1.0.9+102), como BitChord: tocar el
/// mix abre su página tipo lista —portada grande, nombre, artistas,
/// «Playlist · 500 Pistas · 26h 9min» con datos reales, aleatorio /
/// Reproducir / guardar, y la lista de canciones— en vez de
/// reproducir a ciegas. Una sola página del servidor, sin
/// continuaciones: carga rápida, error real con Reintentar.
/// Reproducir arranca el mix con radio infinita; tocar una canción
/// arranca desde ahí con el resto del mix y el relleno infinito.
class RadioMixPage extends ConsumerStatefulWidget {
  const RadioMixPage({super.key, required this.item});

  final MediaItem item;

  @override
  ConsumerState<RadioMixPage> createState() => _RadioMixPageState();
}

class _RadioMixPageState extends ConsumerState<RadioMixPage> {
  MediaItem? _header;
  List<MediaItem> _tracks = const <MediaItem>[];
  String? _metaText;
  bool _loading = true;
  String? _error;
  bool _filterOpen = false;
  String _filter = '';

  MediaItem get _item => _header ?? widget.item;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final host = ref.read(hostChannelProvider);
    try {
      final page = await host.getRadioMixPage(widget.item);
      if (!mounted) return;
      if (page == null || page.tracks.isEmpty) {
        setState(() {
          _loading = false;
          _error = host.lastError ?? context.s.noTracksHere;
        });
        return;
      }
      setState(() {
        _loading = false;
        _header = page.item.copyWith(
          thumbnailUrl: page.item.thumbnailUrl ?? widget.item.thumbnailUrl,
          channel: page.item.channel.isEmpty
              ? widget.item.channel
              : page.item.channel,
        );
        _tracks = page.tracks;
        _metaText = page.metaText;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  List<MediaItem> get _visibleTracks {
    final query = _filter.trim().toLowerCase();
    if (query.isEmpty) return _tracks;
    return _tracks.where((track) {
      final artists = track.displayArtists.map((a) => a.name).join(' ');
      return track.title.toLowerCase().contains(query) ||
          artists.toLowerCase().contains(query) ||
          track.channel.toLowerCase().contains(query);
    }).toList();
  }

  void _playQueue(List<MediaItem> queue) {
    if (queue.isEmpty) return;
    unawaited(
      ref
          .read(hostChannelProvider)
          .playStream(
            queue.first,
            isVideo: queue.first.isVideo,
            queue: queue,
            orderedCollection: true,
            radio: true,
            radioTitle: _item.title,
          ),
    );
  }

  void _playFrom(MediaItem track) {
    final index = _tracks.indexWhere((t) => t.id == track.id);
    _playQueue(index < 0 ? <MediaItem>[track] : _tracks.sublist(index));
  }

  String get _artistsLine {
    final names = _item.displayArtists.map((a) => a.name).toList();
    if (names.isNotEmpty) return names.join(', ');
    if (_item.channel.trim().isNotEmpty) return _item.channel.trim();
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    final item = _item;
    final visible = _visibleTracks;
    final totalMs = _tracks.fold<int>(
      0,
      (sum, track) => sum + (track.durationMs ?? 0),
    );
    final meta = formatMixMeta(
      playlistLabel: strings.playlist,
      metaText: _metaText,
      trackCount: _tracks.length,
      totalDurationMs: totalMs,
      tracksLabel: (count) => strings.trackCount(count),
    );
    final coverSize = math.min(360.0, MediaQuery.sizeOf(context).width - 72);
    final isSaved = ref.watch(userLibraryProvider).isFavorite(item);

    return Scaffold(
      body: CoverTintBackground(
        imageUrl: item.thumbnailUrl,
        child: Stack(
          children: <Widget>[
            CustomScrollView(
              slivers: <Widget>[
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: MediaQuery.viewPaddingOf(context).top + 72,
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      children: <Widget>[
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.38),
                                blurRadius: 28,
                                offset: const Offset(0, 14),
                              ),
                            ],
                          ),
                          child: CoverImage.forItem(
                            item,
                            width: coverSize,
                            height: coverSize,
                            decodeLogicalSize: coverSize,
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        const SizedBox(height: 20),
                        ExplicitTitle(
                          title: item.title,
                          explicit: item.explicit,
                          maxLines: 2,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                        if (_artistsLine.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 5),
                          Text(
                            _artistsLine,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 17,
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.78,
                              ),
                            ),
                          ),
                        ],
                        if (!_loading && _error == null) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            GlassCircleButton(
                              icon: CupertinoIcons.shuffle,
                              tooltip: strings.shuffle,
                              size: 56,
                              onPressed: _tracks.isEmpty
                                  ? null
                                  : () => _playQueue(
                                      List<MediaItem>.of(_tracks)
                                        ..shuffle(math.Random()),
                                    ),
                            ),
                            const SizedBox(width: 14),
                            Flexible(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 280,
                                ),
                                child: FilledButton.icon(
                                  onPressed: _tracks.isEmpty
                                      ? null
                                      : () => _playQueue(_tracks),
                                  icon: const Icon(CupertinoIcons.play_fill),
                                  label: Text(strings.play),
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
                            ),
                            const SizedBox(width: 14),
                            GlassCircleButton(
                              icon: isSaved
                                  ? CupertinoIcons.checkmark
                                  : CupertinoIcons.plus,
                              tooltip: strings.saveToLibrary,
                              size: 56,
                              selected: isSaved,
                              onPressed: () {
                                final nowSaved = ref
                                    .read(userLibraryProvider.notifier)
                                    .toggleFavorite(item);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      nowSaved
                                          ? strings.savedToLibrary
                                          : strings.removedFromLibrary,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        if (_filterOpen) ...<Widget>[
                          const SizedBox(height: 16),
                          CupertinoTextField(
                            autofocus: true,
                            placeholder: strings.filterInList,
                            prefix: const Padding(
                              padding: EdgeInsets.only(left: 12),
                              child: Icon(CupertinoIcons.search, size: 19),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.08,
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            onChanged: (value) =>
                                setState(() => _filter = value),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 14)),
                if (_loading)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Column(
                        children: <Widget>[
                          const CupertinoActivityIndicator(radius: 13),
                          const SizedBox(height: 12),
                          Text(strings.loadingTracks),
                        ],
                      ),
                    ),
                  )
                else if (_error != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        children: <Widget>[
                          Text(
                            strings.radioOpenFailed(_error!),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 14),
                          FilledButton(
                            onPressed: () => unawaited(_load()),
                            child: Text(strings.retry),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (visible.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        strings.noTracksHere,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else
                  SliverFixedExtentList.builder(
                    itemExtent: SongRow.height,
                    addAutomaticKeepAlives: false,
                    itemCount: visible.length,
                    itemBuilder: (context, index) {
                      final track = visible[index];
                      final artists = track.displayArtists
                          .map((a) => a.name)
                          .join(', ');
                      return SongRow(
                        key: ValueKey('mix-${track.id}-$index'),
                        item: track,
                        queue: _tracks,
                        showDuration: true,
                        subtitle: artists.isEmpty ? null : artists,
                        onTap: () => _playFrom(track),
                      );
                    },
                  ),
                const SliverToBoxAdapter(
                  child: BottomClearanceSpace(extra: 24),
                ),
              ],
            ),
            // Barra superior de vidrio pegada, como la captura:
            // atrás a la izquierda; buscar/filtrar y ⋯ en una
            // pastilla a la derecha.
            Positioned(
              top: MediaQuery.viewPaddingOf(context).top + 10,
              left: 16,
              right: 16,
              child: Row(
                children: <Widget>[
                  GlassCircleButton(
                    icon: CupertinoIcons.chevron_left,
                    tooltip: MaterialLocalizations.of(context)
                        .backButtonTooltip,
                    onPressed: () => context.pop(),
                  ),
                  const Spacer(),
                  MornyeGlass.navigation(
                    radius: 24,
                    blurEnabled: ref.watch(glassActuallyEnabledProvider),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        IconButton(
                          icon: const Icon(CupertinoIcons.search, size: 21),
                          tooltip: strings.filterInList,
                          onPressed: () => setState(() {
                            _filterOpen = !_filterOpen;
                            if (!_filterOpen) _filter = '';
                          }),
                        ),
                        IconButton(
                          icon: const Icon(
                            CupertinoIcons.line_horizontal_3_decrease,
                            size: 21,
                          ),
                          tooltip: strings.filterInList,
                          onPressed: () => setState(() {
                            _filterOpen = !_filterOpen;
                            if (!_filterOpen) _filter = '';
                          }),
                        ),
                        Builder(
                          builder: (buttonContext) => IconButton(
                            icon: const Icon(CupertinoIcons.ellipsis, size: 21),
                            tooltip: strings.moreOptions,
                            onPressed: () {
                              final box =
                                  buttonContext.findRenderObject()
                                      as RenderBox?;
                              final anchor = box == null
                                  ? const Offset(320, 80)
                                  : box.localToGlobal(
                                      box.size.center(Offset.zero),
                                    );
                              unawaited(
                                showCollectionContextMenu(
                                  context,
                                  ref,
                                  item,
                                  anchor: anchor,
                                  tracks: _tracks,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Meta del mix (1.0.9+102): «Playlist · 500 Pistas · 26h 9min».
/// Con el conteo/duración reales del encabezado se usan tal cual
/// (normalizando separadores); sin ellos se calcula de las
/// canciones cargadas. Nunca se inventa un total.
String formatMixMeta({
  required String playlistLabel,
  required String? metaText,
  required int trackCount,
  required int totalDurationMs,
  required String Function(int count) tracksLabel,
}) {
  final raw = metaText?.trim() ?? '';
  if (raw.isNotEmpty) {
    final parts = raw
        .split(RegExp(r'[•·]'))
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .where(
          (part) =>
              part.toLowerCase() != 'playlist' &&
              part.toLowerCase() != 'lista de reproducción' &&
              part.toLowerCase() != 'lista',
        )
        .toList();
    if (parts.isNotEmpty) {
      return <String>[playlistLabel, ...parts].join(' · ');
    }
  }
  final parts = <String>[playlistLabel, tracksLabel(trackCount)];
  if (totalDurationMs > 0) parts.add(formatMixDuration(totalDurationMs));
  return parts.join(' · ');
}

/// Duración total del mix: «26h 9min» / «3h 12min» / «48min».
String formatMixDuration(int totalMs) {
  final totalMinutes = (totalMs / 60000).round();
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours <= 0) return '${minutes}min';
  if (minutes == 0) return '${hours}h';
  return '${hours}h ${minutes}min';
}

/// Abre la página del mix (1.0.9+102). El toque responde al
/// instante: la página nace con portada/nombre de la tarjeta y
/// carga sus canciones con indicador, sin lag.
void openRadioMix(BuildContext context, MediaItem item) {
  context.push('/radio-mix', extra: item);
}
