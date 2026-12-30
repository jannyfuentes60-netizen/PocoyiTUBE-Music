import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../core/providers/providers.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/mornye_sheet.dart';
import '../../widgets/pocoyi_icon.dart';

/// Relleno de grupo Material de Mornye 5.6.1: un paso tranquilo
/// sobre la superficie de la página (blanco 5 % en oscuro, velo
/// 8 %/4 % en el resto), sin borde.
Color _groupFill(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  final dark = scheme.brightness == Brightness.dark;
  final quiet = dark && scheme.surface != Colors.black;
  return Color.alphaBlend(
    quiet
        ? Colors.white.withValues(alpha: 0.05)
        : dark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.04),
    scheme.surface,
  );
}

/// Esquinas de una fila conectada Material: radio de tarjeta (20)
/// en los extremos de la corrida y esquinas apretadas (4) entre
/// filas; el hueco de 2 dp sustituye al divisor.
BorderRadius _connectedRadius({required bool first, required bool last}) {
  const outer = Radius.circular(20);
  const inner = Radius.circular(4);
  return BorderRadius.vertical(
    top: first ? outer : inner,
    bottom: last ? outer : inner,
  );
}

/// Icono plano de cada sección en Material, como en Mornye.
IconData _sectionIcon(String id) => switch (id) {
  'topPicks' => Icons.auto_awesome_mosaic_outlined,
  'recentlyPlayed' => Icons.history,
  'quickPlay' => Icons.grid_view,
  'recentlyAdded' => Icons.library_add_outlined,
  'recommended' => Icons.auto_awesome_outlined,
  _ => Icons.view_agenda_outlined,
};

/// Edit Home: orden y visibilidad de las 5 secciones del inicio.
///
/// Diseño de Mornye (`HomeLayoutPage`, mornyeapp/Mornye,
/// `lib/screens/settings/home_layout_page.dart`, clon fresco 2026-12-09):
/// - Cabecera de página dentro de una hoja
///   (`MornyePageSheetHeader`): botón redondo de vidrio + título
///   centrado 17 w600 (el `SliverAppBar.large` era el cuadro del top
///   que Mornye no tiene, fase 3.6).
/// - Pista arriba: padding `fromLTRB(32, 8, 32, 16)`, `bodyMedium`
///   `onSurfaceVariant`.
/// - Lista con padding horizontal 16; cada fila es una tarjeta
///   `surfaceContainer` radio 16, gap 8 entre filas, padding
///   `fromSTEB(16, 10, 4, 10)`, título `bodyLarge` w500 (en
///   `onSurfaceVariant` si la sección está oculta), subtítulo `bodySmall`
///   `onSurfaceVariant` (hasta 3 líneas), Switch y asa de arrastre
///   cuadrada de 48.
/// - Abajo: `SizedBox(height: 16)`, grupo con la fila Restablecer
///   (icono `restart_alt`, título en color error, sin chevron) y
///   `SizedBox(height: 32)`.
///
/// Carga el layout con `host.getHomeLayout()`; cada reorden o Switch se
/// guarda INMEDIATO con `host.setHomeLayout(ids)` (ids en orden, con "-"
/// delante de los ocultos). Al salir se invalida `homeSectionsProvider`
/// para que el inicio se recargue con el layout nuevo.
class EditHomeScreen extends ConsumerStatefulWidget {
  const EditHomeScreen({super.key});

  @override
  ConsumerState<EditHomeScreen> createState() => _EditHomeScreenState();
}

class _EditHomeScreenState extends ConsumerState<EditHomeScreen> {
  static const List<({String id, bool visible})> _factoryLayout =
      <({String id, bool visible})>[
        (id: 'topPicks', visible: true),
        (id: 'recentlyPlayed', visible: true),
        (id: 'quickPlay', visible: true),
        (id: 'recentlyAdded', visible: true),
        (id: 'recommended', visible: true),
      ];

  String _titleFor(BuildContext context, String id) => switch (id) {
    'topPicks' => context.s.topPicks,
    'recentlyPlayed' => context.s.recentlyPlayed,
    'quickPlay' => context.s.quickPlay,
    'recentlyAdded' => context.s.recentlyAdded,
    'recommended' => context.s.recommendedForYou,
    _ => id,
  };

