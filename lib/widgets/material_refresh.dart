import 'package:flutter/material.dart';

import '../core/theme/material_expressive_theme.dart';

/// Rediseño Material de Mornye 5.6.0/5.6.1 (+136) y su barra e
/// Inicio/Biblioteca del video (+137), solo para el diseño
/// Material 3 Expressive: páginas menos cargadas, canciones,
/// ajustes y acciones en cajas agrupadas de radio grande, barra
/// inferior flotante oscura con pastilla clara que se desliza y
/// se expande, mini reproductor flotante encima, saludo grande y
/// mosaico de formas expresivas de colores. Las animaciones
/// respetan el movimiento reducido del sistema. El diseño de
/// vidrio no usa nada de este archivo.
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

  /// Pastilla de la barra flotante: se desliza al destino nuevo y
  /// se expande/contrae a su ancho con un resorte espacial suave
  /// (sobrepasa apenas y se asienta, sin rebotar de más).
  static const Duration bar = Duration(milliseconds: 460);
  static const Curve barCurve = Cubic(0.34, 1.25, 0.64, 1);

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
    this.radius = 28,
    this.color,
  });

  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;

  /// Radio grande de la caja (28 en grupos, más en tarjetas de
  /// Inicio que se leen como bloque expresivo).
  final double radius;

  /// Superficie tonal; por defecto la tranquila del grupo.
  final Color? color;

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
          color: color ?? scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.45),
          ),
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

/// Una fila dentro de un grupo Material perezoso (listas de
/// Biblioteca e Inicio): la primera redondea arriba, la última
/// abajo y entre filas va un divisor con sangría, así la lista
/// entera se lee como una sola tarjeta agrupada de radio grande
/// sin construir todas las filas de golpe.
class MaterialGroupedRow extends StatelessWidget {
  const MaterialGroupedRow({
    super.key,
    required this.index,
    required this.count,
    required this.child,
  });

