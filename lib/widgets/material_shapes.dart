import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Formas orgánicas Material 3 Expressive (blob, scallop, corazón,
/// estrella, rombo) dibujadas con [CustomPaint], sin assets.
///
/// Se usan como decoración flotante en la configuración inicial:
/// entran con un pop escalonado, flotan y giran despacio. Todo
/// respeta el movimiento reducido del sistema (quedan quietas).

enum MaterialShapeKind { blob, scallop, heart, star, diamond, gear, cookie }

/// Una forma Material rellena, centrada en su caja.
class MaterialShape extends StatelessWidget {
  const MaterialShape({
    super.key,
    required this.kind,
    required this.color,
    this.size = 48,
    this.rotation = 0,
  });

  final MaterialShapeKind kind;
  final Color color;
  final double size;

  /// Rotación en radianes.
  final double rotation;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: rotation,
      child: CustomPaint(
        size: Size.square(size),
        painter: _MaterialShapePainter(kind: kind, color: color),
      ),
    );
  }
}

/// Forma decorativa que entra con pop (retardo escalonado) y luego
/// flota y gira en bucle suave. No captura toques.
class FloatingMaterialShape extends StatefulWidget {
  const FloatingMaterialShape({
    super.key,
    required this.kind,
    required this.color,
    this.size = 48,
    this.rotation = 0,
    this.delay = Duration.zero,
    this.floatDistance = 10,
    this.spin = 0.12,
    this.period = const Duration(milliseconds: 3400),
  });

  final MaterialShapeKind kind;
  final Color color;
  final double size;
  final double rotation;
  final Duration delay;
  final double floatDistance;

  /// Balanceo de rotación en radianes (ida y vuelta).
  final double spin;
  final Duration period;

  @override
  State<FloatingMaterialShape> createState() => _FloatingMaterialShapeState();
}

class _FloatingMaterialShapeState extends State<FloatingMaterialShape>
    with SingleTickerProviderStateMixin {
  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: widget.period,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) == true;
    if (reduced) {
      _float.stop();
      _float.value = 0.5;
    } else if (!_float.isAnimating) {
      _float.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final entranceMs = reduced ? 0 : 620 + widget.delay.inMilliseconds;
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: Duration(milliseconds: entranceMs),
        curve: Curves.linear,
        builder: (context, t, child) {
          // El retardo vive dentro de la curva: antes de su tramo la
          // forma está en 0 y luego entra con resorte expresivo.
          final start = entranceMs == 0
              ? 0.0
              : widget.delay.inMilliseconds / entranceMs;
          final eased = t <= start
              ? 0.0
              : Curves.easeOutBack.transform((t - start) / (1 - start));
          return Opacity(
            opacity: eased.clamp(0.0, 1.0),
            child: Transform.scale(scale: 0.4 + 0.6 * eased, child: child),
          );
        },
        child: AnimatedBuilder(
          animation: _float,
          builder: (context, child) {
            final wave = math.sin(_float.value * math.pi * 2);
            return Transform.translate(
              offset: Offset(0, wave * widget.floatDistance),
              child: Transform.rotate(
                angle: widget.rotation + wave * widget.spin,
                child: child,
              ),
            );
          },
          child: MaterialShape(
            kind: widget.kind,
            color: widget.color,
            size: widget.size,
          ),
        ),
      ),
    );
  }
}

/// Progreso ondulado Material 3 Expressive: la parte hecha es una
/// onda que se mueve, el resto una línea tenue. El valor se anima
/// al cambiar de paso.
class MaterialWavyProgress extends StatefulWidget {
  const MaterialWavyProgress({
    super.key,
    required this.value,
    required this.color,
    required this.trackColor,
    this.height = 14,
  });

  /// 0..1
  final double value;
  final Color color;
  final Color trackColor;
  final double height;

  @override
  State<MaterialWavyProgress> createState() => _MaterialWavyProgressState();
}

