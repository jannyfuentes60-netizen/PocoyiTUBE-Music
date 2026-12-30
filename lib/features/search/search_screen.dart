import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/media.dart';
import '../../core/providers/providers.dart';
import '../../core/session/session_restore.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/desktop_platform.dart';
import '../../core/theme/mornye_tokens.dart';
import '../../widgets/cover_hero.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/profile_glass_button.dart';
import '../../widgets/song_actions.dart';
import '../../widgets/song_row.dart';
import '../downloads/download_sheet.dart';
import '../../widgets/pocoyi_pressable.dart';
import '../../widgets/pocoyi_icon.dart';

/// Relleno de grupo Material de Mornye 5.6.1: un paso tranquilo
/// sobre la superficie, sin borde.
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

/// Una fila de una corrida conectada Material: superficie propia,
/// 2 dp bajo la anterior, radio de tarjeta (20) en los extremos y
/// esquinas apretadas (4) entre filas, sin divisores.
class _ConnectedRow extends StatelessWidget {
  const _ConnectedRow({
    required this.index,
    required this.count,
    required this.child,
  });

  final int index;
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const outer = Radius.circular(20);
    const inner = Radius.circular(4);
    final radius = BorderRadius.vertical(
      top: index == 0 ? outer : inner,
      bottom: index >= count - 1 ? outer : inner,
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(16, index == 0 ? 4 : 2, 16, 0),
      child: PocoyiPressable(
        visualOnly: true,
        pressedScale: 0.985,
        highlightAlpha: 0.04,
        borderRadius: radius,
        child: Material(
          color: _groupFill(context),
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      ),
    );
  }
}

