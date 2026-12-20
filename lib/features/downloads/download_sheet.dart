import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/media.dart';
import '../../core/settings/app_settings.dart';
import '../../core/providers/providers.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/mornye_sheet.dart';
import '../../widgets/song_row.dart';
import '../../widgets/pocoyi_pressable.dart';
import '../../widgets/pocoyi_icon.dart';

/// Hoja de descarga estilo Mornye (`DownloadServicePicker`,
/// `download_service_picker.dart` en el clon de Mornye).
///
/// Diseño copiado del video de Mornye original (fotograma de
/// "Descargar Desde"):
/// - Cabecera con portada 56 radio 8, "N pista(s)" en negrita y el
///   título debajo.
/// - Secciones con filas (icono 22, título w600, subtítulo tenue,
///   chevron) separadas por divisores con indent 52.
/// - Entra con el spring de hoja de Mornye (slow 500 ms, sale en
///   250 ms) vía [showMornyeSheet].
///
/// Secciones (5.0): solo se pide formato y calidad.
/// - **Formato**: audio MP3 / M4A-AAC / Opus / FLAC; video MP4.
/// - **Calidad**: kbps para lossy (320/256/192/128); FLAC con tamaño
///   en MB + 16/24/32-bit; video con altura (mejor/1080/720/480/360).
///
/// Al picar una fila de calidad empieza la descarga: audio a
/// `Music/PocoyiTUBE Music`, video a `Movies/PocoyiTUBE Music`
/// (mismo que la versión Kotlin). Los tamaños con "~" son estimados
/// a partir de la duración: lossy = duración × bitrate; FLAC con la
/// fórmula real de Kotlin (`estimateFlacSizeBytes`: 44.1 kHz, ~60% de
/// compresión) parametrizada por la profundidad de bits.
Future<void> showDownloadSheet(
  BuildContext context,
  WidgetRef ref, {
  required MediaItem track,
  List<MediaItem>? albumTracks,
  String? albumTitle,
  bool collectionExplicit = false,
}) {
  final tracks = albumTracks != null && albumTracks.isNotEmpty
      ? albumTracks
      : <MediaItem>[track];
  return showMornyeSheet<void>(
    context,
    glassEnabled: ref.read(glassActuallyEnabledProvider),
    child: _DownloadSheet(
      tracks: tracks,
      title: albumTitle ?? track.title,
      collectionExplicit: collectionExplicit,
    ),
  );
}

enum _Mode { audio, video }

class _DownloadSheet extends ConsumerStatefulWidget {
  const _DownloadSheet({
    required this.tracks,
    required this.title,
    this.collectionExplicit = false,
  });

  final List<MediaItem> tracks;
  final String title;
  final bool collectionExplicit;

