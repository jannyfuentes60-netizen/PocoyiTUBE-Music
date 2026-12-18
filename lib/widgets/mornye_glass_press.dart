// Copyright 2026 zarzet — SPDX-License-Identifier: LGPL-3.0-only
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:pocoyitube_music/core/theme/mornye_motion.dart';
import 'package:pocoyitube_music/widgets/desktop_platform.dart';

/// How far the press value rests while a mouse is over the control.
const double _hoverLevel = 0.3;

/// The liquid response of a glass control: it swells under the pointer, leans
/// towards a drag, carries a soft light at the pointer and springs back with a
/// small wobble.
///
/// Everything here is paint: the control's layout and hit target never move,
/// and [Listener] stays out of the gesture arena, so a cancelled press behaves
/// exactly as it does without this widget. No ticker runs at rest.
class MornyeGlassPress extends StatefulWidget {
  const MornyeGlassPress({
    super.key,
    required this.radius,
    required this.child,
    this.enabled = true,
    this.cancelOnDrag = false,
    this.paintLight = true,
  });

  /// Corner radius of the glass, which bounds the light.
  final double radius;
  final Widget child;

  /// Disabled controls stay still.
  final bool enabled;

  /// En filas dentro de un scroll (menú 3 puntos): si el dedo pasa
  /// el touch slop, el press cede y deja de deformar la fila
  /// mientras la lista se mueve (1.0.8+93).
  final bool cancelOnDrag;

  /// false en filas de menú (1.0.9+100): sin CustomPaint ni
  /// RepaintBoundary por fila; la deformación sigue, pero el
  /// scroll no carga una capa de luz por opción.
  final bool paintLight;

  @override
  State<MornyeGlassPress> createState() => _MornyeGlassPressState();
}

