import 'dart:async';

import 'core/perf/frame_boost.dart';

import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassBackdropGroup;

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:go_router/go_router.dart';

import 'core/discord/discord_presence.dart';
import 'core/l10n/app_strings.dart';
import 'core/providers/providers.dart';
import 'core/settings/app_settings.dart';
import 'core/theme/mornye_motion.dart';
import 'core/theme/material_expressive_theme.dart';
import 'core/theme/mornye_tokens.dart';
import 'core/models/media.dart';
import 'core/models/navigation_args.dart';
import 'core/session/session_restore.dart';
import 'features/album/album_page.dart';
import 'features/artist/artist_page.dart';
import 'features/library/library_pages.dart';
import 'features/library/library_song_page.dart';
import 'features/downloads/download_sheet.dart';
import 'features/desktop/desktop_shell.dart';
import 'features/downloads/downloads_screen.dart';
import 'features/home/edit_home_screen.dart';
import 'features/home/home_screen.dart';
import 'features/jam/jam_screen.dart';
import 'features/onboarding/initial_setup_screen.dart';
import 'features/player/player_screen.dart';
import 'features/radio/radio_mix_page.dart';
import 'features/radio/radio_screen.dart';
import 'features/search/search_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/transitions/transition_editor.dart';
import 'features/wrapped/wrapped_screen.dart';
import 'features/update/update_controller.dart';
import 'features/update/update_ui.dart';

import 'package:cached_network_image/cached_network_image.dart';

import 'widgets/cover_image.dart';
import 'widgets/desktop_platform.dart';
import 'widgets/mornye_bottom_bar.dart';
import 'widgets/mornye_chrome.dart';
import 'widgets/mornye_sheet.dart';
import 'features/player/mini_player.dart';
import 'widgets/section_fade_veil.dart';
import 'widgets/material_refresh.dart';

/// Scroll como Mornye de verdad en TODA la app (1.0.3, verificado
/// en mornyeapp/Mornye `lib/app.dart`, `_FluidScrollBehavior`): con
/// el estilo Mornye (vidrio) su física es
/// `BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())`
/// TAL CUAL, con la desaceleración normal de iOS. Su
/// `AndroidGlideScrollPhysics` (glide de Android + rebote) es solo
/// para el estilo Material en Android, no para el vidrio. Aquí
/// había `decelerationRate: fast` (5.6): el fling se moría antes,
/// había que deslizar más veces y la lista se sentía pesada al
/// lado de Mornye. Sin glow de overscroll y sin tope de fps (manda
/// el vsync: 90/120/144 Hz). La fluidez se sostiene con listas
/// perezosas sin cacheExtent inventado (Mornye no pone ninguno: el
/// default del viewport), portadas decodificadas al tamaño exacto
/// mostrado y el vidrio sin degradar al deslizar (1.0.3).
/// Página de go_router con steady-start (1.0.8+92 fluidez).
///
/// go_router crea la ruta por `Page.createRoute`; `CustomTransitionPage`
/// devuelve un `PageRouteBuilder` normal cuyo controlador arranca en el
/// mismo frame del toque, gastando el primer tramo de la curva en el
/// frame más pesado (construir la página). Mornye envuelve TODO en
/// `SteadyStartTicks`: el primer tick de vsync se descarta y la curva
/// arranca con el frame ya estabilizado. Aquí la ruta es
/// [SteadyPageRoute] con los mismos campos que go_router pasa.
class SteadyTransitionPage<T> extends CustomTransitionPage<T> {
  const SteadyTransitionPage({
    required super.child,
    required super.transitionsBuilder,
    super.transitionDuration = const Duration(milliseconds: 300),
    super.reverseTransitionDuration = const Duration(milliseconds: 300),
    super.maintainState = true,
    super.fullscreenDialog = false,
    super.opaque = true,
    super.barrierDismissible = false,
    super.barrierColor,
    super.barrierLabel,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  });

  @override
  Route<T> createRoute(BuildContext context) => SteadyPageRoute<T>(
    settings: this,
    fullscreenDialog: fullscreenDialog,
    maintainState: maintainState,
    opaque: opaque,
    barrierDismissible: barrierDismissible,
    barrierColor: barrierColor,
    barrierLabel: barrierLabel,
    transitionDuration: transitionDuration,
    reverseTransitionDuration: reverseTransitionDuration,
    pageBuilder: (context, animation, secondaryAnimation) => child,
    transitionsBuilder: transitionsBuilder,
  );
}

class PocoyiScrollBehavior extends MaterialScrollBehavior {
  const PocoyiScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;

  @override
  // En PC manda la rueda del ratón: arrastrar con el ratón no debe
  // desplazar listas (pelea con clics, sliders y selección). En
  // Android se conserva el arrastre táctil de siempre.
  Set<PointerDeviceKind> get dragDevices => isDesktopPlatform
      ? <PointerDeviceKind>{
          PointerDeviceKind.trackpad,
          PointerDeviceKind.stylus,
        }
      : <PointerDeviceKind>{
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.trackpad,
          PointerDeviceKind.stylus,
        };
}

/// App raíz: tema PocoyiTUBE (paleta exacta del Kotlin) + navegación.
///
/// Pestañas (fase 3.3): Inicio, Biblioteca, Buscar. Los Ajustes ya no
/// son pestaña: se abren con el icono de personita del encabezado del
/// inicio, en una hoja deslizante estilo Mornye. La barra inferior es
/// la de Mornye en dos estados (normal + compacta al bajar) con la
/// pastilla del reproductor y la píldora de selección arrastrable.
class PocoyiTubeApp extends ConsumerWidget {
  const PocoyiTubeApp({super.key});

