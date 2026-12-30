import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/media.dart';
import '../../core/providers/providers.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/desktop_platform.dart';
import '../../core/models/navigation_args.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../core/theme/mornye_tokens.dart';
import '../../widgets/collection_chrome.dart';
import '../../widgets/cover_hero.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/list_filter.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/mornye_menu.dart';
import '../../widgets/profile_glass_button.dart';
import '../../widgets/song_actions.dart';
import '../../widgets/song_row.dart';
import '../../widgets/pocoyi_pressable.dart';
import '../../widgets/pocoyi_icon.dart';
import '../../core/stats/wrapped_stats.dart';
import '../wrapped/wrapped_screen.dart';

/// Biblioteca (raíz de la pestaña, ruta `/library`): filas de
/// sección reales + "Agregados recientemente". La lista de
/// descargas vive en [DownloadsPage] (ruta `/downloads`, misma
/// rama del shell) y el detalle de rola en `/library-song`.
///
/// Diseño Mornye + captura del usuario (5.5):
/// - Título grande de pestaña y filas de sección de 51 con icono
///   26, etiqueta 17, chevron y divisor fino; la fila Descargas
///   lleva la insignia rosa con las descargas activas. Solo
///   entradas reales: Listas, Artistas, Álbumes, Canciones,
///   Descargas, Favoritos y Lista de deseos.
/// - "Agregados recientemente": cuadrícula de 2 columnas de
///   portadas grandes con título (E si explícita) y artista; tocar
///   abre el detalle de la rola con transición compartida de la
///   portada.
///
/// Fluidez: la pantalla observa `downloadsProvider` con `select` a
/// valores estables (estado de vista y conteo de activas); los
/// ticks de progreso no reconstruyen los slivers. La cuadrícula se
/// suscribe por su cuenta y solo hace `setState` cuando cambia el
/// conjunto de completadas.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // +139 Material moderno (lenguaje Mornye 5.6.1) solo en
    // Material; el vidrio queda tal cual.
    final material = isMaterialExpressive(context);
    final theme = Theme.of(context);
    // Solo el estado de la vista (loading/error/empty/data): un tick
    // de progreso no cambia este String, así que no reconstruye nada.
    final viewState = ref.watch(
      downloadsProvider.select((async) {
        // 5.0: si ya hay datos, la lista se queda en el sitio aunque
        // haya un refresco en curso: nunca volver al spinner (ese era
        // el "parece que se reinicia" de Biblioteca). El spinner y el
        // error solo salen cuando todavía no hay lista que mostrar.
        final items = async.value;
        if (items != null) return items.isEmpty ? 'empty' : 'data';
        return async.hasError ? 'error' : 'loading';
      }),
    );
    final activeCount = ref.watch(
      downloadsProvider.select(
        (async) =>
            async.value
                ?.where(
                  (d) => d.status == 'DOWNLOADING' || d.status == 'QUEUED',
                )
                .length ??
            0,
      ),
    );
    // 1.0.3: sin scrollCacheExtent inventado, como Mornye (default
    // del viewport); el 600 construía celdas de más en cada fling.
    return Stack(
      children: <Widget>[
        CustomScrollView(
          slivers: <Widget>[
            // Encabezado (fase 3.6): como el de Inicio (3.5) — el
            // `SliverAppBar.large` es el cuadro del top que Mornye NO
            // tiene: su raíz de pestaña (`AppSliverHeader.tabRoot`) es
            // compacta, título 28 en negrita con 6 de aire bajo la barra
            // de estado y 16 debajo.
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(
                  top: MediaQuery.paddingOf(context).top + (material ? 12 : 6),
                  bottom: 16,
                  // Mornye Material: título en el margen de contenido 24.
                  left: material ? 24 : 20,
                  // Hueco para la personita pegada arriba a la derecha.
                  right: isDesktopPlatform ? 12 : 76,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    context.s.library,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    // Título de página Material de Mornye: 34/40,
                    // negrita y tracking cerrado.
                    style: material
                        ? theme.textTheme.displaySmall?.copyWith(
                            fontSize: 34,
                            height: 40 / 34,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.8,
                          )
                        : PocoyiDesign.tabTitle.copyWith(
                            color: theme.colorScheme.onSurface,
                          ),
                  ),
                ),
              ),
            ),
            const SliverToBoxAdapter(
              child: MaterialEntrance(
                index: 0,
                id: 'library:wrapped',
                child: _WrappedLibraryShelf(),
              ),
            ),
            SliverToBoxAdapter(
              child: _LibraryOverviewRows(activeDownloads: activeCount),
            ),
            switch (viewState) {
              'loading' => SliverToBoxAdapter(
                child: SizedBox(
                  height: 240,
                  child: Center(
                    child: material
                        ? const CircularProgressIndicator()
                        : const CupertinoActivityIndicator(radius: 13),
                  ),
                ),
              ),
              'error' => SliverToBoxAdapter(
                child: SizedBox(
                  height: 240,
                  child: Center(child: Text(context.s.downloadsLoadFailed)),
                ),
              ),
              'empty' => const SliverToBoxAdapter(
                child: SizedBox(height: 320, child: _EmptyDownloads()),
              ),
              _ => _RecentlyAddedSection(key: const ValueKey('recently-added')),
            },
            // 4.2: la deslizada se extiende hasta abajo DENTRO del scroll
            // (el despeje de la pastilla/barra vive aquí, no en un padding
            // exterior que recorte la pantalla): la última descarga puede
            // subir por encima de la pastilla. Solo con datos: en
            // vacío/cargando/error el `SliverFillRemaining` ya llena la
            // pantalla y un despeje extra sería hueco negro.
            // Despeje siempre, también en vacío/cargando/error.
            const SliverToBoxAdapter(child: BottomClearanceSpace()),
          ],
        ),
        // Personita/foto pegada arriba: acompaña el scroll de Biblioteca.
        const PinnedProfileButton(),
      ],
    );
  }
}

