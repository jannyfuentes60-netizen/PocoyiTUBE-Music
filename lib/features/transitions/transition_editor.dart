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
import '../../widgets/mornye_sheet.dart';
import '../../widgets/pocoyi_pressable.dart';
import '../../widgets/pocoyi_icon.dart';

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
        cueOffsetSeconds: (json['cueOffsetSeconds'] as num?)?.toDouble() ?? 0,
        exitOffsetSeconds: (json['exitOffsetSeconds'] as num?)?.toDouble() ?? 0,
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
    // Alternado manual (call & response): frase de la saliente,
    // el mismo segundo instrumental de la entrante, frase, el
    // mismo segundo… hasta que la entrante entra completa. El
    // corte dura loopSeconds (1 s) y se repite en el motor.
    'alternado' => copyWith(
      preset: name,
      bars: 4,
      seconds: 8,
      curve: 'smooth',
      bassSwap: 0.8,
      bassPoint: 0.5,
      filter: 'none',
      beatmatch: true,
      loopSeconds: 1,
      loopCount: 0,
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
    'melt' => (math.pow(1 - x, 1.6).toDouble(), math.pow(x, 1.6).toDouble()),
    'early' => (
      math.cos(math.min(1, x * 1.6) * math.pi / 2),
      math.sin(math.max(0, (x - 0.35) / 0.65) * math.pi / 2),
    ),
    'late' => (
      math.cos(math.max(0, (x - 0.35) / 0.65) * math.pi / 2),
      math.sin(math.min(1, x * 1.6) * math.pi / 2),
    ),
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
              CustomTransition.fromJson(Map<String, dynamic>.from(entry))
                  .key: CustomTransition.fromJson(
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
          .setCustomTransitions(state.values.map((t) => t.toJson()).toList());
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
      await ref.read(hostChannelProvider).setCustomTransitions(
        <Map<String, dynamic>>[
          ...state.values
              .where((t) => t.key != transition.key)
              .map((t) => t.toJson()),
          transition.toJson(),
        ],
      );
    } catch (_) {}
  }
}

final customTransitionsProvider =
    NotifierProvider<CustomTransitionsNotifier, Map<String, CustomTransition>>(
      CustomTransitionsNotifier.new,
    );

const transitionPresets = <String>[
  'auto',
  'alternado',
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
  'alternado' => context.s.transitionAlternado,
  _ => context.s.transitionAuto,
};