  /// Router real de la app, expuesto para probar que rutas raíz
  /// como /dj sí están registradas (+113: Page Not Found en A07
  /// porque el paquete +112 no incluyó este archivo).
  static GoRouter get router => _router;

  static final GoRouter _router = GoRouter(
    // 1.0.9+99: reabrir donde quedó (Buscar/Biblioteca/Radio…).
    initialLocation: switch (SessionStore.current?.tabIndex ?? 0) {
      1 => '/radio',
      2 => '/library',
      3 => '/search',
      _ => '/home',
    },
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            _Shell(navigationShell: navigationShell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/home',
                builder: (context, state) => const HomeScreen(),
              ),
              ..._detailRoutes(),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/radio',
                builder: (context, state) => const RadioScreen(),
              ),
              ..._detailRoutes(),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              // Biblioteca es la raíz de la pestaña; Descargas y el
              // detalle de rola viven en la MISMA rama: la barra y el
              // mini-reproductor siguen visibles y atrás vuelve a
              // Biblioteca (5.5).
              GoRoute(
                path: '/library',
                builder: (context, state) => const DownloadsScreen(),
              ),
              GoRoute(
                path: '/downloads',
                pageBuilder: (context, state) =>
                    _libraryPage(context, state, const DownloadsPage()),
              ),
              GoRoute(
                path: '/library-song',
                pageBuilder: (context, state) {
                  final args = state.extra as LibrarySongArgs?;
                  return _detailPage(
                    context,
                    state,
                    args == null
                        ? const AlbumPageNoArgs()
                        : LibrarySongPage(args: args),
                  );
                },
              ),
              ..._detailRoutes(),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/search',
                builder: (context, state) => const SearchScreen(),
              ),
              ..._detailRoutes(),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/edit-home',
        // 5.10: misma animación de entrada que los demás menús
        // (derecha a izquierda con su fondo, _libraryPage); antes
        // era la transición por defecto y entraba sin el
        // movimiento del resto de la app.
        pageBuilder: (context, state) =>
            _libraryPage(context, state, const EditHomeScreen()),
      ),
      GoRoute(
        path: '/player',
        pageBuilder: (context, state) => SteadyTransitionPage<void>(
          fullscreenDialog: true,
          // 5.5: ruta NO opaca y sin barrier. Al abrir, cerrar o
          // arrastrar el reproductor hacia abajo se ve el contenido
          // real de la app detrás (como Mornye), no un fondo negro
          // sólido: con `opaque: true` (el default) la ruta de
          // abajo dejaba de pintarse y el hueco era negro de
          // ventana. El fondo del reproductor ya es opaco a pantalla
          // completa en reposo, así que nada se transparenta mal.
          opaque: false,
          barrierColor: Colors.transparent,
          maintainState: true,
          transitionDuration: MornyeMotion.sheetEnter,
          reverseTransitionDuration: MornyeMotion.playerClose,
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            // Apertura con slow spring 500 ms / 0 (Mornye): la superficie
            // nunca rebasa sus límites. `reverseTransitionDuration` sigue
            // en 300 ms (playerClose).
            // Curva creada una vez (MornyeSlideTransition): crear el
            // CurvedAnimation aquí registraba un listener por tick.
            return MornyeSlideTransition(
              animation: animation,
              begin: const Offset(0, 1),
              curve: MornyeMotion.slowCurve,
              reverseCurve: Curves.easeInCubic,
              child: child,
            );
          },
          child: const PlayerScreen(),
        ),
      ),
    ],
  );

  /// 5.7: detalle de canción de Biblioteca, playlist, artista y
  /// álbum (y subpáginas de Biblioteca) viven DENTRO de cada rama
  /// del shell: la barrita de secciones y el mini-reproductor
  /// siguen visibles al entrar, y atrás vuelve a la pestaña.
  /// 1.0.8+94: Ajustes también vive en la rama (orden de
  /// Linejaque: reproductor y secciones visibles en Ajustes);
  /// fuera queda solo el reproductor completo.
  static List<RouteBase> _detailRoutes() => <RouteBase>[
    GoRoute(
      // Álbum/playlist (5.5). `/album` queda como alias.
      path: '/collection',
      pageBuilder: (context, state) {
        final args = state.extra as CollectionPageArgs?;
        return _detailPage(
          context,
          state,
          args == null ? const AlbumPageNoArgs() : AlbumPage(args: args),
        );
      },
    ),
    GoRoute(
      path: '/album',
      pageBuilder: (context, state) {
        final args = state.extra as AlbumPageArgs?;
        return _detailPage(
          context,
          state,
          args == null ? const AlbumPageNoArgs() : AlbumPage(args: args),
        );
      },
    ),
    GoRoute(
      // 1.0.9+102: página del mix de Radio como BitChord.
      path: '/radio-mix',
      pageBuilder: (context, state) {
        final item = state.extra as MediaItem?;
        return _detailPage(
          context,
          state,
          item == null ? const AlbumPageNoArgs() : RadioMixPage(item: item),
        );
      },
    ),
    GoRoute(
      path: '/artist',
      pageBuilder: (context, state) {
        final args = state.extra as ArtistPageArgs?;
        return _detailPage(
          context,
          state,
          args == null ? const AlbumPageNoArgs() : ArtistPage(args: args),
        );
      },
    ),
    GoRoute(
      path: '/playlists',
      pageBuilder: (context, state) =>
          _libraryPage(context, state, const UserPlaylistsPage()),
    ),
    GoRoute(
      path: '/favorites',
      pageBuilder: (context, state) =>
          _libraryPage(context, state, const SavedItemsPage(wishlist: false)),
    ),
    GoRoute(
      path: '/wishlist',
      pageBuilder: (context, state) =>
          _libraryPage(context, state, const SavedItemsPage(wishlist: true)),
    ),
    GoRoute(
      path: '/library-artists',
      pageBuilder: (context, state) =>
          _libraryPage(context, state, const LibraryArtistsPage()),
    ),
    GoRoute(
      path: '/library-albums',
      pageBuilder: (context, state) =>
          _libraryPage(context, state, const LibraryAlbumsPage()),
    ),
    GoRoute(
      path: '/jam',
      pageBuilder: (context, state) =>
          _libraryPage(context, state, const JamScreen()),
    ),
    GoRoute(
      path: '/wrapped',
      pageBuilder: (context, state) =>
          _libraryPage(context, state, const WrappedScreen()),
    ),
    GoRoute(
      path: '/library-songs',
      pageBuilder: (context, state) =>
          _libraryPage(context, state, const LibrarySongsPage()),
    ),
    GoRoute(
      // 1.0.8+94: misma entrada de antes (sube 0.06, steady-start)
      // pero dentro de la rama: las pastillas del shell quedan
      // encima, funcionales, y el scroll de Ajustes alimenta la
      // división/unión como en Inicio/Biblioteca/Buscar.
      path: '/settings',
      pageBuilder: (context, state) => SteadyTransitionPage<void>(
        key: state.pageKey,
        transitionDuration: const Duration(milliseconds: 340),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            MornyeSlideTransition(
              animation: animation,
              begin: const Offset(0, 0.06),
              child: ColoredBox(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: child,
              ),
            ),
        child: const SettingsPage(),
      ),
    ),
  ];

  /// Transición de detalle (álbum/playlist/artista/rola de
  /// Biblioteca): la portada vuela con Hero y la pantalla SOLO se
  /// desvanece, sin desplazarse (5.6, vuelo continuo). Antes la
  /// página subía 0.035 mientras la portada volaba: el rectángulo
  /// destino se movía durante el vuelo y al aterrizar la portada
  /// saltaba a su sitio final (el "teletransporte"). Sin
  /// desplazamiento el destino está quieto desde el primer frame,
  /// el vuelo aterriza exacto en tamaño y posición, y al volver
  /// hace el camino inverso igual de continuo. Sin blur nuevo
  /// durante el vuelo. Con "reducir animaciones", duración cero
  /// (sin vuelo ni fade).
  static Page<void> _detailPage(
    BuildContext context,
    GoRouterState state,
    Widget child,
  ) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return SteadyTransitionPage<void>(
      key: state.pageKey,
      transitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 340),
      reverseTransitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 340),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        // 1.0.8+92 fluidez: sin FadeTransition. Fundir la página
        // entera pone un saveLayer de pantalla completa sobre el
        // vidrio en cada frame de la transición (lo que Mornye
        // evita: Opacity sobre vidrio aísla el backdrop). Entra
        // deslizando con su fondo, composición pura.
        return MornyeSlideTransition(
          animation: animation,
          begin: const Offset(0.06, 0),
          // 5.10: el fondo viaja CON el contenido. Las páginas de
          // detalle/Biblioteca no traen fondo opaco propio (su
          // CustomScrollView es transparente sobre el Scaffold del
          // shell): en la transición los elementos se deslizaban
          // sobre el menú anterior y el fondo "llegaba" al final.
          // Con el ColoredBox dentro de la transición, todo entra
          // junto, fondo incluido, como los demás menús.
          child: ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: child,
          ),
        );
      },
      child: child,
    );
  }

  /// Transición de las pantallas del menú de Biblioteca (Listas,
  /// Artistas, Álbumes, Canciones, Descargas, Favoritos, Lista de
  /// deseos): entran de derecha a izquierda (5.6), deslizamiento
  /// profesional con fade corto y easeOutCubic; al volver salen
  /// hacia la derecha. Sin Hero en estas rutas, así que el
  /// desplazamiento no pelea con ningún vuelo. Con "reducir
  /// animaciones", duración cero.
  static Page<void> _libraryPage(
    BuildContext context,
    GoRouterState state,
    Widget child,
  ) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return SteadyTransitionPage<void>(
      key: state.pageKey,
      transitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 340),
      reverseTransitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 320),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        // 1.0.8+92: sin fundido de página entera (saveLayer sobre
        // el vidrio cada frame); el deslizamiento con fondo ya da
        // la entrada, como Mornye.
        return MornyeSlideTransition(
          animation: animation,
          begin: const Offset(0.12, 0),
          // 5.10: fondo opaco dentro de la transición (ver
          // _detailPage). Descargas y demás pantallas del menú
          // de Biblioteca no traen fondo propio: primero salían
          // los elementos sobre el menú anterior y luego el
          // fondo. Ahora entra todo junto.
          child: ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: child,
          ),
        );
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(updateControllerProvider);
    final language = ref.watch(appLanguageProvider);
    final setupCompleted = ref.watch(initialSetupCompletedProvider);
    final material = ref.watch(effectiveMaterialProvider);
    final colorMode = ref.watch(materialColorModeProvider);
    final materialSeed = Color(ref.watch(materialSeedProvider));
    // 1.0.6+61: AutoMix y transiciones creadas ya NO se instancian
    // en el build raíz: su carga (prefs + empuje al motor por canal)
    // competía con el primer frame. El shell los instancia tras el
    // primer frame (ver _ShellState.initState).
    // Sin alternador de temas (cancelado por el usuario): la app
    // sigue el tema del sistema. El idioma sí es ajuste (5.4): del
    // dispositivo o fijado, aplicado en vivo por MaterialApp.
    const delegates = <LocalizationsDelegate<dynamic>>[
      GlobalMaterialLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ];
    const supported = <Locale>[Locale('es'), Locale('en')];
    Locale resolveLocale(Locale? locale, Iterable<Locale> supportedLocales) {
      // Solo idiomas completos: español e inglés. Un dispositivo en
      // otro idioma cae a español, el idioma de origen de la app.
      return locale?.languageCode == 'en'
          ? const Locale('en')
          : const Locale('es');
    }

    Widget builder(BuildContext context, Widget? child) {
      // +144: las listas que siguen tras el dedo mantienen el
      // hint de rendimiento (FrameBoost, como Mornye).
      final content = FrameBoostScrolls(
        child: child ?? const SizedBox.shrink(),
      );
      if (!update.isForced) return content;
      return Stack(
        children: <Widget>[
          content,
          const Positioned.fill(child: ForcedUpdateScreen()),
        ],
      );
    }

    // Configuración inicial de una sola vez (5.4): primer arranque
    // o actualización sin bandera. Al completarla se guarda la
    // bandera y entra Inicio; nunca vuelve a salir.
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        // Semilla elegida manda salvo modo dinámico explícito: antes
        // el dinámico de Android pisaba la semilla y el color no cambiaba.
        final useDynamic = colorMode == MaterialColorMode.dynamic;
        final lightTheme = material
            ? MaterialExpressiveTheme.build(
                (useDynamic ? lightDynamic : null) ??
                    ColorScheme.fromSeed(seedColor: materialSeed),
              )
            : PocoyiTheme.light;
        final darkTheme = material
            ? MaterialExpressiveTheme.build(
                (useDynamic ? darkDynamic : null) ??
                    ColorScheme.fromSeed(
                      seedColor: materialSeed,
                      brightness: Brightness.dark,
                    ),
              )
            : PocoyiTheme.dark;
        if (!setupCompleted) {
          return MaterialApp(
            scrollBehavior: const PocoyiScrollBehavior(),
            title: 'PocoyiTUBE Music',
            debugShowCheckedModeBanner: false,
            theme: lightTheme,
            darkTheme: darkTheme,
            themeMode: ThemeMode.system,
            locale: language.locale,
            supportedLocales: supported,
            localizationsDelegates: delegates,
            localeResolutionCallback: resolveLocale,
            home: const InitialSetupScreen(),
            builder: builder,
          );
        }
        return MaterialApp.router(
          scrollBehavior: const PocoyiScrollBehavior(),
          title: 'PocoyiTUBE Music',
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          darkTheme: darkTheme,
          themeMode: ThemeMode.system,
          locale: language.locale,
          supportedLocales: supported,
          localizationsDelegates: delegates,
          localeResolutionCallback: resolveLocale,
          routerConfig: _router,
          builder: builder,
        );
      },
    );
  }
}

