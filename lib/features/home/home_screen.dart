import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/media.dart';
import '../../core/providers/providers.dart';
import '../../core/providers/runtime_profile_provider.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../core/theme/mornye_tokens.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/desktop_platform.dart';
import '../../widgets/collection_chrome.dart';
import '../../widgets/cover_hero.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/profile_glass_button.dart';
import '../../widgets/song_actions.dart';
import '../../widgets/song_row.dart';
import '../downloads/download_sheet.dart';
import 'visible_songs.dart';
import '../../widgets/pocoyi_pressable.dart';
import '../../widgets/pocoyi_icon.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/mornye_chrome.dart';

/// Inicio fusionado BitChord + Mornye (fase 3.3).
///
/// La 3.2 alineó el inicio solo a Mornye. La fusión junta los dos
/// diseños que el usuario pidió, sobre DATOS REALES (nada inventado):
///
/// De Mornye (verificado contra mornyeapp/Mornye, clon fresco
/// 2026-12-09, `lib/screens/home_tab_intro.dart` + `lib/screens/home_tab.dart`
/// + `lib/utils/adaptive_layout.dart` + `lib/widgets/cover_caption.dart`):
/// - Margen de página 20 (`mornyePageMargin`, adaptive_layout.dart:245);
///   las secciones llevan inset 12 (20 − 8) y el encabezado y las
///   estanterías se alinean a 20 desde el borde.
/// - Encabezado de sección (`_HomeSection`, home_tab_intro.dart:1023):
///   `titleMedium` w600, padding `fromLTRB(20, 0, 20, 12)`; con destino
///   ("Show all") el título lleva chevron 15 `onSurfaceVariant`, gap 4.
///   Nuestras secciones aún no tienen página de destino (fase 6), así que
///   el encabezado es texto plano, sin chevron.
/// - Separación entre secciones: primera `top: 8`, resto `top: 16`
///   (4.1: antes 28, que junto con la re-derivación duplicada dejaba
///   huecos negros grandes entre secciones); pie: `SizedBox(height: 16)`
///   + botón Edit Home + `bottom: 16`.
///
/// 4.1 — composición del host: el host YA compone las secciones
/// (`HomeComposer` en Kotlin: topPicks / quickPlay / recentlyPlayed /
/// recentlyAdded / recommended / ytmShelf / ytmList, en el orden de
/// Edit Home). Dart solo las RENDERIZA por `kind`. Antes Dart
/// re-derivaba Top Picks y Quick play de `nonList.first` (la primera
/// sección no-lista, que NO era Quick play) y luego volvía a añadir
/// TODAS las secciones compuestas abajo: Quick play mostraba las
/// rolas equivocadas (las de Top Picks) y las secciones salían
/// duplicadas, con huecos entre ellas. Eso también explica que las
/// tarjetas de Quick play mostraran el ♪: no eran las rolas
/// recuperadas. Ahora Quick play ES la sección compuesta del host
/// (descargas + YTM) y cada sección sale una sola vez, en su orden,
/// y las vacías no ocupan nada (ni el margen).
/// - Recently Played SÍ existe ahora: el host la compone del
///   historial (`recentlyPlayedRaw`) y se renderiza como estantería.
/// - Las secciones cambian de tamaño con `AnimatedSize` + spring standard
///   350 ms / 0 (`sectionMotion`, home_tab.dart:1070, 1545).
/// - Estantería (`_HomeShelf`/`_HomeShelfTile`, home_tab_intro.dart:1517):
///   portada 120, radio 10, gap 16, altura `120 + 52 * textScale`,
///   caption gap 8, título `labelLarge` 13 w400 `onSurface`, subtítulo
///   `bodySmall` 13 `onSurfaceVariant`.
/// - Top Picks (`_HomeTopPicksShelf`, home_tab_intro.dart:2437): tarjeta
///   `min(0.61 * ancho, 280)`, aspecto 3/4, radio 12, gap 16; el título
///   vive DENTRO de la tarjeta sobre el degradado (caption 13: título
///   w700 blanco, subtítulo w500 blanco 0.9, padding 16).
/// - Quick play (`_HomeQuickTile`, home_tab_quick.dart:228): cuadrícula
///   de 3 columnas, gap 4, radio 10, degradado transparente → negro 0.60
///   (stops 0.45, 1.0), título `labelLarge` 13 w600 blanco, 2 líneas,
///   padding `fromLTRB(8, 0, 8, 7)`.
/// - Estado vacío (`EmptyState`, error_card.dart:120): icono 52
///   `onSurfaceVariant`, gap 16, título `titleLarge` 22 w700, mensaje
///   gap 8, `bodyLarge` 17 `onSurfaceVariant`, padding 24.
///
/// De BitChord — el inicio de NUESTRA Kotlin v1.11.0
/// (`DiscoverScreen.kt`, que ya era estilo BitChord con secciones reales
/// de YT Music; solo valores de diseño, nada de código GPL de BitChord):
/// - Encabezado con título grande "Inicio" + botón de perfil circular
///   de vidrio de 40 dp con persona de 24 dp a la derecha (abre Ajustes).
/// - Las 5 secciones curadas en el orden de Edit Home, derivadas de los
///   datos reales: Top Picks (la sección de mixes de YT Music), Recently
///   Played, Quick play (9 rolas), Añadidos recientemente (descargas
///   completadas) y Recommended (resto de secciones de YT Music), y
///   después el resto de secciones reales de YT Music en el orden del
///   servidor. Cada sección que venga vacía simplemente no se muestra.
/// - El botón Edit Home al pie de las secciones.
///
/// Qué de la fusión quedó y qué no (datos reales actuales):
/// - Top Picks, Quick play, Añadidos recientemente y Recommended SÍ:
///   salen de las secciones compuestas del host (4.1: ya no se
///   re-derivan en Dart) y de las descargas completadas.
/// - Recently Played SÍ (4.1): el host la compone del historial y se
///   renderiza como estantería, como las demás secciones de YT Music.
/// - La sección de mixes que alimenta Top Picks no se repite abajo en
///   las secciones de YT Music (como en Kotlin): cada sección
///   compuesta se renderiza UNA sola vez (4.1).
///
/// 90 fps (fase 3.4): cada sección lleva su propio margen superior y
/// su `AnimatedSize` con el spring standard de Mornye (primera
/// `top: 8`, resto `top: 16` desde la 4.1, antes 28), y tiene `ValueKey`
/// estable, así que al llegar datos solo se reconstruye la sección que
/// cambió. En particular "Añadidos recientemente" es SU PROPIO widget
/// (`_RecentlyAddedSection`) que observa `downloadsProvider`: cuando
/// avanza una descarga solo se reconstruye esa sección, no todo el
/// inicio — y si no hay descargas no ocupa nada, ni el margen. El
/// `build` del inicio solo observa `downloadsProvider` con `select`
/// del NÚMERO de completadas (los ticks de progreso no lo cambian, así
/// que no reconstruyen nada) para decidir el estado vacío. Las
/// portadas se decodifican al tamaño exacto mostrado, como Mornye.
///
/// Pulido del Inicio (fase 3.5): el encabezado compacto de Mornye
/// (título 28 en negrita en la línea del botón de perfil, 6 de aire
/// bajo la barra de estado, 16 debajo) en vez del large de Material,
/// que dejaba ~70 dp de negro vacío arriba; las tarjetas de Top Picks
/// con base teñida que nunca es negro vacío, borde fino que define la
/// tarjeta sobre arte oscuro y etiqueta superior en el bloque del pie
/// (caption de Mornye: etiqueta + título + artista); y el pie con el
/// despeje completo de la pastilla + barra inferior, para que el botón
/// Edit Home nunca quede tapado.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  /// Orden de fábrica de las secciones curadas (el mismo de Edit Home).
  static const List<String> _factoryOrder = <String>[
    'topPicks',
    'recentlyPlayed',
    'quickPlay',
    'recentlyAdded',
    'recommended',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sectionsAsync = ref.watch(homeSectionsProvider);
    // Fase 3.12: cuando cargan las secciones, pre-resolver +
    // pre-bufferear las primeras 3 rolas visibles (las que se ven sin
    // hacer scroll). El host resuelve su URL y descarga el primer
    // pedazo al caché de ExoPlayer; si el usuario pica una de estas
    // rolas, el primer byte sale del caché y suena al instante.
    // Fire-and-forget. Si las secciones se recargan, la llamada nueva
    // cancela el pre-buffer anterior en el host.
    ref.listen(homeSectionsProvider, (previous, next) {
      next.whenData((sections) {
        var first = firstVisibleSongs(sections);
        // 5.8 papa: en gama baja pre-buffer solo la primera visible
        // (red/CPU/batería); el tap sigue resolviendo al momento.
        if (ref.read(lowEndDeviceProvider) && first.length > 1) {
          first = first.sublist(0, 1);
        }
        if (first.isNotEmpty) {
          unawaited(ref.read(hostChannelProvider).prebufferVisible(first));
        }
      });
    });
    final layoutAsync = ref.watch(homeLayoutProvider);
    // 4.2/5.0: el despeje inferior vive DENTRO de la deslizada y lo
    // observa solo el pie (BottomClearanceSpace), no esta pantalla:
    // plegar la barra al deslizar ya no reconstruye el Inicio entero.
    // +137: solo el diseño Material cambia el encabezado y las
    // tarjetas; el de vidrio sigue con su título compacto.
    final material = isMaterialExpressive(context);
    // 1.0.3 scroll como Mornye: SIN scrollCacheExtent inventado.
    // Mornye no pone ninguno en Inicio/Biblioteca/Buscar (default
    // del viewport, 250 px); el 600 de la 5.0 construía ~10 filas
    // extra por adelantado (medido: 20 filas y 42 RepaintBoundary
    // al abrir vs 14 y 30 con el default, viewport 360x640) y cada
    // fling pagaba ese trabajo extra en los frames del gesto, con
    // más capas vivas compitiendo por la caché raster de la Mali.
    return Stack(
      children: <Widget>[
        CustomScrollView(
          slivers: <Widget>[
            // Encabezado (fase 3.5): el `SliverAppBar.large` dejaba ~70 dp
            // de negro vacío arriba — su alto expandido (~128 + barra de
            // estado) está hecho para un título de 28 con su fila de
            // acciones arriba, y el nuestro era de 22 en la fila de abajo.
            // Mornye no usa el large de Material: su raíz de pestaña
            // (`AppSliverHeader.tabRoot`, caso titleLed, en el clon
            // `mornyeapp/Mornye`) es compacta — 6 de aire bajo la barra de
            // estado (`_tabRootTopGap`), título grande 28 en negrita
            // (`headerExpandedTitleSize: 28`, `letterSpacing: -0.7`) y 16
            // (`gapLg`) debajo antes del contenido — con el botón de perfil
            // EN la línea del título (`titleTrailing`), no arriba. Aquí lo
            // mismo, como caja fija: se desplaza con el contenido igual que
            // el large no fijado de antes. (Corrección: el doc anterior
            // decía que el título grande de Mornye era `titleLarge` 22;
            // ese 22 es el del aviso de búsqueda, no el del título de la
            // pestaña.)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(
                  top: MediaQuery.paddingOf(context).top + (material ? 14 : 6),
                  bottom: material ? 18 : 16,
                  left: 20,
                  // Hueco para la personita pegada arriba a la derecha.
                  right: isDesktopPlatform ? 12 : 76,
                ),
                // +137 Material: saludo grande según la hora, como
                // en el video. Vidrio: su título compacto de siempre.
                child: material
                    ? const MaterialGreeting()
                    : Row(
                        children: <Widget>[
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                context.s.home,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PocoyiDesign.tabTitle.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            // +137 Material: mosaico de formas expresivas y
            // colores con accesos reales a Radio, Biblioteca y
            // Buscar, bajo el saludo. En vidrio no existe.
            if (material)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: MaterialExpressiveMosaic(
                    items: <MaterialMosaicItem>[
                      (
                        label: context.s.radio,
                        icon: Icons.radio,
                        onTap: () => context.go('/radio'),
                      ),
                      (
                        label: context.s.library,
                        icon: Icons.library_music,
                        onTap: () => context.go('/library'),
                      ),
                      (
                        label: context.s.search,
                        icon: Icons.search,
                        onTap: () => context.go('/search'),
                      ),
                    ],
                  ),
                ),
              ),
            // +139: Jam vive en Inicio como tarjeta práctica en
            // ambos diseños; ya no está escondido en Ajustes.
            const SliverToBoxAdapter(child: JamHomeCard()),
            sectionsAsync.when(
              data: (sections) {
                // Solo el NÚMERO de descargas completadas: los ticks de
                // progreso no cambian el conteo y por tanto no reconstruyen
                // el inicio. Sirve para el estado vacío: sin secciones de
                // YT Music ni descargas, el inicio muestra su EmptyState
                // (sin esto, el slot de "Añadidos recientemente" — vacío —
                // lo taparía).
                final completedCount = ref.watch(
                  downloadsProvider.select(
                    (async) => (async.value ?? const <DownloadEntity>[])
                        .where(
                          (d) =>
                              d.status == 'COMPLETED' &&
                              ((d.fileUri?.isNotEmpty ?? false) ||
                                  (d.filePath?.isNotEmpty ?? false)),
                        )
                        .length,
                  ),
                );
                final widgets = _buildHomeWidgets(
                  context,
                  ref,
                  sections,
                  layoutAsync.value ?? _factoryLayout,
                );
                if (widgets.isEmpty ||
                    (sections.isEmpty && completedCount == 0)) {
                  return const SliverFillRemaining(
                    hasScrollBody: false,
                    child: _EmptyHome(),
                  );
                }
                // 1.0.8+92: mapa clave→índice una vez; antes
                // findChildIndexCallback escaneaba lineal por hijo.
                final indexByKey = <Key, int>{
                  for (var i = 0; i < widgets.length; i++)
                    if (widgets[i].key != null) widgets[i].key!: i,
                };
                return SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      if (index == widgets.length) {
                        // Pie: gap 16 sobre el botón (4.1: antes 28) + 16 de
                        // respiro debajo (antes 24) + el despeje del cromo
                        // real (4.2, `bottomClearance`): el despeje vive
                        // AQUÍ, dentro de la deslizada, no en un padding
                        // exterior — la deslizada se extiende hasta abajo y
                        // el botón sube por encima de la pastilla/barra.
                        return const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Padding(
                              padding: EdgeInsets.only(top: 16, bottom: 16),
                              child: _EditHomeButton(),
                            ),
                            BottomClearanceSpace(),
                          ],
                        );
                      }
                      // Cada sección lleva su propio margen superior y su
                      // AnimatedSize (ver el doc de la clase).
                      return MaterialEntrance(
                        index: index,
                        id: 'home:${widgets[index].key}',
                        child: widgets[index],
                      );
                    },
                    childCount: widgets.length + 1,
                    // 1.0.8+92: las secciones fuera de pantalla no se
                    // quedan vivas (antes cada shelf/portada de Inicio
                    // seguía en memoria al bajar).
                    addAutomaticKeepAlives: false,
                    // 5.10: reubicar hijos por su ValueKey cuando la
                    // lista de secciones cambia (llegan datos, cambia el
                    // conteo de descargas): sin esto el sliver empareja
                    // por índice y reconstruye secciones enteras que no
                    // cambiaron, como si cargara todo otra vez.
                    findChildIndexCallback: (key) => indexByKey[key],
                  ),
                );
              },
              loading: () => const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CupertinoActivityIndicator(radius: 16)),
              ),
              error: (error, _) => SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptyHome(error: error.toString()),
              ),
            ),
          ],
        ),
        // Personita/foto pegada arriba: acompaña el scroll de Inicio.
        const PinnedProfileButton(),
      ],
    );
  }

  static List<({String id, bool visible})> get _factoryLayout =>
      _factoryOrder.map((id) => (id: id, visible: true)).toList();

  /// Título visible de una sección compuesta del host.
  static String _sectionTitle(BuildContext context, HomeSection section) =>
      switch (section.kind) {
        'topPicks' => context.s.topPicks,
        'recentlyPlayed' => context.s.recentlyPlayed,
        'quickPlay' => context.s.quickPlay,
        'recentlyAdded' => context.s.recentlyAdded,
        'recommended' => context.s.recommendedForYou,
        _ => section.title,
      };

  /// Secciones compuestas del host, renderizadas por `kind` en el
  /// orden del servidor (4.1).
  ///
  /// El host YA compone topPicks / quickPlay / recentlyPlayed /
  /// recentlyAdded / recommended / ytmShelf / ytmList (HomeComposer en
  /// Kotlin, en el orden de Edit Home). Dart NO re-deriva nada: cada
  /// sección se renderiza UNA sola vez, por su `kind`, con su propio
  /// título. Las vacías se saltan (no ocupan nada, ni el margen) y las
  /// curadas ocultas en Edit Home también se saltan. "Añadidos
  /// recientemente" es su propio widget en vivo (`_RecentlyAddedSection`,
  /// con `downloadsProvider`), no el snapshot del host.
  ///
  /// Cada sección lleva su `top` (8 la primera, 16 el resto, 4.1: antes
  /// 28) y su `ValueKey` estable: al llegar datos solo se reconstruye
  /// la que cambió.
  List<Widget> _buildHomeWidgets(
    BuildContext context,
    WidgetRef ref,
    List<HomeSection> sections,
    List<({String id, bool visible})> layout,
  ) {
    final widgets = <Widget>[];
    final material = isMaterialExpressive(context);
    // Margen superior de la siguiente sección que se añada. En
    // Material las tarjetas agrupadas respiran un poco más.
    double topForNext() =>
        widgets.isEmpty ? (material ? 12 : 8) : (material ? 20 : 16);
    // Solo las secciones curadas que Edit Home deja visibles. Las de
    // YTM (ytmShelf/ytmList y kinds desconocidos) no tienen entrada en
    // el layout: siempre se muestran, en el orden del servidor.
    final visibleKinds = <String>{
      for (final entry in layout)
        if (entry.visible) entry.id,
    };
    bool isCuratedKind(String kind) =>
        kind == 'topPicks' ||
        kind == 'quickPlay' ||
        kind == 'recentlyPlayed' ||
        kind == 'recentlyAdded' ||
        kind == 'recommended';
    var sectionIndex = 0;
    for (final section in sections) {
      final currentSectionIndex = sectionIndex++;
      if (section.items.isEmpty) continue;
      if (isCuratedKind(section.kind) && !visibleKinds.contains(section.kind)) {
        continue;
      }
      if (section.kind == 'recentlyAdded') {
        // En vivo con downloadsProvider (no el snapshot del host).
        widgets.add(
          _RecentlyAddedSection(
            key: const ValueKey<String>('curated:recentlyAdded'),
            top: topForNext(),
          ),
        );
        continue;
      }
      final origin = 'home:$currentSectionIndex:${section.kind}';
      final isListSection =
          section.kind == 'ytmList' ||
          (section.isList &&
              section.kind != 'topPicks' &&
              section.kind != 'quickPlay');
      if (isListSection) {
        // 5.10: las secciones de lista se aplanan en el sliver:
        // encabezado + una fila por hijo. Antes la sección era una
        // Column con TODAS sus filas: al entrar en el cacheExtent
        // se construían de golpe decenas
        // de SongRow con su portada y menú en un solo frame — el
        // trabón en el medio de la lista que reportó el usuario
        // ("como que cada vez que deslizas estuviera cargando todo
        // otra vez"; en el rebote de los extremos no entra nada
        // nuevo y va fluido). Aplanadas, cada fila se construye
        // cuando le toca entrar, como en Mornye.
        widgets.add(
          _SectionHeader(
            key: ValueKey<String>(
              'home:$currentSectionIndex:${section.kind}:${section.title}',
            ),
            title: _sectionTitle(context, section),
            top: topForNext(),
          ),
        );
        for (var index = 0; index < section.items.length; index++) {
          final item = section.items[index];
          // Sin RepaintBoundary manual: el delegate del sliver ya
          // envuelve cada hijo en uno (addRepaintBoundaries por
          // defecto, como en Mornye); el manual duplicaba la capa
          // y su memoria raster por fila (1.0.3).
          final row = SongRow(
            key: ValueKey<String>('$origin:row:$index:${item.id}'),
            item: item,
            heroTag: item.browseId == null
                ? null
                : coverHeroTag('$origin:$index', item),
            queue: section.items,
            subtitle: item.year == null
                ? item.channel
                : '${item.channel} • ${item.year}',
            onDownload: (downloadItem) =>
                showDownloadSheet(context, ref, track: downloadItem),
            onTap: () => HomeScreen._play(
              context,
              ref,
              item,
              section.items,
              heroTag: coverHeroTag('$origin:$index', item),
              heroFromRadius: item.isArtist ? 26 : (material ? 18 : 8),
            ),
          );
          // +137 Material: las filas de lista van agrupadas en
          // una tarjeta de radio grande (primera/última
          // redondean, divisor con sangría entre filas), sin
          // perder lo perezoso del sliver. En vidrio, fila tal cual.
          widgets.add(
            material
                ? MaterialGroupedRow(
                    key: ValueKey<String>('$origin:group:$index:${item.id}'),
                    index: index,
                    count: section.items.length,
                    child: row,
                  )
                : row,
          );
        }
        continue;
      }
      widgets.add(
        _HomeSectionView(
          key: ValueKey<String>(
            'home:$currentSectionIndex:${section.kind}:${section.title}',
          ),
          section: section,
          top: topForNext(),
          origin: origin,
        ),
      );
    }
    return widgets;
  }

  static void _play(
    BuildContext context,
    WidgetRef ref,
    MediaItem item,
    List<MediaItem>? queue, {
    String? heroTag,
    double? heroFromRadius,
  }) {
    // Una playlist/álbum/artista (browseId) no es una rola: en Kotlin
    // abre su pantalla de lista; aquí todavía no hay pantalla de
    // lista (fase 6), así que se avisa en vez de intentar sonar.
    if (item.browseId != null) {
      openMediaItem(
        context,
        ref,
        item,
        queue: queue,
        heroTag: heroTag,
        heroFromRadius: heroFromRadius,
      );
      return;
    }
    // Un archivo local suena solo, sin cola de respaldo (como en
    // Biblioteca).
    if (item.isLocal || queue == null) {
      ref.read(hostChannelProvider).playStream(item, isVideo: item.isVideo);
      return;
    }
    // La cola de respaldo es la sección de donde salió la rola.
    ref
        .read(hostChannelProvider)
        .playStream(item, isVideo: item.isVideo, queue: queue);
  }
}

