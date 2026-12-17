import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';

import '../core/theme/mornye_motion.dart';
import '../core/theme/mornye_tokens.dart';
import 'mornye_chrome.dart';
import 'mornye_glass_press.dart';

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
  });

  final List<MornyeMenuAction> quickActions;
  final List<List<MornyeMenuAction>> groups;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final visibleGroups = groups.where((group) => group.isNotEmpty).toList();
    // RepaintBoundary (fase 3.6, fluidez): el menú se anima con
    // escala en cada tick; sin esto cada tick repintaba también la
    // página de atrás. El panel de vidrio es lo pesado (desenfoque)
    // y queda aislado en su propia capa.
    // Sin boundary propio: el vertido ya aísla el menú completo.
    return MornyeGlassPanel.overlay(
      radius: 28,
      // El vidrio y las opciones grandes de arriba quedan fijos:
      // solo se desliza la lista de opciones en fila, dentro del
      // panel. Antes todo el menú iba en un solo scroll y al
      // deslizar se arrastraba el vidrio completo con sus opciones.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (quickActions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Con 3 atajos o menos ocupan todo el ancho, como
                  // siempre; si algún menú trae más, la tira se
                  // desliza en horizontal sin mover el resto.
                  final itemWidth = quickActions.length <= 3
                      ? constraints.maxWidth / quickActions.length
                      : 96.0;
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        for (final action in quickActions)
                          SizedBox(
                            width: itemWidth,
                            child: _QuickAction(action: action, dense: dense),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          Flexible(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 10, 0, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (var i = 0; i < visibleGroups.length; i++) ...<Widget>[
                      if (i > 0 || quickActions.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: i == 0
                                ? 0
                                : dense
                                ? 4
                                : 8,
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
                      for (final action in visibleGroups[i])
                        _MenuRow(action: action, dense: dense),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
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
      enabled: action.onPressed != null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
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
                    Icon(action.icon, size: 25, color: color),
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
    return MornyeGlassPress(
      radius: 12,
      enabled: action.onPressed != null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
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
                    Icon(action.icon, size: 23, color: color),
                    SizedBox(width: dense ? 12 : 16),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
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
                    Icon(
                      CupertinoIcons.chevron_forward,
                      size: 16,
                      color: color,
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
/// Fluidez: el contenido se construye y rasteriza UNA vez a su
/// tamaño final dentro de un [RepaintBoundary]; por frame solo
/// cambian el recorte y la posición (composición), sin re-layout
/// ni re-raster del vidrio. Mornye redimensiona el vidrio de
/// verdad para que la lente sea exacta en cada frame; aquí el
/// recorte sobre el vidrio ya rasterizado es lo que sostiene
/// 90/120 Hz en gama baja, y el vidrio en reposo es el mismo
/// exacto de siempre. La ruta corre sobre `SteadyStartTicks`: el
/// frame pesado de construir el menú no se come el arranque.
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
  // Alto estimado solo para COLOCAR el menú (debajo o encima del
  // ancla); el alto real lo mide el contenido ya construido.
  final rowCount = groups.fold<int>(0, (sum, g) => sum + g.length);
  final estimatedHeight =
      20.0 +
      rowCount * 48.0 +
      (groups.length - 1) * 17.0 +
      (quickActions.isEmpty ? 0.0 : 64.0 + 17.0);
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
  return Navigator.of(context, rootNavigator: true).push<T>(
    SteadyPageRoute<T>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.12),
      barrierLabel: 'Cerrar',
      transitionDuration: reduceMotion
          ? Duration.zero
          : Duration(milliseconds: MornyeSprings.glassMorph.durationMs),
      reverseTransitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 240),
      pageBuilder: (context, animation, secondaryAnimation) {
        return _PouringMenu(
          animation: animation,
          anchor: anchor,
          left: left,
          top: top,
          width: menuWidth,
          estimatedHeight: height,
          maxHeight: maxHeight,
          child: MornyeContextMenu(
            quickActions: quickActions,
            groups: groups,
            dense: dense,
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

  final GlobalKey _contentKey = GlobalKey();
  double? _measuredHeight;

  void _measure() {
    final box = _contentKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize && box.size.height > 0) {
      if (_measuredHeight != box.size.height && mounted) {
        setState(() => _measuredHeight = box.size.height);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_measuredHeight == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
    final restingHeight = _measuredHeight ?? widget.estimatedHeight;
    return AnimatedBuilder(
      animation: widget.animation,
      // El contenido no se reconstruye por tick: entra como hijo
      // cacheado y su raster vive en su propia capa.
      child: RepaintBoundary(
        child: KeyedSubtree(
          key: _contentKey,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: widget.maxHeight),
            child: widget.child,
          ),
        ),
      ),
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
            Positioned(
              left: currentLeft,
              top: currentTop,
              width: currentWidth,
              height: currentHeight,
              child: IgnorePointer(
                // Como Mornye: las filas aceptan toques desde el
                // 38% de la apertura; al cerrar, ya no.
                ignoring: closing || animation.value < 0.38,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: widget.width,
                    maxWidth: widget.width,
                    minHeight: 0,
                    maxHeight: widget.maxHeight,
                    // El contenido queda quieto en su sitio final
                    // en pantalla; el recorte lo va revelando.
                    child: Transform.translate(
                      offset: Offset(
                        widget.left - currentLeft,
                        widget.top - currentTop,
                      ),
                      child: content,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