/// Buscar de Mornye (verificado contra mornyeapp/Mornye, clon fresco
/// 2026-12-09, `lib/screens/home_tab_search_results.dart` +
/// `lib/widgets/app_search_field.dart`):
/// - Campo (`AppSearchField`): píldora de vidrio (`MornyeGlass.navigation`,
///   radio 28), altura 44 (`toolbarHeight`), icono de búsqueda Cupertino
///   15.5, botón de limpiar `clear_circled_solid` solo con texto, sin
///   borde, relleno transparente dentro del vidrio, padding de contenido
///   horizontal 20 / vertical 11.
/// - Chips de filtro (`MornyeFilterChip`): Todo / Canciones /
///   Colecciones, sobre los datos reales (una rola es `browseId == null`;
///   una colección — lista, álbum o artista — trae `browseId`). El host
///   no distingue álbum de artista ni de lista, así que no se inventa
///   esa separación: las colecciones van en un solo grupo.
/// - Recientes: el historial LOCAL de consultas
///   (`recentSearchesProvider`, lo que el usuario buscó de verdad en
///   esta app, máx. 10) con "Eliminar todo" y × por fila; tocar una
///   fila vuelve a buscar. El historial del host (Room
///   `search_history`) aún no tiene canal para leerlo ni borrarlo:
///   pendiente del frente del host.
/// - Resultados en secciones como Mornye (colecciones primero, canciones
///   después): filas de 48 radio 8, título 16, subtítulo 14
///   `onSurfaceVariant`, alineadas al margen de página 20.
/// - Estados: vacío (`EmptyState`, error_card.dart:120: icono 52,
///   título 22 w700, mensaje 17), cargando (barra lineal + esqueleto),
///   sin resultados (mismo EmptyState con la consulta), error.
/// - Cada rola tiene su menú contextual de vidrio (long-press o "•••"):
///   Reproducir / Descargar. Las colecciones se abren en su pantalla
///   aparte (fase 6): el toque avisa, no inventa una página.
///
/// PENDIENTE (no se inventa): las secciones "Artistas" (con subtítulo
/// "Artista" y "Ordenar") y "Álbumes" del video, y los chips
/// Todo/Songs/Albums. El host SÍ separa canciones, videos y listas
/// (`YtmSearchResult`: songs/videos/lists; en listas, el artista lleva
/// `channel == "Artista"`), pero `HostChannel.searchYtmusic` solo
/// devuelve `songs` y descarta videos y listas. Falta que el canal
/// exponga las tres listas (frente del host): entonces Artistas sale
/// de las listas con `channel == "Artista"` y Álbumes de las listas
/// restantes.
///
/// La búsqueda es por envío (Enter), no en vivo con cada tecla: el host
/// resuelve contra YT Music y no se quiere martillarlo por carácter.
///
/// Fuente: solo YouTube Music (host, con pre-buffer de las primeras
/// 3 visibles), sin selector de fuente (1.0.6+62).
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  CategorizedSearchResults _results = const CategorizedSearchResults();
  bool _searching = false;
  bool _searched = false;
  String? _error;
  String _filter = 'all';

  /// Sugerencias en vivo de YouTube Music mientras escribe.
  List<String> _suggestions = const <String>[];
  bool _showSuggestions = false;
  Timer? _suggestTimer;
  int _suggestSeq = 0;

  /// +117: campo y tarjeta de sugerencias comparten grupo TapRegion.
  /// Sin esto, picar una sugerencia era tap-outside: el campo perdía
  /// foco al bajar el dedo, las sugerencias desaparecían (volvía a
  /// Recientes) y el toque nunca completaba, así que no buscaba nada.
  final Object _searchTapGroup = Object();

  @override
  void initState() {
    super.initState();
    // 1.0.9+99: texto de búsqueda restaurado, sin disparar
    // sugerencias ni búsqueda al abrir.
    final savedQuery = SessionStore.current?.searchQuery ?? '';
    if (savedQuery.isNotEmpty) _controller.text = savedQuery;
    _controller.addListener(_onTextChanged);
    _focusNode.addListener(() {
      if (!mounted) return;
      if (_focusNode.hasFocus && _controller.text.trim().isNotEmpty) {
        _onTextChanged();
      } else if (!_focusNode.hasFocus) {
        setState(() => _showSuggestions = false);
      }
    });
  }

  void _onTextChanged() {
    if (!mounted) return;
    final saved = SessionStore.current;
    SessionStore.update(
      SessionSnapshot(
        tabIndex: saved?.tabIndex ?? 3,
        searchQuery: _controller.text,
        queue: saved?.queue ?? const [],
        currentIndex: saved?.currentIndex ?? 0,
        positionMs: saved?.positionMs ?? 0,
        durationMs: saved?.durationMs ?? 0,
        radioActive: saved?.radioActive ?? false,
        radioTitle: saved?.radioTitle,
      ),
    );
    final query = _controller.text.trim();
    _suggestTimer?.cancel();
    if (query.isEmpty) {
      setState(() {
        _suggestions = const <String>[];
        _showSuggestions = false;
      });
      return;
    }
    setState(() => _showSuggestions = true);
    final seq = ++_suggestSeq;
    _suggestTimer = Timer(const Duration(milliseconds: 180), () async {
      final found = await ref
          .read(hostChannelProvider)
          .searchSuggestions(query);
      if (!mounted || seq != _suggestSeq) return;
      if (_controller.text.trim() != query) return;
      setState(() => _suggestions = found);
    });
  }

  void Function()? _cancelPrebuffer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // +117: guardar el host fuera de dispose; usar ref ahí truena
    // (widget ya desmontado, visto en el test de sugerencias).
    final host = ref.read(hostChannelProvider);
    _cancelPrebuffer = () =>
        unawaited(host.prebufferVisible(const <MediaItem>[]));
  }

  @override
  void dispose() {
    _suggestTimer?.cancel();
    // Fase 3.12: cancelar el pre-buffer de visibles al salir de
    // Buscar (la lista ya no vale).
    _cancelPrebuffer?.call();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final query = _controller.text.trim();
    if (query.isEmpty) return;
    // La consulta se guarda en el historial local de búsquedas
    // (Recientes): es lo que el usuario buscó de verdad, no un dato
    // inventado. El historial del host (Room) aún no tiene canal.
    ref.read(recentSearchesProvider.notifier).add(query);
    _suggestTimer?.cancel();
    _suggestSeq++;
    setState(() => _showSuggestions = false);
    _focusNode.unfocus();
    setState(() {
      _searching = true;
      _searched = true;
      _error = null;
    });
    try {
      final host = ref.read(hostChannelProvider);
      final results = await host.searchYtmusicCategorized(query, limit: 40);
      if (!mounted) return;
      setState(() {
        _results = results;
        _searching = false;
      });
      // Fase 3.12: pre-resolver + pre-bufferear las primeras 3 rolas
      // visibles del resultado, para que el tap suene al instante en
      // vez de esperar los ~5-7 s del primer byte. Fire-and-forget;
      // una búsqueda nueva cancela el pre-buffer anterior en el host.
      final firstSongs = _songs
          .where((item) => !item.isLocal && item.id.isNotEmpty)
          .take(3)
          .toList();
      if (firstSongs.isNotEmpty) {
        unawaited(host.prebufferVisible(firstSongs));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _results = const CategorizedSearchResults();
        _searching = false;
        _error = e.toString();
      });
    }
  }

  void _clear() {
    _controller.clear();
    // Fase 3.12: sin resultados ya no hay visibles que pre-bufferear.
    unawaited(
      ref.read(hostChannelProvider).prebufferVisible(const <MediaItem>[]),
    );
    setState(() {
      _results = const CategorizedSearchResults();
      _searched = false;
      _error = null;
      _filter = 'all';
      _suggestions = const <String>[];
      _showSuggestions = false;
    });
  }

  /// Vuelve a buscar una consulta de Recientes.
  void _runQuery(String query) {
    _controller.text = query;
    unawaited(_submit());
  }

  List<MediaItem> get _songs => _results.songs;
  List<MediaItem> get _videos => _results.videos;
  List<MediaItem> get _albums => _results.albums;
  List<MediaItem> get _playlists => _results.playlists;
  // Solo artistas registrados: el host filtra por página de artista
  // y el modelo vuelve a filtrar al parsear (5.5).
  // 1.0.8+92: cache por identidad de resultados; antes where+toList
  // en cada acceso (varias veces por build al teclear/deslizar).
  Object? _artistsCacheSource;
  List<MediaItem> _artistsCache = const <MediaItem>[];

  List<MediaItem> get _artists {
    if (!identical(_results, _artistsCacheSource)) {
      _artistsCacheSource = _results;
      _artistsCache = _results.artists.where((item) => item.isArtist).toList();
    }
    return _artistsCache;
  }

  void _open(
    MediaItem item, {
    List<MediaItem>? queue,
    String? heroTag,
    double? heroFromRadius,
  }) {
    openMediaItem(
      context,
      ref,
      item,
      // +134: la cola es la lista que se está viendo (Videos trae
      // videos); antes siempre era _songs y un video picado
      // quedaba fuera de su propia cola.
      queue: queue ?? _songs,
      fromSearch: true,
      heroTag: heroTag,
      heroFromRadius: heroFromRadius,
    );
  }

  Widget _songSliver(List<MediaItem> items) {
    // PC: resultados en dos columnas que aprovechan la ventana.
    if (isDesktopPlatform) {
      return SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 560,
            // SongRow mide 70: con 64 se recortaban 6 px por fila.
            mainAxisExtent: SongRow.height,
            crossAxisSpacing: 12,
          ),
          addAutomaticKeepAlives: false,
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return SongRow(
              key: ValueKey('search-song-${item.id}-$index'),
              item: item,
              queue: items,
              onTap: () => _open(item, queue: items),
              onDownload: (downloadItem) =>
                  showDownloadSheet(context, ref, track: downloadItem),
            );
          },
        ),
      );
    }
    // En Material la fila mide más que el extent de vidrio
    // (portada 60 + relleno) y la corrida conectada suma su hueco:
    // lista perezosa sin extent fijo, como Mornye.
    if (isMaterialExpressive(context)) {
      return SliverList.builder(
        addAutomaticKeepAlives: false,
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          return _ConnectedRow(
            index: index,
            count: items.length,
            child: SongRow(
              key: ValueKey('search-song-${item.id}-$index'),
              item: item,
              queue: items,
              onTap: () => _open(item, queue: items),
              onDownload: (downloadItem) =>
                  showDownloadSheet(context, ref, track: downloadItem),
            ),
          );
        },
      );
    }
    return SliverFixedExtentList.builder(
      itemExtent: SongRow.height,
      addAutomaticKeepAlives: false,
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final row = SongRow(
          key: ValueKey('search-song-${item.id}-$index'),
          item: item,
          queue: items,
          onTap: () => _open(item, queue: items),
          onDownload: (downloadItem) =>
              showDownloadSheet(context, ref, track: downloadItem),
        );
        // +139 Material: corrida conectada de Mornye; en vidrio
        // la fila va tal cual.
        return isMaterialExpressive(context)
            ? _ConnectedRow(index: index, count: items.length, child: row)
            : row;
      },
    );
  }

  Widget _collectionSliver(List<MediaItem> items, String origin) {
    if (isMaterialExpressive(context)) {
      return SliverList.builder(
        addAutomaticKeepAlives: false,
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          final heroTag = coverHeroTag('$origin:$index', item);
          return _ConnectedRow(
            index: index,
            count: items.length,
            child: _CollectionSearchRow(
              key: ValueKey('search-collection-${item.browseId}-$index'),
              item: item,
              heroTag: heroTag,
              onTap: () => _open(
                item,
                heroTag: heroTag,
                heroFromRadius: item.isArtist ? 26 : 10,
              ),
            ),
          );
        },
      );
    }
    return SliverFixedExtentList.builder(
      itemExtent: SongRow.height,
      addAutomaticKeepAlives: false,
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final heroTag = coverHeroTag('$origin:$index', item);
        final material = isMaterialExpressive(context);
        final row = _CollectionSearchRow(
          key: ValueKey('search-collection-${item.browseId}-$index'),
          item: item,
          heroTag: heroTag,
          onTap: () => _open(
            item,
            heroTag: heroTag,
            heroFromRadius: item.isArtist ? (material ? 26 : 28) : 10,
          ),
        );
        return material
            ? _ConnectedRow(index: index, count: items.length, child: row)
            : row;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // +139 Material moderno solo en Material; vidrio intacto.
    final material = isMaterialExpressive(context);
    final glassEnabled = ref.watch(glassActuallyEnabledProvider);
    final recents = ref.watch(recentSearchesProvider);
    final query = _controller.text.trim();
    // 4.2/5.0: el despeje inferior vive DENTRO de la deslizada y lo
    // observa solo el espaciador final (BottomClearanceSpace), no
    // esta pantalla: plegar la barra al deslizar ya no reconstruye
    // Buscar entero.
    // 1.0.3: sin scrollCacheExtent inventado, como Mornye (default
    // del viewport); el 600 construía filas de más en cada fling.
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
                  bottom: material ? 10 : 16,
                  left: material ? 24 : 20,
                  // Hueco para la personita pegada arriba a la derecha.
                  right: isDesktopPlatform ? 12 : 76,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    context.s.search,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  material ? 16 : 20,
                  8,
                  material ? 16 : 20,
                  12,
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: material
                          // Campo Material de Mornye: pastilla tonal
                          // radio 28 sin borde, anillo primario de
                          // 2 dp al enfocar. TextField (no SearchBar)
                          // para conservar el grupo TapRegion +117.
                          ? TextField(
                              controller: _controller,
                              focusNode: _focusNode,
                              textInputAction: TextInputAction.search,
                              onSubmitted: (_) => _submit(),
                              groupId: _searchTapGroup,
                              onTapOutside: (_) => _focusNode.unfocus(),
                              decoration: InputDecoration(
                                hintText: context.s.searchSongsArtistsLists,
                                hintStyle: TextStyle(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                prefixIcon: Icon(
                                  Icons.search,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                suffixIcon: _controller.text.isEmpty
                                    ? null
                                    : IconButton(
                                        icon: const Icon(Icons.clear),
                                        tooltip: context.s.clear,
                                        onPressed: _clear,
                                      ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(28),
                                  borderSide: BorderSide.none,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(28),
                                  borderSide: BorderSide.none,
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(28),
                                  borderSide: BorderSide(
                                    color: theme.colorScheme.primary,
                                    width: 2,
                                  ),
                                ),
                                filled: true,
                                fillColor:
                                    theme.colorScheme.surfaceContainerHigh,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 16,
                                ),
                              ),
                            )
                          : MornyeGlass.navigation(
                              radius: 26,
                              blurEnabled: glassEnabled,
                              // Dentro del contenido, sobre fondo uniforme:
                              // mismo material sin gastar una pasada de
                              // backdrop/lente por frame de scroll.
                              samplesBackdrop: false,
                              child: SizedBox(
                                height: 56,
                                child: TextField(
                                  controller: _controller,
                                  focusNode: _focusNode,
                                  textInputAction: TextInputAction.search,
                                  onSubmitted: (_) => _submit(),
                                  groupId: _searchTapGroup,
                                  onTapOutside: (_) => _focusNode.unfocus(),
                                  decoration: InputDecoration(
                                    hintText: context.s.searchSongsArtistsLists,
                                    hintStyle: TextStyle(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                    prefixIcon: PocoyiIcon(
                                      CupertinoIcons.search,
                                      size: 19,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                    prefixIconConstraints:
                                        const BoxConstraints.tightFor(
                                          width: 50,
                                          height: 56,
                                        ),
                                    suffixIcon: _controller.text.isEmpty
                                        ? null
                                        : IconButton(
                                            icon: const PocoyiIcon(
                                              CupertinoIcons
                                                  .clear_circled_solid,
                                            ),
                                            tooltip: context.s.clear,
                                            onPressed: _clear,
                                          ),
                                    suffixIconConstraints:
                                        const BoxConstraints.tightFor(
                                          width: 50,
                                          height: 56,
                                        ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(26),
                                      borderSide: BorderSide.none,
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(26),
                                      borderSide: BorderSide.none,
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(26),
                                      borderSide: BorderSide.none,
                                    ),
                                    filled: true,
                                    fillColor: Colors.transparent,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                      vertical: 16,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      child: _focusNode.hasFocus || _controller.text.isNotEmpty
                          ? TextButton(
                              onPressed: () {
                                _clear();
                                _focusNode.unfocus();
                              },
                              child: Text(
                                context.s.cancel,
                                style: material
                                    ? theme.textTheme.labelLarge?.copyWith(
                                        color: theme.colorScheme.primary,
                                        fontWeight: FontWeight.w700,
                                      )
                                    : TextStyle(
                                        fontSize: 17,
                                        color: theme.colorScheme.primary,
                                      ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ),
            if (_showSuggestions && query.isNotEmpty)
              SliverToBoxAdapter(
                child: TapRegion(
                  groupId: _searchTapGroup,
                  child: _SuggestionsCard(
                    query: query,
                    suggestions: _suggestions,
                    glassEnabled: glassEnabled,
                    onPick: _runQuery,
                    onFill: (text) {
                      _controller.text = text;
                      _controller.selection = TextSelection.collapsed(
                        offset: text.length,
                      );
                    },
                  ),
                ),
              )
            else if (!_searched && !_searching)
              if (recents.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _SearchEmptyState(
                    icon: CupertinoIcons.search,
                    title: context.s.searchIn('YouTube Music'),
                    message: context.s.searchEmptyHint,
                  ),
                )
              else ...<Widget>[
                SliverToBoxAdapter(
                  child: MaterialEntrance(
                    index: 0,
                    id: 'search:recents-header',
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        material ? 24 : 20,
                        material ? 32 : 8,
                        20,
                        12,
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                context.s.recents,
                                style: material
                                    ? theme.textTheme.titleLarge
                                    : theme.textTheme.titleMedium?.copyWith(
                                        color: theme.colorScheme.onSurface,
                                        fontWeight: FontWeight.w600,
                                      ),
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              ref.read(recentSearchesProvider.notifier).clear();
                            },
                            child: Text(
                              context.s.deleteAll,
                              style: material
                                  ? theme.textTheme.labelLarge?.copyWith(
                                      color: theme.colorScheme.error,
                                      fontWeight: FontWeight.w700,
                                    )
                                  : const TextStyle(
                                      color: Color(0xFFFF3B30),
                                      fontWeight: FontWeight.w600,
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: MaterialEntrance(
                    index: 1,
                    id: 'search:recents',
                    child: _RecentsCard(
                      recents: recents,
                      glassEnabled: glassEnabled,
                      onPick: _runQuery,
                      onDelete: (recent) => ref
                          .read(recentSearchesProvider.notifier)
                          .remove(recent),
                    ),
                  ),
                ),
              ]
            else if (_searching && _results.isEmpty)
              SliverToBoxAdapter(
                child: Column(
                  children: <Widget>[
                    const SizedBox(height: 20),
                    _IosLoadingPill(glassEnabled: glassEnabled),
                    const SizedBox(height: 20),
                    const _SearchSkeleton(),
                  ],
                ),
              )
            else if (_error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _SearchEmptyState(
                  icon: CupertinoIcons.exclamationmark_triangle,
                  title: context.s.searchFailed,
                  message: _error!,
                ),
              )
            else if (_results.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _SearchEmptyState(
                  icon: CupertinoIcons.search,
                  title: context.s.noResults,
                  message: context.s.noResultsFor(query),
                ),
              )
            else ...<Widget>[
              if (_searching)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: _IosLoadingPill(glassEnabled: glassEnabled),
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    material ? 16 : 20,
                    material ? 12 : 8,
                    material ? 16 : 20,
                    material ? 2 : 4,
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: <Widget>[
                        for (final chip in <({String id, String label})>[
                          (id: 'all', label: context.s.all),
                          (id: 'songs', label: context.s.songs),
                          (id: 'albums', label: context.s.albums),
                          (id: 'artists', label: context.s.artists),
                          (id: 'playlists', label: context.s.playlists),
                          if (_videos.isNotEmpty)
                            (id: 'videos', label: context.s.videos),
                        ]) ...<Widget>[
                          if (material)
                            // Chip Material de Mornye: pastilla sin
                            // borde ni palomita; elegido en
                            // secondaryContainer, quieto en
                            // surfaceContainerLow.
                            FilterChip(
                              label: Text(chip.label),
                              selected: _filter == chip.id,
                              showCheckmark: false,
                              shape: const StadiumBorder(),
                              side: BorderSide.none,
                              backgroundColor:
                                  theme.colorScheme.surfaceContainerLow,
                              selectedColor:
                                  theme.colorScheme.secondaryContainer,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 8,
                              ),
                              labelStyle: TextStyle(
                                fontSize: 14,
                                height: 20 / 14,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0.1,
                                color: _filter == chip.id
                                    ? theme.colorScheme.onSecondaryContainer
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                              onSelected: (_) {
                                HapticFeedback.selectionClick();
                                setState(() => _filter = chip.id);
                              },
                            )
                          else
                            MornyeFilterChip(
                              label: chip.label,
                              selected: _filter == chip.id,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _filter = chip.id);
                              },
                            ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              // Vista general (5.5): Artistas muestra 3 + "Ver todos";
              // Ver todos lleva a la sección de artistas completa.
              if ((_filter == 'all' || _filter == 'artists') &&
                  _artists.isNotEmpty) ...<Widget>[
                SliverToBoxAdapter(
                  child: MaterialEntrance(
                    index: 2,
                    id: 'search:artists',
                    child: _ResultSectionHeader(
                      title: context.s.artists,
                      trailingLabel: _filter == 'all' && _artists.length > 3
                          ? context.s.viewAll
                          : null,
                      onTrailingTap: () => setState(() => _filter = 'artists'),
                    ),
                  ),
                ),
                _collectionSliver(
                  _filter == 'all' ? _artists.take(3).toList() : _artists,
                  'search-artists',
                ),
              ],
              if ((_filter == 'all' || _filter == 'songs') &&
                  _songs.isNotEmpty) ...<Widget>[
                SliverToBoxAdapter(
                  child: MaterialEntrance(
                    index: 3,
                    id: 'search:songs',
                    child: _ResultSectionHeader(title: context.s.songs),
                  ),
                ),
                _songSliver(_songs),
              ],
              if ((_filter == 'all' || _filter == 'albums') &&
                  _albums.isNotEmpty) ...<Widget>[
                SliverToBoxAdapter(
                  child: MaterialEntrance(
                    index: 4,
                    id: 'search:albums',
                    child: _ResultSectionHeader(title: context.s.albums),
                  ),
                ),
                _collectionSliver(_albums, 'search-albums'),
              ],
              if ((_filter == 'all' || _filter == 'playlists') &&
                  _playlists.isNotEmpty) ...<Widget>[
                SliverToBoxAdapter(
                  child: MaterialEntrance(
                    index: 5,
                    id: 'search:playlists',
                    child: _ResultSectionHeader(title: context.s.playlists),
                  ),
                ),
                _collectionSliver(_playlists, 'search-playlists'),
              ],
              if ((_filter == 'all' || _filter == 'videos') &&
                  _videos.isNotEmpty) ...<Widget>[
                SliverToBoxAdapter(
                  child: MaterialEntrance(
                    index: 6,
                    id: 'search:videos',
                    child: _ResultSectionHeader(title: context.s.videos),
                  ),
                ),
                _songSliver(_videos),
              ],
              // 4.2: 16 de respiro + el despeje del cromo real dentro
              // de la deslizada: la última rola puede subir por encima
              // de la pastilla/barra y la deslizada llega hasta abajo.
              const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 16)),
            ],
            // Despeje en TODOS los estados (sugerencias, recientes,
            // vacío, error): el último contenido nunca queda bajo
            // la barra de secciones + reproductor.
            if (_showSuggestions || !_searched || _error != null)
              const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 16)),
          ],
        ),
        // Personita/foto pegada arriba: acompaña el scroll de Buscar.
        const PinnedProfileButton(),
      ],
    );
  }
}

/// +139 Material: Recientes/Sugerencias como corrida conectada
/// de Mornye (superficie propia por fila, hueco 2, radio 20/4,
/// icono plano 24). El vidrio sigue con su tarjeta de siempre.
class _MaterialQueryRows extends StatelessWidget {
  const _MaterialQueryRows({
    required this.count,
    required this.labelAt,
    required this.icon,
    required this.trailingIcon,
    required this.trailingTooltipAt,
    required this.onPickAt,
    required this.onTrailingAt,
  });

  final int count;
  final Widget Function(int index) labelAt;
  final IconData icon;
  final IconData trailingIcon;
  final String Function(int index) trailingTooltipAt;
  final ValueChanged<int> onPickAt;
  final ValueChanged<int> onTrailingAt;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < count; i++)
            _ConnectedRow(
              index: i,
              count: count,
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onPickAt(i);
                },
                splashColor: scheme.primary.withValues(alpha: 0.12),
                highlightColor: Colors.transparent,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 6, 4, 6),
                  child: Row(
                    children: <Widget>[
                      Icon(icon, size: 24, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 16),
                      Expanded(child: labelAt(i)),
                      IconButton(
                        icon: Icon(trailingIcon, size: 20),
                        color: scheme.onSurfaceVariant,
                        tooltip: trailingTooltipAt(i),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          onTrailingAt(i);
                        },
                      ),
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

/// Recientes con el mismo diseño que las sugerencias (1.0.6+62):
/// tarjeta de vidrio Mornye, filas agrupadas con lupa en círculo,
/// divisores y × para borrar cada consulta. Tocar vuelve a buscar.
class _RecentsCard extends StatelessWidget {
  const _RecentsCard({
    required this.recents,
    required this.glassEnabled,
    required this.onPick,
    required this.onDelete,
  });

  final List<String> recents;
  final bool glassEnabled;
  final ValueChanged<String> onPick;
  final ValueChanged<String> onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (isMaterialExpressive(context)) {
      return _MaterialQueryRows(
        count: recents.length,
        icon: Icons.history,
        trailingIcon: Icons.close,
        labelAt: (i) => Text(
          recents[i],
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyLarge,
        ),
        trailingTooltipAt: (_) => context.s.removeRecent,
        onPickAt: (i) => onPick(recents[i]),
        onTrailingAt: (i) => onDelete(recents[i]),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: MornyeGlass.navigation(
        radius: 26,
        blurEnabled: glassEnabled,
        samplesBackdrop: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (var i = 0; i < recents.length; i++) ...<Widget>[
              if (i > 0)
                Divider(
                  height: 0.5,
                  indent: 64,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
                ),
              Material(
                color: Colors.transparent,
                child: PocoyiPressable(
                  visualOnly: true,
                  pressedScale: 0.99,
                  highlightAlpha: 0.04,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onPick(recents[i]);
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: theme.colorScheme.primary.withValues(
                                alpha: 0.14,
                              ),
                            ),
                            child: PocoyiIcon(
                              CupertinoIcons.search,
                              size: 17,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              recents[i],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 17),
                            ),
                          ),
                          IconButton(
                            icon: const PocoyiIcon(
                              CupertinoIcons.xmark,
                              size: 16,
                            ),
                            color: theme.colorScheme.onSurfaceVariant,
                            tooltip: context.s.removeRecent,
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              onDelete(recents[i]);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Encabezado de sección de resultados (Mornye `_HomeSection`):
/// `titleMedium` w600, padding `fromLTRB(20, 16, 20, 12)`.
class _ResultSectionHeader extends StatelessWidget {
  const _ResultSectionHeader({
    required this.title,
    this.trailingLabel,
    this.onTrailingTap,
  });

  final String title;
  final String? trailingLabel;
  final VoidCallback? onTrailingTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final material = isMaterialExpressive(context);
    return Padding(
      // Encabezado plano Material: titleLarge en 24, 32 arriba y
      // 8 abajo (la corrida empieza 4 más abajo).
      padding: EdgeInsets.fromLTRB(
        material ? 24 : 20,
        material ? 32 : 16,
        material ? 8 : 20,
        material ? 8 : 12,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: material
                    ? theme.textTheme.titleLarge
                    : const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
              ),
            ),
          ),
          if (trailingLabel != null)
            GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                onTrailingTap?.call();
              },
              child: Text(
                trailingLabel!,
                style: material
                    ? theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      )
                    : TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Estado vacío / sin resultados / error (Mornye `EmptyState`):
/// icono 52 `onSurfaceVariant`, gap 16, título 22 w700, mensaje 17.
class _SearchEmptyState extends StatelessWidget {
  const _SearchEmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (isMaterialExpressive(context)) {
      // Estado de página Material de Mornye: insignia circular 56,
      // título titleLarge en negrita y una línea tranquila, sin caja.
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
                  child: PocoyiIcon(
                    icon,
                    size: 28,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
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
              icon,
              size: 52,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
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

/// Esqueleto de carga (Mornye `HomeSearchSkeleton`): filas con portada
/// y barras en `surfaceContainerHigh`, sin contenido inventado.
class _SearchSkeleton extends StatelessWidget {
  const _SearchSkeleton();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final material = isMaterialExpressive(context);
    final fill = material
        ? theme.colorScheme.surfaceContainerHighest
        : theme.colorScheme.surfaceContainerHigh;
    final rows = Column(
      children: <Widget>[
        for (var i = 0; i < 6; i++)
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: material ? 14 : 20,
              vertical: 7,
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: BorderRadius.circular(material ? 16 : 10),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Container(
                        height: 14,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: fill,
                          borderRadius: BorderRadius.circular(
                            material ? 999 : 7,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        height: 12,
                        width: 160,
                        decoration: BoxDecoration(
                          color: fill,
                          borderRadius: BorderRadius.circular(
                            material ? 999 : 6,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (!material) return rows;
    // Esqueleto en la misma corrida conectada que los resultados.
    return Column(
      children: <Widget>[
        for (var i = 0; i < 6; i++)
          _ConnectedRow(
            index: i,
            count: 6,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 16, 8),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Container(
                          height: 14,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: fill,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 12,
                          width: 160,
                          decoration: BoxDecoration(
                            color: fill,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Fila de álbum/playlist/artista en Buscar: portada (redonda si
/// es artista), título con E si aplica, subtítulo real y menú de
/// tres puntos de colección.
class _CollectionSearchRow extends ConsumerWidget {
  const _CollectionSearchRow({
    super.key,
    required this.item,
    required this.onTap,
    required this.heroTag,
  });

  final MediaItem item;
  final VoidCallback onTap;
  final String heroTag;

  String _subtitle(BuildContext context) {
    if (item.isArtist) {
      final subtitle = item.subtitle?.trim();
      return subtitle == null || subtitle.isEmpty ? context.s.artist : subtitle;
    }
    final parts = <String>[
      if (item.isAlbum)
        item.kind == 'single' ? context.s.single : context.s.album
      else if (item.isPlaylist)
        context.s.playlist,
      if (item.channel.isNotEmpty) item.channel,
      if (item.year != null) '${item.year}',
    ];
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final material = isMaterialExpressive(context);
    // Portada de fila Material de Mornye: 52, radio 10 (artista en
    // círculo mientras no haya forma cookie en el repo).
    final coverRadius = item.isArtist ? (material ? 26.0 : 28.0) : 10.0;
    final coverSize = material ? 52.0 : 56.0;
    return GestureDetector(
      onLongPressStart: (details) => showCollectionContextMenu(
        context,
        ref,
        item,
        anchor: details.globalPosition,
      ),
      child: Material(
        color: Colors.transparent,
        child: PocoyiPressable(
          visualOnly: true,
          pressedScale: material ? 1 : 0.99,
          highlightAlpha: 0.04,
          borderRadius: BorderRadius.circular(material ? 20 : 14),
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            borderRadius: BorderRadius.circular(material ? 20 : 14),
            splashColor: material
                ? theme.colorScheme.primary.withValues(alpha: 0.12)
                : null,
            highlightColor: material ? Colors.transparent : null,
            child: Padding(
              padding: material
                  ? const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8)
                  : const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
              child: Row(
                children: <Widget>[
                  // Sin boundary de portada: la fila ya va en el del
                  // delegate (1.0.3, capas duplicadas fuera).
                  CoverHero(
                    tag: heroTag,
                    radius: coverRadius,
                    otherRadius: item.isArtist ? 0 : 18,
                    imageUrl: item.thumbnailUrl,
                    child: CoverImage.forItem(
                      item,
                      width: coverSize,
                      height: coverSize,
                      borderRadius: BorderRadius.circular(coverRadius),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        ExplicitTitle(
                          title: item.title,
                          explicit: item.explicit,
                          style: material
                              ? theme.textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w500,
                                )
                              : const TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w500,
                                ),
                        ),
                        Text(
                          _subtitle(context),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: material
                              ? theme.textTheme.bodyMedium?.copyWith(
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
                  Builder(
                    builder: (buttonContext) => IconButton(
                      icon: material
                          ? const Icon(Icons.more_vert)
                          : const PocoyiIcon(CupertinoIcons.ellipsis, size: 23),
                      tooltip: context.s.moreOptions,
                      onPressed: () {
                        final box = buttonContext.findRenderObject();
                        final anchor = box is RenderBox
                            ? box.localToGlobal(box.size.center(Offset.zero))
                            : Offset(
                                MediaQuery.sizeOf(context).width - 32,
                                160,
                              );
                        showCollectionContextMenu(
                          context,
                          ref,
                          item,
                          anchor: anchor,
                        );
                      },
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

/// Sugerencias en vivo estilo iOS 27: tarjeta de vidrio Mornye con
/// filas agrupadas, lupa en círculo, lo ya escrito en negrita y
/// flecha para completar sin buscar todavía.
class _SuggestionsCard extends StatelessWidget {
  const _SuggestionsCard({
    required this.query,
    required this.suggestions,
    required this.glassEnabled,
    required this.onPick,
    required this.onFill,
  });

  final String query;
  final List<String> suggestions;
  final bool glassEnabled;
  final ValueChanged<String> onPick;
  final ValueChanged<String> onFill;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (suggestions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 28),
        child: _IosLoadingPill(glassEnabled: glassEnabled),
      );
    }
    if (isMaterialExpressive(context)) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: _MaterialQueryRows(
          count: suggestions.length,
          icon: Icons.search,
          trailingIcon: Icons.north_west,
          labelAt: (i) => _highlight(context, suggestions[i]),
          trailingTooltipAt: (i) => suggestions[i],
          onPickAt: (i) => onPick(suggestions[i]),
          onTrailingAt: (i) => onFill(suggestions[i]),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: MornyeGlass.navigation(
        radius: 26,
        blurEnabled: glassEnabled,
        samplesBackdrop: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (var i = 0; i < suggestions.length; i++) ...<Widget>[
              if (i > 0)
                Divider(
                  height: 0.5,
                  indent: 64,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
                ),
              Material(
                color: Colors.transparent,
                child: PocoyiPressable(
                  visualOnly: true,
                  pressedScale: 0.99,
                  highlightAlpha: 0.04,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onPick(suggestions[i]);
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: theme.colorScheme.primary.withValues(
                                alpha: 0.14,
                              ),
                            ),
                            child: PocoyiIcon(
                              CupertinoIcons.search,
                              size: 17,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(child: _highlight(context, suggestions[i])),
                          IconButton(
                            icon: const PocoyiIcon(
                              CupertinoIcons.arrow_up_left,
                              size: 19,
                            ),
                            color: theme.colorScheme.onSurfaceVariant,
                            tooltip: suggestions[i],
                            onPressed: () => onFill(suggestions[i]),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _highlight(BuildContext context, String text) {
    final theme = Theme.of(context);
    final lower = text.toLowerCase();
    final q = query.toLowerCase();
    final at = lower.indexOf(q);
    final base = isMaterialExpressive(context)
        ? (theme.textTheme.bodyLarge ?? const TextStyle(fontSize: 16))
        : const TextStyle(fontSize: 17);
    if (at < 0) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: base,
      );
    }
    return RichText(
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(
        style: base.copyWith(color: theme.colorScheme.onSurface),
        children: <TextSpan>[
          TextSpan(text: text.substring(0, at)),
          TextSpan(
            text: text.substring(at, at + q.length),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          TextSpan(text: text.substring(at + q.length)),
        ],
      ),
    );
  }
}

/// Carga estilo iOS: círculo de Cupertino dentro de pastilla de
/// vidrio. Cero barra lineal de Android.
class _IosLoadingPill extends StatelessWidget {
  const _IosLoadingPill({required this.glassEnabled});

  final bool glassEnabled;

  @override
  Widget build(BuildContext context) {
    if (isMaterialExpressive(context)) {
      return const Center(child: CircularProgressIndicator());
    }
    return Center(
      child: MornyeGlass.navigation(
        radius: 28,
        blurEnabled: glassEnabled,
        samplesBackdrop: false,
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: CupertinoActivityIndicator(radius: 14),
        ),
      ),
    );
  }
}
