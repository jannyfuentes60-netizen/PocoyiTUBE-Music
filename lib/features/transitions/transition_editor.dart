import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/media.dart';
import '../../core/providers/providers.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/mornye_chrome.dart';

/// Creador de transiciones tipo Spotify Mix (1.0.6): en una
/// playlist, entre dos rolas seguidas se guarda UNA transición con
/// preset, duración en compases, curva de volumen, EQ/bajos,
/// filtro, beatmatch BPM, puntos de entrada/salida y repetición
/// del outro. Al reproducir ese par, el motor de decks AutoMix
/// aplica exactamente eso, aunque AutoMix general esté apagado.
class CustomTransition {
  const CustomTransition({
    required this.playlistId,
    required this.fromId,
    required this.toId,
    this.preset = 'auto',
    this.bars = 4,
    this.seconds = 8,
    this.curve = 'smooth',
    this.bassSwap = 0.5,
    this.bassPoint = 0.5,
    this.filter = 'none',
    this.beatmatch = true,
    this.tempoPercent = 0,
    this.cueOffsetSeconds = 0,
    this.exitOffsetSeconds = 0,
    this.loopSeconds = 0,
    this.loopCount = 0,
  });

  final String playlistId;
  final String fromId;
  final String toId;
  final String preset;
  final int bars;
  final double seconds;
  final String curve;
  final double bassSwap;
  final double bassPoint;
  final String filter;
  final bool beatmatch;
  final double tempoPercent;
  final double cueOffsetSeconds;
  final double exitOffsetSeconds;
  final double loopSeconds;
  final int loopCount;

  String get key => '$playlistId|$fromId>$toId';
  String get pairKey => '$fromId>$toId';

  CustomTransition copyWith({
    String? preset,
    int? bars,
    double? seconds,
    String? curve,
    double? bassSwap,
    double? bassPoint,
    String? filter,
    bool? beatmatch,
    double? tempoPercent,
    double? cueOffsetSeconds,
    double? exitOffsetSeconds,
    double? loopSeconds,
    int? loopCount,
  }) => CustomTransition(
    playlistId: playlistId,
    fromId: fromId,
    toId: toId,
    preset: preset ?? this.preset,
    bars: bars ?? this.bars,
    seconds: seconds ?? this.seconds,
    curve: curve ?? this.curve,
    bassSwap: bassSwap ?? this.bassSwap,
    bassPoint: bassPoint ?? this.bassPoint,
    filter: filter ?? this.filter,
    beatmatch: beatmatch ?? this.beatmatch,
    tempoPercent: tempoPercent ?? this.tempoPercent,
    cueOffsetSeconds: cueOffsetSeconds ?? this.cueOffsetSeconds,
    exitOffsetSeconds: exitOffsetSeconds ?? this.exitOffsetSeconds,
    loopSeconds: loopSeconds ?? this.loopSeconds,
    loopCount: loopCount ?? this.loopCount,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'playlistId': playlistId,
    'fromId': fromId,
    'toId': toId,
    'preset': preset,
    'bars': bars,
    'seconds': seconds,
    'curve': curve,
    'bassSwap': bassSwap,
    'bassPoint': bassPoint,
    'filter': filter,
    'beatmatch': beatmatch,
    'tempoPercent': tempoPercent,
    'cueOffsetSeconds': cueOffsetSeconds,
    'exitOffsetSeconds': exitOffsetSeconds,
    'loopSeconds': loopSeconds,
    'loopCount': loopCount,
  };

  factory CustomTransition.fromJson(Map<String, dynamic> json) =>
      CustomTransition(
        playlistId: json['playlistId'] as String? ?? '',
        fromId: json['fromId'] as String? ?? '',
        toId: json['toId'] as String? ?? '',
        preset: json['preset'] as String? ?? 'auto',
        bars: (json['bars'] as num?)?.toInt() ?? 4,
        seconds: (json['seconds'] as num?)?.toDouble() ?? 8,
        curve: json['curve'] as String? ?? 'smooth',
        bassSwap: (json['bassSwap'] as num?)?.toDouble() ?? 0.5,
        bassPoint: (json['bassPoint'] as num?)?.toDouble() ?? 0.5,
        filter: json['filter'] as String? ?? 'none',
        beatmatch: json['beatmatch'] as bool? ?? true,
        tempoPercent: (json['tempoPercent'] as num?)?.toDouble() ?? 0,
        cueOffsetSeconds:
            (json['cueOffsetSeconds'] as num?)?.toDouble() ?? 0,
        exitOffsetSeconds:
            (json['exitOffsetSeconds'] as num?)?.toDouble() ?? 0,
        loopSeconds: (json['loopSeconds'] as num?)?.toDouble() ?? 0,
        loopCount: (json['loopCount'] as num?)?.toInt() ?? 0,
      );