/// Título de sección: en Material más grande y con peso, como
/// las tarjetas agrupadas del video; en vidrio el de siempre.
TextStyle _sectionTitleStyle(BuildContext context) =>
    isMaterialExpressive(context)
    ? const TextStyle(
        fontSize: 23,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        height: 1.2,
      )
    : const TextStyle(
        fontSize: 21,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      );

/// Encabezado de una sección de lista aplanada en el sliver
/// (5.10): mismo título y margen que [_HomeSectionView], sin
/// AnimatedSize ni Column de filas — las filas son hijos
/// perezosos del sliver, una por una.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({super.key, required this.title, this.top = 16});

  final String title;

  /// Margen superior (8 la primera sección, 16 el resto).
  final double top;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          isMaterialExpressive(context) ? 12 : 8,
        ),
        child: Semantics(
          header: true,
          child: Text(title, style: _sectionTitleStyle(context)),
        ),
      ),
    );
  }
}

/// Sección curada con su encabezado Mornye (`titleMedium` w600,
/// padding `fromLTRB(20, 0, 20, 8)` — 4.1: antes 12, para que no
/// queden huecos grandes entre el título y las tarjetas).
///
/// Lleva su propio margen superior ([top]: 8 la primera, 16 el resto
/// — 4.1: antes 28) y anima su altura con el spring standard de
/// Mornye (350 ms / 0).
/// Sección de Inicio con su título. En Material (+137) va
/// dentro de una tarjeta agrupada tonal de radio grande y el
/// contenido (estantería, selecciones, acceso rápido) se
/// desplaza dentro de la tarjeta; en vidrio, columna tal cual
/// sobre el fondo, como siempre.
Widget _homeSection(
  BuildContext context, {
  required String title,
  required double top,
  required Widget child,
}) {
  final content = Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Padding(
        // +139: en Material la caja ya trae 16 de margen; otros
        // 20 adentro dejaban el título y las tarjetas a 36 del
        // borde y todo se leía apretado/cortado contra la caja.
        // 16 adentro = 32 total, alineado con Jam y el mosaico.
        // En vidrio, el inset de Mornye de siempre.
        padding: EdgeInsets.fromLTRB(
          isMaterialExpressive(context) ? 16 : 20,
          0,
          isMaterialExpressive(context) ? 16 : 20,
          isMaterialExpressive(context) ? 14 : 8,
        ),
        child: Semantics(
          header: true,
          child: Text(title, style: _sectionTitleStyle(context)),
        ),
      ),
      child,
    ],
  );
  if (!isMaterialExpressive(context)) {
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: content,
    );
  }
  return Padding(
    padding: EdgeInsets.only(top: top),
    child: MaterialGroupedBox(
      radius: 32,
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: content,
    ),
  );
}

