import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';

import '../core/theme/material_expressive_theme.dart';
import '../core/theme/mornye_motion.dart';
import 'mornye_chrome.dart';
import 'mornye_glass_press.dart';
import 'pocoyi_icon.dart';

/// Menú contextual estilo Mornye (valores de diseño de
/// `mornye_context_menu.dart`, código propio, no copiado):
/// - Ancho 250 (`mornyeMenuWidth`), superficie de vidrio radio 28.
/// - Filas mínimo 44 pt, padding horizontal 16, vertical 11 (denso 8);
///   icono 22, gap 16 (denso 12), etiqueta `bodyLarge` 17 (denso 16),
///   subtítulo `bodySmall` 14, chevron 15.
/// - Divisor entre grupos: alto 0.5, indent 16, `onSurface` alfa 0.18
///   (oscuro) / 0.12 (claro), separación vertical 8 (denso 4).
/// - Entra con glassMorph 480 ms / 0.22 y sale en 240 ms; barrera
///   negra 0.12. Cada acción tiene press de vidrio y háptico
///   (`selectionClick` al tocar, `lightImpact` al abrir).
///
/// Nada de `PopupMenuButton` Material ni `AlertDialog` plano: todos los
/// menús de la app (canciones, descargas) pasan por aquí.
class MornyeMenuAction {
  const MornyeMenuAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.subtitle,
    this.selected = false,
    this.destructive = false,
    this.disclosure = false,
    this.labelListenable,
  });

  /// Null para una fila solo de texto.
  final IconData? icon;
  final String label;
  final String? subtitle;
  final VoidCallback? onPressed;
  final bool selected;
  final bool destructive;

  /// Marca una fila que lleva a más opciones con un chevron.
  final bool disclosure;

  /// Etiqueta viva (1.0.9+100): p. ej. "Ir al álbum" que se vuelve
  /// "Ir al single" cuando se confirma el tipo real sin retrasar
  /// la apertura del menú.
  final ValueListenable<String>? labelListenable;
}

/// Un popover de vidrio con atajos compactos y grupos de acciones
/// separados.
///
/// Los atajos (`quickActions`, Mornye `MornyeContextMenu`): fila
/// superior de botones compactos — icono 24, hueco 4 (denso), etiqueta
/// 14 w600 centrada, objetivo mínimo 48×48, padding horizontal 4 /
/// vertical 6 (denso) — con un divisor debajo, antes de los grupos.
class MornyeContextMenu extends StatelessWidget {
  const MornyeContextMenu({
    super.key,
    this.quickActions = const <MornyeMenuAction>[],
    required this.groups,
    this.dense = false,
    this.showGlass = true,
  });

  final List<MornyeMenuAction> quickActions;
  final List<List<MornyeMenuAction>> groups;
  final bool dense;

  /// false cuando el vertido pinta el vidrio separado, al tamaño
  /// actual, y este widget es solo el contenido (1.0.8+93).
  final bool showGlass;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final visibleGroups = groups.where((group) => group.isNotEmpty).toList();
    final entries = <Widget?>[];
    for (var i = 0; i < visibleGroups.length; i++) {
      if (i > 0 || quickActions.isNotEmpty) entries.add(null);
      entries.addAll(
        visibleGroups[i].map<Widget?>((a) => _MenuRow(action: a, dense: dense)),
      );
    }
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (quickActions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = quickActions.length <= 3
                    ? constraints.maxWidth / quickActions.length
                    : 96.0;
                final row = Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    for (final action in quickActions)
                      SizedBox(
                        width: itemWidth,
                        child: _QuickAction(action: action, dense: dense),
                      ),
                  ],
                );
                // Con <=3 atajos ya caben: sin scroll horizontal
                // muerto compitiendo con el gesto (1.0.8+93).
                return quickActions.length <= 3
                    ? row
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: row,
                      );
              },
            ),
          ),
        Flexible(
          // 1.0.9+100: scroll de una sola capa. Son 8-14 filas: se
          // construyen una vez y scrollear es trasladar el raster
          // ya hecho. Antes ListView.builder con cacheExtent 1200 +
          // keepAlives mantenía filas vivas entrando/saliendo del
          // viewport (build/layout/raster en el frame del scroll)
          // sobre la lente del vidrio: en el A07 iba más fluido
          // GTA 6 en un A12, según Linejaque.
          child: RepaintBoundary(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(0, 10, 0, 24),
              physics: const _MenuScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (var i = 0; i < entries.length; i++)
                    if (entries[i] != null)
                      entries[i]!
                    else
                      Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: i == 0 ? 0 : (dense ? 4 : 8),
                        ),
                        child: Divider(
                          height: 0.5,
                          thickness: 0.5,
                          indent: 16,
                          endIndent: 16,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: dark ? 0.18 : 0.12,
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
    if (isMaterialExpressive(context)) {
      return Material(
        color: theme.colorScheme.surfaceContainer,
        elevation: 3,
        shadowColor: theme.colorScheme.shadow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: content,
      );
    }
    if (!showGlass) {
      return Material(color: Colors.transparent, child: content);
    }
    return MornyeGlassPanel.overlay(
      radius: 28,
      refracts: false,
      highlightBorder: true,
      child: content,
    );
  }
}

