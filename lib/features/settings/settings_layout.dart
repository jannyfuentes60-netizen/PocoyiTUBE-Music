import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme/material_expressive_theme.dart';
import '../../widgets/collapsing_title.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/pocoyi_pressable.dart';
import '../../widgets/pocoyi_icon.dart';

/// Sistema de layout compartido de Ajustes (fase 3.11).
///
/// El usuario (2026-12-09 23:13): "todo está mal pegado, mal
/// acomodado, mal retamañado". Lo que estaba mal, en concreto:
/// * **Mal pegado**: la lista principal iba a borde de pantalla
///   (margen 0, decisión 3.6) mientras Apariencia y Perfil usaban
///   16; las subpáginas no tenían margen y sus filas iban sueltas.
/// * **Mal acomodado**: cada pantalla definía su propio encabezado
///   de sección (tres copias con los mismos valores), sus propias
///   tarjetas (radio 28 en la lista, 16 en Apariencia/Perfil) y
///   sus propios divisores (indent 52 en la lista, 56 en
///   Apariencia); las subpáginas ni siquiera agrupaban sus filas
///   en tarjetas.
/// * **Mal retamañado**: chevron 20 en las categorías y 15 en las
///   filas de subpágina; filas de 16h/12v en la lista y Apariencia
///   pero `ListTile` 20h/2v en las subpáginas; subtítulos a 14 en
///   Perfil y a `bodySmall` en el resto.
///
/// El sistema (valores Mornye / iOS 27, un solo sitio):
/// * margen de página 16 en todas las pantallas (nada a borde);
/// * tarjetas de grupo radio 28 (`SettingsGroup` de Mornye),
///   gap 16 entre grupos;
/// * filas 16h/12v, icono 24 + gap 12, chevron `forward` 20;
/// * divisor indent 52 (= 16 + 24 + 12) y endIndent 16;
/// * encabezado de sección 16/20/16/8, nota al pie 16/12/16/32.
///
/// No agrega opciones ni cambia qué ajustes existen: solo layout,
/// espaciado y tamaños. La hoja sigue a pantalla menos safe-area +
/// 20 dp con radio 28 y sin barra ni mini-reproductor (3.9); las
/// secciones se dibujan dentro del mismo menú (Navigator anidado).
abstract final class SettingsLayout {
  /// Margen horizontal de la página (16): nada pegado al borde.
  static const double pageMargin = 16;

  /// Radio de las tarjetas de grupo (Mornye `SettingsGroup`).
  static const double groupRadius = 14;

  /// Gap entre grupos de la lista principal.
  static const double groupGap = 0;

  /// Padding interno de cada fila (16h/12v): todas las filas miden
  /// lo mismo (título `bodyLarge` + subtítulo `bodySmall`).
  static const EdgeInsets rowPadding = EdgeInsets.symmetric(
    horizontal: 16,
    vertical: 12,
  );

  /// Tamaño del icono de fila (24, Mornye `SettingsItem`).
  static const double rowIconSize = 22;

  /// Gap entre el icono y el texto de la fila.
  static const double rowIconGap = 14;

  /// Tamaño del chevron de fila (`CupertinoIcons.forward`).
  static const double chevronSize = 20;

  /// Indent del divisor entre filas (= padding 16 + icono 24 +
  /// gap 12): el divisor empieza donde empieza el texto.
  static const double dividerIndent = 52;

  /// End indent del divisor entre filas.
  static const double dividerEndIndent = 0;

  /// Padding del encabezado de sección (16/20/16/8).
  static const EdgeInsets sectionHeaderPadding = EdgeInsets.fromLTRB(
    20,
    26,
    20,
    8,
  );

  /// Padding de la nota al pie de página (16/12/16/32).
  static const EdgeInsets notePadding = EdgeInsets.fromLTRB(20, 8, 20, 28);
}