class _CuratedSection extends StatelessWidget {
  const _CuratedSection({
    required this.title,
    required this.child,
    this.top = 16,
  });

  final String title;
  final Widget child;

  /// Margen superior (8 la primera sección, 16 el resto).
  final double top;

  @override
  Widget build(BuildContext context) =>
      _homeSection(context, title: title, top: top, child: child);
}

/// "Añadidos recientemente": descargas completadas con archivo.
///
/// Es SU PROPIO widget que observa `downloadsProvider`: cuando avanza
/// una descarga solo se reconstruye esta sección, no todo el inicio
/// (rebuild acotado). Si no hay descargas no ocupa nada, ni el margen
/// superior.
class _RecentlyAddedSection extends ConsumerWidget {
  const _RecentlyAddedSection({super.key, this.top = 16});

  /// Margen superior (8 si es la primera sección, 16 si no).
  final double top;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 5.8 papa: solo reconstruir cuando cambia el conjunto de
    // COMPLETADAS. Antes cada tick de progreso de una descarga
    // reconstruía esta sección y remapeaba la lista entera.
    // 1.0.8+92: catálogo sin progreso (solo cambia si cambia lo
    // visible); antes el select mapeaba y unía TODAS las
    // completadas en cada tick de progreso.
    final catalog = ref.watch(downloadCatalogProvider);
    final recentlyAdded = catalog
        .where(
          (d) =>
              d.status == 'COMPLETED' &&
              ((d.fileUri?.isNotEmpty ?? false) ||
                  (d.filePath?.isNotEmpty ?? false)),
        )
        .map(
          (d) => MediaItem(
            id: 'local:${d.id}',
            title: d.title,
            channel: d.channel,
            thumbnailUrl: d.thumbnailUrl,
            webpageUrl: d.fileUri ?? d.filePath,
            isLocal: true,
          ),
        )
        .toList();
    if (recentlyAdded.isEmpty) return const SizedBox.shrink();
    return _CuratedSection(
      title: context.s.recentlyAdded,
      top: top,
      child: _ShelfRow(
        items: recentlyAdded,
        origin: 'home-recently-added',
        onTap: (item, heroTag, heroRadius) =>
            HomeScreen._play(context, ref, item, null),
        onLongPress: null,
      ),
    );
  }
}