  @override
  ConsumerState<_DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends ConsumerState<_DownloadSheet> {
  _Mode _mode = _Mode.audio;
  String _audioFormat = 'MP3';
  String _audioBitrate = '320';
  int _flacBitDepth = 16;
  int? _videoHeight;

  @override
  void initState() {
    super.initState();
    // 5.4: formato/calidad por defecto de Ajustes/configuración
    // inicial ya preseleccionados; se pueden cambiar en la hoja.
    final defaults = ref.read(downloadDefaultsProvider);
    _mode = defaults.isVideo ? _Mode.video : _Mode.audio;
    _audioFormat = defaults.isVideo ? 'MP3' : defaults.format;
    _audioBitrate = defaults.audioBitrate;
    _flacBitDepth = defaults.flacBitDepth;
    _videoHeight = defaults.videoHeight;
  }

  bool _starting = false;
  bool _resolving = false;
  bool get _needsResolve =>
      widget.tracks.isNotEmpty && widget.tracks.first.id.startsWith('deezer:');

  int get _totalDurationMs =>
      widget.tracks.fold<int>(0, (sum, t) => sum + (t.durationMs ?? 0));

  String get _countLabel => context.s.trackCount(widget.tracks.length);

  /// Tamaño estimado de un FLAC (fórmula real de Kotlin,
  /// `estimateFlacSizeBytes(durationSeconds, bitDepth)` en
  /// MediaModels.kt: PCM 44.1 kHz estéreo comprimido a ~60%).
  String _flacSizeLabel(int bitDepth) {
    if (_totalDurationMs <= 0) return '';
    final bytes = (_totalDurationMs / 1000) * 44100 * 2 * (bitDepth / 8) * 0.6;
    return '~${_formatBytes(bytes)}';
  }

  /// Tamaño estimado de un audio con pérdida: duración × bitrate.
  String _lossySizeLabel(int kbps) {
    if (_totalDurationMs <= 0) return '';
    final bytes = (_totalDurationMs / 1000) * kbps * 1000 / 8;
    return '~${_formatBytes(bytes)}';
  }

  static String _formatBytes(double bytes) {
    if (bytes <= 0) return '';
    final mb = bytes / 1024 / 1024;
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    final kb = bytes / 1024;
    return '${kb.toStringAsFixed(0)} KB';
  }

  /// Resuelve el objetivo real de la descarga: si la pista viene de
  /// una búsqueda externa (id con prefijo), se busca
  /// `"<título> <artista>"` y se baja el primer resultado. Sin
  /// match, error honesto.
  Future<MediaItem?> _resolveTarget(MediaItem track) async {
    if (!track.id.startsWith('deezer:')) return track;
    final host = ref.read(hostChannelProvider);
    final query = '${track.title} ${track.channel}'.trim();
    final results = await host.searchYtmusic(query);
    return results.isEmpty ? null : results.first;
  }

  Future<void> _select() async {
    if (_starting || _resolving) return;
    setState(() {
      _starting = true;
    });
    final host = ref.read(hostChannelProvider);
    String? startedId;
    String? failure;
    for (final track in widget.tracks) {
      MediaItem? target;
      if (_needsResolve) {
        setState(() => _resolving = true);
        target = await _resolveTarget(track);
        if (!mounted) return;
        setState(() => _resolving = false);
        if (target == null) {
          failure = context.s.songNotFoundForDownload;
          break;
        }
      } else {
        target = track;
      }
      final id = await host.startDownload(
        target,
        mode: _mode == _Mode.video ? 'VIDEO' : 'AUDIO',
        audioFormat: _audioFormat,
        audioBitrate: _audioBitrate,
        videoFormat: 'MP4',
        videoHeight: _videoHeight,
        flacBitDepth: _flacBitDepth,
      );
      startedId ??= id;
    }
    if (startedId != null) {
      // 4.3: la descarga se encoló: forzar la re-lectura para que su
      // fila aparezca en Biblioteca/Descargas ("Descargando…" con
      // progreso) sin esperar a que el EventChannel emita.
      ref.read(downloadsRefreshProvider.notifier).bump();
    }
    if (!mounted) return;
    // El messenger se captura ANTES del pop: tras cerrar la hoja el
    // contexto se desmonta y el snackbar ya no lo encontraría.
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    // 4.2: si no arrancó, se muestra el MOTIVO REAL (el host lo
    // devuelve en `lastStartDownloadError`) en vez del genérico, y
    // se escribe en el registro: antes el fallo era silencioso.
    final startError = startedId == null ? host.lastStartDownloadError : null;
    if (startError != null) {
      unawaited(host.logLine('descarga: no se pudo iniciar: $startError'));
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          failure ??
              (startedId != null
                  ? widget.tracks.length == 1
                        ? context.s.downloadStarted
                        : context.s.downloadStartedTracks(widget.tracks.length)
                  : (context.s.languageCode == 'en'
                            ? context.s.downloadStartFailed
                            : startError) ??
                        context.s.downloadStartFailed),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final first = widget.tracks.first;
    final busy = _starting || _resolving;
    final folder = ref.watch(downloadFolderProvider).value;
    final folderName = folder != null && folder.isCustom && folder.available
        ? folder.name
        : null;
    return SafeArea(
      top: false,
      // Altura SIEMPRE la misma, haya las opciones que haya en el
      // formato: la lista interna se desliza, el menú no crece.
      child: SizedBox(
        height: (MediaQuery.sizeOf(context).height * 0.74).clamp(480.0, 700.0),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _TrackInfoHeader(
                countLabel: _countLabel,
                title: widget.title,
                artistName: first.channel,
                coverUrl: first.thumbnailUrl,
                videoId: first.id,
                explicit: widget.tracks.length == 1
                    ? first.explicit
                    : widget.collectionExplicit,
              ),
              Divider(
                height: 1,
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
              _SectionTitle(context.s.format),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    _ServiceChip(
                      label: 'MP3',
                      isSelected: _mode == _Mode.audio && _audioFormat == 'MP3',
                      onTap: busy
                          ? null
                          : () => setState(() {
                              _mode = _Mode.audio;
                              _audioFormat = 'MP3';
                            }),
                    ),
                    _ServiceChip(
                      label: 'M4A-AAC',
                      isSelected: _mode == _Mode.audio && _audioFormat == 'M4A',
                      onTap: busy
                          ? null
                          : () => setState(() {
                              _mode = _Mode.audio;
                              _audioFormat = 'M4A';
                            }),
                    ),
                    _ServiceChip(
                      label: 'Opus',
                      isSelected:
                          _mode == _Mode.audio && _audioFormat == 'OPUS',
                      onTap: busy
                          ? null
                          : () => setState(() {
                              _mode = _Mode.audio;
                              _audioFormat = 'OPUS';
                            }),
                    ),
                    _ServiceChip(
                      label: 'FLAC',
                      isSelected:
                          _mode == _Mode.audio && _audioFormat == 'FLAC',
                      onTap: busy
                          ? null
                          : () => setState(() {
                              _mode = _Mode.audio;
                              _audioFormat = 'FLAC';
                            }),
                    ),
                    _ServiceChip(
                      label: 'MP4',
                      isSelected: _mode == _Mode.video,
                      onTap: busy
                          ? null
                          : () => setState(() => _mode = _Mode.video),
                    ),
                  ],
                ),
              ),
              _SectionTitle(context.s.quality),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: RepaintBoundary(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (_mode == _Mode.audio && _audioFormat == 'FLAC')
                        ..._flacRows(theme, busy)
                      else if (_mode == _Mode.audio)
                        ..._lossyRows(theme, busy)
                      else
                        ..._videoRows(theme, busy),
                    ],
                  ),
                ),
              ),
              if (_resolving)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                  child: Row(
                    children: <Widget>[
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CupertinoActivityIndicator(radius: 9),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(context.s.findingSong)),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                child: Text(
                  context.s.downloadDestinationNote(folderName),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _lossyRows(ThemeData theme, bool busy) {
    const bitrates = <int>[320, 256, 192, 128];
    final rows = <Widget>[];
    for (var i = 0; i < bitrates.length; i++) {
      final kbps = bitrates[i];
      final size = _lossySizeLabel(kbps);
      rows.add(
        _QualityOption(
          title: '$_audioFormat · $kbps kbps',
          subtitle: size.isEmpty
              ? context.s.compatibleWithEverything
              : context.s.estimatedCompatible(size),
          icon: Icons.audiotrack,
          isSelected: _audioBitrate == '$kbps',
          enabled: !busy,
          onTap: () {
            setState(() => _audioBitrate = '$kbps');
            _select();
          },
        ),
      );
      if (i < bitrates.length - 1) rows.add(_RowDivider(theme));
    }
    return rows;
  }

  List<Widget> _flacRows(ThemeData theme, bool busy) {
    const depths = <int>[16, 24, 32];
    final rows = <Widget>[];
    for (var i = 0; i < depths.length; i++) {
      final bits = depths[i];
      final size = _flacSizeLabel(bits);
      rows.add(
        _QualityOption(
          title: 'FLAC · $bits-bit',
          subtitle: size.isEmpty
              ? context.s.lossless
              : context.s.estimatedLossless(size),
          icon: Icons.music_note,
          isSelected: _flacBitDepth == bits,
          enabled: !busy,
          onTap: () {
            setState(() => _flacBitDepth = bits);
            _select();
          },
        ),
      );
      if (i < depths.length - 1) rows.add(_RowDivider(theme));
    }
    return rows;
  }

  List<Widget> _videoRows(ThemeData theme, bool busy) {
    const heights = <int?>[null, 1080, 720, 480, 360];
    final rows = <Widget>[];
    for (var i = 0; i < heights.length; i++) {
      final height = heights[i];
      rows.add(
        _QualityOption(
          title: height == null
              ? 'MP4 · ${context.s.bestQuality}'
              : 'MP4 · ${height}p',
          subtitle: context.s.videoWithAudio,
          icon: Icons.videocam,
          isSelected: _videoHeight == height,
          enabled: !busy,
          onTap: () {
            setState(() => _videoHeight = height);
            _select();
          },
        ),
      );
      if (i < heights.length - 1) rows.add(_RowDivider(theme));
    }
    return rows;
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider(this.theme);

  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 0.5,
      indent: 52,
      endIndent: 16,
      color: theme.colorScheme.onSurface.withValues(alpha: 0.12),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 8),
      child: Text(
        label,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
    );
  }
}

/// Cabecera de la hoja: portada 56 radio 8 + "N pista(s)" en negrita
/// + título (Mornye `_TrackInfoHeader`, `download_service_picker.dart`).
class _TrackInfoHeader extends StatelessWidget {
  const _TrackInfoHeader({
    required this.countLabel,
    required this.title,
    required this.artistName,
    required this.coverUrl,
    this.videoId,
    this.explicit = false,
  });