class _EmptyDownloads extends StatelessWidget {
  const _EmptyDownloads();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (isMaterialExpressive(context)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.download_outlined,
                    size: 28,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  context.s.noDownloadsYet,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  context.s.noDownloadsHint,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            PocoyiIcon(
              CupertinoIcons.arrow_down_circle,
              size: 52,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              context.s.noDownloadsYet,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              context.s.noDownloadsHint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontSize: 17,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Filas de sección reales de Biblioteca. Todas abren su página;
/// Descargas abre `/downloads` dentro de la misma rama.
///
/// 5.6: al abrir Biblioteca las entradas entran deslizándose de
/// derecha a izquierda con un stagger suave (cada fila arranca un
/// poco después de la anterior, fade + desplazamiento corto con
/// easeOutCubic). La pestaña vive en un IndexedStack: el ticker se
/// pausa mientras Biblioteca no se ve, así que la animación corre
/// al entrar y se repite al volver a la pestaña. Con "reducir
/// animaciones" las filas salen directas, sin desplazamiento.
class _LibraryOverviewRows extends ConsumerStatefulWidget {
  const _LibraryOverviewRows({required this.activeDownloads});

  final int activeDownloads;

  @override
  ConsumerState<_LibraryOverviewRows> createState() =>
      _LibraryOverviewRowsState();
}

class _LibraryOverviewRowsState extends ConsumerState<_LibraryOverviewRows>
    with SingleTickerProviderStateMixin {
  late final AnimationController _enter;
  bool _wasVisible = false;
  bool _entered = false;

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // TickerMode apagado = otra pestaña visible (IndexedStack).
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_wasVisible && !_entered) {
      _entered = true;
      if (MediaQuery.disableAnimationsOf(context)) {
        _enter.value = 1;
      } else {
        _enter.forward(from: 0);
      }
    }
    _wasVisible = visible;
  }

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  /// Fila [index] de [count] con su tramo del stagger: entra de
  /// derecha a izquierda (desplazamiento corto, no desde fuera de
  /// pantalla) desvaneciéndose, sin tirones (solo transform+opacity
  /// sobre una fila ya construida).
  Widget _staggered(int index, int count, Widget child) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final start = count <= 1 ? 0.0 : (index / count) * 0.45;
    final animation = CurvedAnimation(
      parent: _enter,
      curve: Interval(start, start + 0.55, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.value;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(36 * (1 - t), 0),
            child: child,
          ),
        );
      },
    );
  }

  List<
    ({
      IconData icon,
      IconData materialIcon,
      String label,
      String? route,
      int badge,
    })
  >
  _rows(BuildContext context, UserLibraryState library) =>
      <
        ({
          IconData icon,
          IconData materialIcon,
          String label,
          String? route,
          int badge,
        })
      >[
        (
          icon: CupertinoIcons.music_note_list,
          materialIcon: Icons.queue_music,
          label: context.s.playlists,
          route: '/playlists',
          badge: library.playlists.length,
        ),
        (
          icon: CupertinoIcons.mic,
          materialIcon: Icons.mic_none,
          label: context.s.artists,
          route: '/library-artists',
          badge: 0,
        ),
        (
          icon: CupertinoIcons.square_stack,
          materialIcon: Icons.album_outlined,
          label: context.s.albums,
          route: '/library-albums',
          badge: 0,
        ),
        (
          icon: CupertinoIcons.music_note,
          materialIcon: Icons.music_note_outlined,
          label: context.s.songs,
          route: '/library-songs',
          badge: 0,
        ),
      ];
  @override
  Widget build(BuildContext context) {
    final library = ref.watch(userLibraryProvider);
    final rows = <Widget>[
      for (final row in _rows(context, library))
        _LibrarySectionRow(
          icon: row.icon,
          materialIcon: row.materialIcon,
          label: row.label,
          badge: row.badge,
          onOpen: () {
            HapticFeedback.selectionClick();
            final route = row.route;
            if (route != null) context.push(route);
          },
        ),
      _LibrarySectionRow(
        icon: CupertinoIcons.arrow_down_circle,
        materialIcon: Icons.downloading_outlined,
        label: context.s.downloads,
        badge: widget.activeDownloads,
        onOpen: () {
          HapticFeedback.selectionClick();
          context.push('/downloads');
        },
      ),
      _LibrarySectionRow(
        icon: CupertinoIcons.star,
        materialIcon: Icons.star_border,
        label: context.s.favorites,
        badge: library.favorites.length,
        onOpen: () => context.push('/favorites'),
      ),
      _LibrarySectionRow(
        icon: CupertinoIcons.heart,
        materialIcon: Icons.favorite_border,
        label: context.s.wishlist,
        badge: library.wishlist.length,
        onOpen: () => context.push('/wishlist'),
      ),
    ];
    if (isMaterialExpressive(context)) {
      // Biblioteca Material de Mornye: filas planas sobre la
      // superficie, margen 20, sin cajas; la calma es el diseño.
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          children: <Widget>[
            for (var i = 0; i < rows.length; i++)
              MaterialEntrance(
                index: i + 1,
                id: 'library:section:$i',
                child: rows[i],
              ),
          ],
        ),
      );
    }
    return Padding(
      // Padding exterior 8: 8 + padding interno 12 = margen 20 (Mornye).
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        children: <Widget>[
          for (var i = 0; i < rows.length; i++)
            _staggered(i, rows.length, rows[i]),
        ],
      ),
    );
  }
}