/// Tarjeta de grupo de ajustes (Mornye `SettingsGroup`):
/// `surfaceContainer`, radio 28, margen horizontal 16. Pone el
/// divisor entre filas sola (indent 52): las filas ya no dibujan
/// su propio divisor ni se pasan `showDivider` entre ellas.
class SettingsGroupCard extends StatelessWidget {
  const SettingsGroupCard({
    super.key,
    required this.children,
    this.dividerIndent = SettingsLayout.dividerIndent,
  });

  final List<Widget> children;

  /// Indent del divisor entre las filas de ESTE grupo (52 por
  /// defecto; 76 cuando la fila lleva portada de 48 en vez de
  /// icono de 24, p. ej. las descargas recientes de Perfil).
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final material = isMaterialExpressive(context);
    if (material) {
      // Lista conectada Mornye 5.6: cada fila es su propia
      // superficie tranquila, separada por 2 dp; los extremos del
      // grupo llevan el radio grande y las esquinas internas van
      // cerradas. Sin divisores ni bordes: el hueco separa.
      final scheme = Theme.of(context).colorScheme;
      final last = children.length - 1;
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SettingsLayout.pageMargin,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (var i = 0; i < children.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 2),
              Material(
                color: scheme.surfaceContainer,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(i == 0 ? 24 : 4),
                    bottom: Radius.circular(i == last ? 24 : 4),
                  ),
                ),
                child: children[i],
              ),
            ],
          ],
        ),
      );
    }
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rows.add(SettingsRowDivider(indent: dividerIndent));
      rows.add(children[i]);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SettingsLayout.pageMargin,
      ),
      // Botones/grupos de Ajustes con liquid glass real de Mornye.
      // No muestrea el fondo: conserva tinte, borde y lente sin
      // pagar un blur completo por grupo al deslizar en gama baja.
      child: MornyeGlass.navigation(
        radius: SettingsLayout.groupRadius,
        blurEnabled: true,
        samplesBackdrop: false,
        child: Material(
          type: MaterialType.transparency,
          child: Column(mainAxisSize: MainAxisSize.min, children: rows),
        ),
      ),
    );
  }
}

/// Divisor entre filas de un grupo (indent 52, endIndent 16).
class SettingsRowDivider extends StatelessWidget {
  const SettingsRowDivider({super.key, this.indent = 52});

  final double indent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (isMaterialExpressive(context)) {
      return Divider(
        height: 1,
        thickness: 1,
        indent: indent,
        endIndent: 16,
        color: scheme.outlineVariant.withValues(alpha: 0.55),
      );
    }
    return Divider(
      height: 1,
      thickness: 0.5,
      indent: indent,
      endIndent: SettingsLayout.dividerEndIndent,
      color: scheme.onSurface.withValues(alpha: 0.10),
    );
  }
}

/// Encabezado de sección de ajustes (único en toda la app):
/// `titleMedium` w600, padding 16/20/16/8.
class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final material = isMaterialExpressive(context);
    return Padding(
      padding: material
          ? const EdgeInsets.fromLTRB(32, 24, 32, 8)
          : SettingsLayout.sectionHeaderPadding,
      child: Semantics(
        header: true,
        child: Text(
          material ? title : title.toUpperCase(),
          style: material
              ? theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                )
              : theme.textTheme.labelLarge?.copyWith(
                  fontSize: 11,
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
        ),
      ),
    );
  }
}

/// Nota al pie de una página de ajustes: texto tenue `bodySmall`,
/// padding 16/12/16/32.
class SettingsNote extends StatelessWidget {
  const SettingsNote({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final material = isMaterialExpressive(context);
    return Padding(
      padding: SettingsLayout.notePadding,
      child: Text(
        text,
        style: material
            ? theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              )
            : theme.textTheme.bodySmall?.copyWith(
                fontSize: 14,
                height: 1.3,
                letterSpacing: -0.2,
                color: theme.colorScheme.onSurfaceVariant,
              ),
      ),
    );
  }
}

