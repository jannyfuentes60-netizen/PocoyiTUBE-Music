import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/material_expressive_theme.dart';
import '../core/theme/mornye_motion.dart';
import '../core/l10n/app_strings.dart';
import 'collapsing_title.dart';
import 'mornye_chrome.dart';
import 'pocoyi_pressable.dart';
import 'pocoyi_icon.dart';

/// Hoja inferior estilo Mornye (`showAppBottomSheet`).
///
/// Mornye real usa `showModalBottomSheet` con `enableDrag: true` y
/// `sheetAnimationStyle = surfaceEntrance` (entrada slow 500 ms,
/// salida fast 250 ms — `app_bottom_sheet.dart:524`): el arrastre
/// sigue el dedo y al soltar con velocidad cierra la hoja. El
/// `PageRouteBuilder` propio anterior no tenía arrastre: la hoja solo
/// se cerraba con la X o tocando la barrera.
///
/// `isScrollControlled: true` para que el contenido con altura propia
/// (hojas con `SizedBox` de altura fija + `Expanded` dentro, como
/// Ajustes o A continuación) siga funcionando igual que antes: la
/// hoja recibe como máximo la altura de la pantalla. `useSafeArea:
/// false` conserva el `SafeArea` interno. La barra de minimizar va
/// AQUÍ, pegada arriba del menú flotante y fuera del contenido: no
/// se desliza junto con la lista, y arrastrarla hacia abajo quita
/// el menú (el arrastre de la hoja sigue el dedo desde esa zona,
/// que no es desplazable). Los llamadores ya no traen su propio
/// tirador, salvo la hoja a pantalla completa de Ajustes.
///
/// Fase 3.8 — `fullScreen: true`: hoja a pantalla completa, sin
/// márgenes laterales, pegada a los bordes; el contenido sigue
/// siendo el que trae el llamador.
///
/// Fase 3.9 — la hoja NO llega al mero borde superior (orden del
/// usuario 2026-12-09: "solo déjalo al tamaño de la pantalla, pero
/// la altura no tan hasta arriba"): arriba queda un margen de la
/// barra de estado + 20 dp de respiro, como las páginas de Mornye.
/// El alto es la pantalla menos ese margen; la esquina superior
/// lleva radio 28 para que no se vea recortada.
Future<T?> showMornyeSheet<T>(
  BuildContext context, {
  required Widget child,
  bool glassEnabled = true,
  bool fullScreen = false,
}) {
  // Margen superior de la hoja a pantalla completa: se calcula con
  // el contexto del llamador (MediaQuery real, con la barra de
  // estado); dentro del builder de la hoja ese padding ya viene
  // recortado por la ruta del modal.
  final topMargin = fullScreen ? MediaQuery.paddingOf(context).top + 20 : 0.0;
  // +120 Material: hoja modal Material de verdad (ancho completo,
  // radio 28 arriba, drag handle del tema, superficie tonal),
  // nada de tarjeta flotante de vidrio.
  if (isMaterialExpressive(context)) {
    return showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      enableDrag: true,
      isScrollControlled: true,
      isDismissible: true,
      useSafeArea: fullScreen,
      showDragHandle: !fullScreen,
      barrierLabel: 'Cerrar',
      builder: (context) => fullScreen
          ? SizedBox(
              height: MediaQuery.sizeOf(context).height - topMargin,
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                child: SafeArea(top: false, child: child),
              ),
            )
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: child,
              ),
            ),
    );
  }
  // 1.0.8+93: SIN controlador propio. La +92 pasaba un
  // AnimationController con SteadyStartTicks y lo disponía en
  // whenComplete del futuro de showModalBottomSheet; ese futuro
  // completa al hacer pop, ANTES de que termine la animación de
  // salida. Disponer el controlador ahí mataba el ticker de
  // reversa: la ruta ya no existía (atrás/Inico respondían
  // detrás, barrera fuera) pero su capa quedaba pintada como
  // fantasma y la barrita no arrastraba. El controlador de la
  // ruta lo crea y dispone Flutter en el momento correcto; la
  // curva/duraciones siguen siendo las de Mornye vía
  // sheetAnimationStyle.
  return showModalBottomSheet<T>(
    context: context,
    // En el navegador raíz: la hoja queda ENCIMA del mini-
    // reproductor y la barra de secciones, que se quedan atrás.
    // En el navegador de la rama, la barra del shell tapaba la hoja.
    useRootNavigator: true,
    enableDrag: true,
    isScrollControlled: true,
    isDismissible: true,
    useSafeArea: false,
    backgroundColor: Colors.transparent,
    // 1.0.6+61: barrera más ligera (antes black54): la hoja es
    // vidrio y el fondo debe seguir viéndose desenfocado.
    barrierColor: Colors.black26,
    barrierLabel: 'Cerrar',
    sheetAnimationStyle: AnimationStyle(
      duration: MornyeMotion.sheetEnter,
      reverseDuration: MornyeMotion.sheetExit,
      // Mornye `surfaceEntrance` (`app_motion.dart`): el spring lento
      // (500 ms / 0) al entrar y el rápido (250 ms / 0) al salir, no
      // curvas genéricas (`easeOutCubic`/`easeIn` de antes). La
      // duración de asentamiento de cada spring coincide con los 500 /
      // 250 ms de arriba; `SpringCurve.of` corre la simulación una
      // sola vez por apertura.
      curve: MornyeMotion.slowCurve,
      reverseCurve: MornyeMotion.fastCurve,
    ),
    builder: (context) {
      if (fullScreen) {
        return SizedBox(
          height: MediaQuery.sizeOf(context).height - topMargin,
          // 1.0.6+58: igual que la hoja normal, el contenido no se
          // re-rasteriza en cada frame de la entrada (Ajustes es
          // la hoja más grande: sin esto abrirla costaba frames).
          child: RepaintBoundary(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(28),
              ),
              // Ajustes tipo BitChord: superficie sólida, cero blur
              // de pantalla completa compitiendo con el scroll. El
              // vidrio vive en barras/controles, no en esta lista.
              child: Material(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: SafeArea(top: false, child: child),
              ),
            ),
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        // 90 fps: una hoja es una superficie grande; el lente
        // cuesta por píxel en cada frame. Mornye usa `refracts:
        // false` en sus hojas (`app_bottom_sheet.dart:544`): blur
        // de fondo sin refracción.
        // 90 fps: el contenido de la hoja no se vuelve a rasterizar
        // en cada fotograma de la animación de entrada.
        child: RepaintBoundary(
          child: MornyeGlass.navigation(
            radius: 32,
            refracts: false,
            tintOpacity: 0.45,
            darkVeil: 0.12,
            blurEnabled: glassEnabled,
            // +116: contenido en su propia capa dentro del vidrio.
            // Antes el RepaintBoundary envolvía TODO (vidrio +
            // contenido): scrollear la lista de la hoja (A
            // continuación, playlists) repintaba la misma capa que
            // el BackdropFilter agrupado y re-rasterizaba el blur
            // de la superficie grande en cada frame. Ahora el blur
            // vive en su capa y el contenido en la suya, como el
            // menú +115; tinte/velo/borde/sombra iguales.
            child: RepaintBoundary(
              child: Material(
                color: Colors.transparent,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 20),
                    // Barra de minimizar fija arriba del menú: fuera
                    // del contenido desplazable, no se va con la
                    // lista. Zona de arrastre ancha y alta para que
                    // deslizarla hacia abajo quite el menú.
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const MornyeSheetHandle(),
                        Flexible(fit: FlexFit.loose, child: child),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Tirador superior de las hojas (la barrita de arrastre).
class MornyeSheetHandle extends StatelessWidget {
  const MornyeSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    // 1.0.8+93: zona de arrastre real, todo el ancho y 36 dp de
    // alto, fija arriba y fuera del scroll. Antes solo los
    // 40x5 dp pintados recibían hit-test; el padding de alrededor
    // era transparente al tacto y el gesto de la hoja ni nacía
    // si el dedo no caía exacto sobre la barrita. El color
    // transparente con SizedBox sí entra al hit-test y el
    // GestureDetector interno de BottomSheet sigue el dedo 1:1,
    // cierra por umbral/velocidad y regresa con resorte si se
    // suelta poquito.
    return SizedBox(
      height: 36,
      width: double.infinity,
      child: ColoredBox(
        color: Colors.transparent,
        child: Center(
          child: Container(
            width: 40,
            height: 5,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.onSurface
                  .withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ),
    );
  }
}

/// Encabezado de página empujada dentro de una hoja (Mornye
/// `MornyePageSheetHeader`, variante no-raíz: "a pushed page shows a
/// round glass Back button and its title centered"). Sin cuadro grande
/// arriba: el `SliverAppBar.large` de Material dejaba un cajón de
/// ~70 dp en todas las subpáginas de ajustes, Apariencia, Perfil y
/// Edit Home. Botón redondo 44 dp + título 17 w600 centrado; alto
/// fijo 16 + 44 + 12 = 72. El botón usa el mismo círculo de la X de
/// `SettingsSheet` (sin proveedor de vidrio aquí).
class MornyeSheetPageHeader extends StatelessWidget {
  const MornyeSheetPageHeader({super.key, required this.title, this.onBack});

  final String title;

  /// Qué hace el botón de volver; null = `Navigator.maybePop`.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Row(
        children: <Widget>[
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: PocoyiPressable(
              visualOnly: true,
              pressedScale: 0.99,
              highlightAlpha: 0.04,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (onBack != null) {
                    onBack!();
                  } else {
                    Navigator.maybePop(context);
                  }
                },
                child: Tooltip(
                  message: context.s.back,
                  child: SizedBox.square(
                    dimension: 44,
                    child: PocoyiIcon(CupertinoIcons.chevron_left, size: 22),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 44),
        ],
      ),
    );
  }
}

/// Fila de menú estilo Mornye/iOS 27 (fase 3.3, estándar de calidad
/// de menús: `mornye_context_menu.dart` denso + `MornyePlayerActionsSheet`).
///
/// 44 dp de alto, icono 21 dp en columna de 28 dp, gap 10 dp,
/// etiqueta 17 sp (letterSpacing −0.3), seleccionada en primary
/// w600, subtítulo tenue a la derecha. Cada acción tiene su press
/// (splash blanco 0.10) y su háptico ligero: nada de menús genéricos
/// de Flutter (PopupMenuButton, AlertDialog) dentro del reproductor.
class MornyeMenuRow extends StatelessWidget {
  const MornyeMenuRow({
    super.key,
    required this.icon,
    required this.label,
    this.subtitle,
    this.selected = false,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = selected ? theme.colorScheme.primary : Colors.white;
    return Material(
      color: Colors.transparent,
      child: PocoyiPressable(
        visualOnly: true,
        pressedScale: 0.99,
        highlightAlpha: 0.04,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          splashColor: Colors.white.withValues(alpha: 0.10),
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          child: SizedBox(
            height: 44,
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 28,
                  child: Center(
                    child: PocoyiIcon(icon, size: 21, color: color),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      height: 21 / 17,
                      letterSpacing: -0.3,
                      color: color,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.55),
                    ),
                  ),
                const SizedBox(width: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [MornyeSheetPageHeader] pegado arriba acompañando el scroll de
/// la subpágina (Ajustes y Editar Inicio): el botón de regresar y
/// el título quedan fijos mientras el contenido pasa por debajo,
/// con fundido de material cuando ya hay contenido debajo. Mismo
/// comportamiento que los botones de playlist/álbum/artista y de
/// las listas de Biblioteca.
class MornyeSheetPageHeaderSliver extends StatelessWidget {
  const MornyeSheetPageHeaderSliver({
    super.key,
    required this.title,
    this.onBack,
    this.topInset = 0,
  });

  final String title;
  final VoidCallback? onBack;

  /// Inset de la barra de estado cuando la página es ruta completa
  /// (Editar Inicio); dentro de una hoja va en 0.
  final double topInset;

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _MornyeSheetPageHeaderDelegate(
        title: title,
        onBack: onBack,
        topInset: topInset,
      ),
    );
  }
}

class _MornyeSheetPageHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _MornyeSheetPageHeaderDelegate({
    required this.title,
    required this.onBack,
    required this.topInset,
  });

  final String title;
  final VoidCallback? onBack;
  final double topInset;

  // 16 + botón 44 + 12 del encabezado, más el inset si aplica.
  double get _extent => topInset + 72;

  @override
  double get minExtent => _extent;

  @override
  double get maxExtent => _extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    // 1.0.8+92: degradado estático cacheado con opacidad animada
    // (composición) y encabezado cacheado: el delegate llama
    // build en cada frame de scroll de la hoja.
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: HeaderFadeGradient(
            visible: overlapsContent,
            topAlpha: 0.94,
            midStop: 0.75,
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: topInset),
          child: _CachedSheetPageHeader(title: title, onBack: onBack),
        ),
      ],
    );
  }

  @override
  bool shouldRebuild(covariant _MornyeSheetPageHeaderDelegate oldDelegate) =>
      oldDelegate.title != title ||
      oldDelegate.onBack != onBack ||
      oldDelegate.topInset != topInset;
}

class _CachedSheetPageHeader extends StatefulWidget {
  const _CachedSheetPageHeader({required this.title, required this.onBack});

  final String title;
  final VoidCallback? onBack;

  @override
  State<_CachedSheetPageHeader> createState() => _CachedSheetPageHeaderState();
}

class _CachedSheetPageHeaderState extends State<_CachedSheetPageHeader> {
  Widget? _header;
  String? _headerTitle;
  VoidCallback? _headerOnBack;

  @override
  Widget build(BuildContext context) {
    if (_header == null ||
        _headerTitle != widget.title ||
        _headerOnBack != widget.onBack) {
      _headerTitle = widget.title;
      _headerOnBack = widget.onBack;
      _header = MornyeSheetPageHeader(
        title: widget.title,
        onBack: widget.onBack,
      );
    }
    return _header!;
  }
}
