import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/channels/host_channel.dart';
import '../../core/models/media.dart';
import '../../core/theme/mornye_theme.dart';
import '../../widgets/mornye_sheet.dart';

/// Hoja "Audio info" — el diseño de Mornye fase 3.4
/// (`widgets/audio_info_sheet.dart`, video de referencia: fotogramas
/// `sheet_0.png` / `f_001.png`).
///
/// Título "Audio info" + subtítulo con la pastilla de formato
/// ("OPUS · 48 kHz · 320 kbps", la fórmula de `qualityLabel`); secciones
/// "Source file" (Calidad, Formato, Códec, Sample rate, Tasa de bits,
/// Duración, Location), "Signal" (Frequency range, y rango dinámico solo
/// si el archivo es sin pérdida con bitDepth conocido) y "Loudness"
/// (Track gain). Textos en la mezcla exacta de Mornye es-ES (encabezados
/// y Location/Frequency range en inglés, filas en español).
///
/// Valores REALES, nunca inventados: la hoja sale al instante con lo que
/// ya tiene el [PlayerState] (`formatInfo` local + duración del
/// reproductor) y mezcla encima UNA lectura de
/// `HostChannel.getAudioInfo()` (códec, ubicación y —en streams— el
/// formato real del track de ExoPlayer; el resolve solo devuelve la URL).
/// Lo que no se sabe se muestra como "No disponible".
///
/// La abren la pastilla de formato del reproductor y el ítem "Detalles"
/// del menú de 3 puntos (frente 1): `showAudioInfoSheet(context,
/// player: player, host: host)`. No se toca `player_screen.dart` aquí.
///
/// 90 fps: `showMornyeSheet` entra con slow 500 ms / sale con fast
/// 250 ms (`MornyeMotion.sheetEnter/sheetExit`); el contenido es
/// estático tras la única lectura (sin streams ni tickers) y va dentro
/// de un `RepaintBoundary`.
Future<void> showAudioInfoSheet(
  BuildContext context, {
  required PlayerState player,
  required HostChannel host,
  bool glassEnabled = true,
}) {
  return showMornyeSheet<void>(
    context,
    glassEnabled: glassEnabled,
    child: _AudioInfoSheet(player: player, host: host),
  );
}

/// Valores reales de la rola que suena, mezclados de dos fuentes: el
/// [PlayerState] que ya tiene Dart y el mapa de `getAudioInfo()` del
/// host. Todo nullable: lo que no se sabe es "No disponible".
class _AudioInfo {
  const _AudioInfo({
    required this.source,
    this.format,
    this.codec,
    this.sampleRateHz,
    this.bitDepth,
    this.bitrateKbps,
    this.durationMs,
    this.location,
  });

  factory _AudioInfo.fromPlayer(PlayerState player) {
    if (!player.hasTrack) return const _AudioInfo(source: 'none');
    final info = player.formatInfo;
    return _AudioInfo(
      source: player.videoId.isEmpty ? 'local' : 'stream',
      format: info?.format,
      sampleRateHz: info?.sampleRateHz,
      bitDepth: info?.bitDepth,
      bitrateKbps: info?.bitrateKbps,
      durationMs: player.durationMs > 0 ? player.durationMs : null,
    );
  }

  /// El mapa del host tapa huecos o corrige con datos reales; lo que el
  /// host no trae (null) no pisa lo que ya se tenía.
  _AudioInfo merged(Map<String, dynamic> map) => _AudioInfo(
    source: map['source'] as String? ?? source,
    format: map['format'] as String? ?? format,
    codec: map['codec'] as String? ?? codec,
    sampleRateHz: (map['sampleRateHz'] as num?)?.toInt() ?? sampleRateHz,
    bitDepth: (map['bitDepth'] as num?)?.toInt() ?? bitDepth,
    bitrateKbps: (map['bitrateKbps'] as num?)?.toInt() ?? bitrateKbps,
    durationMs: (map['durationMs'] as num?)?.toInt() ?? durationMs,
    location: map['location'] as String? ?? location,
  );

  /// 'local' | 'stream' | 'none' (sin rola).
  final String source;
  final String? format;
  final String? codec;
  final int? sampleRateHz;
  final int? bitDepth;
  final int? bitrateKbps;
  final int? durationMs;

  /// Código del host: 'shared' (carpeta compartida, content://) o
  /// 'local' (almacenamiento del dispositivo, ruta absoluta).
  final String? location;