/// Estado vacío genuino de Inicio (5.3): solo sale si de verdad no
/// llegaron secciones tras el reintento. Texto final para usuario
/// (antes era el placeholder de desarrollo "motor nativo (fase 2)")
/// y botón Reintentar que vuelve a pedir las secciones en el sitio,
/// sin reiniciar la app.

/// Tarjeta de Jam en Inicio (+139): acceso práctico en Material y
/// vidrio a la ruta /jam, que sigue intacta.
class JamHomeCard extends StatelessWidget {
  const JamHomeCard({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final material = isMaterialExpressive(context);
    final content = Row(
      children: <Widget>[
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: material
                ? scheme.primary
                : Colors.pink.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(material ? 18 : 16),
          ),
          child: Icon(
            Icons.people_alt_rounded,
            color: material ? scheme.onPrimary : Colors.white,
            size: 28,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'Jam',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Escucha con amigos en tiempo real',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
      ],
    );
    final padded = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      child: content,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Semantics(
        button: true,
        label: 'Jam. Escucha con amigos en tiempo real',
        child: PocoyiPressable(
          onTap: () => context.push('/jam'),
          child: material
              ? MaterialGroupedBox(
                  margin: EdgeInsets.zero,
                  radius: 28,
                  color: scheme.primaryContainer,
                  child: padded,
                )
              : MornyeGlassPanel(radius: 24, child: padded),
        ),
      ),
    );
  }
}

