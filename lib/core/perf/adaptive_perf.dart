import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// +143: optimización adaptativa por presupuesto de frame.
///
/// El perfil de arranque se decidía solo por RAM: un equipo de 8 GB
/// caía en vidrio FULL premium aunque su GPU sea de gama media
/// (Adreno 710) y su panel pida 144 Hz (6.9 ms por frame, contra
/// 11.1 ms a 90 Hz). No es que el equipo sea débil: es que la app
/// le exigía el shader más caro con el presupuesto más corto.
///
/// Esto no baja la calidad global ni toca el modo FULL/FROST/OFF
/// que eligió el usuario: mide frames reales y ajusta solo el
/// costo del shader de vidrio y cuántas superficies muestrean el
/// fondo a la vez. Si los frames sobran, vuelve solo a premium.
/// +146: cómo rasteriza una superficie de vidrio según nivel.
/// En Meizu, Ahorro seguía a 50 fps con raster p90 18.9 ms:
/// cada superficie focal pagaba lente shader. En Ahorro las
/// focales en reposo pasan a blur agrupado (una captura
/// compartida) y solo la lente de interacción bajo el dedo
/// conserva el shader premium focal.
enum GlassRasterMode { lens, groupedBlur, tintOnly }

GlassRasterMode glassRasterMode(
  PerfLevel level, {
  required bool focal,
  required bool interaction,
}) {
  if (interaction) return GlassRasterMode.lens;
  if (!focal) {
    return level == PerfLevel.premium
        ? GlassRasterMode.groupedBlur
        : GlassRasterMode.tintOnly;
  }
  return level == PerfLevel.saver
      ? GlassRasterMode.groupedBlur
      : GlassRasterMode.lens;
}

enum PerfLevel {
  /// Shader premium completo en todas las superficies de vidrio.
  premium,

  /// Shader ligero (el paquete lo mide 5-10x más barato que
  /// BackdropFilter) y las superficies no focales dejan de
  /// muestrear el fondo: conservan tinte y borde, una capa menos.
  balanced,

  /// Como balanced, con blur más corto y sin aberración cromática.
  saver,
}

class PerfStats {
  const PerfStats({
    required this.level,
    required this.refreshRate,
    required this.p90Ms,
    required this.jankRatio,
    required this.samples,
    this.fps = 0,
    this.buildP90Ms = 0,
    this.rasterP90Ms = 0,
    this.worstMs = 0,
  });

  final PerfLevel level;
  final double refreshRate;

  /// Percentil 90 del tiempo build+raster de la ventana, en ms.
  final double p90Ms;

  /// Fracción de frames que pasaron del presupuesto del panel.
  final double jankRatio;
  final int samples;

  /// +145 fps real: cuadros presentados por segundo según el
  /// intervalo entre vsync (totalSpan), no build+raster sumados
  /// (van en pipeline y sumarlos duplica el costo).
  final double fps;
  final double buildP90Ms;
  final double rasterP90Ms;
  final double worstMs;

  double get budgetMs => refreshRate > 0 ? 1000 / refreshRate : 16.7;

  String get levelLabel => switch (level) {
    PerfLevel.premium => 'Premium',
    PerfLevel.balanced => 'Equilibrado',
    PerfLevel.saver => 'Ahorro',
  };

  String get diagnostic =>
      'Rendimiento adaptativo: $levelLabel · '
      '${fps > 0 ? '${fps.round()} fps reales de ' : ''}'
      '${refreshRate.round()} Hz · p90 ${p90Ms.toStringAsFixed(1)} ms '
      'de ${budgetMs.toStringAsFixed(1)} ms '
      '(build ${buildP90Ms.toStringAsFixed(1)} · '
      'raster ${rasterP90Ms.toStringAsFixed(1)} · '
      'peor ${worstMs.toStringAsFixed(0)}) · '
      'frames tardíos ${(jankRatio * 100).round()}%';
}

/// Gobernador puro y testeable: recibe tiempos de frame (build +
/// raster, en ms) y decide el nivel con histéresis para no oscilar.
class PerfGovernor {
  PerfGovernor({
    required this.refreshRate,
    PerfLevel initial = PerfLevel.premium,
  }) : level = initial;

  final double refreshRate;
  PerfLevel level;

  static const int windowSize = 90;
  final List<double> _window = <double>[];
  int _cleanWindows = 0;
  int totalSamples = 0;
  double lastP90Ms = 0;
  double lastJankRatio = 0;
  double lastFps = 0;
  double lastBuildP90Ms = 0;
  double lastRasterP90Ms = 0;
  double lastWorstMs = 0;
  final List<double> _buildWindow = <double>[];
  final List<double> _rasterWindow = <double>[];
  final List<double> _spanWindow = <double>[];

  double get budgetMs => refreshRate > 0 ? 1000 / refreshRate : 16.7;

  /// Nivel inicial según píxeles por segundo, no por marca de
  /// chip: la abuela (Moto G 5G 2023, Snapdragon, 720p a 120 Hz,
  /// ~138 Mpx/s) va fluida; el Meizu (1.5K a 144 Hz, ~476 Mpx/s)
  /// y el Moto G85 (1080p a 120 Hz, ~311 Mpx/s) pagan 2-3x más
  /// píxeles de blur/shader por segundo con GPU de gama media.
  /// Sobre ~240 Mpx/s se arranca en equilibrado y se sube a
  /// premium solo si los frames reales sobran.
  static PerfLevel initialForDisplay({
    required double refreshRate,
    required double widthPx,
    required double heightPx,
  }) {
    final megapixelsPerSecond = widthPx * heightPx * refreshRate / 1e6;
    return megapixelsPerSecond > 240 ? PerfLevel.balanced : PerfLevel.premium;
  }