  final String countLabel;
  final String title;
  final String artistName;
  final String? coverUrl;

  /// VideoId para el fallback de portada de YouTube (4.1).
  final String? videoId;
  final bool explicit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      child: Row(
        children: <Widget>[
          RepaintBoundary(
            // 4.1: portada con caché + fallback de YouTube.
            child: CoverImage(
              url: coverUrl,
              videoId: videoId,
              width: 48,
              height: 48,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  countLabel,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                ExplicitTitle(
                  title: title,
                  explicit: explicit,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (artistName.isNotEmpty)
                  Text(
                    artistName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Chip de proveedor estilo Mornye (`_ServiceChip`): radio 24,
/// padding 16/12, seleccionado con fondo primary 0.14 + checkmark.
class _ServiceChip extends StatelessWidget {
  const _ServiceChip({
    required this.label,
    required this.isSelected,
    this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = isSelected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurface;
    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        color: Colors.transparent,
        child: PocoyiPressable(
          visualOnly: true,
          pressedScale: 0.99,
          highlightAlpha: 0.04,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onTap == null
                ? null
                : () {
                    HapticFeedback.lightImpact();
                    onTap!();
                  },
            borderRadius: BorderRadius.circular(24),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: isSelected
                    ? theme.colorScheme.primary.withValues(alpha: 0.14)
                    : theme.colorScheme.onSurface.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (isSelected) ...<Widget>[
                    PocoyiIcon(CupertinoIcons.checkmark, color: foreground, size: 18),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Una opción de calidad estilo Mornye (`_QualityOption`): icono 22
/// en columna de 24, gap 12, título w600, subtítulo tenue, chevron
/// 14 a la derecha.
class _QualityOption extends StatelessWidget {
  const _QualityOption({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
    this.isSelected = false,
    this.enabled = true,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;
  final bool isSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: isSelected,
      label: title,
      child: Material(
        color: Colors.transparent,
        child: PocoyiPressable(
          visualOnly: true,
          pressedScale: 0.99,
          highlightAlpha: 0.04,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: enabled
                ? () {
                    HapticFeedback.lightImpact();
                    onTap();
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 24,
                    child: PocoyiIcon(
                      icon,
                      color: theme.colorScheme.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  PocoyiIcon(
                    isSelected
                        ? CupertinoIcons.checkmark_circle_fill
                        : CupertinoIcons.chevron_right,
                    size: isSelected ? 22 : 14,
                    color: isSelected
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