class _EmptyHome extends ConsumerWidget {
  const _EmptyHome({this.error});

  final String? error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final material = isMaterialExpressive(context);
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        PocoyiIcon(
          Icons.music_note,
          size: 52,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: 16),
        Text(
          context.s.nothingHereYet,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          context.s.homeLoadFailed,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            fontSize: 17,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 20),
        if (material)
          MaterialPillButton(
            icon: Icons.refresh,
            label: context.s.retry,
            onPressed: () => ref.invalidate(homeSectionsProvider),
          )
        else
          FilledButton(
            onPressed: () => ref.invalidate(homeSectionsProvider),
            child: Text(context.s.retry),
          ),
      ],
    );
    return Center(
      child: material
          ? MaterialGroupedBox(
              radius: 32,
              padding: const EdgeInsets.all(28),
              child: content,
            )
          : Padding(padding: const EdgeInsets.all(24), child: content),
    );
  }
}

/// Botón al final del inicio: abre la edición del orden/visibilidad.
///
/// Mornye (`_HomeEditButton`, home_tab_intro.dart:919): en teléfono es un
/// botón de texto con icono tune, centrado al pie de las secciones.
class _EditHomeButton extends StatelessWidget {
  const _EditHomeButton();

  @override
  Widget build(BuildContext context) {
    // +137 Material: botón pastilla tonal; vidrio, texto de Mornye.
    if (isMaterialExpressive(context)) {
      return Center(
        child: MaterialPillButton(
          tonal: true,
          icon: Icons.tune,
          label: context.s.editHome,
          onPressed: () => context.push('/edit-home'),
        ),
      );
    }
    return Center(
      child: TextButton.icon(
        icon: const PocoyiIcon(Icons.tune),
        label: Text(context.s.editHome),
        onPressed: () => context.push('/edit-home'),
      ),
    );
  }
}

class _HomeSectionView extends ConsumerWidget {
  const _HomeSectionView({
    super.key,
    required this.section,
    this.top = 16,
    required this.origin,
  });

  final HomeSection section;

  /// Origen único de la sección para los tags Hero de portada.
  final String origin;