/// Shell con la barra inferior de Mornye en dos estados.
///
/// El scroll de cada pestaña pliega la barra (MornyeChrome); al
/// minimizarse el reproductor, la pastilla baja con el spring de
/// aterrizaje (dip) que dispara `landingDipProvider`.
class _Shell extends ConsumerStatefulWidget {
  const _Shell({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  // Iconos estilo iOS 27: los mismos glifos Cupertino (SF Symbols) que
  // usa Mornye en su barra (main_shell.dart:890-936) y los mismos que
  // BitChord dibuja a mano en su set propio (BitChordIcons). Nada de
  // iconos Material en la navegación.
  static const List<({String label, IconData icon, IconData activeIcon})>
  _tabs = <({String label, IconData icon, IconData activeIcon})>[
    (
      label: '',
      icon: CupertinoIcons.house,
      activeIcon: CupertinoIcons.house_fill,
    ),
    (
      label: '',
      icon: CupertinoIcons.antenna_radiowaves_left_right,
      activeIcon: CupertinoIcons.antenna_radiowaves_left_right,
    ),
    (
      label: '',
      // Biblioteca tipo pila/librería (captura 5.5). El SDK no trae
      // square_stack_fill (verificado en cupertino icons): activa
      // se distingue por el rojo de Mornye, mismo glifo.
      icon: CupertinoIcons.square_stack,
      activeIcon: CupertinoIcons.square_stack,
    ),
    (label: '', icon: CupertinoIcons.search, activeIcon: CupertinoIcons.search),
  ];

  @override
  ConsumerState<_Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<_Shell> with TickerProviderStateMixin {
  late final MornyeChrome _chrome;
  late final AnimationController _dip;

  /// Apaga el estado "deslizando" un poco después del ScrollEnd
  /// (5.1 fluidez): el vidrio vuelve a lente completa al parar.

  /// Suscripción al enlace compartido (ACTION_SEND en caliente).
  StreamSubscription<String>? _shareSubscription;

  /// Anti doble-apertura de la hoja de descarga por compartir.
  bool _shareSheetOpen = false;

  /// 5.9: calentamiento del vidrio en reposo (ver [_warmUp]).
  bool _warmingGlass = false;

  /// 1.0.8+92: destinos de la barra cacheados por idioma. El
  /// Consumer de la barra se reconstruye en cada volteo
  /// colapsar/expandir; recrear la lista y sus records ahí era
  /// trabajo en el frame que dispara la división.
  List<({String label, IconData icon, IconData activeIcon})>? _destinations;
  String? _destinationsKey;
  bool _warmedUp = false;

  @override
  void initState() {
    super.initState();
    _chrome = MornyeChrome(
      (collapsed) => ref.read(chromeCollapsedProvider.notifier).set(collapsed),
    );
    _dip = AnimationController.unbounded(vsync: this)..value = 0;
    // Revisión de actualización SOLO al entrar a la aplicación
    // (1.0.1): una vez en este arranque, solo oficiales. No se
    // repite al reanudar ni al cambiar de sección, y Ajustes ya
    // no tiene botón manual. Espera corta para no competir con
    // la carga de Inicio al abrir.
    Future<void>.delayed(const Duration(seconds: 6), () {
      if (mounted) {
        ref.read(updateControllerProvider.notifier).checkUpdate();
      }
    });
    // Fase 4.0: importar las descargas de la versión Kotlin (una sola
    // vez, con bandera en DataStore) + abrir la hoja de descarga si
    // la app se abrió compartiendo un link de YouTube (arranque en
    // frío). El compartir en caliente llega por `shareUrlStream`.
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleLaunchShare());
    // 1.0.9+99: restaurar rola/cola/posición/radio en pausa si
    // el proceso murió; si el servicio seguía vivo, el host no
    // toca nada. Sin autoplay sorpresivo.
    // 1.0.9+102: restaurar tras una espera corta. Crear el
    // reproductor/servicio en el primer frame competía con la
    // primera pintura; la canción sigue quedando como estaba,
    // en pausa, sin autoplay.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 450), () {
        final snapshot = SessionStore.current;
        if (!mounted || snapshot == null || !snapshot.hasTrack) return;
        unawaited(
          ref.read(hostChannelProvider).restoreSession(snapshot.toJson()),
        );
      });
    });
    _shareSubscription = ref
        .read(hostChannelProvider)
        .shareUrlStream
        .listen(_openShareSheet);
    // 1.0.6+61: ajustes que se empujan al motor (AutoMix y
    // transiciones creadas) tras el primer frame, no en el build
    // raíz: su carga de prefs + canal no compite con el arranque.
    // 1.0.9+102: AutoMix/transiciones/ecualizador/Discord se
    // instancian ya asentada la primera pantalla, no en el
    // primer frame: su carga de prefs + canal + red competía
    // con la apertura en el A07.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 1400), () {
        if (!mounted) return;
        ref.read(autoMixProvider);
        ref.read(customTransitionsProvider);
        ref.read(audioProcessingProvider);
        ref.read(discordPresenceProvider);
      });
    });
    // Calentar el vidrio poco después del primer frame (1.0.6+61:
    // antes tarea idle, que con Inicio cargando red/portadas podía
    // tardar segundos y la primera animación pagaba los shaders).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(seconds: 4), _warmUp);
    });
  }

  /// Primera entrada a otra sección sin trabón (5.9).
  ///
  /// Tras instalar una actualización, entrar por primera vez a
  /// Biblioteca o Buscar se trababa: esa pestaña se construye hasta
  /// que se pica (las ramas del shell son perezosas), sus datos se
  /// pedían en ese momento, las portadas decodificaban en frío y
  /// los shaders del vidrio/lente compilaban en primer uso, todo
  /// en el mismo frame del cambio de sección. Las siguientes
  /// entradas ya iban suaves porque la rama queda viva
  /// (indexedStack).
  ///
  /// Arreglo: en reposo tras arrancar se precargan los datos de
  /// Biblioteca/Buscar, se precachean las primeras portadas de
  /// Biblioteca y se pinta una superficie de vidrio diminuta
  /// escondida tras la barra unos frames para compilar los
  /// shaders. Nada bloquea el primer frame: es tarea idle y el
  /// vidrio de calentamiento se retira solo.
  void _warmUp() {
    if (!mounted || _warmedUp) return;
    _warmedUp = true;
    // Datos de las otras secciones, ya: al picarlas no hay espera
    // ni spinner ni salto de layout.
    ref.read(userLibraryProvider);
    ref.read(recentSearchesProvider);
    final sub = ref.listenManual(downloadsProvider, (previous, next) {
      final items = next.value;
      if (items == null) return;
      // Primeras portadas de Biblioteca a caché de imagen, al
      // decode EXACTO de la cuadrícula (1.0.3, como Mornye): si el
      // precache pidiera otro tamaño, la celda decodificaría otra
      // vez al entrar y el calentamiento no serviría. Mismo cálculo
      // de columnas/celda que `_RecentlyAddedSection`.
      final width = MediaQuery.sizeOf(context).width;
      final columns = isDesktopPlatform
          ? ((width - 280) / 230).floor().clamp(3, 6)
          : 2;
      final tileWidth = (width - 40 - 20 * (columns - 1)) / columns;
      final decodeWidth =
          (tileWidth * MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0))
              .round()
              .clamp(64, 512)
              .toInt();
      var count = 0;
      for (final item in items) {
        if (count >= 12) break;
        final url = item.thumbnailUrl?.trim();
        if (item.status != 'COMPLETED' || url == null || url.isEmpty) {
          continue;
        }
        if (!url.startsWith('http')) continue;
        count++;
        unawaited(
          precacheImage(
            CachedNetworkImageProvider(
              CoverImage.sizedCoverUrl(url, decodeWidth),
              maxWidth: decodeWidth,
            ),
            context,
          ).catchError((_) {}),
        );
      }
    }, fireImmediately: true);
    // La suscripción solo calienta: se cierra tras el primer dato
    // útil o a los pocos segundos, lo que pase primero. Sin Timer
    // en tests: la tarea idle ni siquiera corre ahí.
    Future<void>.delayed(const Duration(seconds: 8), sub.close);
    // Shaders del vidrio: superficie diminuta tras la barra.
    if (mounted) {
      setState(() => _warmingGlass = true);
      var frames = 0;
      void tick(Duration _) {
        if (!mounted) return;
        if (++frames >= 3) {
          setState(() => _warmingGlass = false);
        } else {
          WidgetsBinding.instance.addPostFrameCallback(tick);
        }
      }

      WidgetsBinding.instance.addPostFrameCallback(tick);
    }
  }

  List<({String label, IconData icon, IconData activeIcon})>
  _cachedDestinations(BuildContext context) {
    final key =
        '${context.s.home}|${context.s.radio}|${context.s.library}|${context.s.search}';
    if (_destinations == null || _destinationsKey != key) {
      _destinationsKey = key;
      _destinations = <({String label, IconData icon, IconData activeIcon})>[
        (
          label: context.s.home,
          icon: _Shell._tabs[0].icon,
          activeIcon: _Shell._tabs[0].activeIcon,
        ),
        (
          label: context.s.radio,
          icon: _Shell._tabs[1].icon,
          activeIcon: _Shell._tabs[1].activeIcon,
        ),
        (
          label: context.s.library,
          icon: _Shell._tabs[2].icon,
          activeIcon: _Shell._tabs[2].activeIcon,
        ),
        (
          label: context.s.search,
          icon: _Shell._tabs[3].icon,
          activeIcon: _Shell._tabs[3].activeIcon,
        ),
      ];
    }
    return _destinations!;
  }

  bool _handleScroll(ScrollNotification notification) {
    // 1.0.3: el vidrio ya no se degrada al deslizar (perdía el
    // borde 3D y al soltar saltaba el brillo). Solo queda el
    // plegado de la barra, que decide por eje en MornyeChrome.
    // 1.0.8+94: con el cromo fijado (Ver todo) el scroll no
    // acumula volteos escondidos que disparen al despinar.
    if (ref.read(chromePinnedProvider)) return false;
    return _chrome.handleScroll(notification);
  }

  @override
  void dispose() {
    _shareSubscription?.cancel();
    _dip.dispose();
    super.dispose();
  }

  Future<void> _handleLaunchShare() async {
    // 1.0.9+102: importar descargas viejas no es del arranque;
    // espera a que la app ya esté usable.
    unawaited(
      Future<void>.delayed(
        const Duration(seconds: 3),
        () => ref.read(hostChannelProvider).importKotlinDownloads(),
      ),
    );
    final url = await ref.read(hostChannelProvider).consumePendingShareUrl();
    if (url != null && url.isNotEmpty) _openShareSheet(url);
  }

  /// Abre la hoja de descarga flotante con los datos del video del
  /// enlace compartido (como el ShareOverlayActivity de Kotlin).
  Future<void> _openShareSheet(String url) async {
    if (_shareSheetOpen || !mounted) return;
    _shareSheetOpen = true;
    final details = await ref.read(hostChannelProvider).fetchVideoDetails(url);
    if (!mounted) {
      _shareSheetOpen = false;
      return;
    }
    if (details == null) {
      _shareSheetOpen = false;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.s.couldNotReadVideo)));
      return;
    }
    await showDownloadSheet(context, ref, track: details);
    _shareSheetOpen = false;
  }

  void _triggerDip() {
    _dip.value = 1.0;
    _dip.animateWith(
      MornyeMotion.spring(spring: MornyeSprings.landing, from: 1.0, to: 0.0),
    );
  }

  void _goBranch(int index) {
    final saved = SessionStore.current;
    SessionStore.update(
      SessionSnapshot(
        tabIndex: index,
        searchQuery: saved?.searchQuery ?? '',
        queue: saved?.queue ?? const [],
        currentIndex: saved?.currentIndex ?? 0,
        positionMs: saved?.positionMs ?? 0,
        durationMs: saved?.durationMs ?? 0,
        radioActive: saved?.radioActive ?? false,
        radioTitle: saved?.radioTitle,
      ),
    );
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Colapso/vidrio/Ajustes se observan solo en la barra inferior:
    // plegar la barra al deslizar no reconstruye todo el shell ni
    // las ramas (arquitectura Mornye: child fijo + barra aparte).
    // 1.0.6+61: el vidrio va puesto desde el primer frame (ver
    // GlassArmedNotifier); ya no hay armado tras el primer frame ni
    // la reconstrucción masiva que clavaba el arranque.
    ref.listen(landingDipProvider, (previous, next) {
      if (previous != next) _triggerDip();
    });
    // 1.0.8+94: sincronizar MornyeChrome al fijar/soltar el cromo
    // para que interno y provider no diverjan (colapso de golpe
    // al salir de Ver todo).
    ref.listen(chromePinnedProvider, (previous, next) {
      _chrome.sync(next ? false : ref.read(chromeCollapsedProvider));
    });
    // 1.0.9+99: guardar la foto de sesión (sección + rola/cola/
    // posición/radio) con throttle: solo si cambió la rola/cola
    // o la posición avanzó >=5 s. Escritura debounced en el store.
    ref.listen(playerStateProvider, (previous, next) {
      if (!next.hasTrack || next.queue.isEmpty) return;
      final saved = SessionStore.current;
      final sameTrack =
          saved != null &&
          saved.queue.isNotEmpty &&
          saved.currentIndex == next.currentIndex &&
          saved.queue.length == next.queue.length &&
          saved.queue[saved.currentIndex.clamp(0, saved.queue.length - 1)].id ==
              next.videoId;
      if (sameTrack && (next.positionMs - saved.positionMs).abs() < 5000) {
        return;
      }
      SessionStore.update(
        SessionSnapshot(
          tabIndex: widget.navigationShell.currentIndex,
          searchQuery: saved?.searchQuery ?? '',
          queue: next.queue.map((t) => t.toMediaItem()).toList(),
          currentIndex: next.currentIndex,
          positionMs: next.positionMs,
          durationMs: next.durationMs,
          radioActive: next.radioActive,
          radioTitle: next.radioTitle,
        ),
      );
    });
    // Discord Rich Presence (1.0.7): se instancia tras el primer
    // frame (ver initState), no en el build del arranque.
    // Fallo de reproducción: el motivo real se muestra, nunca
    // silencio (Windows lo manda en errorMessage al fallar la carga).
    ref.listen(playerStateProvider.select((s) => s.errorMessage), (
      previous,
      next,
    ) {
      if (next == null || next.isEmpty || next == previous) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(next), duration: const Duration(seconds: 6)),
      );
    });
    // Hay versión nueva (opcional): hoja de vidrio con Actualizar /
    // Ahora no. Cerrar la hoja por fuera equivale a "Ahora no".
    ref.listen(updateControllerProvider, (previous, next) {
      // Novedades tras actualizar: una vez, con "Entendido". Cerrar
      // la hoja por fuera también cuenta como entendido.
      if (next.whatsNewNotes != null && previous?.whatsNewNotes == null) {
        unawaited(
          showMornyeSheet<void>(context, child: const WhatsNewSheet()).then((
            _,
          ) {
            if (!mounted) return;
            final current = ref.read(updateControllerProvider);
            if (current.whatsNewNotes != null) {
              unawaited(
                ref
                    .read(updateControllerProvider.notifier)
                    .acknowledgeWhatsNew(),
              );
            }
          }),
        );
      }
      if (next.status == UpdateStatus.optional &&
          previous?.status != UpdateStatus.optional) {
        unawaited(
          showMornyeSheet<void>(
            context,
            child: const UpdateAvailableSheet(),
          ).then((_) {
            if (!mounted) return;
            final current = ref.read(updateControllerProvider);
            if (current.status == UpdateStatus.optional) {
              unawaited(
                ref.read(updateControllerProvider.notifier).dismissOptional(),
              );
            }
          }),
        );
      }
    });
    // Interfaz de PC: barra lateral + reproductor inferior de
    // escritorio. Android conserva el shell de teléfono de abajo.
    if (isDesktopPlatform) {
      return DesktopShell(navigationShell: widget.navigationShell);
    }
    // +137 Material del video de Mornye: barra inferior flotante
    // oscura y redondeada, destino elegido en pastilla clara con
    // icono y etiqueta, el resto solo iconos, y la pastilla se
    // desliza/expande al cambiar (MaterialFloatingNavBar). El
    // mini reproductor flota encima de la barra, sobre la
    // página. Nada de pastilla de vidrio recoloreada: la rama de
    // vidrio de abajo queda intacta.
    if (ref.watch(designStyleProvider) == DesignStyle.materialExpressive) {
      return Scaffold(
        extendBody: true,
        body: widget.navigationShell,
        bottomNavigationBar: Consumer(
          builder: (context, ref, _) {
            // Solo si hay canción: sin ella no queda hueco entre
            // la página y la barra, y el tick de posición no
            // reconstruye este cromo (select, como MiniPlayer).
            final hasTrack = ref.watch(
              playerStateProvider.select((state) => state.hasTrack),
            );
            return Offstage(
              offstage: ref.watch(transitionEditorOpenProvider),
              child: SafeArea(
                top: false,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: MornyeBarSizes.maxWidth,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          if (hasTrack) ...<Widget>[
                            const MaterialFloatingMiniPlayer(
                              child: MiniPlayer(),
                            ),
                            const SizedBox(height: 8),
                          ],
                          Center(
                            child: MaterialFloatingNavBar(
                              selectedIndex:
                                  widget.navigationShell.currentIndex,
                              onSelected: _goBranch,
                              destinations: <MaterialNavDestination>[
                                (
                                  label: context.s.home,
                                  icon: Icons.home_outlined,
                                  selectedIcon: Icons.home,
                                ),
                                (
                                  label: context.s.radio,
                                  icon: Icons.radio_outlined,
                                  selectedIcon: Icons.radio,
                                ),
                                (
                                  label: context.s.library,
                                  icon: Icons.library_music_outlined,
                                  selectedIcon: Icons.library_music,
                                ),
                                (
                                  label: context.s.search,
                                  icon: Icons.search,
                                  selectedIcon: Icons.search,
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
            );
          },
        ),
      );
    }
    return Scaffold(
      extendBody: true,
      body: NotificationListener<ScrollNotification>(
        onNotification: _handleScroll,
        // Fase 4.2: NADA recorta la pantalla de abajo, ni por la
        // pastilla de secciones (corrección del usuario, tercera
        // vez): el `Padding` inferior de la 4.1 achicaba el viewport
        // y dejaba hueco negro abajo. Ahora el contenido usa TODA
        // la pantalla (`extendBody: true`, la barra flota encima) y
        // el despeje vive DENTRO de la deslizada de cada pestaña
        // (último sliver/ítem con el alto del cromo real), así que
        // se desliza hasta el final sin recortar nada.
        // +147 causa raíz raster: el grupo +144 envolvía TODO el
        // tab stack. El paquete advierte no hacerlo: las pestañas
        // keep-alive cuentan como miembros y el cuerpo interfiere
        // con el cromo flotante; sin hoist cada superficie seguía
        // pagando copia de pantalla completa en Impeller (Meizu
        // 55 fps, raster 19.4 ms en Ahorro). Arquitectura Mornye/
        // GlassScaffold: cuerpo fuera del grupo, cromo flotante
        // hoisted (2 copias compartidas) y BackdropGroup de
        // Flutter para que BackdropFilter.grouped comparta clave.
        child: BackdropGroup(
          child: GlassBackdropGroup.hoisted(
            backdrop: Stack(
              children: <Widget>[
                widget.navigationShell,
                // Desvanecido de cambio de sección (5.1, corregido en
                // 5.2): velo que entra opaco y se apaga en 220 ms. La
                // 5.1 hacía forward(from: 1) y el velo quedaba opaco
                // para siempre (pantalla negra). SectionFadeVeil solo
                // existe mientras anima y tiene temporizador de
                // seguridad: nunca puede quedarse tapando el contenido.
                Positioned.fill(
                  child: SectionFadeVeil(
                    index: widget.navigationShell.currentIndex,
                    color: Theme.of(context).scaffoldBackgroundColor,
                  ),
                ),
                // 5.9 calentamiento de shaders del vidrio: superficie
                // diminuta escondida tras la barra inferior unos frames
                // en reposo, para que la primera entrada a otra sección
                // no compile la lente/blur en el frame del cambio.
                if (_warmingGlass)
                  Positioned(
                    left: 24,
                    bottom: 8,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: 0.01,
                        child: Consumer(
                          builder: (context, ref, _) => MornyeGlass.navigation(
                            radius: 24,
                            blurEnabled: ref.watch(
                              glassActuallyEnabledProvider,
                            ),
                            child: const SizedBox(width: 96, height: 48),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            overlay: // 1.0.8+94: la barra es OVERLAY del body, no slot
                // bottomNavigationBar. Con extendBody, el slot hacía
                // que Scaffold inyectara padding.bottom = alto de la
                // barra en el body: al dividirse (126→54) el
                // MediaQuery del contenido cambiaba CADA frame,
                // reconstruyendo dependientes y moviendo el extent
                // del scroll en pleno gesto — el lag de la división
                // en el A07. Como overlay, el morph solo anima la
                // barra; el contenido ni se entera. En Ajustes sí
                // salen reproductor y secciones; solo el creador de
                // transiciones sigue sin pastillas (keep-alive).
                Positioned(
                  left: 20,
                  right: 20,
                  // 1.0.8+96: SOLO viewPadding, sin viewInsets. El
                  // Scaffold ya encoge el body con el teclado
                  // (resizeToAvoidBottomInset), así que el fondo del
                  // body ES el borde superior del teclado; sumar
                  // viewInsets otra vez contaba el teclado dos veces
                  // y la barra salía disparada arriba, encimada sobre
                  // el buscador en Buscar. Así queda pegada abajo,
                  // sobre el teclado, y regresa suave al cerrarlo.
                  bottom: MediaQuery.viewPaddingOf(context).bottom,
                  child: Consumer(
                    builder: (context, ref, _) => Offstage(
                      // 1.0.8+94: keep-alive. Antes SizedBox.shrink desmontaba
                      // la barra entera y al volver se recreaban controller,
                      // MiniPlayer y vidrios en el frame de regreso.
                      offstage: ref.watch(transitionEditorOpenProvider),
                      child: TickerMode(
                        enabled: !ref.watch(transitionEditorOpenProvider),
                        child: AnimatedBuilder(
                          animation: _dip,
                          builder: (context, child) {
                            // Dip de la pastilla al aterrizar la portada: baja lo que el
                            // spring de cierre haya pasado (Mornye `landingDip`).
                            return Transform.translate(
                              offset: Offset(0, _dip.value * 12),
                              child: child,
                            );
                          },
                          child: SafeArea(
                            top: false,
                            bottom: false,
                            // 4.1: la barra va pegada hasta abajo (sin el margen
                            // flotante de 8 dp de la 4.0): el usuario pidió extender
                            // la navegación hasta el borde inferior, no recortar nada.
                            minimum: EdgeInsets.zero,
                            // 5.0 fluidez: la barra de vidrio (blur sobre el contenido
                            // que se desliza debajo) en su propia capa: su repintado no
                            // arrastra al resto y viceversa.
                            child: RepaintBoundary(
                              child: MornyeBottomBar(
                                collapsed: ref.watch(chromePinnedProvider)
                                    ? false
                                    : ref.watch(chromeCollapsedProvider),
                                destinations: _cachedDestinations(context),
                                selectedIndex:
                                    widget.navigationShell.currentIndex,
                                onSelected: _goBranch,
                                onHome: () => _goBranch(0),
                                onSearch: () => _goBranch(3),
                                // Bolita de la sección actual en compacto:
                                // expandir el menú completo sin cambiar de
                                // sección; al deslizar se encoge otra vez.
                                onExpand: _chrome.expand,
                                glassEnabled: ref.watch(
                                  glassActuallyEnabledProvider,
                                ),
                              ),
                            ),
                          ),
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
