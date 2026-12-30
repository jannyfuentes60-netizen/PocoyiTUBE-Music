import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/media.dart';
import '../../core/models/navigation_args.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../core/theme/mornye_tokens.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/collection_chrome.dart';
import '../../widgets/cover_hero.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/material_shapes.dart';
import '../../widgets/song_actions.dart';
import '../../widgets/song_row.dart';
import '../../widgets/pocoyi_pressable.dart';
import '../../widgets/pocoyi_icon.dart';

/// Detalle de una rola agregada/descargada en Biblioteca (5.5,
/// captura LOBA): fondo teñido del color de la portada, botones
/// liquid glass arriba (atrás; compartir + tres puntos con el menú
/// exacto de canción), portada grande centrada con transición
/// compartida desde la cuadrícula/fila, título con E, artista, línea
/// de datos reales, aleatorio / Reproducir / agregar a lista, la
/// rola numerada, fecha y resumen reales, y sugeridas reales (otras
/// descargas del mismo artista o recientes) solo si existen.
///
/// La descarga se lee en vivo de `downloadsProvider` por id: si se
/// borra desde el menú, la página lo refleja. Duración/formato/kbps/
/// fecha salen de la entidad si el host los manda o de
/// `getLocalAudioInfo` del archivo; lo que no exista se omite, nunca
/// se inventa.
class LibrarySongPage extends ConsumerStatefulWidget {
  const LibrarySongPage({super.key, required this.args});

  final LibrarySongArgs args;

  @override
  ConsumerState<LibrarySongPage> createState() => _LibrarySongPageState();
}

class _LibrarySongPageState extends ConsumerState<LibrarySongPage> {
  Map<String, dynamic>? _fileInfo;
  String? _fileInfoForId;

  void _loadFileInfo(DownloadEntity item) {
    if (_fileInfoForId == item.id) return;
    _fileInfoForId = item.id;
    final uri = item.fileUri ?? item.filePath;
    if (uri == null || uri.isEmpty) return;
    unawaited(
      ref.read(hostChannelProvider).getLocalAudioInfo(uri).then((info) {
        if (!mounted || info == null) return;
        setState(() => _fileInfo = info);
      }),
    );
  }

  int? _infoInt(String key) => (_fileInfo?[key] as num?)?.toInt();

  void _play(DownloadEntity item) {
    final uri = item.fileUri ?? item.filePath;
    if (uri == null || uri.isEmpty) return;
    ref
        .read(hostChannelProvider)
        .playStream(
          MediaItem(
            id: 'local:${item.id}',
            title: item.title,
            channel: item.channel,
            thumbnailUrl: item.thumbnailUrl,
            webpageUrl: uri,
            isLocal: true,
            explicit: item.explicit,
            artistBrowseId: item.artistBrowseId,
            albumBrowseId: item.albumBrowseId,
            albumTitle: item.albumTitle,
            durationMs: item.durationMs ?? _infoInt('durationMs'),
          ),
        );
  }