  /// Margen superior (8 la primera sección, 16 el resto — 4.1).
  final double top;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _homeSection(
      context,
      title: HomeScreen._sectionTitle(context, section),
      top: top,
      child: switch (section.kind) {
        'topPicks' => _TopPicksRow(
          items: section.items,
          origin: origin,
          onTap: (item, heroTag, heroRadius) => HomeScreen._play(
            context,
            ref,
            item,
            section.items,
            heroTag: heroTag,
            heroFromRadius: heroRadius,
          ),
          onLongPress: (item, anchor) =>
              _showItemMenu(context, ref, item, anchor, section.items),
        ),
        'quickPlay' => QuickPicksGrid(
          items: section.items,
          origin: origin,
          onTap: (item, heroTag, heroRadius) => HomeScreen._play(
            context,
            ref,
            item,
            section.items,
            heroTag: heroTag,
            heroFromRadius: heroRadius,
          ),
          onLongPress: (item, anchor) =>
              _showItemMenu(context, ref, item, anchor, section.items),
        ),
        // 'recentlyPlayed', 'recentlyAdded', 'recommended',
        // 'ytmShelf' y cualquier kind desconocido: estantería
        // horizontal. Las secciones de lista ya no llegan
        // aquí: se aplanan en el sliver (5.10).
        _ => _ShelfRow(
          items: section.items,
          origin: origin,
          onTap: (item, heroTag, heroRadius) => HomeScreen._play(
            context,
            ref,
            item,
            section.items,
            heroTag: heroTag,
            heroFromRadius: heroRadius,
          ),
          onLongPress: (item, anchor) =>
              _showItemMenu(context, ref, item, anchor, section.items),
        ),
      },
    );
  }
}

/// Portada cuadrada con título y artista debajo.
///
/// 4.1: usa [CoverImage] (caché + fallback de YouTube + archivo local),
/// así las recuperadas muestran su portada real en vez del ♪.
Widget _coverImage(
  MediaItem item, {
  required double width,
  required double height,
  required double radius,
  String? heroTag,
}) {
  // Sin RepaintBoundary propio: la tarjeta entera ya va en el del
  // delegate de la lista; otro aquí duplicaba capa y memoria (1.0.3).
  return CoverHero(
    // Solo vuela lo que abre página (álbum/playlist/artista).
    tag: item.browseId == null ? null : heroTag,
    radius: radius,
    otherRadius: item.isArtist ? 0 : 16,
    imageUrl: item.thumbnailUrl,
    // +139: el vuelo usa la miniatura real del videoId si la
    // tarjeta no traía thumbnailUrl (antes volaba el ♪).
    videoId: looksLikeYoutubeVideoId(item.id) ? item.id : null,
    child: CoverImage.forItem(
      item,
      width: width,
      height: height,
      borderRadius: BorderRadius.circular(radius),
      iconSize: 40,
    ),
  );
}

/// Título bajo una portada de estantería: `labelLarge` 13 w400 `onSurface`
/// (Mornye `_HomeShelfTile`, home_tab_intro.dart:1608).
Widget _titleText(BuildContext context, MediaItem item) {
  final theme = Theme.of(context);
  return ExplicitTitle(
    title: item.title,
    explicit: item.explicit,
    style: theme.textTheme.labelLarge?.copyWith(
      color: theme.colorScheme.onSurface,
      fontSize: 14,
      fontWeight: FontWeight.w500,
    ),
  );
}

/// Artista bajo una portada de estantería: `bodySmall` 13
/// `onSurfaceVariant` (Mornye `_HomeShelfTile`).
Widget _artistText(BuildContext context, String text) {
  final theme = Theme.of(context);
  return Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontSize: 13.5,
    ),
  );
}

/// Envuelve una tarjeta de rola con el long-press que abre su menú
/// contextual anclado en el punto tocado. Solo para rolas
/// (`browseId == null` y no locales): las listas no tienen menú.
Widget _withSongMenu(
  MediaItem item,
  void Function(MediaItem item, Offset anchor)? onLongPress, {
  required Widget child,
}) {
  if (onLongPress == null) {
    return child;
  }
  return MouseRegion(
    cursor: isDesktopPlatform
        ? SystemMouseCursors.click
        : SystemMouseCursors.basic,
    child: GestureDetector(
      onLongPressStart: (details) => onLongPress(item, details.globalPosition),
      // PC: clic derecho = mismo menú que el long-press.
      onSecondaryTapDown: isDesktopPlatform
          ? (details) => onLongPress(item, details.globalPosition)
          : null,
      child: child,
    ),
  );
}

/// 'topPicks': tarjetas banner anchas (Mornye `_HomeTopPicksShelf`).
/// Ancho `min(0.61 * pantalla, 280)`, aspecto 3/4, radio 12, gap 16;
/// el título y el artista viven DENTRO de la tarjeta, abajo sobre el
/// degradado (caption 13: título w700 blanco, subtítulo w500 blanco 0.9,
/// padding 16). Sin caption de eyebrow: el host no trae ese dato.
class _TopPicksRow extends StatelessWidget {
  const _TopPicksRow({
    required this.items,
    required this.onTap,
    required this.onLongPress,
    required this.origin,
  });

