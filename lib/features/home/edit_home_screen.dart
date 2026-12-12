import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/mornye_sheet.dart';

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
            SliverToBoxAdapter(
              // 5.10: área segura superior como las demás
              // pantallas. El encabezado de hoja no trae el inset
              // de la barra de estado (en una hoja lo pone la
              // hoja): aquí la página es ruta completa y el
              // contenido quedaba debajo de las notificaciones.
              child: Padding(
                padding: EdgeInsets.only(
                  top: MediaQuery.paddingOf(context).top,
                ),
                child: MornyeSheetPageHeader(title: context.s.editHome),
              ),
            ),
            if (_loading || _layout == null)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else ...<Widget>[
              SliverToBoxAdapter(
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
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverReorderableList(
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
                    return Padding(
                      key: ValueKey<String>(entry.id),
                      padding: EdgeInsets.only(
                        bottom: index == _layout!.length - 1 ? 0 : 8,
                      ),
                      child: Material(
                        color: colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(16),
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
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      _titleFor(context, entry.id),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyLarge
                                          ?.copyWith(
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
                                              color:
                                                  colorScheme.onSurfaceVariant,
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
                                  child: Icon(
                                    Icons.drag_handle,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(
                  child: Material(
                    color: colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(16),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      leading: Icon(
                        Icons.restart_alt,
                        color: colorScheme.error,
                      ),
                      title: Text(
                        context.s.reset,
                        style: TextStyle(color: colorScheme.error),
                      ),
                      // Una acción, no un camino a otra página: sin chevron.
                      onTap: _loading ? null : _reset,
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