  Future<void> _delete(DownloadEntity item) async {
    await ref.read(hostChannelProvider).deleteDownload(item.id);
    ref.read(downloadsRefreshProvider.notifier).bump();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.s.downloadDeleted)));
    Navigator.of(context).maybePop();
  }

  void _openMenu(DownloadEntity item, Offset anchor) {
    unawaited(
      showSongContextMenu(
        context,
        ref,
        item.toMediaItem(),
        anchor: anchor,
        extraActions: <SongMenuExtraAction>[
          SongMenuExtraAction(
            icon: CupertinoIcons.trash,
            label: context.s.delete,
            destructive: true,
            onPressed: () => unawaited(_delete(item)),
          ),
        ],
      ),
    );
  }

  String _formatDuration(int ms) {
    final totalSeconds = ms ~/ 1000;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final downloads = ref.watch(downloadCatalogProvider);
    final item = downloads
        .where((d) => d.id == widget.args.downloadId)
        .firstOrNull;
    if (item == null) {
      // Se borró (o aún no llega la lista): atrás sin inventar nada.
      final material = isMaterialExpressive(context);
      return Scaffold(
        body: Center(
          child: material
              ? MaterialEntrance(
                  index: 0,
                  child: MaterialGroupedBox(
                    radius: 20,
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        MaterialShape(
                          kind: MaterialShapeKind.scallop,
                          color: theme.colorScheme.primaryContainer.withValues(
                            alpha: 0.65,
                          ),
                          size: 72,
                        ),
                        const SizedBox(height: 14),
                        Text(
                          context.s.noDownloadsYet,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 16),
                        MaterialPillButton(
                          icon: Icons.arrow_back,
                          label: context.s.back,
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(context.s.noDownloadsYet),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: Text(context.s.back),
                    ),
                  ],
                ),
        ),
      );
    }
    _loadFileInfo(item);

    final durationMs = item.durationMs ?? _infoInt('durationMs');
    final format =
        item.format ??
        (_fileInfo?['format'] as String?) ??
        _extensionFormat(item.filePath);
    final bitrateKbps = item.bitrateKbps ?? _infoInt('bitrateKbps');
    final createdAtMs =
        item.createdAtMs ??
        _infoInt('createdAtMs') ??
        _infoInt('downloadedAtMs') ??
        _infoInt('dateAddedMs') ??
        _infoInt('lastModifiedMs') ??
        _infoInt('modifiedAtMs');
    final metaParts = <String>[
      context.s.downloadedAlbumCount(1),
      if (durationMs != null && durationMs > 0)
        context.s.durationMinutes((durationMs / 60000).round()),
      if (format != null && format.isNotEmpty)
        bitrateKbps != null && bitrateKbps > 0
            ? '${format.toUpperCase()} ${bitrateKbps}kbps'
            : format.toUpperCase(),
    ];
    final completed = downloads
        .where((d) => d.status == 'COMPLETED' && d.id != item.id)
        .toList();
    final sameArtist = completed
        .where(
          (d) =>
              d.channel.trim().toLowerCase() ==
              item.channel.trim().toLowerCase(),
        )
        .toList();
    final suggested = (sameArtist.isNotEmpty ? sameArtist : completed)
        .take(8)
        .toList();
    final material = isMaterialExpressive(context);
    final coverSize = material
        ? 232.0
        : (MediaQuery.sizeOf(context).width - 96).clamp(220.0, 320.0);
    final en = Localizations.localeOf(context).languageCode == 'en';

    return Scaffold(
      body: _SongBackground(
        material: material,
        imageUrl: item.thumbnailUrl,
        child: CustomScrollView(
          slivers: <Widget>[
            CollectionTopBarSliver(
              onShare: () =>
                  unawaited(shareMediaItem(context, ref, item.toMediaItem())),
              onMenu: (anchor) => _openMenu(item, anchor),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  material ? 16 : 24,
                  material ? 4 : 10,
                  material ? 16 : 24,
                  0,
                ),
                child: _SongHeaderBox(
                  material: material,
                  child: Column(
                    children: <Widget>[
                      RepaintBoundary(
                        // Sombra dentro del Hero (ver album_page): fuera
                        // se veía el cuadro ya puesto mientras la
                        // portada volaba, doble.
                        child: CoverHero(
                          tag: widget.args.heroTag,
                          radius: material
                              ? 24
                              : PocoyiDesign.detailCoverRadius,
                          otherRadius: widget.args.heroFromRadius ?? 12,
                          imageUrl: item.thumbnailUrl,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                material ? 24 : PocoyiDesign.detailCoverRadius,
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
                              url: item.thumbnailUrl,
                              width: coverSize,
                              height: coverSize,
                              borderRadius: BorderRadius.circular(
                                material ? 24 : PocoyiDesign.detailCoverRadius,
                              ),
                              iconSize: 72,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      ExplicitTitle(
                        title: item.title,
                        explicit: item.explicit,
                        maxLines: 2,
                        style: material
                            ? theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              )
                            : theme.textTheme.titleLarge?.copyWith(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                              ),
                      ),
                      if (item.channel.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          item.channel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: material ? 16 : 18,
                            fontWeight: material
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: material
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurface.withValues(
                                    alpha: 0.82,
                                  ),
                          ),
                        ),
                      ],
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
                            metaParts.join('  •  '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                          ),
                        )
                      else
                        Text(
                          metaParts.join('  •  '),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      if (material &&
                          (durationMs != null ||
                              format != null ||
                              bitrateKbps != null)) ...<Widget>[
                        const SizedBox(height: 16),
                        MaterialEntrance(
                          index: 1,
                          id: 'library-song-stats-${item.id}',
                          child: Row(
                            children: <Widget>[
                              if (durationMs != null && durationMs > 0)
                                _SongStat(
                                  icon: Icons.schedule,
                                  value: _formatDuration(durationMs),
                                  label: en ? 'Duration' : 'Duración',
                                  tone: 0,
                                ),
                              if (format != null && format.isNotEmpty)
                                _SongStat(
                                  icon: Icons.audio_file_outlined,
                                  value: format.toUpperCase(),
                                  label: en ? 'Format' : 'Formato',
                                  tone: 1,
                                ),
                              if (bitrateKbps != null && bitrateKbps > 0)
                                _SongStat(
                                  icon: Icons.graphic_eq,
                                  value: '$bitrateKbps kbps',
                                  label: en ? 'Quality' : 'Calidad',
                                  tone: 2,
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      if (material)
                        MaterialEntrance(
                          index: 2,
                          id: 'library-song-actions-${item.id}',
                          child: _SquishRow(
                            children: <Widget>[
                              Expanded(
                                child: FilledButton.tonalIcon(
                                  onPressed: () => _play(item),
                                  icon: const Icon(Icons.shuffle, size: 20),
                                  label: Text(
                                    context.s.shuffle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 52),
                                    shape: const StadiumBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 2,
                                child: FilledButton.icon(
                                  onPressed: () => _play(item),
                                  icon: const Icon(Icons.play_arrow, size: 22),
                                  label: Text(
                                    context.s.play,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 52),
                                    textStyle: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    shape: const StadiumBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton.tonalIcon(
                                  onPressed: () => unawaited(
                                    showAddToPlaylistSheet(
                                      context,
                                      ref,
                                      <MediaItem>[item.toMediaItem()],
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.playlist_add,
                                    size: 20,
                                  ),
                                  label: Text(
                                    context.s.addToPlaylist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 52),
                                    shape: const StadiumBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            GlassCircleButton(
                              icon: CupertinoIcons.shuffle,
                              tooltip: context.s.shuffle,
                              // Una sola rola: el aleatorio la reproduce.
                              onPressed: () => _play(item),
                            ),
                            const SizedBox(width: 14),
                            FilledButton.icon(
                              onPressed: () => _play(item),
                              icon: const PocoyiIcon(
                                CupertinoIcons.play_fill,
                                size: 20,
                              ),
                              label: Text(context.s.play),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(168, 54),
                                textStyle: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(27),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            GlassCircleButton(
                              icon: CupertinoIcons.add,
                              tooltip: context.s.addToPlaylist,
                              onPressed: () => unawaited(
                                showAddToPlaylistSheet(
                                  context,
                                  ref,
                                  <MediaItem>[item.toMediaItem()],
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
            const SliverToBoxAdapter(child: SizedBox(height: 20)),
            if (!material)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: PocoyiDesign.pageMargin,
                  ),
                  child: Divider(
                    height: 1,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.14),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: MaterialEntrance(
                index: 3,
                id: 'library-song-track-${item.id}',
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: material ? 16 : 0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: material
                          ? theme.colorScheme.surfaceContainerLow
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: PocoyiPressable(
                        visualOnly: true,
                        pressedScale: 0.99,
                        highlightAlpha: 0.04,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            _play(item);
                          },
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: material
                                  ? 16
                                  : PocoyiDesign.pageMargin,
                              vertical: 14,
                            ),
                            child: Row(
                              children: <Widget>[
                                SizedBox(
                                  width: 28,
                                  child: Text(
                                    '1',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: material
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                      color: material
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: ExplicitTitle(
                                    title: item.title,
                                    explicit: item.explicit,
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                if (durationMs != null &&
                                    durationMs > 0) ...<Widget>[
                                  Text(
                                    _formatDuration(durationMs),
                                    style: TextStyle(
                                      fontSize: 15,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Builder(
                                  builder: (buttonContext) => IconButton(
                                    icon: material
                                        ? const Icon(Icons.more_vert)
                                        : const PocoyiIcon(
                                            CupertinoIcons.ellipsis,
                                            size: 22,
                                          ),
                                    tooltip: context.s.moreOptions,
                                    onPressed: () {
                                      final box = buttonContext
                                          .findRenderObject();
                                      final anchor = box is RenderBox
                                          ? box.localToGlobal(
                                              box.size.center(Offset.zero),
                                            )
                                          : const Offset(320, 200);
                                      _openMenu(item, anchor);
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
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  material ? 16 : PocoyiDesign.pageMargin,
                  material ? 12 : 6,
                  material ? 16 : PocoyiDesign.pageMargin,
                  0,
                ),
                child: _SongSummaryBox(
                  material: material,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (createdAtMs != null && createdAtMs > 0)
                        Text(
                          context.s.longDate(
                            DateTime.fromMillisecondsSinceEpoch(createdAtMs),
                          ),
                          style: TextStyle(
                            fontSize: 15,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      Text(
                        durationMs != null && durationMs > 0
                            ? '${context.s.songCount(1)}, ${context.s.minutes((durationMs / 60000).round())}'
                            : context.s.songCount(1),
                        style: TextStyle(
                          fontSize: 15,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (suggested.isNotEmpty) ...<Widget>[
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    material ? 20 : PocoyiDesign.pageMargin,
                    28,
                    material ? 16 : PocoyiDesign.pageMargin,
                    12,
                  ),
                  child: MaterialEntrance(
                    index: 4,
                    id: 'library-song-suggested-${item.id}',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                context.s.suggestedSongs,
                                style: material
                                    ? theme.textTheme.titleLarge?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      )
                                    : PocoyiDesign.sectionTitle.copyWith(
                                        color: theme.colorScheme.onSurface,
                                      ),
                              ),
                            ),
                            if (material)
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
                                  '${suggested.length}',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          context.s.suggestedSongsHint,
                          style: TextStyle(
                            fontSize: 14,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SliverFixedExtentList.builder(
                itemExtent: SongRow.height + (material ? 2 : 0),
                addAutomaticKeepAlives: false,
                itemCount: suggested.length,
                itemBuilder: (context, index) {
                  final download = suggested[index];
                  final media = download.toMediaItem();
                  final heroTag = coverHeroTag(
                    'library-song-suggested:$index',
                    media,
                  );
                  return _ConnectedRow(
                    material: material,
                    index: index,
                    count: suggested.length,
                    child: SongRow(
                      key: ValueKey('suggested-${download.id}'),
                      item: media,
                      heroTag: heroTag,
                      extraActions: <SongMenuExtraAction>[
                        SongMenuExtraAction(
                          icon: CupertinoIcons.trash,
                          label: context.s.delete,
                          destructive: true,
                          onPressed: () => unawaited(_delete(download)),
                        ),
                      ],
                      onTap: () => context.push(
                        '/library-song',
                        extra: LibrarySongArgs(
                          downloadId: download.id,
                          heroTag: heroTag,
                          heroFromRadius: 8,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
            const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
          ],
        ),
      ),
    );
  }

  /// Formato real desde la extensión del archivo descargado, solo
  /// si el host no dio el formato. Sin extensión conocida, null.
  String? _extensionFormat(String? filePath) {
    if (filePath == null || filePath.isEmpty) return null;
    final dot = filePath.lastIndexOf('.');
    if (dot < 0 || dot == filePath.length - 1) return null;
    final extension = filePath.substring(dot + 1).toLowerCase();
    const known = <String>{
      'mp3',
      'm4a',
      'aac',
      'opus',
      'ogg',
      'flac',
      'wav',
      'mp4',
      'webm',
    };
    return known.contains(extension) ? extension : null;
  }
}

/// Fondo: Material superficie tranquila; vidrio, el tinte de la
/// portada de siempre, intacto.
class _SongBackground extends StatelessWidget {
  const _SongBackground({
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

/// Cabecera Material (+139, Mornye 5.6.1): caja tranquila radio
/// 28 con una sola forma tonal suave por esquina, sin confeti.
/// En vidrio el hijo va tal cual.
class _SongHeaderBox extends StatelessWidget {
  const _SongHeaderBox({required this.material, required this.child});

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

/// Resumen bajo la pista: en Material, caja agrupada radio 20
/// con entrada escalonada; en vidrio, texto suelto como siempre.
class _SongSummaryBox extends StatelessWidget {
  const _SongSummaryBox({required this.material, required this.child});

  final bool material;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!material) return child;
    return MaterialEntrance(
      index: 3,
      child: MaterialGroupedBox(
        radius: 20,
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    );
  }
}

/// Fact tile tranquilo (Mornye 5.6.1): surfaceContainerHigh,
/// valor 16.5 w600, etiqueta 13, esquinas conectadas 26/6.
class _SongStat extends StatelessWidget {
  const _SongStat({
    required this.icon,
    required this.value,
    required this.label,
    required this.tone,
  });

  final IconData icon;
  final String value;
  final String label;
  final int tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const outer = Radius.circular(26);
    const inner = Radius.circular(6);
    return Expanded(
      child: Container(
        margin: EdgeInsets.only(left: tone == 0 ? 0 : 3),
        constraints: const BoxConstraints(minHeight: 70),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.only(
            topLeft: tone == 0 ? outer : inner,
            bottomLeft: tone == 0 ? outer : inner,
            topRight: tone == 2 ? outer : inner,
            bottomRight: tone == 2 ? outer : inner,
          ),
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

/// Fila de lista conectada Material: superficie propia, hueco de
/// 2 dp, esquinas externas 20 e internas 4. En vidrio, tal cual.
class _ConnectedRow extends StatelessWidget {
  const _ConnectedRow({
    required this.material,
    required this.index,
    required this.count,
    required this.child,
  });

  final bool material;
  final int index;
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!material) return child;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    const outer = Radius.circular(20);
    const inner = Radius.circular(4);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, index == 0 ? 0 : 2, 16, 0),
      child: Material(
        color: Color.alphaBlend(
          (dark ? Colors.white : Colors.black).withValues(
            alpha: dark ? 0.05 : 0.04,
          ),
          scheme.surface,
        ),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: index == 0 ? outer : inner,
            bottom: index >= count - 1 ? outer : inner,
          ),
        ),
        child: child,
      ),
    );
  }
}

/// Grupo de botones expresivo: la acción presionada se ensancha
/// un 15 % y las vecinas ceden (Mornye 5.6.1). Con movimiento
/// reducido es una fila normal.
class _SquishRow extends StatefulWidget {
  const _SquishRow({required this.children});

  final List<Widget> children;

  @override
  State<_SquishRow> createState() => _SquishRowState();
}

class _SquishRowState extends State<_SquishRow> {
  int? _pressed;

  @override
  Widget build(BuildContext context) {
    if (MaterialMotion.reduced(context)) {
      return Row(children: widget.children);
    }
    final children = widget.children;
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