  final List<MediaItem> items;
  final String origin;
  final void Function(MediaItem item, String heroTag, double heroRadius) onTap;
  final void Function(MediaItem item, Offset anchor) onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // +137 Material: tarjetas de radio grande; vidrio, 14.
    final cardRadius = isMaterialExpressive(context) ? 24.0 : 14.0;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final cardWidth = isDesktopPlatform
        ? 336.0
        : math.min(screenWidth * 0.64, 292.0);
    final cardHeight = cardWidth * 4 / 3;
    return SizedBox(
      height: cardHeight,
      // 1.0.3: extent fijo como las estanterías de Explore de
      // Mornye (`ListView.builder(itemExtent: cardSize)`,
      // home_tab_explore.dart): la maquinaria de scroll conoce el
      // ancho de cada tarjeta sin medirla, y el gap de 16 va dentro
      // del extent (padding derecho de la tarjeta). Sin
      // scrollCacheExtent inventado: el default de Mornye.
      // El padding derecho es 4 porque el último extent ya trae
      // sus 16 de gap: la última tarjeta descansa con 20 a la
      // derecha, como antes. El corte de la segunda tarjeta en el
      // borde es el vistazo intencional de Mornye ("A phone shows
      // one card and a good part of the next").
      child: ListView.builder(
        addAutomaticKeepAlives: false,
        scrollDirection: Axis.horizontal,
        itemExtent: cardWidth + 16,
        padding: EdgeInsets.only(
          left: isMaterialExpressive(context) ? 16 : 20,
          right: 4,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          return _withSongMenu(
            item,
            onLongPress,
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: SizedBox(
                width: cardWidth,
                child: PocoyiPressable(
                  visualOnly: true,
                  pressedScale: 0.99,
                  highlightAlpha: 0.04,
                  borderRadius: BorderRadius.circular(cardRadius),
                  child: InkWell(
                    onTap: () => onTap(
                      item,
                      coverHeroTag('$origin:$index', item),
                      cardRadius,
                    ),
                    borderRadius: BorderRadius.circular(cardRadius),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(cardRadius),
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          // Base teñida que nunca es negro vacío: mientras
                          // la portada carga (o si falla) la tarjeta es
                          // una superficie diseñada, no un hueco. Mornye
                          // hace lo mismo en sus picks sin portada
                          // (`_bare = 0xff2c2c2e`, mornye_album_pick.dart).
                          Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: <Color>[
                                  theme.colorScheme.surfaceContainerHigh,
                                  theme.colorScheme.surfaceContainer,
                                ],
                              ),
                            ),
                          ),
                          // 4.1: portada con caché + fallback de YouTube
                          // (las recuperadas ya no caen al ♪).
                          CoverHero(
                            tag: item.browseId == null
                                ? null
                                : coverHeroTag('$origin:$index', item),
                            radius: cardRadius,
                            otherRadius: item.isArtist ? 0 : 16,
                            imageUrl: item.thumbnailUrl,
                            videoId: looksLikeYoutubeVideoId(item.id)
                                ? item.id
                                : null,
                            child: CoverImage.forItem(
                              item,
                              width: cardWidth,
                              height: cardHeight,
                              iconSize: 40,
                            ),
                          ),
                          Container(
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: <Color>[
                                  Colors.transparent,
                                  Color(0x99000000),
                                ],
                                stops: <double>[0.45, 1.0],
                              ),
                              // Borde fino que define la tarjeta: con arte
                              // oscuro (p. ej. "Marlboro Rojo", negro con
                              // el ojo rojo) la tarjeta se perdía en el
                              // fondo negro de la página y su parte superior
                              // se leía como hueco vacío.
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.08),
                              ),
                              borderRadius: BorderRadius.circular(cardRadius),
                            ),
                          ),
                          // Botón de descarga VISIBLE arriba a la derecha
                          // (4.1): abre la hoja directo.
                          Positioned(
                            top: 12,
                            right: 12,
                            child: _HomeMenuButton(item: item),
                          ),
                          PositionedDirectional(
                            start: 16,
                            end: 16,
                            bottom: 16,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                // Etiqueta superior del caption, como en
                                // Mornye (`MornyeMixBanner` /
                                // `MornyeAlbumPick`: etiqueta 13 w500
                                // blanca 0.82 + título + artista).
                                Text(
                                  context.s.madeForYou,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: Colors.white.withValues(alpha: 0.82),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                ExplicitTitle(
                                  title: item.title,
                                  explicit: item.explicit,
                                  onDark: true,
                                  maxLines: 2,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (item.channel.isNotEmpty)
                                  Text(
                                    item.channel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: Colors.white.withValues(
                                        alpha: 0.9,
                                      ),
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Estantería horizontal (Mornye `_HomeShelf`/`_HomeShelfTile`):
/// cover 120x120, radio 10, gap 16, altura `120 + 52 * textScale`,
/// caption gap 8, título + artista debajo.
class _ShelfRow extends StatelessWidget {
  const _ShelfRow({
    required this.items,
    required this.onTap,
    required this.onLongPress,
    required this.origin,
  });

  final List<MediaItem> items;
  final String origin;
  final void Function(MediaItem item, String heroTag, double heroRadius) onTap;
  final void Function(MediaItem item, Offset anchor)? onLongPress;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    // +137 Material: portadas de radio grande; vidrio, 12.
    final coverRadius = isMaterialExpressive(context) ? 20.0 : 12.0;
    final coverSize = isDesktopPlatform ? 176.0 : 128.0;
    // +139: alto desde las líneas reales (título 14x1.43 +
    // artista 13.5x1.33 + hueco 8 = 46 a escala 1) con aire,
    // nunca menos que el de antes; con fuente agrandada la
    // estantería crece en vez de recortar el artista.
    final captionHeight = 8 + (14 * 1.43 + 13.5 * 1.33) * textScale + 6;
    return SizedBox(
      height:
          coverSize +
          (captionHeight > 56 * textScale ? captionHeight : 56 * textScale),
      // 1.0.3: extent fijo (cover + gap) como Mornye Explore y sin
      // scrollCacheExtent inventado; la tarjeta va en el
      // RepaintBoundary del delegate, sin uno manual duplicado.
      // Padding derecho 4 + gap 16 del último extent = 20 al final.
      child: ListView.builder(
        addAutomaticKeepAlives: false,
        scrollDirection: Axis.horizontal,
        itemExtent: coverSize + 16,
        padding: EdgeInsets.only(
          left: isMaterialExpressive(context) ? 16 : 20,
          right: 4,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          return _withSongMenu(
            item,
            onLongPress,
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: SizedBox(
                width: coverSize,
                child: PocoyiPressable(
                  visualOnly: true,
                  pressedScale: 0.99,
                  highlightAlpha: 0.04,
                  borderRadius: BorderRadius.circular(coverRadius),
                  child: InkWell(
                    onTap: () => onTap(
                      item,
                      coverHeroTag('$origin:$index', item),
                      coverRadius,
                    ),
                    borderRadius: BorderRadius.circular(coverRadius),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        // Portada con el botón de descarga VISIBLE arriba a
                        // la derecha (4.1): abre la hoja directo.
                        Stack(
                          children: <Widget>[
                            _coverImage(
                              item,
                              width: coverSize,
                              height: coverSize,
                              radius: coverRadius,
                              heroTag: coverHeroTag('$origin:$index', item),
                            ),
                            Positioned(
                              top: 6,
                              right: 6,
                              child: _HomeMenuButton(item: item),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _titleText(context, item),
                        _artistText(
                          context,
                          item.year == null
                              ? item.channel
                              : '${item.channel} • ${item.year}',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 'quickPlay' / selecciones rápidas: diseño tipo BitChord pedido
/// por el usuario (2026-12-13): lista de 3 en 3 de izquierda a
/// derecha. Cada columna trae 3 filas de rola (portada chica a la
/// izquierda, título y artista a la derecha) y las columnas se
/// deslizan en horizontal, con la siguiente asomando en el borde.
/// Solo el acomodo es de BitChord; el código es propio.
class QuickPicksGrid extends StatelessWidget {
  const QuickPicksGrid({
    super.key,
    required this.items,
    required this.onTap,
    required this.onLongPress,
    required this.origin,
  });

  final List<MediaItem> items;
  final String origin;
  final void Function(MediaItem item, String heroTag, double heroRadius) onTap;
  final void Function(MediaItem item, Offset anchor) onLongPress;

  static const int rows = 3;
  static const double rowHeight = 68;
  static const double rowGap = 6;

  @override
  Widget build(BuildContext context) {
    final columns = (items.length + rows - 1) ~/ rows;
    // +139: la fila crece con la escala de texto (título
    // 15x1.43 + artista 13.5x1.33 = 39.4 a escala 1, más aire);
    // con el alto fijo de 68 el texto se cortaba en el Meizu
    // con la fuente agrandada.
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final textHeight = (15 * 1.43 + 13.5 * 1.33) * textScale + 14;
    final effectiveRowHeight = textHeight > rowHeight ? textHeight : rowHeight;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Móvil: una columna casi completa con la siguiente
        // asomando (vistazo que invita a deslizar). PC: columnas
        // de 360, varias visibles sin estirar la lista.
        final columnWidth = isDesktopPlatform
            ? 360.0
            : math.min(constraints.maxWidth - 64, 420.0);
        return SizedBox(
          height: rows * effectiveRowHeight + (rows - 1) * rowGap,
          child: ListView.builder(
            addAutomaticKeepAlives: false,
            scrollDirection: Axis.horizontal,
            itemExtent: columnWidth + 16,
            padding: EdgeInsets.only(
              left: isMaterialExpressive(context) ? 16 : 20,
              right: 4,
            ),
            itemCount: columns,
            itemBuilder: (context, column) {
              return Padding(
                padding: const EdgeInsets.only(right: 16),
                child: SizedBox(
                  width: columnWidth,
                  child: Column(
                    children: <Widget>[
                      for (var row = 0; row < rows; row++) ...<Widget>[
                        if (row > 0) const SizedBox(height: rowGap),
                        Expanded(child: _row(context, column * rows + row)),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _row(BuildContext context, int index) {
    if (index >= items.length) return const SizedBox.expand();
    final theme = Theme.of(context);
    final item = items[index];
    // +137 Material: cada acceso rápido es una pastilla tonal
    // dentro de la tarjeta agrupada; en vidrio, fila abierta.
    final material = isMaterialExpressive(context);
    final rowRadius = material ? 22.0 : 14.0;
    return _withSongMenu(
      item,
      onLongPress,
      child: PocoyiPressable(
        visualOnly: true,
        pressedScale: 0.99,
        highlightAlpha: 0.04,
        borderRadius: BorderRadius.circular(rowRadius),
        child: Material(
          color: material
              ? theme.colorScheme.surfaceContainerHigh
              : Colors.transparent,
          borderRadius: BorderRadius.circular(rowRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onTap(
              item,
              coverHeroTag('$origin:$index', item),
              material ? 16 : 10,
            ),
            borderRadius: BorderRadius.circular(rowRadius),
            child: Padding(
              padding: EdgeInsets.only(left: material ? 8 : 0),
              child: Row(
                children: <Widget>[
                  _coverImage(
                    item,
                    width: 56,
                    height: 56,
                    radius: material ? 16 : 10,
                    heroTag: coverHeroTag('$origin:$index', item),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        ExplicitTitle(
                          title: item.title,
                          explicit: item.explicit,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurface,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (item.channel.isNotEmpty)
                          Text(
                            item.channel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontSize: 13.5,
                            ),
                          ),
                      ],
                    ),
                  ),
                  _HomeMenuButton(item: item),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void _showItemMenu(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
  Offset anchor,
  List<MediaItem> queue,
) {
  if (item.browseId != null) {
    showCollectionContextMenu(context, ref, item, anchor: anchor);
  } else {
    showSongContextMenu(
      context,
      ref,
      item,
      anchor: anchor,
      queue: queue,
      onDownload: (downloadItem) =>
          showDownloadSheet(context, ref, track: downloadItem),
    );
  }
}

/// Botón sobre una tarjeta de Inicio: SOLO tres puntos.
/// Descargar va dentro de ese menú, sin botón standalone.
class _HomeMenuButton extends ConsumerWidget {
  const _HomeMenuButton({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // +137 Material: círculo tonal sobre la portada, sin vidrio.
    // Solo tres puntos; Descargar sigue dentro del menú.
    final material = isMaterialExpressive(context);
    if (item.browseId == null) {
      final button = SongMenuButton(
        item: item,
        glass: !material,
        glassSize: 38,
        onDownload: (downloadItem) =>
            showDownloadSheet(context, ref, track: downloadItem),
      );
      if (!material) return button;
      return Material(
        color: Theme.of(context).colorScheme.surfaceContainerHigh
            .withValues(alpha: 0.92),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: SizedBox.square(dimension: 38, child: button),
      );
    }
    return Builder(
      builder: (buttonContext) {
        void openMenu() {
          final box = buttonContext.findRenderObject();
          final anchor = box is RenderBox
              ? box.localToGlobal(box.size.center(Offset.zero))
              : const Offset(320, 200);
          showCollectionContextMenu(context, ref, item, anchor: anchor);
        }

        if (material) {
          return IconButton.filledTonal(
            icon: const Icon(Icons.more_vert, size: 20),
            tooltip: context.s.moreOptions,
            visualDensity: VisualDensity.compact,
            onPressed: openMenu,
          );
        }
        return GlassCircleButton(
          icon: CupertinoIcons.ellipsis,
          tooltip: context.s.moreOptions,
          size: 38,
          samplesBackdrop: false,
          onPressed: openMenu,
        );
      },
    );
  }
}