  /// Etiqueta de calidad (fórmula de Mornye, `AudioFormatInfo`):
  /// FORMATO + "N-bit" + "48 kHz" + "320 kbps" (este último solo sin
  /// bitDepth). Vacía si no se sabe nada del formato.
  String get qualityLabel => AudioFormatInfo(
    format: format,
    sampleRateHz: sampleRateHz,
    bitDepth: bitDepth,
    bitrateKbps: bitrateKbps,
  ).qualityLabel;

  /// Sin pérdida: formato o códec en el set de Mornye, o bitDepth
  /// conocido — un códec con pérdida no tiene bit depth (MediaMetadata
  /// Retriever lo devuelve null en MP3/AAC, y en M4A el códec se asume
  /// AAC por la MIME, así que el bitDepth es la señal que distingue un
  /// ALAC en contenedor M4A).
  bool get lossless {
    final f = (format ?? '').toLowerCase();
    final c = (codec ?? '').toLowerCase();
    return _losslessFormats.contains(f) ||
        _losslessFormats.contains(c) ||
        (bitDepth ?? 0) > 0;
  }

  bool get hiRes =>
      lossless && ((bitDepth ?? 0) > 16 || (sampleRateHz ?? 0) > 48000);

  /// "Con pérdida" (rojo) / "Sin pérdida de calidad" / "Hi-Res
  /// Lossless" (Mornye es-ES) / "No disponible" si no se sabe el
  /// formato: un stream sin track legible no se declara con pérdida.
  String qualityText(AppStrings strings) {
    if (format == null && codec == null) return strings.unavailable;
    if (hiRes) return 'Hi-Res Lossless';
    if (lossless) return strings.losslessQuality;
    return strings.lossyQuality;
  }

  String locationLabel(AppStrings strings) => switch (location) {
    'shared' => strings.sharedFolder,
    'local' => strings.deviceStorage,
    _ => strings.unavailable,
  };
}

const _losslessFormats = {'flac', 'alac', 'wav', 'aiff', 'ape', 'wv', 'pcm'};

class _AudioInfoSheet extends StatefulWidget {
  const _AudioInfoSheet({required this.player, required this.host});

  final PlayerState player;
  final HostChannel host;

  @override
  State<_AudioInfoSheet> createState() => _AudioInfoSheetState();
}

class _AudioInfoSheetState extends State<_AudioInfoSheet> {
  late _AudioInfo _info = _AudioInfo.fromPlayer(widget.player);