  /// Presets de Spotify Mix traducidos a parámetros reales:
  /// Fade = equal-power + bajos al centro; Rise = overlap, bajos
  /// al final y filtro que se abre; Blend = overlap largo con
  /// cruce por bandas; Wave = pasa-bajos en ambas; Melt = cruce
  /// difuso con pasa-altos; Slam = corte seco al centro.
  CustomTransition applyPreset(String name) => switch (name) {
    'fade' => copyWith(
      preset: name,
      bars: 4,
      seconds: 8,
      curve: 'smooth',
      bassSwap: 0.8,
      bassPoint: 0.5,
      filter: 'none',
    ),
    'rise' => copyWith(
      preset: name,
      bars: 8,
      seconds: 14,
      curve: 'overlap',
      bassSwap: 1,
      bassPoint: 0.85,
      filter: 'rise',
    ),
    'blend' => copyWith(
      preset: name,
      bars: 8,
      seconds: 14,
      curve: 'overlap',
      bassSwap: 0.7,
      bassPoint: 0.5,
      filter: 'blend',
    ),
    'wave' => copyWith(
      preset: name,
      bars: 4,
      seconds: 10,
      curve: 'overlap',
      bassSwap: 0.8,
      bassPoint: 0.5,
      filter: 'wave',
    ),
    'melt' => copyWith(
      preset: name,
      bars: 8,
      seconds: 12,
      curve: 'melt',
      bassSwap: 0.6,
      bassPoint: 0.5,
      filter: 'melt',
    ),
    'slam' => copyWith(
      preset: name,
      bars: 2,
      seconds: 2,
      curve: 'slam',
      bassSwap: 0,
      bassPoint: 0.5,
      filter: 'none',
    ),
    'loop' => copyWith(
      preset: name,
      bars: 4,
      seconds: 10,
      curve: 'smooth',
      bassSwap: 0.8,
      bassPoint: 0.5,
      filter: 'wave',
      loopSeconds: 2,
      loopCount: 2,
    ),
    _ => copyWith(preset: 'auto', bars: 4, seconds: 8, curve: 'smooth'),
  };
}

/// Ganancias de la curva, espejo de AutoMixCurves en Kotlin: el
/// gráfico del editor dibuja exactamente lo que suena.
(double, double) transitionGains(String curve, double t) {
  final x = t.clamp(0.0, 1.0);
  return switch (curve) {
    'linear' => (1 - x, x),
    'overlap' => (
      x < 0.8 ? 1.0 : math.cos((x - 0.8) / 0.2 * math.pi / 2),
      x > 0.2 ? 1.0 : math.sin(x / 0.2 * math.pi / 2),
    ),
    'slam' => x < 0.5 ? (1.0, 0.0) : (0.0, 1.0),
    'melt' => (
      math.pow(1 - x, 1.6).toDouble(),
      math.pow(x, 1.6).toDouble(),
    ),
    'early' => (math.cos(math.min(1, x * 1.6) * math.pi / 2),
      math.sin(math.max(0, (x - 0.35) / 0.65) * math.pi / 2)),
    'late' => (math.cos(math.max(0, (x - 0.35) / 0.65) * math.pi / 2),
      math.sin(math.min(1, x * 1.6) * math.pi / 2)),
    _ => (math.cos(x * math.pi / 2), math.sin(x * math.pi / 2)),
  };
}