/// Una fila de sección de Mornye: altura 51, icono 26, gap 13,
/// etiqueta 17, chevron 18 `onSurfaceVariant` 0.6, padding 12.
class _LibrarySectionRow extends StatelessWidget {
  const _LibrarySectionRow({
    required this.icon,
    required this.materialIcon,
    required this.label,
    required this.onOpen,
    this.badge = 0,
  });

  final IconData icon;
  final IconData materialIcon;
  final String label;
  final VoidCallback onOpen;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (isMaterialExpressive(context)) {
      // Fila de categoría Material de Mornye: icono primario 28,
      // título 22, chevron tenue y divisor con sangría 48.
      return Material(
        type: MaterialType.transparency,
        child: PocoyiPressable(
          visualOnly: true,
          pressedScale: 0.985,
          highlightAlpha: 0.04,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: onOpen,
            borderRadius: BorderRadius.circular(16),
            splashColor: scheme.primary.withValues(alpha: 0.12),
            highlightColor: Colors.transparent,
            child: Stack(
              children: <Widget>[
                Positioned(
                  left: 48,
                  right: 0,
                  bottom: 0,
                  child: Divider(
                    height: 1,
                    thickness: 1,
                    color: scheme.outlineVariant,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: <Widget>[
                      Icon(materialIcon, size: 28, color: scheme.primary),
                      const SizedBox(width: 20),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 22),
                        ),
                      ),
                      if (badge > 0) ...<Widget>[
                        Badge(label: Text('$badge')),
                        const SizedBox(width: 12),
                      ],
                      Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Material(
      color: Colors.transparent,
      child: PocoyiPressable(
        visualOnly: true,
        pressedScale: 0.99,
        highlightAlpha: 0.04,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onOpen,
          child: Container(
            height: 51,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.10),
                  width: 0.5,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: <Widget>[
                  PocoyiIcon(
                    icon,
                    size: 26,
                    color: theme.colorScheme.onSurface,
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 17),
                    ),
                  ),
                  if (badge > 0) ...<Widget>[
                    Container(
                      constraints: const BoxConstraints(
                        minWidth: 20,
                        minHeight: 20,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: const BoxDecoration(
                        color: PocoyiDesign.badgeBackground,
                        borderRadius: BorderRadius.all(Radius.circular(10)),
                      ),
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: Text(
                          '$badge',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: PocoyiDesign.badgeForeground,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  PocoyiIcon(
                    CupertinoIcons.chevron_right,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.6,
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

/// "Agregados recientemente": cuadrícula de 2 columnas con las
/// descargas COMPLETED reales del host (Mornye `_buildAlbumGrid`:
/// ~160 pt, gap 20, mainAxisSpacing 16; título 2 líneas + artista
/// debajo de la portada).
///
/// Rebuild acotado: se suscribe por su cuenta al EventChannel de
/// descargas y solo hace `setState` cuando cambia el conjunto de
/// completadas (sus ids). Un tick de progreso de una descarga activa
/// no toca esta cuadrícula. Sin completadas, la sección no ocupa
/// nada.
class _RecentlyAddedSection extends ConsumerStatefulWidget {
  const _RecentlyAddedSection({super.key});

  @override
  ConsumerState<_RecentlyAddedSection> createState() =>
      _RecentlyAddedSectionState();
}

class _RecentlyAddedSectionState extends ConsumerState<_RecentlyAddedSection> {
  List<DownloadEntity> _completed = const <DownloadEntity>[];
  String _signature = '';

  @override
  void initState() {
    super.initState();
    // 4.2: NO suscribirse al EventChannel directo (cada
    // `receiveBroadcastStream()` pisaba el handler de los demás y la
    // UI dejaba de actualizarse en vivo). La única suscripción vive
    // en `downloadsProvider`: aquí se siembra con su valor actual y
    // se escucha con `ref.listenManual` (se cierra solo al desmontar).
    // 5.1 CAUSA RAÍZ: aquí y en las otras dos secciones se usaba
    // `ref.listen` dentro de `initState`. Riverpod solo permite
    // `ref.listen` en `build`: la suscripción creada en `initState`
    // queda en la lista de listeners del elemento y el primer
    // `build` la CIERRA (ConsumerElement.build cierra `_listeners`
    // antes de construir; verificado en flutter_riverpod 3.5.0,
    // consumer.dart). En release el assert no salta, así que la
    // sección solo se sembraba en initState y nunca recibía los
    // cambios: descargar/borrar solo se veía al reiniciar. La API
    // para initState es `ref.listenManual`.
    _onDownloads(ref.read(downloadsProvider).value ?? const <DownloadEntity>[]);
    ref.listenManual(downloadsProvider, (_, next) {
      _onDownloads(next.value ?? const <DownloadEntity>[]);
    });
    // 5.0: sin bump() al montar. Antes cada sección hacía bump() en
    // initState y eso recreaba el provider (loading -> desmonte ->
    // remonte -> bump...): el parpadeo/reinicio de Biblioteca. El
    // provider ya trae la lista en vivo (siembra + stream replay=1).
  }

  void _onDownloads(List<DownloadEntity> items) {
    final completed = items
        .where((d) => d.status == 'COMPLETED')
        .toList(growable: false);
    final signature = completed
        .map((d) => '${d.id}:${d.explicit}:${d.title}')
        .join(',');
    if (signature == _signature) return;
    _signature = signature;
    if (!mounted) return;
    setState(() => _completed = completed);
  }

  void _openDetail(DownloadEntity item, int index) {
    // Tocar una rola agregada abre su detalle (captura LOBA), con la
    // portada volando desde la cuadrícula. Reproducir vive dentro
    // del detalle (botón Reproducir / aleatorio / fila numerada).
    final heroTag = coverHeroTag('library-recent:$index', item.toMediaItem());
    context.push(
      '/library-song',
      extra: LibrarySongArgs(
        downloadId: item.id,
        heroTag: heroTag,
        heroFromRadius: isMaterialExpressive(context)
            ? 16
            : PocoyiDesign.coverRadius,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_completed.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final theme = Theme.of(context);
    final material = isMaterialExpressive(context);
    final width = MediaQuery.sizeOf(context).width;
    // Teléfono: 2 columnas (Mornye). PC: columnas según el ancho
    // del contenido (la lateral ya restó lo suyo), portada cuadrada
    // + título (2 líneas) + artista.
    final columns = isDesktopPlatform
        ? ((width - 280) / 230).floor().clamp(3, 6)
        : 2;
    // Cuadrícula Material de Mornye: margen 16, hueco 12 y pie de
    // dos líneas tranquilas (bodyMedium + bodySmall, 8 sobre el
    // título). En vidrio, las medidas de siempre.
    final tileWidth = material
        ? (width - 32 - 12 * (columns - 1)) / columns
        : (width - 40 - 20 * (columns - 1)) / columns;
    final aspectRatio = material
        ? tileWidth / (tileWidth + 48)
        : tileWidth / (tileWidth + 64);
    // 5.0 fluidez: SliverGrid perezoso en vez de GridView shrinkWrap
    // dentro de la deslizada. El shrinkWrap construía TODAS las
    // celdas de completadas de golpe (con cientos de descargas, un
    // tirón al entrar a Biblioteca y memoria de más en gama baja);
    // el sliver solo construye las visibles (+ cacheExtent).
    return SliverMainAxisGroup(
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: MaterialEntrance(
            index: 2,
            id: 'library:recent-header',
            child: Padding(
              // Encabezado plano Material: titleLarge en el margen
              // de contenido (24), 32 arriba y 12 abajo.
              padding: EdgeInsets.fromLTRB(
                material ? 24 : 20,
                material ? 32 : 16,
                20,
                12,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  context.s.addedRecently,
                  style: material
                      ? theme.textTheme.titleLarge
                      : PocoyiDesign.sectionTitle.copyWith(
                          color: theme.colorScheme.onSurface,
                        ),
                ),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: material ? 16 : 20),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: material ? 12 : 20,
              mainAxisSpacing: material ? 20 : 16,
              childAspectRatio: aspectRatio,
            ),
            addAutomaticKeepAlives: false,
            itemCount: _completed.length,
            itemBuilder: (context, index) {
              final item = _completed[index];
              return _RecentlyAddedTile(
                key: ValueKey('recent-${item.id}'),
                item: item,
                tileWidth: tileWidth,
                heroTag: coverHeroTag(
                  'library-recent:$index',
                  item.toMediaItem(),
                ),
                onTap: () => _openDetail(item, index),
              );
            },
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 8)),
      ],
    );
  }
}

/// Una celda de "Agregados recientemente": portada con radio 12,
/// título 16 w600 (2 líneas) y artista 14 tenue.
class _RecentlyAddedTile extends StatelessWidget {
  const _RecentlyAddedTile({
    super.key,
    required this.item,
    required this.onTap,
    required this.heroTag,
    required this.tileWidth,
  });

  final DownloadEntity item;

  /// Ancho de la celda: fija el decode exacto de la portada (1.0.3).
  final double tileWidth;
  final VoidCallback onTap;
  final String heroTag;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final material = isMaterialExpressive(context);
    // Portada de cuadrícula Material de Mornye: radio 16.
    final coverRadius = material ? 16.0 : PocoyiDesign.coverRadius;
    return Material(
      color: Colors.transparent,
      child: PocoyiPressable(
        visualOnly: true,
        pressedScale: material ? 0.97 : 0.99,
        highlightAlpha: 0.04,
        borderRadius: BorderRadius.circular(material ? 16 : 14),
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          borderRadius: BorderRadius.circular(material ? 16 : 14),
          splashColor: material
              ? theme.colorScheme.primary.withValues(alpha: 0.12)
              : null,
          highlightColor: material ? Colors.transparent : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    // Sin boundary de portada: la celda ya va en el del
                    // delegate del grid (1.0.3). Decode exacto al ancho
                    // de la celda, como Mornye.
                    CoverHero(
                      tag: heroTag,
                      radius: coverRadius,
                      otherRadius: PocoyiDesign.detailCoverRadius,
                      imageUrl: item.thumbnailUrl,
                      child: CoverImage(
                        url: item.thumbnailUrl,
                        decodeLogicalSize: tileWidth,
                        borderRadius: BorderRadius.circular(coverRadius),
                      ),
                    ),
                    Positioned(
                      top: 6,
                      right: 6,
                      child: SongMenuButton(
                        item: item.toMediaItem(),
                        glass: true,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              ExplicitTitle(
                title: item.title,
                explicit: item.explicit,
                maxLines: material ? 1 : 2,
                style: material
                    ? theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      )
                    : const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w500,
                      ),
              ),
              Text(
                item.channel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: material
                    ? theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      )
                    : TextStyle(
                        fontSize: 14.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ventana aparte de Descargas (5.5, captura del usuario):
/// atrás liquid glass, título grande, "Descargando (n)" con
/// progreso en vivo y botón detener, fallidas con motivo real y
/// reintento, y completadas. Sin pausa falsa: el motor no soporta
/// pausar/reanudar de verdad, solo cancelar y reintentar.
class DownloadsPage extends ConsumerStatefulWidget {
  const DownloadsPage({super.key});

  @override
  ConsumerState<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends ConsumerState<DownloadsPage>
    with ListFilterMixin<DownloadsPage> {
  List<DownloadEntity> _items = const <DownloadEntity>[];
  String _signature = '';
  bool _loading = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _onDownloads(ref.read(downloadsProvider));
    ref.listenManual(downloadsProvider, (_, next) => _onDownloads(next));
  }

  void _onDownloads(AsyncValue<List<DownloadEntity>> async) {
    final items = async.value;
    if (items == null) {
      if (!mounted) return;
      setState(() {
        _loading = !async.hasError;
        _error = async.hasError;
      });
      return;
    }
    // La estructura solo cambia con ids/estados; el porcentaje lo
    // actualiza cada fila por su cuenta (rebuild acotado).
    final signature = items.map((d) => '${d.id}:${d.status}').join(',');
    if (signature == _signature && !_loading && !_error) return;
    _signature = signature;
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
      _error = false;
    });
  }

  bool _matches(DownloadEntity download) =>
      !filtering ||
      mediaMatchesFilter(download.toMediaItem(), filterQuery) ||
      foldFilterText(download.albumTitle ?? '')
          .contains(foldFilterText(filterQuery));

  @override
  Widget build(BuildContext context) {
    final visibleItems = _items.where(_matches).toList();
    final active = visibleItems
        .where((d) => d.status == 'DOWNLOADING' || d.status == 'QUEUED')
        .toList();
    final failed = visibleItems
        .where(
          (d) =>
              d.status == 'FAILED' ||
              d.status == 'ERROR' ||
              d.status == 'CANCELLED',
        )
        .toList();
    final completed = visibleItems
        .where((d) => d.status == 'COMPLETED')
        .toList();
    return CustomScrollView(
      slivers: <Widget>[
        // Regresar pegado arriba acompañando el scroll, igual que
        // las demás pantallas de detalle/lista.
        DetailTopBarSliver(
          title: context.s.downloads,
          onBack: () =>
              context.canPop() ? context.pop() : context.go('/library'),
          onFilter: toggleListFilter,
          filterActive: filterOpen,
        ),
        if (listFilterSliver() != null) listFilterSliver()!,
        if (_loading)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: CupertinoActivityIndicator(radius: 13)),
          )
        else if (_error)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: Text(context.s.downloadsLoadFailed)),
          )
        else if (_items.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: _EmptyDownloads(),
          )
        else if (filtering && visibleItems.isEmpty)
          SliverToBoxAdapter(
            child: ListFilterEmpty(
              query: filterQuery,
              onClear: clearListFilter,
            ),
          )
        else ...<Widget>[
          if (active.isNotEmpty) ...<Widget>[
            _DownloadsSectionHeader(
              title: context.s.downloadingCount(active.length),
              active: true,
            ),
            _downloadRows(active),
          ],
          if (failed.isNotEmpty) ...<Widget>[
            _DownloadsSectionHeader(title: context.s.failed),
            _downloadRows(failed),
          ],
          if (completed.isNotEmpty) ...<Widget>[
            _DownloadsSectionHeader(title: context.s.completed),
            _downloadRows(completed),
          ],
          const SliverToBoxAdapter(child: BottomClearanceSpace()),
        ],
      ],
    );
  }

  SliverList _downloadRows(List<DownloadEntity> items) {
    return SliverList.builder(
      addAutomaticKeepAlives: false,
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return _DownloadRow(key: ValueKey('download-${item.id}'), item: item);
      },
    );
  }
}

class _DownloadsSectionHeader extends StatelessWidget {
  const _DownloadsSectionHeader({required this.title, this.active = false});

  final String title;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final red = dark ? const Color(0xFFFF453A) : const Color(0xFFFF3B30);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
        child: Row(
          children: <Widget>[
            if (active) ...<Widget>[
              PocoyiIcon(CupertinoIcons.arrow_down_circle, size: 18, color: red),
              const SizedBox(width: 8),
            ],
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                color: active
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Una descarga: portada 48 radio 8, título 16, subtítulo 14
/// `onSurfaceVariant`, alineada al margen de página 20 (Mornye
/// `_buildAlbumTile`, mornye_library_screen.dart:1769).
///
/// Video: la descarga activa lleva el anillo de progreso SOBRE la
/// portada (con el porcentaje dentro) y un botón rojo de parar a la
/// derecha; la completada lleva el botón "•••". El subtítulo activo
/// es "Se están recuperando los metad…" con 0% y "Descargando… N%"
/// con progreso (los MB del video no se pueden mostrar: el modelo
/// Dart no trae bytes).
///
/// Rebuild acotado por fila: se suscribe por su cuenta al
/// EventChannel y solo hace `setState` cuando cambia SU descarga
/// (progreso, estado o título). El resto de la lista no se entera.
///
/// Long-press o el botón "•••" abre su menú contextual de vidrio
/// (Reproducir / Cancelar descarga / Ver error / Borrar /
/// Reintentar, estos dos últimos desde la fase 4.0).
class _DownloadRow extends ConsumerStatefulWidget {
  const _DownloadRow({super.key, required this.item});

  final DownloadEntity item;

  @override
  ConsumerState<_DownloadRow> createState() => _DownloadRowState();
}

class _DownloadRowState extends ConsumerState<_DownloadRow> {
  late DownloadEntity _item;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    // 4.2: del provider, no del canal directo (ver
    // `_RecentlyAddedSectionState`): el progreso y el estado de ESTA
    // descarga se actualizan en vivo, y al borrarla la fila
    // desaparece porque la lista ya no la trae.
    final current = ref.read(downloadByIdProvider(_item.id));
    if (current != null) _item = current;
    // 1.0.8+92: solo SU descarga (downloadByIdProvider), no la
    // lista entera con where por fila en cada tick de progreso.
    ref.listenManual(downloadByIdProvider(_item.id), (_, next) {
      if (next != null) _onDownload(next);
    });
  }

  @override
  void didUpdateWidget(covariant _DownloadRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // La lista le pasa un ítem nuevo cuando cambia su firma: si trae
    // datos más recientes que los de la suscripción propia, se adoptan.
    if (widget.item.id != _item.id ||
        widget.item.status != _item.status ||
        widget.item.progress != _item.progress) {
      _item = widget.item;
    }
  }

  void _onDownload(DownloadEntity next) {
    if (next.progress == _item.progress &&
        next.status == _item.status &&
        next.title == _item.title &&
        next.explicit == _item.explicit &&
        next.videoId == _item.videoId &&
        next.filePath == _item.filePath &&
        next.errorMessage == _item.errorMessage) {
      return;
    }
    if (!mounted) return;
    setState(() => _item = next);
  }

  bool get _active => _item.status == 'DOWNLOADING' || _item.status == 'QUEUED';

  bool get _playable =>
      _item.status == 'COMPLETED' &&
      ((_item.fileUri?.isNotEmpty ?? false) ||
          (_item.filePath?.isNotEmpty ?? false));

  void _openDetail() {
    final heroTag = coverHeroTag(
      'downloads-page:${_item.id}',
      _item.toMediaItem(),
    );
    context.push(
      '/library-song',
      extra: LibrarySongArgs(
        downloadId: _item.id,
        heroTag: heroTag,
        heroFromRadius: 8,
      ),
    );
  }

  void _play() {
    // Fase 3: una descarga completada suena como archivo
    // local (pastilla de formato con datos reales).
    ref
        .read(hostChannelProvider)
        .playStream(
          MediaItem(
            id: 'local:${_item.id}',
            title: _item.title,
            channel: _item.channel,
            thumbnailUrl: _item.thumbnailUrl,
            webpageUrl: _item.fileUri ?? _item.filePath,
            isLocal: true,
            explicit: _item.explicit,
            artistBrowseId: _item.artistBrowseId,
            albumBrowseId: _item.albumBrowseId,
            albumTitle: _item.albumTitle,
          ),
        );
  }

  Future<void> _stop() async {
    await ref.read(hostChannelProvider).cancelDownload(_item.id);
    // 4.4: re-leer Room para que la fila pase a cancelada en vivo y en el sitio:
    // antes solo dependía del EventChannel y si este estaba atascado
    // la fila se quedaba como "Descargando" hasta reiniciar.
    ref.read(downloadsRefreshProvider.notifier).bump();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.s.downloadCancelled)));
  }

  Future<void> _delete() async {
    await ref.read(hostChannelProvider).deleteDownload(_item.id);
    // 4.4: re-leer Room para que la fila desaparezca en vivo y en el sitio: antes
    // solo dependía del EventChannel y si este estaba atascado la fila
    // borrada se quedaba visible hasta reiniciar.
    ref.read(downloadsRefreshProvider.notifier).bump();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.s.downloadDeleted)));
  }

  Future<void> _retry() async {
    final newId = await ref.read(hostChannelProvider).retryDownload(_item.id);
    if (newId != null) {
      // 4.4: la descarga reintentada aparece en vivo con su fila nueva.
      ref.read(downloadsRefreshProvider.notifier).bump();
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          newId != null
              ? context.s.downloadRetried
              : context.s.downloadRetryFailed,
        ),
      ),
    );
  }

  Future<void> _showMenu(Offset anchor) async {
    // Completada = fila de canción: menú exacto de tres puntos,
    // con Borrar al final (5.5).
    if (_item.status == 'COMPLETED') {
      await showSongContextMenu(
        context,
        ref,
        _item.toMediaItem(),
        anchor: anchor,
        extraActions: <SongMenuExtraAction>[
          SongMenuExtraAction(
            icon: CupertinoIcons.trash,
            label: context.s.delete,
            destructive: true,
            onPressed: _delete,
          ),
        ],
      );
      return;
    }
    final failed = _item.status == 'FAILED' || _item.status == 'ERROR';
    await showMornyeContextMenu<void>(
      context,
      anchor: anchor,
      groups: <List<MornyeMenuAction>>[
        if (_playable)
          <MornyeMenuAction>[
            MornyeMenuAction(
              icon: CupertinoIcons.play_fill,
              label: context.s.play,
              onPressed: _play,
            ),
          ],
        if (_active)
          <MornyeMenuAction>[
            MornyeMenuAction(
              icon: CupertinoIcons.xmark_circle,
              label: context.s.cancelDownload,
              destructive: true,
              onPressed: _stop,
            ),
          ],
        if (failed)
          <MornyeMenuAction>[
            MornyeMenuAction(
              icon: CupertinoIcons.exclamationmark_triangle,
              label: context.s.viewError,
              subtitle: _item.errorMessage ?? context.s.downloadFailed,
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      _item.errorMessage ?? context.s.downloadFailed,
                    ),
                  ),
                );
              },
            ),
          ],
        if (failed || _item.status == 'CANCELLED')
          <MornyeMenuAction>[
            MornyeMenuAction(
              icon: CupertinoIcons.arrow_clockwise,
              label: context.s.retry,
              onPressed: _retry,
            ),
          ],
        if (_item.status == 'COMPLETED' ||
            failed ||
            _item.status == 'CANCELLED')
          <MornyeMenuAction>[
            MornyeMenuAction(
              icon: CupertinoIcons.trash,
              label: context.s.delete,
              destructive: true,
              onPressed: _delete,
            ),
          ],
      ],
    );
  }

  String? _statusLine(BuildContext context) {
    if (_item.status == 'DOWNLOADING') {
      if (_item.progress <= 0) return context.s.startingDownload;
      return context.s.downloadingPercent(_item.progress);
    }
    if (_item.status == 'QUEUED') return context.s.queued;
    if (_item.status == 'FAILED' || _item.status == 'ERROR') {
      return _item.errorMessage ?? context.s.downloadFailed;
    }
    if (_item.status == 'CANCELLED') return context.s.cancelled;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final red = dark ? const Color(0xFFFF453A) : const Color(0xFFFF3B30);
    return GestureDetector(
      onLongPressStart: (details) =>
          unawaited(_showMenu(details.globalPosition)),
      child: Material(
        color: Colors.transparent,
        child: PocoyiPressable(
          visualOnly: true,
          pressedScale: 0.99,
          highlightAlpha: 0.04,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: _playable ? _openDetail : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Row(
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          // 4.1: portada con caché + archivo local.
                          // Completada: vuela al detalle al tocarla.
                          CoverHero(
                            tag: _item.status == 'COMPLETED'
                                ? coverHeroTag(
                                    'downloads-page:${_item.id}',
                                    _item.toMediaItem(),
                                  )
                                : null,
                            radius: 8,
                            otherRadius: PocoyiDesign.detailCoverRadius,
                            imageUrl: _item.thumbnailUrl,
                            child: CoverImage(
                              url: _item.thumbnailUrl,
                              width: 48,
                              height: 48,
                            ),
                          ),
                          if (_active && _item.status == 'DOWNLOADING')
                            Container(
                              color: Colors.black.withValues(alpha: 0.35),
                              child: Center(
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: <Widget>[
                                    SizedBox(
                                      width: 36,
                                      height: 36,
                                      child: CircularProgressIndicator(
                                        value: _item.progress / 100,
                                        strokeWidth: 3,
                                        color: Colors.white,
                                        backgroundColor: Colors.white
                                            .withValues(alpha: 0.25),
                                      ),
                                    ),
                                    Text(
                                      '${_item.progress}',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        ExplicitTitle(
                          title: _item.title,
                          explicit: _item.explicit,
                          style: const TextStyle(fontSize: 16),
                        ),
                        Text(
                          _item.channel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (_statusLine(context) != null)
                          Text(
                            _statusLine(context)!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color:
                                  _item.status == 'DOWNLOADING' ||
                                      _item.status == 'QUEUED' ||
                                      _item.status == 'FAILED' ||
                                      _item.status == 'ERROR'
                                  ? red
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_active)
                    _StopButton(onPressed: _stop)
                  else ...<Widget>[
                    if (_item.status == 'FAILED' ||
                        _item.status == 'ERROR' ||
                        _item.status == 'CANCELLED')
                      IconButton(
                        icon: const PocoyiIcon(CupertinoIcons.arrow_clockwise),
                        tooltip: context.s.retry,
                        onPressed: _retry,
                      ),
                    IconButton(
                      icon: const PocoyiIcon(CupertinoIcons.ellipsis, size: 22),
                      tooltip: context.s.options,
                      onPressed: () {
                        final box = context.findRenderObject();
                        final anchor = box is RenderBox
                            ? box.localToGlobal(
                                Offset(
                                  box.size.width - 24,
                                  box.size.height / 2,
                                ),
                              )
                            : Offset(
                                MediaQuery.sizeOf(context).width - 32,
                                100,
                              );
                        unawaited(_showMenu(anchor));
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Botón rojo de parar de Mornye (círculo rojo con cuadrado blanco).
class _StopButton extends StatelessWidget {
  const _StopButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final red = dark ? const Color(0xFFFF453A) : const Color(0xFFFF3B30);
    return SizedBox(
      width: 40,
      height: 40,
      child: Material(
        color: red,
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
              onPressed();
            },
            child: const Center(
              child: PocoyiIcon(
                CupertinoIcons.stop_fill,
                size: 14,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Wrapped en Biblioteca (+124): tarjetas hero horizontales que
/// sangran al borde, como ReplayHeroSection de BitChord en su
/// Library y el banner de temporada Rewind de Mornye en su
/// biblioteca. No es una fila de sección ni vive en Ajustes:
/// cada tarjeta es un periodo con minutos y portadas reales, y
/// abre la historia +123 en ese periodo.
class _WrappedLibraryShelf extends ConsumerWidget {
  const _WrappedLibraryShelf();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(wrappedStoreProvider);
    final periods = <WrappedPeriod>[
      WrappedPeriod.month,
      WrappedPeriod.year,
      WrappedPeriod.all,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: SizedBox(
        height: 154,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          itemCount: periods.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (context, index) {
            final period = periods[index];
            final summary = summarizeWrappedPeriod(entries, period);
            return _WrappedHeroCard(period: period, summary: summary);
          },
        ),
      ),
    );
  }
}

class _WrappedHeroCard extends StatelessWidget {
  const _WrappedHeroCard({required this.period, required this.summary});

  final WrappedPeriod period;
  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final material = isMaterialExpressive(context);
    final cardRadius = material ? 20.0 : 24.0;
    final covers = summary.topSongs
        .map((e) => e.thumbnailUrl)
        .whereType<String>()
        .where((u) => u.isNotEmpty)
        .take(4)
        .toList();
    final gradients = <List<Color>>[
      [const Color(0xFF7B2FF7), const Color(0xFFF107A3)],
      [const Color(0xFF0F9B8E), const Color(0xFF38EF7D)],
      [const Color(0xFFFF512F), const Color(0xFFDD2476)],
    ];
    final colors = gradients[period.index % gradients.length];
    return Semantics(
      button: true,
      label: 'Tu Wrapped, ${period.label}',
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => WrappedScreen(initialPeriod: period),
            ),
          );
        },
        child: Container(
          width: 292,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(cardRadius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: <Widget>[
              if (covers.isNotEmpty)
                Positioned(
                  right: -18,
                  top: 18,
                  child: Transform.rotate(
                    angle: 0.08,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        for (final url in covers)
                          CoverImage(
                            url: url,
                            width: 52,
                            height: 52,
                            borderRadius: BorderRadius.circular(
                              material ? 12 : 10,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          CupertinoIcons.chart_bar_fill,
                          color: Colors.white.withValues(alpha: 0.92),
                          size: 20,
                        ),
                        const SizedBox(width: 7),
                        const Text(
                          'Tu Wrapped',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      period.label,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.88),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      summary.isEmpty
                          ? 'Escucha música y aquí\naparece tu resumen'
                          : '${summary.totalMinutes} minutos · ${summary.totalPlays} reproducciones',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                    if (!summary.isEmpty && summary.topSongs.isNotEmpty)
                      Text(
                        summary.topSongs.first.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.86),
                          fontSize: 13,
                        ),
                      ),
                  ],
                ),
              ),
              Positioned(
                right: 14,
                bottom: 14,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    material
                        ? Icons.arrow_forward
                        : CupertinoIcons.chevron_right,
                    color: Colors.white,
                    size: 17,
                  ),
                ),
              ),
              // Tinte del tema Material sin tapar el degradado.
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: scheme.onSurface.withValues(alpha: 0.08),
                      ),
                      borderRadius: BorderRadius.circular(cardRadius),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