  @override
  void initState() {
    super.initState();
    // Una sola lectura al abrir (sin streams ni tickers: el contenido
    // no se reconstruye por fotograma).
    unawaited(
      widget.host.getAudioInfo().then((map) {
        if (!mounted || map == null) return;
        setState(() => _info = _info.merged(map));
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = _info;
    final qualityLabel = info.qualityLabel;
    final dark = theme.brightness == Brightness.dark;
    // Rojo destructivo iOS (mismo que `mornye_menu.dart`): "Con
    // pérdida" en rojo como en el video; sin pérdida en primary w600.
    final lossyColor = dark ? const Color(0xFFFF453A) : const Color(0xFFFF3B30);
    final qualityKnown = info.format != null || info.codec != null;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: SingleChildScrollView(
        child: RepaintBoundary(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Text(
                  context.s.audioInfo,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (qualityLabel.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    qualityLabel,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              _SectionHeader(title: context.s.sourceFile),
              _FactGroup(
                children: <_FactRow>[
                  _FactRow(
                    label: context.s.quality,
                    value: info.qualityText(context.s),
                    valueColor: !qualityKnown
                        ? null
                        : info.lossless
                        ? theme.colorScheme.primary
                        : lossyColor,
                    valueWeight: qualityKnown ? FontWeight.w600 : null,
                  ),
                  _FactRow(
                    label: context.s.format,
                    value: info.format?.toUpperCase() ?? context.s.unavailable,
                  ),
                  _FactRow(
                    label: context.s.codec,
                    value: info.codec?.toUpperCase() ?? context.s.unavailable,
                  ),
                  _FactRow(
                    label: context.s.sampleRate,
                    value: info.sampleRateHz != null
                        ? _khz(info.sampleRateHz!)
                        : context.s.unavailable,
                  ),
                  _FactRow(
                    label: context.s.bitrate,
                    value: info.bitrateKbps != null
                        ? '${_thousands(info.bitrateKbps!)} kbps'
                        : context.s.unavailable,
                  ),
                  _FactRow(
                    label: context.s.duration,
                    value: info.durationMs != null
                        ? _formatDuration(info.durationMs!)
                        : context.s.unavailable,
                  ),
                  _FactRow(
                    label: context.s.location,
                    value: info.locationLabel(context.s),
                  ),
                ],
              ),
              _SectionHeader(title: context.s.signal),
              _FactGroup(
                children: <Widget>[
                  _FactRow(
                    label: context.s.frequencyRange,
                    value: info.sampleRateHz != null
                        ? context.s.upToNyquist(_khz(info.sampleRateHz! ~/ 2))
                        : context.s.unavailable,
                  ),
                  // Solo sin pérdida con bitDepth real (Mornye): el rango
                  // dinámico teórico es 6.02 dB por bit.
                  if (info.lossless && info.bitDepth != null)
                    _FactRow(
                      label: context.s.dynamicRange,
                      value: '${(6.02 * info.bitDepth!).round()} dB',
                    ),
                ],
              ),
              _SectionHeader(title: context.s.loudness),
              _FactGroup(
                children: <_FactRow>[
                  // Sin etiquetas ReplayGain legibles: el host no expone
                  // ffprobe y MediaMetadataRetriever no da ReplayGain.
                  // "No disponible", nunca un valor inventado.
                  _FactRow(
                    label: context.s.trackGain,
                    value: context.s.unavailable,
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

/// Encabezado de sección (Mornye `SettingsSectionHeader` en vidrio):
/// bodyLarge gris w600. Alineación de Mornye (tokens gapXl 24 / gapLg
/// 16): encabezado a 8, grupo a 24 y texto de fila a 40 del borde del
/// vidrio; la hoja ya aporta 8 de padding interno, así que aquí el
/// encabezado va a 0 y el grupo a 16.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 6),
      child: Text(
        title,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Grupo de filas con el relleno translúcido de control sobre el vidrio
/// (Mornye `_FactGroup`): radio 28, sin componentes Material.
class _FactGroup extends StatelessWidget {
  const _FactGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      rows.add(
        child is _FactRow
            ? _FactRow(
                label: child.label,
                value: child.value,
                valueColor: child.valueColor,
                valueWeight: child.valueWeight,
                last: i == children.length - 1,
              )
            : child,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Material(
        color: MornyeTheme.controlFill(context),
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: Column(mainAxisSize: MainAxisSize.min, children: rows),
      ),
    );
  }
}

/// Una fila etiqueta/valor (Mornye `_FactRow`): etiqueta a la izquierda,
/// valor gris a la derecha (máx. 55% del ancho, alineado a la derecha,
/// dígitos tabulares), hairline entre filas.
class _FactRow extends StatelessWidget {
  const _FactRow({
    required this.label,
    required this.value,
    this.last = false,
    this.valueColor,
    this.valueWeight,
  });

  final String label;
  final String value;
  final bool last;
  final Color? valueColor;
  final FontWeight? valueWeight;

  static final _digits = RegExp(r'\d+');

  /// [value] con solo sus dígitos a ancho fijo, para que "6:45" y
  /// "320 kbps" no bailen (Mornye `_withTabularDigits`).
  static TextSpan _withTabularDigits(String value) {
    final spans = <TextSpan>[];
    var end = 0;
    for (final match in _digits.allMatches(value)) {
      if (match.start > end) {
        spans.add(TextSpan(text: value.substring(end, match.start)));
      }
      spans.add(
        TextSpan(
          text: match[0],
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
      );
      end = match.end;
    }
    if (end < value.length) spans.add(TextSpan(text: value.substring(end)));
    return TextSpan(children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final valueStyle = theme.textTheme.bodyLarge?.copyWith(
      color: valueColor ?? theme.colorScheme.onSurfaceVariant,
      fontWeight: valueWeight,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: LayoutBuilder(
              builder: (context, constraints) => Row(
                children: <Widget>[
                  Expanded(
                    child: Text(label, style: theme.textTheme.bodyLarge),
                  ),
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * 0.55,
                    ),
                    child: Text.rich(
                      _withTabularDigits(value),
                      textAlign: TextAlign.end,
                      style: valueStyle,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (!last)
          Divider(
            height: 1,
            indent: 16,
            color: Colors.white.withValues(alpha: 0.12),
          ),
      ],
    );
  }
}

/// kHz con 0 decimales si es entero (48 kHz), 1 si no (44.1 kHz).
/// Misma regla que `AudioFormatInfo._khz`.
String _khz(int hz) {
  final value = hz / 1000;
  return value == value.truncateToDouble()
      ? '${value.toInt()} kHz'
      : '${value.toStringAsFixed(1)} kHz';
}

/// Miles con coma (Mornye `_thousands`): 1411 → "1,411".
String _thousands(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

/// m:ss (6:45), misma fórmula que el reproductor.
String _formatDuration(int ms) {
  final totalSeconds = ms ~/ 1000;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