class CustomTransitionsNotifier
    extends Notifier<Map<String, CustomTransition>> {
  static const _prefsKey = 'custom_transitions_v1';
  bool _disposed = false;

  @override
  Map<String, CustomTransition> build() {
    ref.onDispose(() => _disposed = true);
    unawaited(_load());
    return const <String, CustomTransition>{};
  }

  CustomTransition? forPair(String playlistId, MediaItem from, MediaItem to) =>
      state['$playlistId|${from.id}>${to.id}'];

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (_disposed) return;
    final raw = prefs.getString(_prefsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        state = <String, CustomTransition>{
          for (final entry in list)
            if (entry is Map)
              CustomTransition.fromJson(
                Map<String, dynamic>.from(entry),
              ).key: CustomTransition.fromJson(
                Map<String, dynamic>.from(entry),
              ),
        };
      } catch (_) {
        state = const <String, CustomTransition>{};
      }
    }
    await _push();
  }

  Future<void> _push() async {
    try {
      await ref
          .read(hostChannelProvider)
          .setCustomTransitions(
            state.values.map((t) => t.toJson()).toList(),
          );
    } catch (_) {
      // Windows sin motor de decks: se guarda igual.
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode(state.values.map((t) => t.toJson()).toList()),
    );
    await _push();
  }

  Future<void> put(CustomTransition transition) async {
    state = <String, CustomTransition>{...state, transition.key: transition};
    await _save();
  }

  Future<void> remove(CustomTransition transition) async {
    state = <String, CustomTransition>{...state}..remove(transition.key);
    await _save();
  }

  /// Vista previa sin guardar: empuja esta transición al motor.
  Future<void> pushPreview(CustomTransition transition) async {
    try {
      await ref.read(hostChannelProvider).setCustomTransitions(<
        Map<String, dynamic>
      >[
        ...state.values
            .where((t) => t.key != transition.key)
            .map((t) => t.toJson()),
        transition.toJson(),
      ]);
    } catch (_) {}
  }
}

final customTransitionsProvider =
    NotifierProvider<
      CustomTransitionsNotifier,
      Map<String, CustomTransition>
    >(CustomTransitionsNotifier.new);

const transitionPresets = <String>[
  'auto',
  'fade',
  'rise',
  'blend',
  'wave',
  'melt',
  'slam',
  'loop',
];

String presetLabel(BuildContext context, String preset) => switch (preset) {
  'fade' => context.s.transitionFade,
  'rise' => context.s.transitionRise,
  'blend' => context.s.transitionBlend,
  'wave' => context.s.transitionWave,
  'melt' => context.s.transitionMelt,
  'slam' => context.s.transitionSlam,
  'loop' => context.s.transitionLoop,
  _ => context.s.transitionAuto,
};

/// Fila entre dos rolas en modo Mix, como la de Spotify.
class TransitionRow extends StatelessWidget {
  const TransitionRow({
    super.key,
    required this.transition,
    required this.onTap,
  });

  final CustomTransition? transition;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(64, 2, 20, 2),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.45,
            ),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: <Widget>[
              const Icon(CupertinoIcons.waveform, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  transition == null
                      ? context.s.transitionCreate
                      : '${presetLabel(context, transition!.preset)} · '
                            '${transition!.bars} ${context.s.transitionBars}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Icon(CupertinoIcons.chevron_right, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> openTransitionEditor(
  BuildContext context, {
  required String playlistId,
  required MediaItem from,
  required MediaItem to,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => TransitionEditorPage(
        playlistId: playlistId,
        from: from,
        to: to,
      ),
    ),
  );
}

class TransitionEditorPage extends ConsumerStatefulWidget {
  const TransitionEditorPage({
    super.key,
    required this.playlistId,
    required this.from,
    required this.to,
  });

  final String playlistId;
  final MediaItem from;
  final MediaItem to;

  @override
  ConsumerState<TransitionEditorPage> createState() =>
      _TransitionEditorPageState();
}

class _TransitionEditorPageState extends ConsumerState<TransitionEditorPage> {
  late CustomTransition _draft;
  Map<String, dynamic>? _fromAnalysis;
  Map<String, dynamic>? _toAnalysis;
  bool _previewing = false;

  @override
  void initState() {
    super.initState();
    _draft =
        ref
            .read(customTransitionsProvider.notifier)
            .forPair(widget.playlistId, widget.from, widget.to) ??
        CustomTransition(
          playlistId: widget.playlistId,
          fromId: widget.from.id,
          toId: widget.to.id,
        );
    unawaited(_loadAnalysis());
  }

  Future<void> _loadAnalysis() async {
    final host = ref.read(hostChannelProvider);
    final from = await host.getAutoMixAnalysis(widget.from.id);
    final to = await host.getAutoMixAnalysis(widget.to.id);
    if (!mounted) return;
    setState(() {
      _fromAnalysis = from;
      _toAnalysis = to;
    });
  }

