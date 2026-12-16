import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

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
  static const double pageMargin = 18;

  /// Radio de las tarjetas de grupo (Mornye `SettingsGroup`).
  static const double groupRadius = 28;

  /// Gap entre grupos de la lista principal.
  static const double groupGap = 24;

  /// Padding interno de cada fila (16h/12v): todas las filas miden
  /// lo mismo (título `bodyLarge` + subtítulo `bodySmall`).
  static const EdgeInsets rowPadding = EdgeInsets.symmetric(
    horizontal: 17,
    vertical: 12.5,
  );

  /// Tamaño del icono de fila (24, Mornye `SettingsItem`).
  static const double rowIconSize = 34;

  /// Gap entre el icono y el texto de la fila.
  static const double rowIconGap = 13;

  /// Tamaño del chevron de fila (`CupertinoIcons.forward`).
  static const double chevronSize = 17;

  /// Indent del divisor entre filas (= padding 16 + icono 24 +
  /// gap 12): el divisor empieza donde empieza el texto.
  static const double dividerIndent = 64;

  /// End indent del divisor entre filas.
  static const double dividerEndIndent = 16;

  /// Padding del encabezado de sección (16/20/16/8).
  static const EdgeInsets sectionHeaderPadding = EdgeInsets.fromLTRB(
    32,
    2,
    32,
    7,
  );

  /// Padding de la nota al pie de página (16/12/16/32).
  static const EdgeInsets notePadding = EdgeInsets.fromLTRB(32, 8, 32, 28);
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
    final theme = Theme.of(context);
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rows.add(SettingsRowDivider(indent: dividerIndent));
      rows.add(children[i]);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SettingsLayout.pageMargin,
      ),
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(SettingsLayout.groupRadius),
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(SettingsLayout.groupRadius),
            border: Border.all(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: theme.brightness == Brightness.dark ? 0.18 : 0.05,
                ),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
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
    return Divider(
      height: 1,
      thickness: 0.5,
      indent: indent,
      endIndent: SettingsLayout.dividerEndIndent,
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.10),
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
    return Padding(
      padding: SettingsLayout.sectionHeaderPadding,
      child: Semantics(
        header: true,
        child: Text(
          title.toUpperCase(),
          style: theme.textTheme.labelLarge?.copyWith(
            fontSize: 13.5,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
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
    return Padding(
      padding: SettingsLayout.notePadding,
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          fontSize: 13.5,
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
    final trailingWidget =
        trailing ??
        (onTap != null
            ? Icon(
                CupertinoIcons.forward,
                size: SettingsLayout.chevronSize,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
              )
            : null);
    final content = Padding(
      padding: SettingsLayout.rowPadding,
      child: Row(
        children: <Widget>[
          if (leading != null) ...<Widget>[
            leading!,
            const SizedBox(width: SettingsLayout.rowIconGap),
          ] else if (icon != null) ...<Widget>[
            // Cuadrito sólido de color con icono blanco, como los
            // Ajustes de iOS (32 dp, radio 9, degradado sutil). El
            // color del cuadrito nunca puede ser casi blanco: el
            // primario del tema oscuro ES blanco y onSurfaceVariant
            // es gris clarito, y con eso el icono blanco se perdía
            // (cuadritos blancos sin nada dentro de cada sección).
            Container(
              width: SettingsLayout.rowIconSize,
              height: SettingsLayout.rowIconSize,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Color.lerp(_tileColor(iconColor), Colors.white, 0.18)!,
                    _tileColor(iconColor),
                  ],
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 20, color: Colors.white),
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
                            theme.textTheme.bodyLarge?.copyWith(
                              fontSize: 17.5,
                              height: 1.2,
                              letterSpacing: -0.4,
                            ),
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
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13.5,
                      height: 1.25,
                      letterSpacing: -0.2,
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
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: Colors.transparent,
        highlightColor: scheme.onSurface.withValues(alpha: 0.07),
        child: content,
      ),
    );
  }
}

/// Color seguro para el cuadrito del icono: el pedido si contrasta
/// con el icono blanco; si es casi blanco (primario oscuro,
/// onSurfaceVariant), gris iOS oscuro para que el icono se vea.
Color _tileColor(Color? requested) {
  if (requested == null || requested.computeLuminance() > 0.45) {
    return const Color(0xFF636366);
  }
  return requested;
}
