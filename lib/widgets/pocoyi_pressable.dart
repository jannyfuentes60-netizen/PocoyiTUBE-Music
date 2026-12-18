import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../core/theme/mornye_motion.dart';

/// Respuesta táctil compartida de PocoyiTUBE (1.0.8+85).
///
/// BitChord/Mornye se sienten vivos porque el control contesta en el
/// mismo frame en que baja el dedo, no cuando termina el tap. Este
/// widget escucha el puntero con [Listener] (fuera de la arena de
/// gestos, así el scroll sigue ganando cuando el usuario desliza) y
/// pinta un highlight + escala sutil con spring interrumpible. El
/// callback sigue siendo el tap normal de [GestureDetector]: si el
/// gesto se convierte en scroll, no se dispara y el highlight se va.
class PocoyiPressable extends StatefulWidget {
  const PocoyiPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius = BorderRadius.zero,
    this.pressedScale = 0.985,
    this.highlightAlpha,
    this.enabled = true,
    this.visualOnly = false,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius borderRadius;

  /// Escala al presionar: filas 0.995, tarjetas 0.985, botones 0.94.
  final double pressedScale;

  /// Alfa del highlight; null = según brillo (oscuro 0.10, claro 0.07).
  final double? highlightAlpha;
  final bool enabled;

  /// Solo pinta la respuesta; el callback lo sigue llevando el
  /// hijo (p. ej. un InkWell ya cableado). Evita doble tap.
  final bool visualOnly;
  final String? semanticLabel;

  @override
  State<PocoyiPressable> createState() => _PocoyiPressableState();
}

class _PocoyiPressableState extends State<PocoyiPressable>
    with SingleTickerProviderStateMixin {
  // Sin controlador por fila en reposo: decenas de filas visibles no
  // necesitan ticker hasta que un dedo baja de verdad (Mornye no
  // pone controladores por fila). El valor vive en un notifier para
  // no remontar el hijo al crear el controlador en el primer toque.
  AnimationController? _press;
  final ValueNotifier<double> _pressValue = ValueNotifier<double>(0);
  int? _pointer;
  Offset _origin = Offset.zero;

  bool get _active =>
      widget.enabled && (widget.onTap != null || widget.visualOnly);

  @override
  void didUpdateWidget(PocoyiPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_active && _pressValue.value != 0) {
      _pointer = null;
      _press?.stop();
      _pressValue.value = 0;
    }
  }

  @override
  void dispose() {
    _press?.dispose();
    _pressValue.dispose();
    super.dispose();
  }

  AnimationController _ensurePress() {
    var press = _press;
    if (press == null) {
      press = AnimationController.unbounded(vsync: this);
      press.addListener(() => _pressValue.value = press!.value);
      _press = press;
    }
    return press;
  }

  void _settle(bool pressed) {
    final target = pressed ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _press?.stop();
      _pressValue.value = target;
      return;
    }
    final press = _ensurePress();
    press.animateWith(
      SpringSimulation(
        MornyeMotion.glassPressSpring,
        press.value,
        target,
        press.velocity,
        snapToEnd: true,
      ),
    );
  }

  void _release(int pointer) {
    if (_pointer != pointer) return;
    _pointer = null;
    _settle(false);
  }

  Widget _animated(BuildContext context, double alpha, Color highlight) {
    return AnimatedBuilder(
      animation: _pressValue,
      child: widget.child,
      builder: (context, child) {
        final t = _pressValue.value.clamp(0.0, 1.0);
        final scale = 1 - (1 - widget.pressedScale) * t;
        // 1.0.8+93: la estructura NUNCA cambia a media presión.
        // La +92 quitaba Transform/Stack en reposo y los insertaba
        // al bajar el dedo: el hijo (InkWell/GestureDetector) se
        // remontaba con el gesto ya empezado y el primer toque se
        // perdía en Cuenta y integraciones e Inicio/Biblioteca/
        // Buscar. Transform identidad en reposo no promueve capa
        // extra (sin filterQuality) y el highlight va siempre con
        // alfa 0, así el reconocedor que recibió el pointer-down
        // es el mismo que recibe el up.
        return Transform(
          alignment: Alignment.center,
          transform: t == 0
              ? Matrix4.identity()
              : (Matrix4.identity()..scaleByDouble(scale, scale, 1, 1)),
          transformHitTests: false,
          child: Stack(
            fit: StackFit.passthrough,
            clipBehavior: widget.borderRadius == BorderRadius.zero
                ? Clip.none
                : Clip.antiAlias,
            children: <Widget>[
              child!,
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: highlight.withValues(alpha: alpha * t),
                      borderRadius: widget.borderRadius,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_active) return widget.child;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final alpha = widget.highlightAlpha ?? (dark ? 0.10 : 0.07);
    final highlight = Theme.of(context).colorScheme.onSurface;
    final surface = Listener(
      onPointerDown: (event) {
        if (_pointer != null) return;
        _pointer = event.pointer;
        _origin = event.localPosition;
        _settle(true);
      },
      onPointerMove: (event) {
        if (event.pointer != _pointer) return;
        if ((event.localPosition - _origin).distance > 18) {
          _release(event.pointer);
        }
      },
      onPointerUp: (event) => _release(event.pointer),
      onPointerCancel: (event) => _release(event.pointer),
      child: widget.visualOnly
          ? _animated(context, alpha, highlight)
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              child: _animated(context, alpha, highlight),
            ),
    );
    if (widget.visualOnly) return surface;
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: surface,
    );
  }
}