  /// +145: alimenta build/raster/span reales. El costo que manda
  /// es max(build, raster) por pipeline; el fps sale del span.
  bool feedTiming({
    required double buildMs,
    required double rasterMs,
    required double spanMs,
  }) {
    _buildWindow.add(buildMs);
    _rasterWindow.add(rasterMs);
    if (spanMs > 0 && spanMs < 250) _spanWindow.add(spanMs);
    return feed(buildMs > rasterMs ? buildMs : rasterMs);
  }

  static double _p90(List<double> values) {
    if (values.isEmpty) return 0;
    final sorted = List<double>.of(values)..sort();
    return sorted[(sorted.length * 0.9).floor().clamp(0, sorted.length - 1)];
  }

  /// Alimenta un frame. Devuelve true si el nivel cambió.
  bool feed(double frameMs) {
    if (frameMs <= 0 || frameMs > 250) return false;
    totalSamples++;
    _window.add(frameMs);
    if (_window.length < windowSize) return false;
    final sorted = List<double>.of(_window)..sort();
    _window.clear();
    lastP90Ms =
        sorted[(sorted.length * 0.9).floor().clamp(0, sorted.length - 1)];
    lastJankRatio = sorted.where((ms) => ms > budgetMs).length / sorted.length;
    lastWorstMs = sorted.last;
    lastBuildP90Ms = _p90(_buildWindow);
    lastRasterP90Ms = _p90(_rasterWindow);
    if (_spanWindow.isNotEmpty) {
      final avgSpan = _spanWindow.reduce((a, b) => a + b) / _spanWindow.length;
      // Span medio menor que el presupuesto = vsync alcanzado;
      // fps real nunca pasa del panel.
      lastFps = avgSpan > 0
          ? (1000 / avgSpan).clamp(0, refreshRate).toDouble()
          : 0;
    }
    _buildWindow.clear();
    _rasterWindow.clear();
    _spanWindow.clear();
    final overloaded = lastJankRatio > 0.25 || lastP90Ms > budgetMs * 1.6;
    final clean = lastJankRatio < 0.05 && lastP90Ms < budgetMs * 0.85;
    if (overloaded && level != PerfLevel.saver) {
      level = PerfLevel.values[level.index + 1];
      _cleanWindows = 0;
      return true;
    }
    if (clean && level != PerfLevel.premium) {
      // Subir exige varias ventanas limpias seguidas: bajar es
      // rápido (quitar el lag), subir es lento (no oscilar).
      if (++_cleanWindows >= 6) {
        level = PerfLevel.values[level.index - 1];
        _cleanWindows = 0;
        return true;
      }
    } else if (!clean) {
      _cleanWindows = 0;
    }
    return false;
  }

  PerfStats get stats => PerfStats(
    level: level,
    refreshRate: refreshRate,
    p90Ms: lastP90Ms,
    jankRatio: lastJankRatio,
    samples: totalSamples,
    fps: lastFps,
    buildP90Ms: lastBuildP90Ms,
    rasterP90Ms: lastRasterP90Ms,
    worstMs: lastWorstMs,
  );
}

class AdaptivePerfNotifier extends Notifier<PerfStats> {
  @override
  PerfStats build() => const PerfStats(
    level: PerfLevel.premium,
    refreshRate: 60,
    p90Ms: 0,
    jankRatio: 0,
    samples: 0,
  );

  PerfGovernor? _governor;
  bool _started = false;
  DateTime? _startedAt;

  void start() {
    if (_started) return;
    _started = true;
    _startedAt = DateTime.now();
    final views = SchedulerBinding.instance.platformDispatcher.views;
    final view = views.isEmpty ? null : views.first;
    final rate = view?.display.refreshRate ?? 60.0;
    final size = view?.physicalSize;
    _governor = PerfGovernor(
      refreshRate: rate > 0 ? rate : 60,
      initial: PerfGovernor.initialForDisplay(
        refreshRate: rate > 0 ? rate : 60,
        widthPx: size?.width ?? 1080,
        heightPx: size?.height ?? 2400,
      ),
    );
    state = _governor!.stats;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void _onTimings(List<ui.FrameTiming> timings) {
    final governor = _governor;
    if (governor == null) return;
    // Los primeros 2 s son arranque (compilación, primera
    // rasterización del vidrio): no cuentan como lag sostenido.
    if (DateTime.now().difference(_startedAt!) < const Duration(seconds: 2)) {
      return;
    }
    var changed = false;
    for (final timing in timings) {
      changed =
          governor.feedTiming(
            buildMs: timing.buildDuration.inMicroseconds / 1000,
            rasterMs: timing.rasterDuration.inMicroseconds / 1000,
            spanMs: timing.totalSpan.inMicroseconds / 1000,
          ) ||
          changed;
    }
    // Actualizar el diagnóstico por ventana, no por frame.
    if (changed || governor.totalSamples % PerfGovernor.windowSize == 0) {
      state = governor.stats;
    }
  }
}

final adaptivePerfProvider = NotifierProvider<AdaptivePerfNotifier, PerfStats>(
  AdaptivePerfNotifier.new,
);
