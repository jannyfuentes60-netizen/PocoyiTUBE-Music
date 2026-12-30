import 'package:flutter/material.dart';

import '../core/theme/material_expressive_theme.dart';

/// Rediseño Material de Mornye 5.6.0/5.6.1 (+136), solo para el
/// diseño Material 3 Expressive: páginas menos cargadas, canciones,
/// ajustes y acciones en cajas agrupadas, barra de navegación y
/// mini reproductor flotando sobre la página, y animaciones
/// expresivas (entrada escalonada, intercambio de iconos, pliegue
/// de grupos) que respetan el movimiento reducido del sistema.
/// El diseño de vidrio no usa nada de este archivo.
abstract final class MaterialMotion {
  /// Entrada de página/sección: resorte espacial expresivo aprox.
  static const Duration entrance = Duration(milliseconds: 450);
  static const Curve entranceCurve = Curves.easeOutBack;

  /// Intercambio de icono al seleccionar.
  static const Duration glyph = Duration(milliseconds: 320);
  static const Curve glyphCurve = Curves.easeOutBack;

  /// Pliegue/despliegue de un grupo o vista previa.
  static const Duration fold = Duration(milliseconds: 350);
  static const Curve foldCurve = Curves.fastOutSlowIn;

  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true ||
      MediaQuery.maybeOf(context)?.accessibleNavigation == true;
}

/// Caja agrupada Material 5.6: superficie tonal tranquila, radio
/// grande y color que se anima al cambiar el tema semilla.
class MaterialGroupedBox extends StatelessWidget {
  const MaterialGroupedBox({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
  });

  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: margin,
      child: AnimatedContainer(
        duration: MaterialMotion.reduced(context)
            ? Duration.zero
            : MaterialMotion.fold,
        curve: MaterialMotion.foldCurve,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(28),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Entrada escalonada de una sección Material: sube y aparece una
/// sola vez, con retardo por índice (tope en la sexta). En vidrio
/// o con movimiento reducido el hijo va tal cual.
class MaterialEntrance extends StatefulWidget {
  const MaterialEntrance({super.key, required this.index, required this.child, this.id});

  final int index;
  final String? id;
  static final Set<String> _seen = <String>{};
  final Widget child;

  @override
  State<MaterialEntrance> createState() => _MaterialEntranceState();
}

class _MaterialEntranceState extends State<MaterialEntrance>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    if (!isMaterialExpressive(context) || MaterialMotion.reduced(context)) {
      return;
    }
    final id = widget.id;
    if (id != null && !MaterialEntrance._seen.add(id)) return;
    final delay = Duration(milliseconds: 45 * widget.index.clamp(0, 6));
    _controller = AnimationController(
      vsync: this,
      duration: MaterialMotion.entrance + delay,
    )..forward();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.child;
    final delay = 45 * widget.index.clamp(0, 6);
    final total = MaterialMotion.entrance.inMilliseconds + delay;
    final animation = CurvedAnimation(
      parent: controller,
      curve: Interval(
        delay / total,
        1,
        curve: MaterialMotion.entranceCurve,
      ),
    );
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.06),
          end: Offset.zero,
        ).animate(animation),
        child: widget.child,
      ),
    );
  }
}

/// Icono que se intercambia con escala y giro leve al cambiar de
/// estado (selección en la barra, marca de elegido en ajustes).
class MaterialGlyphSwap extends StatelessWidget {
  const MaterialGlyphSwap({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MaterialMotion.reduced(context)) return child;
    return AnimatedSwitcher(
      duration: MaterialMotion.glyph,
      switchInCurve: MaterialMotion.glyphCurve,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => ScaleTransition(
        scale: Tween<double>(begin: 0.6, end: 1).animate(animation),
        child: RotationTransition(
          turns: Tween<double>(begin: -0.08, end: 0).animate(animation),
          child: FadeTransition(opacity: animation, child: child),
        ),
      ),
      child: child,
    );
  }
}

/// Vista previa en vivo del diseño Material (Apariencia): mini
/// página con caja agrupada, filas y barra flotante que sigue el
/// color semilla elegido, como las vistas previas de Mornye 5.6.
class MaterialDesignPreview extends StatelessWidget {
  const MaterialDesignPreview({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = MaterialMotion.reduced(context)
        ? Duration.zero
        : MaterialMotion.fold;
    Widget row(Color cover, double titleWidth) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: <Widget>[
          AnimatedContainer(
            duration: duration,
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: cover,
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                AnimatedContainer(
                  duration: duration,
                  width: titleWidth,
                  height: 10,
                  decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
                const SizedBox(height: 6),
                AnimatedContainer(
                  duration: duration,
                  width: titleWidth * 0.6,
                  height: 8,
                  decoration: BoxDecoration(
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.more_vert, size: 18, color: scheme.onSurfaceVariant),
        ],
      ),
    );
    return MaterialGroupedBox(
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          row(scheme.primaryContainer, 120),
          row(scheme.secondaryContainer, 96),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: AnimatedContainer(
              duration: duration,
              height: 44,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: <Widget>[
                  for (final icon in <IconData>[
                    Icons.home,
                    Icons.radio_outlined,
                    Icons.library_music_outlined,
                    Icons.search,
                  ])
                    AnimatedContainer(
                      duration: duration,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: icon == Icons.home
                            ? scheme.secondaryContainer
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        icon,
                        size: 20,
                        color: icon == Icons.home
                            ? scheme.onSecondaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