/// Una fila de ajustes (Mornye `SettingsItem`): icono 24 + título
/// `bodyLarge` + subtítulo `bodySmall` + trailing, todo en la misma
/// línea y con el mismo padding (16h/12v) en todas las pantallas.
/// El trailing por defecto es el chevron `forward` 20 cuando la
/// fila es táctil (`onTap != null`); sin `onTap` no lleva trailing.
/// Con `trailing` explícito (switch, check, spinner…) se usa ese.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    this.leading,
    this.icon,
    this.iconColor,
    required this.title,
    this.titleStyle,
    this.titleSuffix,
    this.subtitle,
    this.subtitleMaxLines = 1,
    this.trailing,
    this.onTap,
  });

  /// Leading personalizado (p. ej. la portada 48 de una descarga):
  /// sustituye al icono. El divisor del grupo debe ajustarse a su
  /// ancho (ver `SettingsGroupCard.dividerIndent`).
  final Widget? leading;

  /// Icono plano 24 de la fila (Mornye: sin baldosa).
  final IconData? icon;

  /// Color del icono (si no se da, `onSurface`).
  final Color? iconColor;

  final String title;

  /// Estilo del título (por defecto `bodyLarge`). Las filas de
  /// elección lo usan para marcar la elegida en w600.
  final TextStyle? titleStyle;

  /// Widget junto al título (p. ej. la píldora "Beta").
  final Widget? titleSuffix;

  final String? subtitle;

  /// Líneas máximas del subtítulo (1 por defecto; null = sin
  /// límite, para las descripciones largas de los switches).
  final int? subtitleMaxLines;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final material = isMaterialExpressive(context);
    final trailingWidget =
        trailing ??
        (onTap != null
            ? PocoyiIcon(
                CupertinoIcons.forward,
                size: SettingsLayout.chevronSize,
                color: material
                    ? scheme.onSurfaceVariant
                    : scheme.onSurfaceVariant.withValues(alpha: 0.7),
              )
            : null);
    final content = Padding(
      padding: material
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 14)
          : SettingsLayout.rowPadding,
      child: Row(
        children: <Widget>[
          if (leading != null) ...<Widget>[
            leading!,
            SizedBox(width: material ? 16 : SettingsLayout.rowIconGap),
          ] else if (icon != null) ...<Widget>[
            // Cuadrito sólido de color con icono blanco, como los
            // Ajustes de iOS (32 dp, radio 9, degradado sutil). El
            // color del cuadrito nunca puede ser casi blanco: el
            // primario del tema oscuro ES blanco y onSurfaceVariant
            // es gris clarito, y con eso el icono blanco se perdía
            // (cuadritos blancos sin nada dentro de cada sección).
            if (material)
              PocoyiIcon(
                icon,
                size: 24,
                color: iconColor ?? scheme.onSurfaceVariant,
              )
            else
              PocoyiIcon(
                icon,
                size: SettingsLayout.rowIconSize,
                color: scheme.onSurface,
              ),
            const SizedBox(width: SettingsLayout.rowIconGap),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            titleStyle ??
                            (material
                                ? theme.textTheme.bodyLarge?.copyWith(
                                    fontWeight: FontWeight.w500,
                                  )
                                : theme.textTheme.bodyLarge?.copyWith(
                                    fontSize: 16,
                                    height: 1.2,
                                    letterSpacing: 0.2,
                                    fontWeight: FontWeight.w400,
                                  )),
                      ),
                    ),
                    if (titleSuffix != null) ...<Widget>[
                      const SizedBox(width: 8),
                      titleSuffix!,
                    ],
                  ],
                ),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: 1),
                  Text(
                    subtitle!,
                    maxLines: subtitleMaxLines,
                    overflow: subtitleMaxLines == null
                        ? null
                        : TextOverflow.ellipsis,
                    style: material
                        ? theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          )
                        : theme.textTheme.bodySmall?.copyWith(
                            fontSize: 14,
                            height: 1.25,
                            letterSpacing: 0.3,
                            color: scheme.onSurfaceVariant,
                          ),
                  ),
                ],
              ],
            ),
          ),
          if (trailingWidget != null) ...<Widget>[
            const SizedBox(width: 8),
            trailingWidget,
          ],
        ],
      ),
    );
    if (onTap == null) return content;
    return material
        ? InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(24),
            child: content,
          )
        : PocoyiPressable(onTap: onTap, pressedScale: 0.995, child: content);
  }
}

