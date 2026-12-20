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
import '../../core/theme/mornye_tokens.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/collection_chrome.dart';
import '../../widgets/cover_hero.dart';
import '../../widgets/cover_image.dart';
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
      return Scaffold(
        body: Center(
          child: Column(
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
    final coverSize = (MediaQuery.sizeOf(context).width - 96).clamp(
      220.0,
      320.0,
    );

    return Scaffold(
      body: CoverTintBackground(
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
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
                child: Column(
                  children: <Widget>[
                    RepaintBoundary(
                      // Sombra dentro del Hero (ver album_page): fuera
                      // se veía el cuadro ya puesto mientras la
                      // portada volaba, doble.
                      child: CoverHero(
                        tag: widget.args.heroTag,
                        radius: PocoyiDesign.detailCoverRadius,
                        otherRadius: widget.args.heroFromRadius ?? 12,
                        imageUrl: item.thumbnailUrl,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              PocoyiDesign.detailCoverRadius,
                            ),
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.38),
                                blurRadius: 28,
                                offset: const Offset(0, 14),
                              ),
                            ],
                          ),
                          child: CoverImage(
                            url: item.thumbnailUrl,
                            width: coverSize,
                            height: coverSize,
                            borderRadius: BorderRadius.circular(
                              PocoyiDesign.detailCoverRadius,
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
                      style: theme.textTheme.titleLarge?.copyWith(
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
                          fontSize: 18,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.82,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      metaParts.join('  •  '),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 18),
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
                          icon: const PocoyiIcon(CupertinoIcons.play_fill, size: 20),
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
                            showAddToPlaylistSheet(context, ref, <MediaItem>[
                              item.toMediaItem(),
                            ]),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 20)),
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
                      padding: const EdgeInsets.symmetric(
                        horizontal: PocoyiDesign.pageMargin,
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
                                color: theme.colorScheme.onSurfaceVariant,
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
                          if (durationMs != null && durationMs > 0) ...<Widget>[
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
                              icon: const PocoyiIcon(
                                CupertinoIcons.ellipsis,
                                size: 22,
                              ),
                              tooltip: context.s.moreOptions,
                              onPressed: () {
                                final box = buttonContext.findRenderObject();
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
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  PocoyiDesign.pageMargin,
                  6,
                  PocoyiDesign.pageMargin,
                  0,
                ),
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
            if (suggested.isNotEmpty) ...<Widget>[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    PocoyiDesign.pageMargin,
                    28,
                    PocoyiDesign.pageMargin,
                    4,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        context.s.suggestedSongs,
                        style: PocoyiDesign.sectionTitle.copyWith(
                          color: theme.colorScheme.onSurface,
                        ),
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
              SliverFixedExtentList.builder(
                itemExtent: SongRow.height,
                addAutomaticKeepAlives: false,
                itemCount: suggested.length,
                itemBuilder: (context, index) {
                  final download = suggested[index];
                  final media = download.toMediaItem();
                  final heroTag = coverHeroTag(
                    'library-song-suggested:$index',
                    media,
                  );
                  return SongRow(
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