class _MornyeGlassPressState extends State<MornyeGlassPress>
    with SingleTickerProviderStateMixin {
  // 1.0.8+92: controlador perezoso. Cada fila del menú 3 puntos
  // creaba el suyo (ticker+merge) en el primer frame de apertura
  // aunque nadie la tocara; ahora nace al primer pointer-down/hover.
  AnimationController? _pressController;
  AnimationController get _press {
    var controller = _pressController;
    if (controller == null) {
      controller = AnimationController.unbounded(vsync: this);
      controller.addListener(() => _pressValue.value = controller!.value);
      _pressController = controller;
    }
    return controller;
  }

  final _drag = ValueNotifier<Offset>(Offset.zero);
  // 1.0.8+93: espejo del valor para no hacer setState al primer
  // pointer-down. La +92 reconstruía el control entero en ese
  // frame (y cada fila del menú 3 puntos al empezar a scrollear);
  // ahora AnimatedBuilder/painter escuchan siempre el mismo
  // Listenable y la estructura no cambia a media presión.
  final _pressValue = ValueNotifier<double>(0);
  late final Listenable _motion = Listenable.merge([_pressValue, _drag]);

  /// The pointer in local coordinates, kept after release so the light fades
  /// where it was.
  Offset? _pointer;
  Offset _origin = Offset.zero;
  Size _size = Size.zero;
  int? _activePointer;
  bool _hovered = false;
  bool _dragCancelled = false;

  @override
  void dispose() {
    _pressController?.dispose();
    _pressValue.dispose();
    _drag.dispose();
    super.dispose();
  }

  void _measure() {
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) _size = box.size;
  }

  void _settle() {
    final target = _activePointer != null
        ? 1.0
        : _hovered
        ? _hoverLevel
        : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _press.value = target;
      return;
    }
    _press.animateWith(
      SpringSimulation(
        MornyeMotion.glassPressSpring,
        _press.value,
        target,
        _press.velocity,
        snapToEnd: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final still = MediaQuery.disableAnimationsOf(context);
    final radius = widget.radius;
    final pressSurface = Listener(
      onPointerDown: (event) {
        if (_activePointer != null) return;
        _measure();
        _activePointer = event.pointer;
        _dragCancelled = false;
        _origin = event.localPosition;
        _pointer = event.localPosition;
        _drag.value = Offset.zero;
        _settle();
      },
      onPointerMove: (event) {
        if (event.pointer != _activePointer || _dragCancelled) return;
        _pointer = event.localPosition;
        final delta = event.localPosition - _origin;
        if (widget.cancelOnDrag && delta.distance > 18) {
          // El scroll ganó (1.0.8+94): corte en seco, sin spring
          // de vuelta. Antes _settle() seguía repintando luz y
          // deformación ~200-300 ms dentro de los primeros
          // frames del scroll del menú: tirón al arrancar.
          _dragCancelled = true;
          _activePointer = null;
          _drag.value = Offset.zero;
          _pressController?.stop();
          _pressValue.value = 0;
          return;
        }
        _drag.value = delta;
      },
      onPointerUp: (event) {
        if (event.pointer != _activePointer) return;
        _activePointer = null;
        _settle();
      },
      onPointerCancel: (event) {
        if (event.pointer != _activePointer) return;
        _activePointer = null;
        _settle();
      },
      child: AnimatedBuilder(
        animation: _motion,
        child: widget.paintLight
            ? CustomPaint(
                foregroundPainter: _GlassLightPainter(
                  repaint: _motion,
                  readCenter: () => _pointer,
                  readStrength: () => _pressValue.value.clamp(0.0, 1.0),
                  radius: radius,
                ),
                child: RepaintBoundary(child: widget.child),
              )
            : widget.child,
        builder: (context, child) {
          final press = _pressValue.value;
          // These stay in the tree at rest: inserting one mid-press would
          // remount the control and lose its gesture.
          return Transform(
            alignment: Alignment.center,
            transform: still || _size.isEmpty || press == 0
                ? Matrix4.identity()
                : _deformation(press),
            // The control answers at its resting bounds.
            transformHitTests: false,
            child: child,
          );
        },
      ),
    );
    // MouseRegion solo en PC: en móvil cada fila cargaba hit-test
    // de hover que nunca se usa (1.0.8+93).
    if (!isDesktopPlatform) return pressSurface;
    return MouseRegion(
      opaque: false,
      onEnter: (event) {
        _measure();
        _hovered = true;
        _pointer = event.localPosition;
        _settle();
      },
      onHover: (event) => _pointer = event.localPosition,
      onExit: (_) {
        _hovered = false;
        _settle();
      },
      child: pressSurface,
    );
  }

  /// A fixed swell in points, so a wide bar moves no more than a small button,
  /// with the shape stretching along a drag and thinning across it.
  Matrix4 _deformation(double press) {
    final swell = (_size.shortestSide * 0.10).clamp(2.0, 5.0) * press;
    var scaleX = 1 + swell / _size.width;
    var scaleY = 1 + swell / _size.height;
    final lean = Offset(
      (_drag.value.dx / 40).clamp(-1.0, 1.0),
      (_drag.value.dy / 40).clamp(-1.0, 1.0),
    );
    final bias = math.max(press, 0.0);
    scaleX += (lean.dx.abs() * 0.05 - lean.dy.abs() * 0.025) * bias;
    scaleY += (lean.dy.abs() * 0.05 - lean.dx.abs() * 0.025) * bias;
    return Matrix4.identity()
      ..translateByDouble(lean.dx * 3 * bias, lean.dy * 3 * bias, 0, 1)
      ..scaleByDouble(scaleX, scaleY, 1, 1);
  }
}

/// A soft light at the pointer, inside the control's shape. It adds no
/// backdrop read, so it costs the same over any page.
class _GlassLightPainter extends CustomPainter {
  const _GlassLightPainter({
    required Listenable repaint,
    required this.readCenter,
    required this.readStrength,
    required this.radius,
  }) : super(repaint: repaint);

  final Offset? Function() readCenter;
  final double Function() readStrength;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final strength = readStrength();
    if (strength <= 0) return;
    final bounds = Offset.zero & size;
    final focus = readCenter() ?? bounds.center;
    final reach = size.longestSide.clamp(40.0, 180.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, Radius.circular(radius)),
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.20 * strength),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: focus, radius: reach)),
    );
  }

  @override
  bool shouldRepaint(covariant _GlassLightPainter oldDelegate) =>
      radius != oldDelegate.radius;
}