  String _analysisLine(Map<String, dynamic>? analysis) {
    if (analysis == null) return context.s.transitionBpmUnknown;
    final bpm = (analysis['bpm'] as num?)?.round();
    final camelot = analysis['camelot'] as String?;
    if (bpm == null || bpm <= 0) return context.s.transitionBpmUnknown;
    return '$bpm BPM${camelot == null ? '' : ' · $camelot'}';
  }

  Future<void> _preview() async {
    if (_previewing) return;
    setState(() => _previewing = true);
    try {
      await ref
          .read(customTransitionsProvider.notifier)
          .pushPreview(_draft);
      final host = ref.read(hostChannelProvider);
      await host.playStream(
        widget.from,
        queue: <MediaItem>[widget.from, widget.to],
        orderedCollection: true,
      );
      // Saltar cerca del final en cuanto la rola cargue: se escucha
      // el outro, la transición creada y la entrante.
      final deadline = DateTime.now().add(const Duration(seconds: 45));
      while (mounted && DateTime.now().isBefore(deadline)) {
        final player = ref.read(playerStateProvider);
        final duration = player.durationMs > 0
            ? player.durationMs
            : (widget.from.durationMs ?? 0);
        if (player.videoId == widget.from.id && duration > 30000) {
          final leadMs = (_draft.seconds * 1000).round() + 6000;
          await host.seekTo(math.max(0, duration - leadMs));
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final saved = ref
        .watch(customTransitionsProvider.notifier)
        .forPair(widget.playlistId, widget.from, widget.to);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.s.transitionEditor),
        actions: <Widget>[
          TextButton(
            onPressed: () async {
              await ref.read(customTransitionsProvider.notifier).put(_draft);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: Text(context.s.save),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: _trackCard(widget.from, _fromAnalysis)),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(CupertinoIcons.arrow_right),
              ),
              Expanded(child: _trackCard(widget.to, _toAnalysis)),
            ],
          ),
          const SizedBox(height: 16),
          _CurveGraph(curve: _draft.curve),
          const SizedBox(height: 8),
          Text(
            context.s.transitionCurveHint,
            style: TextStyle(
              fontSize: 13,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          _label(context.s.transitionPresets),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final preset in transitionPresets)
                ChoiceChip(
                  label: Text(presetLabel(context, preset)),
                  selected: _draft.preset == preset,
                  onSelected: (_) =>
                      setState(() => _draft = _draft.applyPreset(preset)),
                ),
            ],
          ),
          const SizedBox(height: 20),
          _label(context.s.transitionLength),
          SegmentedButton<int>(
            segments: <ButtonSegment<int>>[
              for (final bars in <int>[2, 4, 8])
                ButtonSegment<int>(
                  value: bars,
                  label: Text('$bars ${context.s.transitionBars}'),
                ),
            ],
            selected: <int>{_draft.bars},
            onSelectionChanged: (value) =>
                setState(() => _draft = _draft.copyWith(bars: value.first)),
          ),
          _slider(
            context.s.transitionSeconds,
            _draft.seconds,
            1,
            20,
            (v) => _draft = _draft.copyWith(seconds: v),
            suffix: 's',
          ),
          _label(context.s.transitionVolumeCurve),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final curve in <String>[
                'smooth',
                'linear',
                'overlap',
                'melt',
                'early',
                'late',
                'slam',
              ])
                ChoiceChip(
                  label: Text(switch (curve) {
                    'linear' => context.s.transitionCurveLinear,
                    'overlap' => context.s.transitionCurveOverlap,
                    'melt' => context.s.transitionMelt,
                    'early' => context.s.transitionCurveEarly,
                    'late' => context.s.transitionCurveLate,
                    'slam' => context.s.transitionSlam,
                    _ => context.s.transitionCurveSmooth,
                  }),
                  selected: _draft.curve == curve,
                  onSelected: (_) =>
                      setState(() => _draft = _draft.copyWith(curve: curve)),
                ),
            ],
          ),
          _slider(
            context.s.transitionBassSwap,
            _draft.bassSwap * 100,
            0,
            100,
            (v) => _draft = _draft.copyWith(bassSwap: v / 100),
            suffix: '%',
          ),
          _slider(
            context.s.transitionBassPoint,
            _draft.bassPoint * 100,
            10,
            95,
            (v) => _draft = _draft.copyWith(bassPoint: v / 100),
            suffix: '%',
          ),
          _label(context.s.transitionFilter),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final filter in <String>[
                'none',
                'rise',
                'wave',
                'melt',
                'blend',
              ])
                ChoiceChip(
                  label: Text(switch (filter) {
                    'rise' => context.s.transitionFilterRise,
                    'wave' => context.s.transitionFilterWave,
                    'melt' => context.s.transitionFilterMelt,
                    'blend' => context.s.transitionFilterBlend,
                    _ => context.s.transitionFilterNone,
                  }),
                  selected: _draft.filter == filter,
                  onSelected: (_) => setState(
                    () => _draft = _draft.copyWith(filter: filter),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(child: Text(context.s.transitionBeatmatch)),
              Ios27Switch(
                value: _draft.beatmatch,
                onChanged: (v) =>
                    setState(() => _draft = _draft.copyWith(beatmatch: v)),
              ),
            ],
          ),
          _slider(
            context.s.transitionTempo,
            _draft.tempoPercent,
            -8,
            8,
            (v) => _draft = _draft.copyWith(tempoPercent: v),
            suffix: '%',
            signed: true,
          ),
          _slider(
            context.s.transitionCue,
            _draft.cueOffsetSeconds,
            -8,
            16,
            (v) => _draft = _draft.copyWith(cueOffsetSeconds: v),
            suffix: 's',
            signed: true,
          ),
          _slider(
            context.s.transitionExit,
            _draft.exitOffsetSeconds,
            -12,
            12,
            (v) => _draft = _draft.copyWith(exitOffsetSeconds: v),
            suffix: 's',
            signed: true,
          ),
          _slider(
            context.s.transitionLoopSeconds,
            _draft.loopSeconds,
            0,
            8,
            (v) => _draft = _draft.copyWith(loopSeconds: v),
            suffix: 's',
          ),
          _slider(
            context.s.transitionLoopCount,
            _draft.loopCount.toDouble(),
            0,
            4,
            (v) => _draft = _draft.copyWith(loopCount: v.round()),
            suffix: '×',
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _previewing ? null : _preview,
            icon: Icon(
              _previewing
                  ? CupertinoIcons.hourglass
                  : CupertinoIcons.play_fill,
            ),
            label: Text(context.s.transitionPreview),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(27),
              ),
            ),
          ),
          if (saved != null) ...<Widget>[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                await ref
                    .read(customTransitionsProvider.notifier)
                    .remove(saved);
                if (context.mounted) Navigator.of(context).pop();
              },
              icon: const Icon(CupertinoIcons.trash),
              label: Text(context.s.transitionDelete),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _trackCard(MediaItem item, Map<String, dynamic>? analysis) {
    return Column(
      children: <Widget>[
        CoverImage.forItem(
          item,
          width: 96,
          height: 96,
          borderRadius: BorderRadius.circular(14),
        ),
        const SizedBox(height: 8),
        Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        Text(
          item.channel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
        Text(
          _analysisLine(analysis),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
  );

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    void Function(double) apply, {
    required String suffix,
    bool signed = false,
  }) {
    final shown = value == value.roundToDouble()
        ? value.round().toString()
        : value.toStringAsFixed(1);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: Text(label)),
              Text('${signed && value > 0 ? '+' : ''}$shown$suffix'),
            ],
          ),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: (v) => setState(() => apply(v)),
          ),
        ],
      ),
    );
  }
}

class _CurveGraph extends StatelessWidget {
  const _CurveGraph({required this.curve});

  final String curve;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 120,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(18),
      ),
      child: CustomPaint(
        painter: _CurvePainter(
          curve: curve,
          outColor: scheme.primary,
          inColor: scheme.tertiary,
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _CurvePainter extends CustomPainter {
  const _CurvePainter({
    required this.curve,
    required this.outColor,
    required this.inColor,
  });

  final String curve;
  final Color outColor;
  final Color inColor;

  @override
  void paint(Canvas canvas, Size size) {
    void line(bool outgoing, Color color) {
      final path = Path();
      for (var i = 0; i <= 60; i++) {
        final t = i / 60;
        final gains = transitionGains(curve, t);
        final gain = outgoing ? gains.$1 : gains.$2;
        final x = 14 + t * (size.width - 28);
        final y = size.height - 14 - gain * (size.height - 28);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 3
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    }

    line(true, outColor);
    line(false, inColor);
  }

  @override
  bool shouldRepaint(_CurvePainter oldDelegate) =>
      oldDelegate.curve != curve ||
      oldDelegate.outColor != outColor ||
      oldDelegate.inColor != inColor;
}
