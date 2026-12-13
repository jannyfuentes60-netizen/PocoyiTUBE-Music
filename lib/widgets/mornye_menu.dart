import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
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
    return RepaintBoundary(
      child: MornyeGlassPanel.overlay(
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
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      for (
                        var i = 0;
                        i < visibleGroups.length;
                        i++
                      ) ...<Widget>[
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
                  action.onPressed!.call();
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 4,
                vertical: dense ? 6 : 10,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (action.icon != null)
                    Icon(action.icon, size: 24, color: color),
                  SizedBox(height: dense ? 4 : 7),
                  Text(
                    action.label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: color,
                      fontSize: 14,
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
                  action.onPressed!.call();
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 16,
                vertical: dense ? 8 : 11,
              ),
              child: Row(
                children: <Widget>[
                  if (action.icon != null) ...<Widget>[
                    Icon(action.icon, size: 22, color: color),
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
                            fontSize: dense ? 16 : 17,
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
                              fontSize: 14,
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
                      size: 15,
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

/// Curva glassMorph construida una sola vez: `SpringCurve.of` corre
/// la simulación de asentamiento y el `transitionsBuilder` se
/// reconstruye en cada tick de la animación de entrada.
final _glassMorphCurve = SpringCurve.of(MornyeSprings.glassMorph.description);

/// Escala de entrada del menú construida una sola vez (fase 3.6,
/// fluidez): el `transitionsBuilder` se reconstruye en cada tick y
/// crear el `Tween` ahí era una asignación por frame.
final _menuScaleTween = Tween<double>(begin: 0.92, end: 1);

/// Abre un [MornyeContextMenu] de vidrio cerca de [anchor] (punto global
/// donde se tocó: centro del botón o posición del long-press).
///
/// El menú entra con glassMorph (480 ms / 0.22) y sale en 240 ms, con
/// escala desde el ancla y fundido. Se coloca debajo del ancla si cabe y
/// si no encima, siempre dentro de la pantalla con 12 de margen.
Future<T?> showMornyeContextMenu<T>(
  BuildContext context, {
  required Offset anchor,
  List<MornyeMenuAction> quickActions = const <MornyeMenuAction>[],
  required List<List<MornyeMenuAction>> groups,
  bool dense = false,
  double width = 250,
}) {
  HapticFeedback.lightImpact();
  final menuWidth = width.clamp(220.0, MediaQuery.sizeOf(context).width - 24);
  // Alto estimado: atajos (~64 + divisor 17) + filas de 44 + divisores
  // + padding vertical 20.
  final rowCount = groups.fold<int>(0, (sum, g) => sum + g.length);
  final estimatedHeight =
      20.0 +
      rowCount * 44.0 +
      (groups.length - 1) * 17.0 +
      (quickActions.isEmpty ? 0.0 : 64.0 + 17.0);
  // La posición se calcula con la pantalla del llamador: el menú va
  // debajo del ancla si cabe y si no encima, siempre con 12 de margen.
  final media = MediaQuery.of(context);
  final screen = media.size;
  final padding = media.padding;
  final maxHeight = screen.height * 0.7;
  final height = estimatedHeight.clamp(0.0, maxHeight);
  var top = anchor.dy + 8;
  var above = false;
  if (top + height > screen.height - padding.bottom - 12) {
    top = anchor.dy - 8 - height;
    above = true;
  }
  top = top.clamp(padding.top + 8, screen.height - height - 12);
  final left = (anchor.dx - menuWidth / 2).clamp(
    12.0,
    screen.width - menuWidth - 12,
  );
  return Navigator.of(context, rootNavigator: true).push<T>(
    PageRouteBuilder<T>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.12),
      barrierLabel: 'Cerrar',
      transitionDuration: Duration(
        milliseconds: MornyeSprings.glassMorph.durationMs,
      ),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Stack(
          children: <Widget>[
            Positioned(
              left: left,
              top: top,
              width: menuWidth,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                // Sin scroll aquí fuera: el panel de vidrio queda fijo
                // y el único scroll vertical es el de la lista de
                // opciones dentro del menú.
                child: MornyeContextMenu(
                  quickActions: quickActions,
                  groups: groups,
                  dense: dense,
                ),
              ),
            ),
          ],
        );
      },
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: _glassMorphCurve,
          reverseCurve: Curves.easeIn,
        );
        // El menú crece desde el ancla: desde abajo si quedó encima.
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: _menuScaleTween.animate(curved),
            alignment: above ? Alignment.bottomCenter : Alignment.topCenter,
            child: child,
          ),
        );
      },
    ),
  );
}