  String? _subtitleFor(BuildContext context, String id) => switch (id) {
    'topPicks' => context.s.mixesSubtitle,
    'recentlyPlayed' => context.s.recentlyPlayedSubtitle,
    'quickPlay' => context.s.quickPicksSubtitle,
    'recentlyAdded' => context.s.recentlyAddedSubtitle,
    'recommended' => context.s.recommendationsSubtitle,
    _ => null,
  };

  List<({String id, bool visible})>? _layout;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final layout = await ref.read(hostChannelProvider).getHomeLayout();
    if (!mounted) return;
    setState(() {
      // Sin host conectado el layout viene vacío: se muestra el de
      // fábrica para que la lista no quede en blanco.
      _layout = layout.isEmpty ? List.of(_factoryLayout) : layout;
      _loading = false;
    });
  }

  List<String> get _ids =>
      _layout!.map((e) => e.visible ? e.id : '-${e.id}').toList();

  Future<void> _save() async {
    await ref.read(hostChannelProvider).setHomeLayout(_ids);
  }

  Future<void> _reset() async {
    setState(() => _layout = List.of(_factoryLayout));
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    // +139 Material moderno (lenguaje Mornye 5.6.1) solo en
    // Material; el vidrio queda tal cual.
    final material = isMaterialExpressive(context);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) ref.invalidate(homeSectionsProvider);
      },
      child: Scaffold(
        body: CustomScrollView(
          slivers: <Widget>[
            // Encabezado (fase 3.6): sin el cuadro del top — Mornye no
            // usa `SliverAppBar.large` en sus páginas: la página
            // dentro de una hoja usa `MornyePageSheetHeader` (botón
            // redondo de vidrio + título centrado 17 w600).
            // Regresar pegado arriba acompañando el scroll, con el
            // inset de la barra de estado (ruta completa).
            if (material) ...<Widget>[
              // Barra Material de Mornye: volver en círculo tonal
              // de 40 (surfaceContainerHighest) sobre objetivo de
              // 48, pegado arriba acompañando el scroll.
              SliverAppBar(
                pinned: true,
                backgroundColor: colorScheme.surface,
                surfaceTintColor: Colors.transparent,
                scrolledUnderElevation: 0,
                leadingWidth: 72,
                leading: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 16),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: 1,
                    heightFactor: 1,
                    child: IconButton.filledTonal(
                      tooltip: context.s.back,
                      icon: const Icon(Icons.arrow_back),
                      style: IconButton.styleFrom(
                        backgroundColor: colorScheme.surfaceContainerHighest,
                        foregroundColor: colorScheme.onSurface,
                        fixedSize: const Size.square(40),
                        minimumSize: const Size.square(48),
                      ),
                      onPressed: () => Navigator.maybePop(context),
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
                  child: Semantics(
                    header: true,
                    child: Text(
                      context.s.editHome,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      // Título de página Material: 34/40, negrita,
                      // tracking cerrado.
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontSize: 34,
                        height: 40 / 34,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                      ),
                    ),
                  ),
                ),
              ),
            ] else
              MornyeSheetPageHeaderSliver(
                title: context.s.editHome,
                topInset: MediaQuery.paddingOf(context).top,
              ),
            if (_loading || _layout == null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: material
                      ? const CircularProgressIndicator()
                      : const CupertinoActivityIndicator(radius: 13),
                ),
              )
            else ...<Widget>[
              SliverToBoxAdapter(
                child: MaterialEntrance(
                  index: 0,
                  id: 'edit-home:hint',
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 8, 32, 16),
                    child: Text(
                      context.s.editHomeHint,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverReorderableList(
                  // Al levantar una fila Material: crece 3 %, redondea
                  // todas sus esquinas a 20, toma un velo presionado
                  // y proyecta sombra; un tick al despegarla.
                  proxyDecorator: material
                      ? (child, index, animation) =>
                            _ReorderLift(animation: animation, child: child)
                      : null,
                  onReorderStart: material
                      ? (_) => HapticFeedback.selectionClick()
                      : null,
                  itemCount: _layout!.length,
                  onReorderItem: (oldIndex, newIndex) async {
                    setState(() {
                      final item = _layout!.removeAt(oldIndex);
                      _layout!.insert(newIndex, item);
                    });
                    await _save();
                  },
                  itemBuilder: (context, index) {
                    final entry = _layout![index];
                    // Una sección oculta se lee como apartada.
                    final onRow = entry.visible
                        ? colorScheme.onSurface
                        : colorScheme.onSurfaceVariant;
                    final row = Material(
                      color: material
                          ? _groupFill(context)
                          : colorScheme.surfaceContainer,
                      borderRadius: material
                          ? _connectedRadius(
                              first: index == 0,
                              last: index == _layout!.length - 1,
                            )
                          : BorderRadius.circular(16),
                      clipBehavior: Clip.antiAlias,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          10,
                          4,
                          10,
                        ),
                        child: Row(
                          children: <Widget>[
                            if (material) ...<Widget>[
                              // Glifo plano, sin baldosa: el switch
                              // ya dice el estado.
                              Icon(
                                _sectionIcon(entry.id),
                                size: 24,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 16),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    _titleFor(context, entry.id),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      color: onRow,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  if (_subtitleFor(context, entry.id) != null)
                                    Text(
                                      _subtitleFor(context, entry.id)!,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Ios27Switch(
                              value: entry.visible,
                              onChanged: (value) async {
                                setState(() {
                                  _layout![index] = (
                                    id: entry.id,
                                    visible: value,
                                  );
                                });
                                await _save();
                              },
                            ),
                            ReorderableDragStartListener(
                              index: index,
                              child: SizedBox.square(
                                dimension: 48,
                                child: PocoyiIcon(
                                  Icons.drag_handle,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                    return Padding(
                      key: ValueKey<String>(entry.id),
                      // Hueco conectado Material: 2 entre filas y 8
                      // tras la última; en vidrio, 8 entre tarjetas.
                      padding: EdgeInsets.only(
                        bottom: material
                            ? (index == _layout!.length - 1 ? 8 : 2)
                            : (index == _layout!.length - 1 ? 0 : 8),
                      ),
                      child: MaterialEntrance(
                        index: index + 1,
                        id: 'edit-home:${entry.id}',
                        // En Material una pulsación larga en cualquier
                        // parte de la fila también la arrastra.
                        child: material
                            ? ReorderableDelayedDragStartListener(
                                index: index,
                                child: row,
                              )
                            : row,
                      ),
                    );
                  },
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(
                  child: MaterialEntrance(
                    index: 6,
                    id: 'edit-home:reset',
                    child: Material(
                      color: material
                          ? _groupFill(context)
                          : colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(material ? 20 : 16),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        contentPadding: material
                            ? const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 4,
                              )
                            : null,
                        leading: PocoyiIcon(
                          Icons.restart_alt,
                          color: colorScheme.error,
                        ),
                        title: Text(
                          context.s.reset,
                          style: material
                              ? theme.textTheme.bodyLarge?.copyWith(
                                  color: colorScheme.error,
                                )
                              : TextStyle(color: colorScheme.error),
                        ),
                        // Una acción, no un camino a otra página: sin chevron.
                        onTap: _loading ? null : _reset,
                      ),
                    ),
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          ],
        ),
      ),
    );
  }
}

/// La fila que se arrastra en Material, levantada de la lista:
/// crece 3 %, redondea todas sus esquinas como fila propia (20),
/// toma el velo presionado y proyecta sombra; al soltarla se
/// asienta de vuelta en su hueco.
class _ReorderLift extends StatelessWidget {
  const _ReorderLift({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final landed = _connectedRadius(first: false, last: false);
    final lifted = _connectedRadius(first: true, last: true);
    final fill = _groupFill(context);
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final value = animation.value;
        final t = still
            ? (value > 0 ? 1.0 : 0.0)
            : Curves.easeOutBack.transform(value.clamp(0.0, 1.0));
        final shown = t.clamp(0.0, 1.0);
        // Al cuadrado: la fila que aterriza no deja línea en la lista.
        final card = shown * shown;
        return Transform.scale(
          scale: 1 + 0.03 * t,
          filterQuality: t != 0 ? FilterQuality.low : null,
          child: PhysicalModel(
            elevation: 6 * card,
            color: fill.withValues(alpha: fill.a * card),
            shadowColor: theme.shadowColor.withValues(
              alpha: theme.shadowColor.a * card,
            ),
            borderRadius: BorderRadius.lerp(landed, lifted, shown),
            clipBehavior: shown > 0 ? Clip.antiAlias : Clip.none,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurface.withValues(
                  alpha: 0.1 * card,
                ),
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