/// Encabezado de subpágina BitChord con título grande que colapsa
/// continuo con el scroll: el mismo texto sube y se hace chiquito
/// hasta acomodarse junto al botón liquid glass de volver.
class BitChordSettingsHeader extends StatefulWidget {
  const BitChordSettingsHeader({
    super.key,
    required this.title,
    this.onBack,
    this.compact = 1,
  });

  final String title;
  final VoidCallback? onBack;
  final double compact;

  @override
  State<BitChordSettingsHeader> createState() => _BitChordSettingsHeaderState();
}

class _BitChordSettingsHeaderState extends State<BitChordSettingsHeader> {
  /// 1.0.8+92: el botón de vidrio se construye una vez; el
  /// delegate llama build en cada frame de scroll.
  Widget? _backButton;
  VoidCallback? _backButtonOnBack;

  Widget _button(BuildContext context) {
    if (_backButton == null || _backButtonOnBack != widget.onBack) {
      _backButtonOnBack = widget.onBack;
      _backButton = isMaterialExpressive(context)
          ? IconButton.filledTonal(
              icon: const Icon(Icons.arrow_back),
              tooltip: 'Volver',
              style: IconButton.styleFrom(
                minimumSize: const Size(48, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: widget.onBack ?? () => Navigator.maybePop(context),
            )
          : MornyeGlass.navigation(
              radius: 22,
              blurEnabled: true,
              child: SizedBox.square(
                dimension: 44,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  icon: const PocoyiIcon(CupertinoIcons.chevron_left, size: 22),
                  tooltip: 'Volver',
                  onPressed: widget.onBack ?? () => Navigator.maybePop(context),
                ),
              ),
            );
    }
    return _backButton!;
  }

  @override
  Widget build(BuildContext context) {
    // Misma trayectoria que Biblioteca: primero se corre a la
    // derecha bajo el botón y después sube ya libre, para nunca
    // quedar detrás de regresar. Movimiento por transform sobre
    // raster cacheado (CollapsingLargeTitle), sin animar el
    // tamaño de fuente ni re-layoutear por frame.
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned(
          left: 20,
          right: 20,
          top: 62,
          child: CollapsingLargeTitle(
            title: widget.title,
            compact: widget.compact,
            leftShift: 48,
            topShift: 50,
            endFontSize: 20,
          ),
        ),
        Positioned(left: 12, top: 4, child: _button(context)),
      ],
    );
  }
}

/// [BitChordSettingsHeader] pegado arriba, fondo continuo sin cuadro.
class BitChordSettingsHeaderSliver extends StatelessWidget {
  const BitChordSettingsHeaderSliver({
    super.key,
    required this.title,
    this.onBack,
  });

  final String title;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _BitChordHeaderDelegate(title, onBack: onBack),
    );
  }
}

class _BitChordHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _BitChordHeaderDelegate(this.title, {this.onBack});

  final String title;
  final VoidCallback? onBack;

  @override
  double get minExtent => 52;

  @override
  double get maxExtent => 118;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final compact = (shrinkOffset / 66).clamp(0.0, 1.0);
    // Altura exacta del extent actual, igual que Biblioteca: el
    // hijo del sliver debe pintar todo lo que el sliver reserva.
    // 1.0.8+92: degradado estático cacheado, opacidad por scroll
    // (composición), sin re-pintar el degradado cada frame.
    return SizedBox(
      height: maxExtent - shrinkOffset.clamp(0.0, maxExtent - minExtent),
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned.fill(child: HeaderScrollFadeGradient(progress: compact)),
          BitChordSettingsHeader(
            title: title,
            onBack: onBack,
            compact: compact,
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _BitChordHeaderDelegate oldDelegate) =>
      oldDelegate.title != title || oldDelegate.onBack != onBack;
}