/// Física del menú: rebote iOS solo si hay algo que desplazar.
/// Si el contenido cabe, arrastrar no mueve nada (antes el
/// AlwaysScrollable global aceptaba offset con extent 0 y el
/// rubber-band se sentía como tironeo).
class _MenuScrollPhysics extends BouncingScrollPhysics {
  const _MenuScrollPhysics({super.parent});

  @override
  _MenuScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _MenuScrollPhysics(parent: buildParent(ancestor));

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) =>
      position.minScrollExtent != position.maxScrollExtent;
}

/// Atajo compacto de la fila superior del menú (Mornye `_action` con
/// `compact: true`): icono arriba, etiqueta 14 w600 centrada debajo.
class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.action, required this.dense});

  final MornyeMenuAction action;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = action.onPressed == null
        ? theme.colorScheme.onSurfaceVariant
        : action.selected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurface;
    return MornyeGlassPress(
      radius: 12,
      cancelOnDrag: true,
      enabled: action.onPressed != null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          // 1.0.8+94: sin InkRipple/highlight compitiendo con el
          // arranque del scroll; el feedback ya es la luz del
          // press de vidrio, como Mornye.
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          onTap: action.onPressed == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  Navigator.of(context).pop();
                  // 1.0.8+92: la acción corre cuando el menú ya se
                  // recogió (~200 ms de los 240 de cierre). Antes
                  // Descargar/hojas abrían en el mismo frame: la
                  // lente del menú encogiéndose y la hoja subiendo
                  // con blur a la vez = tirón en las dos.
                  final actionCallback = action.onPressed!;
                  unawaited(
                    Future<void>.delayed(
                      const Duration(milliseconds: 200),
                      actionCallback,
                    ),
                  );
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 4,
                vertical: dense ? 6 : 10,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (action.icon != null)
                    PocoyiIcon(action.icon, size: 25, color: color),
                  SizedBox(height: dense ? 4 : 7),
                  Text(
                    action.label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: color,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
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

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.action, required this.dense});

  final MornyeMenuAction action;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final destructiveColor = dark
        ? const Color(0xFFFF453A)
        : const Color(0xFFFF3B30);
    final color = action.onPressed == null
        ? theme.colorScheme.onSurfaceVariant
        : action.destructive
        ? destructiveColor
        : action.selected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurface;
    // +115: fila sin deformación por fila; highlight simple.
    return Material(
      color: Colors.transparent,
      child: InkWell(
        // 1.0.8+94: sin InkRipple/highlight compitiendo con el
        // arranque del scroll; el feedback ya es la luz del
        // press de vidrio, como Mornye.
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        onTap: action.onPressed == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                Navigator.of(context).pop();
                // 1.0.8+92: la acción corre cuando el menú ya se
                // recogió (~200 ms de los 240 de cierre). Antes
                // Descargar/hojas abrían en el mismo frame: la
                // lente del menú encogiéndose y la hoja subiendo
                // con blur a la vez = tirón en las dos.
                final actionCallback = action.onPressed!;
                unawaited(
                  Future<void>.delayed(
                    const Duration(milliseconds: 200),
                    actionCallback,
                  ),
                );
              },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 16,
              vertical: dense ? 9 : 12,
            ),
            child: Row(
              children: <Widget>[
                if (action.icon != null) ...<Widget>[
                  PocoyiIcon(action.icon, size: 23, color: color),
                  SizedBox(width: dense ? 12 : 16),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (action.labelListenable != null)
                        ValueListenableBuilder<String>(
                          valueListenable: action.labelListenable!,
                          builder: (context, label, _) => Text(
                            label,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: color,
                              fontSize: dense ? 16.5 : 17.5,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        )
                      else
                        Text(
                          action.label,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: color,
                            fontSize: dense ? 16.5 : 17.5,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      if (action.subtitle != null) ...<Widget>[
                        const SizedBox(height: 3),
                        Text(
                          action.subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 14.5,
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.96,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (action.disclosure)
                  PocoyiIcon(
                    CupertinoIcons.chevron_forward,
                    size: 16,
                    color: color,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Progreso de vertido del menú en un eje (1.0.6+58): el alto
/// sale primero y el ancho lo sigue con retraso, como el menú de
/// Mornye (`_LiquidMenuGlass`/`_pour` en
/// `mornye_context_menu.dart`): una gota en el botón se estira
/// hacia abajo como un trapo/toallita que se saca y luego se
/// extiende al ancho del menú, asentándose con el spring
/// glassMorph (480 ms / 0.22, leve rebote). Al cerrar es al
/// revés: el ancho se recoge primero y el alto después, de vuelta
/// al botón, con el spring rápido.
@visibleForTesting
({double width, double height}) mornyeMenuPour(
  double progress, {
  required bool closing,
}) {
  final p = progress.clamp(0.0, 1.0);
  if (closing) {
    final closingProgress = 1 - p;
    return (
      width:
          1 -
          MornyeMotion.fastCurve.transform(
            (closingProgress * 1.15).clamp(0.0, 1.0),
          ),
      height: 1 - MornyeMotion.fastCurve.transform(closingProgress),
    );
  }
  return (
    width: MornyeMotion.glassMorphCurve.transform(
      ((p - 0.08) / 0.92).clamp(0.0, 1.0),
    ),
    height: MornyeMotion.glassMorphCurve.transform(p),
  );
}

/// Abre un [MornyeContextMenu] de vidrio saliendo de [anchor]
/// (centro del botón de 3 puntos o posición del long-press).
///
/// 1.0.6+58: ya no entra escalando 0.92→1 desde el centro (eso se
/// veía como un cuadro que aparece); se vierte desde el botón
/// como Mornye: gota redonda del tamaño del botón (44) que se
/// estira en alto y luego en ancho hasta el menú, con las filas
/// quietas en su sitio final revelándose dentro del vidrio (no se
/// estiran). Al cerrar se recoge de vuelta al botón. Se coloca
/// debajo del ancla si cabe y si no encima, siempre dentro de la
/// pantalla con 12 de margen.
///
/// Fluidez (1.0.8+93): el VIDRIO se redimensiona de verdad al
/// tamaño actual del vertido, como Mornye, en su propia capa; el
/// contenido va encima, fijo en su sitio final, recortado. Antes
/// el panel completo a tamaño final se recortaba: un
/// RepaintBoundary no cachea un BackdropFilter/lente cuya región
/// muestreada se mueve y crece, así que la lente premium se
/// re-ejecutaba por tick sobre el área final y la apertura
/// tironeaba en el A07. Ahora el shader solo cubre el área
/// visible que crece desde la gota, y al scrollear el contenido
/// no ensucia la capa del vidrio. En reposo es el mismo vidrio
/// exacto. La ruta corre sobre `SteadyStartTicks`.
Future<T?> showMornyeContextMenu<T>(
  BuildContext context, {
  required Offset anchor,
  List<MornyeMenuAction> quickActions = const <MornyeMenuAction>[],
  required List<List<MornyeMenuAction>> groups,
  bool dense = false,
  double width = 264,
}) {
  HapticFeedback.lightImpact();
  final menuWidth = width.clamp(220.0, MediaQuery.sizeOf(context).width - 24);
  // Alto EXACTO calculado (1.0.8+93): antes se estimaba y luego
  // se medía con setState tras el primer frame; el objetivo del
  // vertido saltaba ~13 dp a mitad de apertura. Fórmula = la
  // geometría real de filas/atajos/divisores de abajo.
  final scaler = MediaQuery.textScalerOf(context);
  double rowHeight(MornyeMenuAction a) {
    final label = scaler.scale(dense ? 16.5 : 17.5) * 1.2;
    final subtitle = a.subtitle == null
        ? 0.0
        : 3 + scaler.scale(14.5) * 1.2 * (a.subtitle!.length > 34 ? 2 : 1);
    final content = (dense ? 18.0 : 24.0) + label + subtitle;
    return content < 48 ? 48 : content;
  }

  final visibleGroups = groups.where((g) => g.isNotEmpty).toList();
  var estimatedHeight = 34.0; // padding lista 10 + 24
  if (quickActions.isNotEmpty) {
    estimatedHeight +=
        8 +
        (dense ? 12.0 : 20.0) +
        25 +
        (dense ? 4.0 : 7.0) +
        scaler.scale(14.5) * 1.2 +
        0.5;
  }
  for (var i = 0; i < visibleGroups.length; i++) {
    if (i > 0) estimatedHeight += (dense ? 8.0 : 16.0) + 0.5;
    for (final a in visibleGroups[i]) {
      estimatedHeight += rowHeight(a);
    }
  }
  final media = MediaQuery.of(context);
  final screen = media.size;
  final padding = media.padding;
  final maxHeight = screen.height * 0.7;
  final height = estimatedHeight.clamp(0.0, maxHeight);
  var top = anchor.dy + 8;
  if (top + height > screen.height - padding.bottom - 12) {
    top = anchor.dy - 8 - height;
  }
  top = top.clamp(padding.top + 8, screen.height - height - 12);
  final left = (anchor.dx - menuWidth / 2).clamp(
    12.0,
    screen.width - menuWidth - 12,
  );
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  if (isMaterialExpressive(context)) {
    return Navigator.of(context, rootNavigator: true).push<T>(
      PageRouteBuilder<T>(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.black.withValues(alpha: 0.32),
        barrierLabel: 'Cerrar',
        transitionDuration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
        reverseTransitionDuration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 150),
        pageBuilder: (context, animation, secondaryAnimation) => Stack(
          children: <Widget>[
            Positioned(
              left: left,
              top: top,
              width: menuWidth,
              height: height,
              child: FadeTransition(
                opacity: CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeOut,
                ),
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.92, end: 1).animate(
                    CurvedAnimation(
                      parent: animation,
                      curve: Curves.easeOutCubic,
                    ),
                  ),
                  alignment: Alignment.topRight,
                  child: MornyeContextMenu(
                    quickActions: quickActions,
                    groups: groups,
                    dense: dense,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
  return Navigator.of(context, rootNavigator: true).push<T>(
    SteadyPageRoute<T>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.12),
      barrierLabel: 'Cerrar',
      // Duración = asentamiento real del spring (1.0.8+93):
      // 480 ms comprimía la curva glassMorph (~658 ms) 1.37x y
      // un frame perdido en la zona empinada saltaba decenas de
      // dp. El movimiento visible sigue rápido; la cola asienta.
      transitionDuration: reduceMotion
          ? Duration.zero
          : MornyeMotion.glassMorphCurve.duration,
      reverseTransitionDuration: reduceMotion
          ? Duration.zero
          : MornyeMotion.fastCurve.duration,
      pageBuilder: (context, animation, secondaryAnimation) {
        return _PouringMenu(
          animation: animation,
          anchor: anchor,
          left: left,
          top: top,
          width: menuWidth,
          estimatedHeight: height,
          maxHeight: maxHeight,
          child: SizedBox(
            width: menuWidth,
            height: height,
            child: MornyeContextMenu(
              quickActions: quickActions,
              groups: groups,
              dense: dense,
              showGlass: false,
            ),
          ),
        );
      },
      // Sin fundido ni escala de ruta: el vertido ES la transición
      // (un Opacity sobre el vidrio aislaría el backdrop y costaría
      // un saveLayer por frame, como advierte Mornye).
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          child,
    ),
  );
}

/// El menú vertiéndose desde el botón: recorte que crece de gota
/// (44, redonda) al rectángulo final, con el contenido fijo en su
/// sitio de reposo revelándose dentro.
class _PouringMenu extends StatefulWidget {
  const _PouringMenu({
    required this.animation,
    required this.anchor,
    required this.left,
    required this.top,
    required this.width,
    required this.estimatedHeight,
    required this.maxHeight,
    required this.child,
  });

  final Animation<double> animation;
  final Offset anchor;
  final double left;
  final double top;
  final double width;
  final double estimatedHeight;
  final double maxHeight;
  final Widget child;

  @override
  State<_PouringMenu> createState() => _PouringMenuState();
}

class _PouringMenuState extends State<_PouringMenu> {
  /// Gota inicial: el tamaño del botón redondo de donde sale.
  static const double _dropSize = 44;

  /// Radio del menú en reposo.
  static const double _restingRadius = 28;

  @override
  Widget build(BuildContext context) {
    final restingHeight = widget.estimatedHeight;
    return AnimatedBuilder(
      animation: widget.animation,
      // El contenido no se reconstruye por tick: entra como hijo
      // cacheado y su raster vive en su propia capa.
      child: RepaintBoundary(child: widget.child),
      builder: (context, content) {
        final animation = widget.animation;
        final closing = animation.status == AnimationStatus.reverse;
        final pour = mornyeMenuPour(animation.value, closing: closing);
        final currentWidth = math.max<double>(
          lerpDouble(_dropSize, widget.width, pour.width)!,
          0,
        );
        final currentHeight = math.max<double>(
          lerpDouble(_dropSize, restingHeight, pour.height)!,
          0,
        );
        final currentLeft = lerpDouble(
          widget.anchor.dx - _dropSize / 2,
          widget.left,
          pour.width,
        )!;
        final currentTop = lerpDouble(
          widget.anchor.dy - _dropSize / 2,
          widget.top,
          pour.height,
        )!;
        // Gota redonda al salir; las esquinas se aprietan al
        // extenderse hasta el radio de reposo (Mornye).
        final shortest = math.min(currentWidth, currentHeight);
        final radius = math.min(
          shortest / 2,
          lerpDouble(
            shortest / 2,
            _restingRadius,
            Curves.easeInCubic.transform(pour.width.clamp(0.0, 1.0)),
          )!,
        );
        return Stack(
          children: <Widget>[
            // Vidrio al tamaño ACTUAL, capa propia (1.0.8+93).
            Positioned(
              left: currentLeft,
              top: currentTop,
              width: currentWidth,
              height: currentHeight,
              child: IgnorePointer(
                child: RepaintBoundary(
                  // +115: superficie grande = blur agrupado Mornye,
                  // no lente premium por píxel redimensionándose.
                  // En Moto G 5G 2023 la lente iba a ~2 fps aunque
                  // el resto volaba; tinte/velo/borde/sombra iguales.
                  child: MornyeGlassPanel.overlay(
                    radius: radius,
                    refracts: false,
                    highlightBorder: true,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
            // +115: contenido fijo en sitio final, solo cambia el
            // clip; sin OverflowBox/Transform por frame.
            Positioned(
              left: widget.left,
              top: widget.top,
              width: widget.width,
              height: restingHeight,
              child: IgnorePointer(
                ignoring: closing || animation.value < 0.38,
                child: ClipPath(
                  clipBehavior: Clip.hardEdge,
                  clipper: _PourClipper(
                    rect: Rect.fromLTWH(
                      currentLeft - widget.left,
                      currentTop - widget.top,
                      currentWidth,
                      currentHeight,
                    ),
                    radius: radius,
                  ),
                  child: content,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PourClipper extends CustomClipper<Path> {
  const _PourClipper({required this.rect, required this.radius});
  final Rect rect;
  final double radius;
  @override
  Path getClip(Size size) =>
      Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
  @override
  bool shouldReclip(_PourClipper old) =>
      rect != old.rect || radius != old.radius;
}