class _MaterialWavyProgressState extends State<MaterialWavyProgress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) == true;
    if (reduced) {
      _phase.stop();
    } else if (!_phase.isAnimating) {
      _phase.repeat();
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) == true;
    return Semantics(
      value: '${(widget.value.clamp(0.0, 1.0) * 100).round()}%',
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: widget.value.clamp(0.0, 1.0)),
        duration: reduced ? Duration.zero : const Duration(milliseconds: 650),
        curve: Curves.easeInOutCubic,
        builder: (context, value, _) => AnimatedBuilder(
          animation: _phase,
          builder: (context, _) => CustomPaint(
            size: Size(double.infinity, widget.height),
            painter: _WavyProgressPainter(
              value: value,
              phase: _phase.value * math.pi * 2,
              color: widget.color,
              trackColor: widget.trackColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _WavyProgressPainter extends CustomPainter {
  const _WavyProgressPainter({
    required this.value,
    required this.phase,
    required this.color,
    required this.trackColor,
  });

  final double value;
  final double phase;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    final amplitude = size.height / 2 - 2.5;
    const wavelength = 34.0;
    final doneX = size.width * value;

    final track = Paint()
      ..color = trackColor
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    if (doneX < size.width) {
      canvas.drawLine(Offset(doneX + 4, midY), Offset(size.width, midY), track);
    }

    if (doneX <= 0) return;
    final wave = Paint()
      ..color = color
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final path = Path();
    for (var x = 0.0; x <= doneX; x += 2) {
      // La onda se aplana al llegar a la punta, como en Material.
      final taper = math.min(1.0, (doneX - x) / 18 + 0.25);
      final y =
          midY +
          math.sin(x / wavelength * math.pi * 2 - phase) * amplitude * taper;
      if (x == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, wave);
    // Punta con anillo: el «cabezal» que avanza sobre la onda.
    canvas.drawCircle(Offset(doneX, midY), 5.2, Paint()..color = color);
    canvas.drawCircle(
      Offset(doneX, midY),
      2.1,
      Paint()..color = trackColor.withValues(alpha: 1),
    );
  }

  @override
  bool shouldRepaint(_WavyProgressPainter old) =>
      old.value != value ||
      old.phase != phase ||
      old.color != color ||
      old.trackColor != trackColor;
}

class _MaterialShapePainter extends CustomPainter {
  const _MaterialShapePainter({required this.kind, required this.color});

  final MaterialShapeKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(materialShapePath(kind, size), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_MaterialShapePainter old) =>
      old.kind != kind || old.color != color;
}

/// Ruta de cada forma dentro de [size] (cuadrada en la práctica).
Path materialShapePath(MaterialShapeKind kind, Size size) {
  final center = Offset(size.width / 2, size.height / 2);
  final r = math.min(size.width, size.height) / 2;
  switch (kind) {
    case MaterialShapeKind.blob:
      // Radios desparejos suavizados: la gota orgánica de Material.
      return _smoothPolar(center, r, const <double>[
        1.0,
        0.84,
        1.02,
        0.78,
        0.96,
        0.86,
        1.04,
        0.9,
      ]);
    case MaterialShapeKind.scallop:
      // Borde de festón: muchos lóbulos pequeños.
      final points = <Offset>[
        for (var i = 0; i < 160; i++)
          _polar(
            center,
            r * (0.92 + 0.08 * math.sin(i / 160 * math.pi * 2 * 12)),
            i / 160 * math.pi * 2,
          ),
      ];
      return Path()..addPolygon(points, true);
    case MaterialShapeKind.heart:
      final w = size.width;
      final h = size.height;
      return Path()
        ..moveTo(w * 0.5, h * 0.92)
        ..cubicTo(w * 0.08, h * 0.62, w * 0.02, h * 0.38, w * 0.06, h * 0.24)
        ..cubicTo(w * 0.11, h * 0.06, w * 0.32, h * 0.02, w * 0.5, h * 0.2)
        ..cubicTo(w * 0.68, h * 0.02, w * 0.89, h * 0.06, w * 0.94, h * 0.24)
        ..cubicTo(w * 0.98, h * 0.38, w * 0.92, h * 0.62, w * 0.5, h * 0.92)
        ..close();
    case MaterialShapeKind.star:
      // Estrella de puntas redondeadas (cuadráticas por el vértice).
      final points = <Offset>[
        for (var i = 0; i < 10; i++)
          _polar(
            center,
            i.isEven ? r : r * 0.52,
            -math.pi / 2 + i * math.pi / 5,
          ),
      ];
      return _roundedPolygon(points, 0.32);
    case MaterialShapeKind.diamond:
      final points = <Offset>[
        Offset(center.dx, center.dy - r),
        Offset(center.dx + r * 0.78, center.dy),
        Offset(center.dx, center.dy + r),
        Offset(center.dx - r * 0.78, center.dy),
      ];
      return _roundedPolygon(points, 0.22);
    case MaterialShapeKind.gear:
      // Rueda dentada suave: 12 dientes redondeados, como el dial
      // del selector de idioma de la configuración inicial.
      final points = <Offset>[
        for (var i = 0; i < 288; i++)
          _polar(
            center,
            r * (0.9 + 0.1 * math.cos(i / 288 * math.pi * 2 * 12)),
            i / 288 * math.pi * 2,
          ),
      ];
      return Path()..addPolygon(points, true);
    case MaterialShapeKind.cookie:
      // Festón de lóbulos grandes (8), la «galleta» expresiva.
      final points = <Offset>[
        for (var i = 0; i < 192; i++)
          _polar(
            center,
            r * (0.91 + 0.09 * math.sin(i / 192 * math.pi * 2 * 8)),
            i / 192 * math.pi * 2,
          ),
      ];
      return Path()..addPolygon(points, true);
  }
}

Offset _polar(Offset center, double radius, double angle) =>
    center + Offset(math.cos(angle) * radius, math.sin(angle) * radius);

/// Polígono polar suavizado con Catmull-Rom → Bézier cúbica.
Path _smoothPolar(Offset center, double r, List<double> factors) {
  final points = <Offset>[
    for (var i = 0; i < factors.length; i++)
      _polar(center, r * factors[i], i / factors.length * math.pi * 2),
  ];
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  for (var i = 0; i < points.length; i++) {
    final p0 = points[(i - 1) % points.length];
    final p1 = points[i];
    final p2 = points[(i + 1) % points.length];
    final p3 = points[(i + 2) % points.length];
    path.cubicTo(
      p1.dx + (p2.dx - p0.dx) / 6,
      p1.dy + (p2.dy - p0.dy) / 6,
      p2.dx - (p3.dx - p1.dx) / 6,
      p2.dy - (p3.dy - p1.dy) / 6,
      p2.dx,
      p2.dy,
    );
  }
  return path..close();
}

/// Polígono con esquinas redondeadas: [roundness] es la fracción de
/// cada lado que se recorta para la curva.
Path _roundedPolygon(List<Offset> points, double roundness) {
  final path = Path();
  for (var i = 0; i < points.length; i++) {
    final prev = points[(i - 1) % points.length];
    final point = points[i];
    final next = points[(i + 1) % points.length];
    final inPoint = Offset.lerp(point, prev, roundness)!;
    final outPoint = Offset.lerp(point, next, roundness)!;
    if (i == 0) {
      path.moveTo(inPoint.dx, inPoint.dy);
    } else {
      path.lineTo(inPoint.dx, inPoint.dy);
    }
    path.quadraticBezierTo(point.dx, point.dy, outPoint.dx, outPoint.dy);
  }
  return path..close();
}