  final int index;
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final first = index == 0;
    final last = index >= count - 1;
    final radius = BorderRadius.vertical(
      top: Radius.circular(first ? 28 : 6),
      bottom: Radius.circular(last ? 28 : 6),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: radius,
          border: Border(
            left: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.45),
            ),
            right: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.45),
            ),
            top: first
                ? BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.45),
                  )
                : BorderSide.none,
            bottom: last
                ? BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.45),
                  )
                : BorderSide.none,
          ),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            children: <Widget>[
              Material(type: MaterialType.transparency, child: child),
              if (!last)
                Positioned(
                  left: 88,
                  right: 16,
                  bottom: 0,
                  child: Divider(
                    height: 1,
                    thickness: 1,
                    color: scheme.outlineVariant.withValues(alpha: 0.55),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Botón pastilla Material: alto cómodo, radio completo e icono
/// opcional. [tonal] para acciones secundarias (Editar Inicio,
/// crear lista local) y relleno para la principal.
class MaterialPillButton extends StatelessWidget {
  const MaterialPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.tonal = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
      shape: const StadiumBorder(),
      textStyle: Theme.of(context).textTheme.labelLarge
          ?.copyWith(fontWeight: FontWeight.w700),
    );
    if (icon == null) {
      return tonal
          ? FilledButton.tonal(
              onPressed: onPressed,
              style: style,
              child: Text(label),
            )
          : FilledButton(
              onPressed: onPressed,
              style: style,
              child: Text(label),
            );
    }
    return tonal
        ? FilledButton.tonalIcon(
            onPressed: onPressed,
            style: style,
            icon: Icon(icon, size: 20),
            label: Text(label),
          )
        : FilledButton.icon(
            onPressed: onPressed,
            style: style,
            icon: Icon(icon, size: 20),
            label: Text(label),
          );
  }
}

/// Entrada escalonada de una sección Material: sube y aparece una
/// sola vez, con retardo por índice (tope en la sexta). En vidrio
/// o con movimiento reducido el hijo va tal cual.
class MaterialEntrance extends StatefulWidget {
  const MaterialEntrance({
    super.key,
    required this.index,
    required this.child,
    this.id,
  });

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
      curve: Interval(delay / total, 1, curve: MaterialMotion.entranceCurve),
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

/// Destino de la barra flotante Material.
typedef MaterialNavDestination = ({
  String label,
  IconData icon,
  IconData selectedIcon,
});

/// Barra inferior flotante del video de Mornye (+137), solo
/// Material: cápsula oscura redondeada que flota sobre la página
/// (no pegada a los bordes), el destino elegido va en una
/// pastilla clara con icono y etiqueta y el resto solo con su
/// icono. Al cambiar, la pastilla clara se desliza hasta el
/// destino nuevo mientras se expande o se contrae a su ancho;
/// la barra entera también ajusta su ancho con el mismo resorte.
/// En tema claro y oscuro la barra sigue oscura y la pastilla
/// clara, teñidas apenas por el color semilla.
class MaterialFloatingNavBar extends StatelessWidget {
  const MaterialFloatingNavBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.destinations,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<MaterialNavDestination> destinations;

  static const double _height = 60;
  static const double _pad = 6;
  static const double _iconOnlyWidth = 50;

  /// Ancho de la pastilla elegida: icono + hueco + etiqueta
  /// medida de verdad, con tope para etiquetas largas.
  double _selectedWidth(BuildContext context, String label) {
    final style = Theme.of(context).textTheme.labelLarge
        ?.copyWith(fontSize: 14, fontWeight: FontWeight.w700);
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    // 18 de aire por lado + icono 24 + hueco 8 + etiqueta.
    // +139: sin tope corto que recorte «Biblioteca» con la
    // fuente del sistema agrandada; si la pantalla no da, el
    // ajuste de abajo aprieta primero los iconos solos.
    return (36 + 24 + 8 + painter.width).clamp(104.0, 220.0);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final duration = MaterialMotion.reduced(context)
        ? Duration.zero
        : MaterialMotion.bar;
    // Barra oscura siempre, con un toque del color semilla para
    // que combine con el tema elegido sin dejar de ser oscura.
    final barColor = Color.alphaBlend(
      scheme.primary.withValues(alpha: dark ? 0.22 : 0.16),
      const Color(0xFF16151A),
    );
    // Pastilla clara siempre: en claro es el contenedor primario
    // (pastel) y en oscuro su pareja clara; el texto va al revés.
    final pillColor = dark
        ? scheme.onPrimaryContainer
        : scheme.primaryContainer;
    final pillForeground = dark
        ? scheme.primaryContainer
        : scheme.onPrimaryContainer;
    return LayoutBuilder(
      builder: (context, constraints) {
        final widths = <double>[
          for (var i = 0; i < destinations.length; i++)
            i == selectedIndex
                ? _selectedWidth(context, destinations[i].label)
                : _iconOnlyWidth,
        ];
        var totalWidth = _pad * 2 + widths.fold<double>(0, (a, b) => a + b);
        // Pantalla angosta: primero se aprietan los iconos solos
        // y luego la pastilla, nunca se sale de la página.
        if (constraints.maxWidth.isFinite &&
            totalWidth > constraints.maxWidth) {
          var excess = totalWidth - constraints.maxWidth;
          for (var i = 0; i < widths.length && excess > 0; i++) {
            if (i == selectedIndex) continue;
            final shrink = excess.clamp(0.0, widths[i] - 42);
            widths[i] -= shrink;
            excess -= shrink;
          }
          if (excess > 0) {
            widths[selectedIndex] = (widths[selectedIndex] - excess).clamp(
              92.0,
              widths[selectedIndex],
            );
          }
          totalWidth = _pad * 2 + widths.fold<double>(0, (a, b) => a + b);
        }
        var pillLeft = _pad;
        for (var i = 0; i < selectedIndex && i < widths.length; i++) {
          pillLeft += widths[i];
        }
        return Semantics(
          container: true,
          child: AnimatedContainer(
            duration: duration,
            curve: MaterialMotion.barCurve,
            width: totalWidth,
            height: _height,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius: BorderRadius.circular(_height / 2),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.45 : 0.28),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Stack(
              children: <Widget>[
                // La pastilla clara: una sola, que viaja. Su posición
                // y su ancho animan juntos, así se desliza y se
                // expande/contrae en el mismo gesto.
                AnimatedPositioned(
                  duration: duration,
                  curve: MaterialMotion.barCurve,
                  left: pillLeft,
                  top: _pad,
                  width: widths[selectedIndex],
                  height: _height - _pad * 2,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: pillColor,
                      borderRadius: BorderRadius.circular(
                        (_height - _pad * 2) / 2,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(_pad),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      for (var i = 0; i < destinations.length; i++)
                        _destination(
                          context,
                          index: i,
                          width: widths[i],
                          duration: duration,
                          foreground: i == selectedIndex
                              ? pillForeground
                              : Colors.white.withValues(alpha: 0.72),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _destination(
    BuildContext context, {
    required int index,
    required double width,
    required Duration duration,
    required Color foreground,
  }) {
    final destination = destinations[index];
    final selected = index == selectedIndex;
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: ExcludeSemantics(
        child: Tooltip(
          message: destination.label,
          child: AnimatedContainer(
            duration: duration,
            curve: MaterialMotion.barCurve,
            width: width,
            height: _height - _pad * 2,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => onSelected(index),
                borderRadius: BorderRadius.circular((_height - _pad * 2) / 2),
                splashColor: foreground.withValues(alpha: 0.14),
                highlightColor: foreground.withValues(alpha: 0.08),
                child: ClipRect(
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        MaterialGlyphSwap(
                          child: Icon(
                            selected
                                ? destination.selectedIcon
                                : destination.icon,
                            key: ValueKey<String>(
                              '${destination.label}:$selected',
                            ),
                            size: 24,
                            color: foreground,
                          ),
                        ),
                        // La etiqueta solo vive en el destino elegido
                        // y entra mientras la pastilla se expande.
                        Flexible(
                          child: AnimatedSize(
                            duration: duration,
                            curve: MaterialMotion.barCurve,
                            alignment: Alignment.centerLeft,
                            child: selected
                                ? Padding(
                                    padding: const EdgeInsets.only(left: 8),
                                    child: AnimatedOpacity(
                                      duration: duration,
                                      curve: Curves.easeOut,
                                      opacity: 1,
                                      child: Text(
                                        destination.label,
                                        maxLines: 1,
                                        softWrap: false,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelLarge
                                            ?.copyWith(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: foreground,
                                            ),
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mini reproductor flotante Material: sombra y radio grande
/// alrededor de la tarjeta del reproductor, para que flote sobre
/// la página encima de la barra, como en el video. Solo envuelve;
/// el reproductor de vidrio no pasa por aquí.
class MaterialFloatingMiniPlayer extends StatelessWidget {
  const MaterialFloatingMiniPlayer({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.45 : 0.22),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(28), child: child),
    );
  }
}

/// Saludo grande de Inicio Material según la hora, con una línea
/// corta debajo. Español neutro e inglés según el idioma de la
/// app; el título de pestaña de vidrio no cambia.
class MaterialGreeting extends StatelessWidget {
  const MaterialGreeting({super.key, this.now});

  /// Solo para pruebas; en la app manda la hora del teléfono.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final en = Localizations.localeOf(context).languageCode == 'en';
    final hour = (now ?? DateTime.now()).hour;
    final greeting = switch (hour) {
      >= 6 && < 13 => en ? 'Good morning' : 'Buenos días',
      >= 13 && < 21 => en ? 'Good afternoon' : 'Buenas tardes',
      _ => en ? 'Good evening' : 'Buenas noches',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(
            greeting,
            // +139: completo aunque la fuente venga agrandada;
            // salta de línea en vez de cortarse con «…».
            softWrap: true,
            style: theme.textTheme.displaySmall?.copyWith(
              fontSize: 34,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              height: 1.12,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          en ? 'Your music, your way' : 'Tu música, a tu manera',
          softWrap: true,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

/// Acceso del mosaico expresivo de Inicio.
typedef MaterialMosaicItem = ({
  String label,
  IconData icon,
  VoidCallback onTap,
});

/// Mosaico de formas expresivas y colores de Inicio Material:
/// una tarjeta ancha con esquina de hoja y dos apiladas con
/// arcos distintos, cada una en un contenedor tonal de la
/// semilla (primario, secundario y terciario). Son accesos
/// reales, no adorno: cada forma lleva a su sección.
class MaterialExpressiveMosaic extends StatelessWidget {
  const MaterialExpressiveMosaic({super.key, required this.items});

  /// Exactamente tres accesos: el ancho y los dos apilados.
  final List<MaterialMosaicItem> items;

  @override
  Widget build(BuildContext context) {
    assert(items.length == 3, 'El mosaico lleva tres accesos');
    final scheme = Theme.of(context).colorScheme;
    final tones = <(Color, Color)>[
      (scheme.primaryContainer, scheme.onPrimaryContainer),
      (scheme.secondaryContainer, scheme.onSecondaryContainer),
      (scheme.tertiaryContainer, scheme.onTertiaryContainer),
    ];
    // Formas expresivas distintas por tarjeta: hoja, arco y
    // gota, todas con radio grande.
    final shapes = <BorderRadius>[
      const BorderRadius.only(
        topLeft: Radius.circular(36),
        topRight: Radius.circular(14),
        bottomLeft: Radius.circular(14),
        bottomRight: Radius.circular(36),
      ),
      const BorderRadius.only(
        topLeft: Radius.circular(14),
        topRight: Radius.circular(36),
        bottomLeft: Radius.circular(36),
        bottomRight: Radius.circular(14),
      ),
      const BorderRadius.only(
        topLeft: Radius.circular(36),
        topRight: Radius.circular(36),
        bottomLeft: Radius.circular(14),
        bottomRight: Radius.circular(14),
      ),
    ];
    TextStyle labelStyle(int index, {required bool wide}) =>
        Theme.of(context).textTheme.titleMedium!.copyWith(
          color: tones[index].$2,
          fontSize: wide ? 19 : 15,
          fontWeight: FontWeight.w700,
          height: 1.15,
        );
    Widget tile(int index, {required bool wide}) {
      final item = items[index];
      final (background, foreground) = tones[index];
      final iconChip = Container(
        width: wide ? 46 : 34,
        height: wide ? 46 : 34,
        decoration: BoxDecoration(
          color: foreground.withValues(alpha: 0.14),
          shape: wide ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: wide ? null : BorderRadius.circular(12),
        ),
        child: Icon(item.icon, size: wide ? 26 : 20, color: foreground),
      );
      // La etiqueta va COMPLETA: sin ellipsis y con salto de
      // línea si el ancho o la escala de texto lo piden; el alto
      // del mosaico se mide abajo con el mismo texto, así que
      // nunca queda recortada por la tarjeta.
      final label = Text(
        item.label,
        softWrap: true,
        style: labelStyle(index, wide: wide),
      );
      return Semantics(
        button: true,
        label: item.label,
        child: Material(
          color: background,
          borderRadius: shapes[index],
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: item.onTap,
            borderRadius: shapes[index],
            child: Padding(
              padding: wide
                  ? const EdgeInsets.fromLTRB(18, 16, 18, 14)
                  : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: wide
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        iconChip,
                        const SizedBox(height: 10),
                        label,
                      ],
                    )
                  // +139: las tarjetas chicas van en fila (icono +
                  // etiqueta). En columna pedían ~84 dp
                  // (relleno 26 + icono 38 + etiqueta) dentro de
                  // los 60 dp que les dejaba el alto fijo de 132:
                  // Biblioteca/Buscar salían cortadas en el Meizu.
                  : Row(
                      children: <Widget>[
                        iconChip,
                        const SizedBox(width: 9),
                        Expanded(child: label),
                      ],
                    ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Alto responsive de verdad: se mide cada etiqueta con
          // el ancho real de su tarjeta y la escala de texto del
          // sistema, y el mosaico crece lo que haga falta. Nada
          // de alto fijo que recorte con fuente grande o pantalla
          // angosta (Meizu 1264x2780 incluido).
          final inner = (constraints.maxWidth - 12).clamp(0.0, double.infinity);
          final wideWidth = inner * 5 / 9;
          final smallWidth = inner * 4 / 9;
          double labelHeight(int index, {required bool wide}) {
            final available = wide ? wideWidth - 36 : smallWidth - 28 - 34 - 9;
            final painter = TextPainter(
              text: TextSpan(
                text: items[index].label,
                style: labelStyle(index, wide: wide),
              ),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout(maxWidth: available.clamp(24.0, double.infinity));
            return painter.height;
          }

          final wideHeight = 16 + 46 + 10 + labelHeight(0, wide: true) + 14;
          double smallHeight(int index) {
            final label = labelHeight(index, wide: false);
            return 20 + (label > 34 ? label : 34);
          }

          final stacked = smallHeight(1) + 12 + smallHeight(2);
          final height = <double>[
            132,
            wideHeight,
            stacked,
          ].reduce((a, b) => a > b ? a : b);
          return SizedBox(
            height: height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(flex: 5, child: tile(0, wide: true)),
                const SizedBox(width: 12),
                Expanded(
                  flex: 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(child: tile(1, wide: false)),
                      const SizedBox(height: 12),
                      Expanded(child: tile(2, wide: false)),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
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
          // La barra real en miniatura: cápsula oscura flotante,
          // destino elegido en pastilla clara con icono y
          // etiqueta, el resto solo iconos.
          Center(
            child: AnimatedContainer(
              duration: duration,
              height: 48,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: Color.alphaBlend(
                  scheme.primary.withValues(alpha: 0.16),
                  const Color(0xFF16151A),
                ),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  AnimatedContainer(
                    duration: duration,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.brightness == Brightness.dark
                          ? scheme.onPrimaryContainer
                          : scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(19),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.home,
                          size: 20,
                          color: scheme.brightness == Brightness.dark
                              ? scheme.primaryContainer
                              : scheme.onPrimaryContainer,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          Localizations.localeOf(context).languageCode == 'en'
                              ? 'Home'
                              : 'Inicio',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: scheme.brightness == Brightness.dark
                                ? scheme.primaryContainer
                                : scheme.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final icon in <IconData>[
                    Icons.radio_outlined,
                    Icons.library_music_outlined,
                    Icons.search,
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      child: Icon(
                        icon,
                        size: 20,
                        color: Colors.white.withValues(alpha: 0.72),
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