String presetHint(BuildContext context, String preset) => switch (preset) {
  'fade' => context.s.transitionHintFade,
  'rise' => context.s.transitionHintRise,
  'blend' => context.s.transitionHintBlend,
  'wave' => context.s.transitionHintWave,
  'melt' => context.s.transitionHintMelt,
  'slam' => context.s.transitionHintSlam,
  'loop' => context.s.transitionHintLoop,
  'alternado' => context.s.transitionHintAlternado,
  _ => context.s.transitionHintAuto,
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
      child: PocoyiPressable(
        visualOnly: true,
        pressedScale: 0.99,
        highlightAlpha: 0.04,
        borderRadius: BorderRadius.circular(14),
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
                const PocoyiIcon(CupertinoIcons.waveform, size: 18),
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
                const PocoyiIcon(CupertinoIcons.chevron_right, size: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Menú deslizante desde abajo, simple como Spotify Mix: preset,
/// duración en compases, escuchar y guardar. Lo técnico (curva,
/// bajos, filtro, cue…) queda colapsado en «Avanzado».
Future<void> openTransitionEditor(
  BuildContext context, {
  required String playlistId,
  required MediaItem from,
  required MediaItem to,
}) async {
  // Sin pastilla de secciones ni pastilla del reproductor
  // mientras el creador está abierto: el shell las esconde.
  final container = ProviderScope.containerOf(context);
  final editorOpen = container.read(transitionEditorOpenProvider.notifier);
  editorOpen.set(true);
  try {
    await showMornyeSheet<void>(
      context,
      glassEnabled: container.read(glassActuallyEnabledProvider),
      child: TransitionEditorPage(playlistId: playlistId, from: from, to: to),
    );
  } finally {
    editorOpen.set(false);
  }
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
  bool _advanced = false;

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

  String? _bpmLine(Map<String, dynamic>? analysis) {
    final bpm = (analysis?['bpm'] as num?)?.round();
    if (bpm == null || bpm <= 0) return null;
    final camelot = analysis?['camelot'] as String?;
    return '$bpm BPM${camelot == null ? '' : ' · $camelot'}';
  }

  Future<void> _preview() async {
    if (_previewing) return;
    setState(() => _previewing = true);
    try {
      await ref.read(customTransitionsProvider.notifier).pushPreview(_draft);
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
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.86,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              context.s.transitionEditor,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(child: _trackMini(widget.from, _fromAnalysis)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: PocoyiIcon(
                    CupertinoIcons.arrow_right,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Expanded(child: _trackMini(widget.to, _toAnalysis)),
              ],
            ),
            const SizedBox(height: 14),
            _CurveGraph(curve: _draft.curve, preset: _draft.preset),
            const SizedBox(height: 16),
            _label(context.s.transitionPresets),
            SizedBox(
              height: 42,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: transitionPresets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final preset = transitionPresets[i];
                  final selected = _draft.preset == preset;
                  return _Pill(
                    label: presetLabel(context, preset),
                    selected: selected,
                    onTap: () =>
                        setState(() => _draft = _draft.applyPreset(preset)),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Text(
              presetHint(context, _draft.preset),
              style: TextStyle(
                fontSize: 13,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            _label(context.s.transitionLength),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.45,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: <Widget>[
                  for (final bars in <int>[2, 4, 8])
                    Expanded(
                      child: _Segment(
                        label: '$bars ${context.s.transitionBars}',
                        selected: _draft.bars == bars,
                        onTap: () => setState(
                          () => _draft = _draft.copyWith(bars: bars),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.35,
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          context.s.transitionBeatmatch,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          context.s.transitionBeatmatchHint,
                          style: TextStyle(
                            fontSize: 13,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Ios27Switch(
                    value: _draft.beatmatch,
                    onChanged: (v) =>
                        setState(() => _draft = _draft.copyWith(beatmatch: v)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _previewing ? null : _preview,
                    icon: PocoyiIcon(
                      _previewing
                          ? CupertinoIcons.hourglass
                          : CupertinoIcons.play_fill,
                      size: 18,
                    ),
                    label: Text(context.s.transitionPreview),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(27),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () async {
                      await ref
                          .read(customTransitionsProvider.notifier)
                          .put(_draft);
                      if (context.mounted) Navigator.of(context).pop();
                    },
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(27),
                      ),
                    ),
                    child: Text(
                      context.s.save,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            PocoyiPressable(
              visualOnly: true,
              pressedScale: 0.99,
              highlightAlpha: 0.04,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                onTap: () => setState(() => _advanced = !_advanced),
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        context.s.transitionAdvanced,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: _advanced ? 0.5 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: PocoyiIcon(
                          CupertinoIcons.chevron_down,
                          size: 16,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_advanced) ..._advancedControls(),
            if (saved != null)
              TextButton.icon(
                onPressed: () async {
                  await ref
                      .read(customTransitionsProvider.notifier)
                      .remove(saved);
                  if (context.mounted) Navigator.of(context).pop();
                },
                icon: const PocoyiIcon(CupertinoIcons.trash, size: 17),
                label: Text(context.s.transitionDelete),
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Lo técnico, escondido: solo quien lo busca lo abre.
  List<Widget> _advancedControls() {
    return <Widget>[
      _slider(
        context.s.transitionSeconds,
        _draft.seconds,
        1,
        20,
        (v) => _draft = _draft.copyWith(seconds: v),
        suffix: 's',
      ),
      const SizedBox(height: 12),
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
            _Pill(
              label: switch (curve) {
                'linear' => context.s.transitionCurveLinear,
                'overlap' => context.s.transitionCurveOverlap,
                'melt' => context.s.transitionMelt,
                'early' => context.s.transitionCurveEarly,
                'late' => context.s.transitionCurveLate,
                'slam' => context.s.transitionSlam,
                _ => context.s.transitionCurveSmooth,
              },
              selected: _draft.curve == curve,
              onTap: () =>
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
      const SizedBox(height: 12),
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
            _Pill(
              label: switch (filter) {
                'rise' => context.s.transitionFilterRise,
                'wave' => context.s.transitionFilterWave,
                'melt' => context.s.transitionFilterMelt,
                'blend' => context.s.transitionFilterBlend,
                _ => context.s.transitionFilterNone,
              },
              selected: _draft.filter == filter,
              onTap: () =>
                  setState(() => _draft = _draft.copyWith(filter: filter)),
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
      const SizedBox(height: 8),
    ];
  }

  Widget _trackMini(MediaItem item, Map<String, dynamic>? analysis) {
    final bpm = _bpmLine(analysis);
    return Row(
      children: <Widget>[
        CoverImage.forItem(
          item,
          width: 52,
          height: 52,
          borderRadius: BorderRadius.circular(10),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                bpm == null ? item.channel : '${item.channel} · $bpm',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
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

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? scheme.primary
          : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(21),
      clipBehavior: Clip.antiAlias,
      child: PocoyiPressable(
        visualOnly: true,
        pressedScale: 0.99,
        highlightAlpha: 0.04,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: selected ? scheme.onPrimary : scheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primary : Colors.transparent,
      borderRadius: BorderRadius.circular(13),
      clipBehavior: Clip.antiAlias,
      child: PocoyiPressable(
        visualOnly: true,
        pressedScale: 0.99,
        highlightAlpha: 0.04,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: selected ? scheme.onPrimary : scheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CurveGraph extends StatelessWidget {
  const _CurveGraph({required this.curve, this.preset = 'auto'});

  final String curve;
  final String preset;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 68,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(18),
      ),
      child: CustomPaint(
        painter: _CurvePainter(
          curve: curve,
          preset: preset,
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
    this.preset = 'auto',
    required this.outColor,
    required this.inColor,
  });

  final String curve;
  final String preset;
  final Color outColor;
  final Color inColor;

  @override
  void paint(Canvas canvas, Size size) {
    void line(bool outgoing, Color color) {
      final path = Path();
      for (var i = 0; i <= 60; i++) {
        final t = i / 60;
        final gains = preset == 'alternado'
            ? _alternadoGains(t)
            : transitionGains(curve, t);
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

  /// Frase / instrumental / frase… y entrada completa al final:
  /// el gráfico dibuja el patrón que suena.
  (double, double) _alternadoGains(double t) {
    if (t >= 0.75) {
      final x = (t - 0.75) / 0.25;
      return (1 - x, x);
    }
    final phase = (t / 0.75 * 3) % 1;
    return phase > 2 / 3 ? (0.12, 1.0) : (1.0, 0.0);
  }

  @override
  bool shouldRepaint(_CurvePainter oldDelegate) =>
      oldDelegate.curve != curve ||
      oldDelegate.preset != preset ||
      oldDelegate.outColor != outColor ||
      oldDelegate.inColor != inColor;
}
