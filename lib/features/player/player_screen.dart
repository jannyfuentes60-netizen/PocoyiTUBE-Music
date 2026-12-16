import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/media.dart';
import '../../core/models/navigation_args.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/mornye_motion.dart';
import '../../core/theme/mornye_tokens.dart';
import '../../widgets/desktop_platform.dart';
import '../../widgets/mornye_menu.dart';
import '../../widgets/mornye_sheet.dart';
import '../../widgets/song_actions.dart';
import '../downloads/download_sheet.dart';
import 'animated_artwork.dart';
import 'mixing_cover.dart';
import 'artwork_mesh.dart';
import 'audio_info_sheet.dart';
import 'audio_output_sheet.dart';
import 'synced_lyrics_view.dart';
import 'thin_slider.dart';
import 'up_next_sheet.dart';

/// Reproductor completo — PORT FIEL de Mornye, fase 3.4.
///
/// Medido fotograma por fotograma contra el vídeo de Mornye original
/// (`/tmp/mornye-frames/`) y contra su código real (`mornye_player_
/// layout.dart`, `player_playback_controls.dart`, `player_lyrics.dart`,
/// `mornye_player_actions_sheet.dart`, `mornye_player_queue.dart`,
/// `mornye_player_slider.dart`, `overflow_marquee.dart`,
/// `mornye_playback_button.dart`, `app_motion.dart`), con las
/// animaciones ORIGINALES afinadas para 90 fps en el A07 (mismos
/// springs, mismas trayectorias, mismas duraciones; sin rediseñar el
/// movimiento ni inventar animaciones nuevas).
///
/// * Fondo: degradado Mornye de dos tonos apagados del color fuente
///   de la portada, el mismo en las tres páginas.
/// * Arriba: tirador centrado 36×5 blanco 0.40 (el minimizar de
///   Mornye es ese tirador, no un chevron).
/// * Páginas **0 = portada, 1 = letra, 2 = Up Next** (Mornye). La
///   portada hace morph al header compacto de 72 dp con el panel
///   motion (standard 350/0): título 20→18, artista 18→16, estrella
///   24→28 dp. Sin puntos indicadores. El morph escala con
///   `Transform.scale` (Mornye): nunca interpola `fontSize` por
///   fotograma, así que el texto no se vuelve a medir mientras se
///   mueve.
/// * Portada radio **12**, escala **0.73 al pausar** (panel motion).
///   Hero `'now-playing-artwork'` compartido con la pastilla.
/// * Título **20 w600 lineHeight 1.2** con marquee de Mornye (hueco
///   32, pausa 3 s, 28 dp/s, bucle sin costura; en pausa descansa al
///   inicio), artista **18 alfa 0.72**, tira de la línea que suena
///   debajo (tap → letra), estrella + ⋯ (48 dp, icono 24; compacto
///   28) a la derecha. Badge E cuando el host mande el flag
///   explícito (hoy no lo manda: pendiente, ver TODO en el header).
/// * Seek: pista de **6 dp SIN perilla** (Mornye `MornyePlayerSlider`),
///   banda táctil 44 dp, inset 8; tiempos bodySmall onSurfaceVariant
///   levantados **-12 dp**, pastilla de formato entre ellos.
/// * Transporte: SOLO anterior / play-pausa / siguiente (shuffle y
///   repeat viven en la cola, no aquí), spaceEvenly, padding 32;
///   saltos **40 dp**, play **60 dp** sonando / **54 dp** en pausa
///   con objetivo táctil de **68 dp**; el glifo cambia con el spring
///   de reemplazo de Mornye (480 ms / 0.38, salida en 100 ms), press
///   0.95 + 0.72, y los saltos se estiran 7.9% al soltar (370 ms).
/// * Volumen: alto **44 dp**, pista 6 dp sin perilla, activo blanco
///   0.70, inactivo 0.12, bocinas 16 dp alfa 0.54.
/// * Fila inferior 72% del ancho, spaceBetween: [letra] [salida]
///   [A continuación]; seleccionado → fondo blanco 0.16. La salida
///   todavía no abre nada: el host no implementa
///   `showSystemOutputSwitcher` y el botón lo dice con un mensaje
///   honesto ("La salida de audio llega en fase 5").
/// * Fila "Playing on" 36 dp solo si alto ≥ 720 dp: Mornye la reserva
///   VACÍA en reposo (el vídeo no muestra texto ahí).
/// * Cierre por arrastre (Mornye): se cierra si se baja más del
///   **30%** de la altura o la velocidad supera **1 altura/s**, con
///   landing 500 ms / 0.22 + dip de la pastilla.
/// * Auto-ocultado de controles a los **5 s** en letra/cola.
/// * Menú ⋯ como MENÚ CONTEXTUAL anclado al botón (Mornye
///   `MornyePlayerActionsSheet`, denso, vidrio, glassMorph 480 ms /
///   0.22), atajos Favorito + Compartir arriba y grupos después, solo
///   con acciones reales; el botón ⋯ vuelve con `MornyeMenuReturn`.
/// * Se conserva: ruta `/player` (500 ms / 300 ms), Tempo y Sleep
///   timer reales, pastilla de formato solo para audio local.
enum PlayerPanel { cover, lyrics, queue }

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key});

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen>
    with SingleTickerProviderStateMixin {
  // El panel motion se construye una sola vez: el getter
  // `_panelMotion` corre la simulación de asentamiento
  // del spring en cada acceso, y el cover lo lee en cada fotograma
  // del arrastre de página.
  static final _panelMotion = MornyeMotion.panelMotion;

  late final PageController _pageController;
  late final AnimationController _dragAnim;

  /// El botón ⋯ vuelve a su sitio cuando el menú se cierra (Mornye
  /// `MornyeMenuReturn`: se comprime a 0.78 y rebota en 420 ms).
  final GlobalKey<_MenuReturnState> _menuReturnKey =
      GlobalKey<_MenuReturnState>();

  /// Progreso de página 0..2 (el dedo lo mueve por frames; los
  /// estados redondeados van por `_page`).
  final ValueNotifier<double> _pageProgress = ValueNotifier<double>(0);
  double _page = 0;
  bool _artistsExpanded = false;
  bool _seeking = false;
  double _seekValue = 0;
  bool _showVolume = true;

  /// Karaoke (1.0.8): nivel de voz 1 = original, 0 = instrumental.
  /// Estático para que sobreviva cerrar y abrir el reproductor.
  static double _karaokeVocal = 1;
  Timer? _sleepTimer;
  int? _sleepMinutes;

  /// Controles visibles (auto-ocultado a los 5 s en letra/cola, Mornye).
  bool _controlsVisible = true;
  Timer? _idleTimer;

  Color? _sourceColor;
  String? _sourceColorUrl;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _dragAnim = AnimationController.unbounded(vsync: this);
    _pageController.addListener(() {
      final page = _pageController.page;
      if (page == null) return;
      _pageProgress.value = page;
      final rounded = page.roundToDouble();
      if (rounded != _page) {
        setState(() => _page = rounded);
        _resetIdleTimer();
      }
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _dragAnim.dispose();
    _pageProgress.dispose();
    _sleepTimer?.cancel();
    _idleTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Al rotar de apaisado a portrait el PageView se recrea en la
    // página 0: si la pestaña era otra (letra/cola), se salta a ella
    // sin animar. Sin esto la cola quedaría seleccionada en estado
    // pero la portada visible. No corre durante un arrastre o una
    // animación de página en curso.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageController.hasClients) return;
      if (_pageController.position.isScrollingNotifier.value) return;
      final target = _page.round();
      if ((_pageController.page?.round() ?? 0) != target) {
        _pageController.jumpToPage(target);
      }
    });
  }

  void _minimize() {
    ref.read(landingDipProvider.notifier).trigger();
    Navigator.of(context).pop();
  }

  /// Abrir el artista desde el reproductor: primero el reproductor
  /// se baja suavemente con su animación de cierre, y ya abajo se
  /// busca y se abre el perfil. Nada aparece de repente encima.
  Future<void> _openArtistSmoothly(MediaItem item) async {
    final router = GoRouter.of(context);
    final host = ref.read(hostChannelProvider);
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    final errorMessage = context.s.couldNotOpenArtist;
    final artistLabel = context.s.artist;
    _minimize();
    await Future<void>.delayed(MornyeMotion.playerClose);
    final directId = item.artistBrowseId;
    final artist = directId != null && directId.isNotEmpty
        ? MediaItem(
            id: directId,
            title: item.channel,
            channel: artistLabel,
            browseId: directId,
            kind: 'artist',
            pageType: 'MUSIC_PAGE_TYPE_ARTIST',
          )
        : await resolveArtistItem(host, item);
    if (artist == null || (artist.browseId?.isEmpty ?? true)) {
      if (rootContext.mounted) {
        ScaffoldMessenger.of(
          rootContext,
        ).showSnackBar(SnackBar(content: Text(errorMessage)));
      }
      return;
    }
    router.push('/artist', extra: ArtistPageArgs(item: artist));
  }

  void _goToPage(PlayerPanel panel) {
    final motion = _panelMotion;
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        panel.index,
        duration: motion.duration,
        curve: motion.curve,
      );
      return;
    }
    // Apaisado: no hay PageView montado (el controlador no tiene
    // clientes y `animateToPage` tiraría); la pestaña cambia directo
    // por estado — el cuerpo apaisado hace crossfade con `_page`.
    setState(() {
      _page = panel.index.toDouble();
      _pageProgress.value = _page;
    });
    _resetIdleTimer();
  }

  String _formatDuration(int ms) {
    final totalSeconds = ms ~/ 1000;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  /// Auto-ocultado de controles a los 5 s (Mornye
  /// `PlayerControlsIdleHide`): fade con panel motion; al tocar
  /// vuelve y el temporizador reinicia. No se oculta en la portada
  /// ni mientras se arrastra el scrubber.
  void _resetIdleTimer() {
    // En PC los controles no se esconden: hay ratón y aire.
    if (isDesktopPlatform) return;
    _idleTimer?.cancel();
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    if (_page < 0.5 || _seeking) return;
    _idleTimer = Timer(MornyePlayer.idleHideDelay, () {
      if (!mounted) return;
      setState(() => _controlsVisible = false);
    });
  }

  void _updateSourceColor(String? thumbnailUrl) {
    if (thumbnailUrl == _sourceColorUrl) return;
    _sourceColorUrl = thumbnailUrl;
    if (thumbnailUrl == null || thumbnailUrl.isEmpty) {
      if (_sourceColor != null) setState(() => _sourceColor = null);
      return;
    }
    CoverPalette.averageColor(thumbnailUrl).then((color) {
      if (!mounted || _sourceColorUrl != thumbnailUrl) return;
      setState(() => _sourceColor = color);
    });
  }

  void _setSleepTimer(int? minutes) {
    _sleepTimer?.cancel();
    setState(() => _sleepMinutes = minutes);
    if (minutes == null) return;
    _sleepTimer = Timer(Duration(minutes: minutes), () {
      ref.read(hostChannelProvider).stopPlayback();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.s.timerStopped)));
      setState(() => _sleepMinutes = null);
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.s.timerSet(minutes))));
  }

  @override
  Widget build(BuildContext context) {
    // 5.8 papa: NO observar el estado entero. El ticker nativo emite
    // ~cada 250 ms con la posición y eso reconstruía TODO el
    // reproductor (portada, header, letra, fondo) 4 veces por
    // segundo. Aquí solo los campos que pinta el escenario; la
    // posición la observan aparte el cluster inferior y la tira de
    // letra, que son lo único que cambia por tick.
    ref.watch(
      playerStateProvider.select(
        (s) => (
          s.videoId,
          s.title,
          s.channel,
          s.thumbnailUrl,
          s.durationMs,
          s.isPlaying,
          s.explicit,
          s.isVideo,
          s.artistBrowseId,
          s.albumBrowseId,
          s.albumTitle,
        ),
      ),
    );
    final player = ref.read(playerStateProvider);
    final screenSize = MediaQuery.sizeOf(context);
    final isLandscape = screenSize.width > screenSize.height;

    _updateSourceColor(player.thumbnailUrl);

    final lyricsAsync = ref.watch(
      lyricsProvider((
        videoId: player.videoId,
        title: player.title ?? '',
        artist: player.channel ?? '',
        durationMs: player.durationMs,
      )),
    );
    final lyrics = lyricsAsync.value;

    return Theme(
      data: PocoyiTheme.dark,
      child: Listener(
        // Cualquier toque reinicia el temporizador de auto-ocultado.
        onPointerDown: (_) => _resetIdleTimer(),
        child: AnimatedBuilder(
          animation: _dragAnim,
          builder: (context, child) {
            // 5.5: la hoja se mueve SÓLIDA sobre el contenido de la
            // app (ruta no opaca): sin desvanecerla a fantasma ni
            // fondo negro detrás del arrastre, como Mornye.
            return Transform.translate(
              offset: Offset(0, _dragAnim.value),
              // Al bajar, la hoja muestra sus esquinas superiores
              // redondeadas sobre el contenido de atrás; en reposo
              // va a sangre completa, sin recorte.
              child: _dragAnim.value > 0.5
                  ? ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(28),
                      ),
                      child: child,
                    )
                  : child,
            );
          },
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Stack(
              children: <Widget>[
                // 1.0.4: portada a pantalla completa como la
                // referencia: imagen arriba y colores que continúan
                // abajo con blur; animada si el álbum tiene. En
                // letra/cola la capa nítida baja para leer el texto,
                // y en PC queda el blur de fondo sin estirar.
                Positioned.fill(
                  child: RepaintBoundary(
                    child: ValueListenableBuilder<double>(
                      valueListenable: _pageProgress,
                      builder: (context, progress, _) => Consumer(
                        builder: (context, ref, _) {
                          final mix = ref.watch(
                            playerStateProvider.select(
                              (s) => (
                                s.isMixing,
                                s.mixingNextThumbnailUrl,
                                s.mixingNextVideoId,
                                s.mixProgress,
                              ),
                            ),
                          );
                          return FullBleedArtworkBackground(
                            thumbnailUrl: player.thumbnailUrl,
                            videoId: player.videoId,
                            artist: player.channel ?? '',
                            album: player.albumTitle,
                            title: player.title ?? '',
                            isPlaying: player.isPlaying,
                            // Apaisado igual que PC: solo la
                            // continuación con blur de fondo. La capa
                            // nítida a todo el ancho se agrandaba
                            // detrás de los controles y rompía el
                            // acomodo; la portada nítida vive en su
                            // columna.
                            sharpOpacity: isDesktopPlatform || isLandscape
                                ? 0
                                : 1 - progress.clamp(0.0, 1.0) * 0.9,
                            nextThumbnailUrl: mix.$1 ? mix.$2 : null,
                            nextVideoId: mix.$1 ? mix.$3 : null,
                            mixProgress: mix.$1 ? mix.$4 : 0,
                          );
                        },
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  child: Column(
                    children: <Widget>[
                      _buildHandleRow(
                        landscape: isLandscape && !isDesktopPlatform,
                      ),
                      Expanded(
                        child: isDesktopPlatform
                            ? _buildDesktopBody(player: player, lyrics: lyrics)
                            : isLandscape
                            ? _buildLandscapeBody(
                                player: player,
                                lyrics: lyrics,
                              )
                            : _buildPortraitStage(
                                player: player,
                                lyrics: lyrics,
                              ),
                      ),
                      // Al ocultarse los controles en letra/cola, el
                      // cluster TAMBIÉN deja de ocupar su sitio: la
                      // letra se expande y llena ese espacio (Mornye:
                      // la letra ocupa lo rojo y la franja de abajo es
                      // la zona de toque para regresar los controles —
                      // cualquier toque ya los regresa vía
                      // `_resetIdleTimer` del Listener de arriba). En
                      // portada nunca se colapsa (ahí los controles no
                      // se ocultan). `AnimatedSize` anima el alto; el
                      // `ClipRect` recorta el desborde mientras se
                      // encoge y el fade/slide interno del cluster
                      // sigue corriendo.
                      // En apaisado los controles viven en la
                      // columna derecha del cuerpo, no a todo el
                      // ancho abajo sobre la portada.
                      if (!isDesktopPlatform && !isLandscape)
                        AnimatedSize(
                          duration: _panelMotion.duration,
                          curve: _panelMotion.curve,
                          alignment: Alignment.bottomCenter,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: _page >= 0.5 && !_controlsVisible
                                  ? 0
                                  : double.infinity,
                            ),
                            child: ClipRect(
                              child: Consumer(
                                builder: (context, ref, _) =>
                                    _buildBottomCluster(
                                      player: ref.watch(playerStateProvider),
                                    ),
                              ),
                            ),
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
    );
  }

  /// Tirador centrado 36×5 blanco 0.40 (Mornye: el título del AppBar
  /// es este tirador). El arrastre vertical aquí cierra con landing.
  /// En escritorio (ratón) deslizar es difícil: en vez de la barra
  /// va una X arriba a la derecha para cerrar/minimizar.
  Widget _buildHandleRow({bool landscape = false}) {
    if (isDesktopPlatform) {
      return SizedBox(
        height: 56,
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton(
              key: const ValueKey('player-close-x'),
              tooltip: context.s.close,
              onPressed: _minimize,
              style: IconButton.styleFrom(
                hoverColor: Colors.white.withValues(alpha: 0.12),
                backgroundColor: Colors.white.withValues(alpha: 0.08),
              ),
              icon: const Icon(Icons.close, color: Colors.white, size: 28),
            ),
          ),
        ),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: (_) => _startDrag(),
      onVerticalDragUpdate: (details) {
        _dragAnim.value = (_dragAnim.value + details.delta.dy).clamp(
          0.0,
          600.0,
        );
      },
      onVerticalDragEnd: (details) => _endDrag(details.primaryVelocity ?? 0),
      onVerticalDragCancel: () => _endDrag(0),
      child: SizedBox(
        // Apaisado: el alto es escaso (~360 dp en el A07); un
        // tirador de 56 empujaba la fila letra/cola fuera de
        // pantalla y no se podía entrar a los paneles.
        height: landscape ? 32 : 56,
        child: Center(
          child: IconButton(
            tooltip: context.s.minimize,
            onPressed: _minimize,
            icon: Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.40),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _startDrag() {
    // Si el spring de regreso seguía corriendo, el dedo manda: sin
    // esto el valor peleaba con la animación y el reproductor se
    // quedaba suspendido donde se soltó.
    _dragAnim.stop();
  }

  void _endDrag(double velocity) {
    // Con poquito deslizar hacia abajo ya baja (1.0.6 fixed): basta
    // unos dp de arrastre o soltar bajando; solo un aventón claro
    // hacia arriba lo regresa a su sitio, siempre con spring para
    // que nunca quede trabado a media pantalla.
    final height = MediaQuery.sizeOf(context).height;
    final progress = _dragAnim.value / height;
    final draggedDown =
        _dragAnim.value > MornyePlayer.dismissDistance ||
        progress > MornyePlayer.dismissProgress;
    if (velocity > MornyePlayer.dismissCancelVelocity &&
        (draggedDown || velocity > MornyePlayer.dismissVelocity)) {
      _minimize();
    } else {
      _dragAnim.animateWith(
        MornyeMotion.spring(
          spring: MornyeSprings.landing,
          from: _dragAnim.value,
          to: 0,
          velocity: velocity,
        ),
      );
    }
  }

  /// Escenario portrait: la portada hace morph al header compacto
  /// con el progreso de página (panel motion), y el panel de letra o
  /// cola entra con fade + slide 0.035 (Mornye `mornye_player_layout`
  /// + `AnimatedSwitcher` del panel).
  Widget _buildPortraitStage({
    required PlayerState player,
    required LyricsResult? lyrics,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final coverMax = MediaQuery.sizeOf(context).shortestSide >= 600
            ? MornyePlayer.coverMaxLarge
            : MornyePlayer.coverMaxPhone;
        final coverSize = (width - 48).clamp(
          0.0,
          (height - 8).clamp(0.0, coverMax),
        );
        // 1.0.4: ya no hay cuadrado simple en la página de portada
        // (la imagen llena el fondo). El rect grande solo ancla el
        // header abajo, sobre la continuación con blur, y el morph
        // a la carátula compacta de letra/cola.
        final fullRect = Rect.fromLTWH(
          (width - coverSize) / 2,
          (height - 132 - coverSize).clamp(8.0, height),
          coverSize,
          coverSize,
        );
        const compactRect = Rect.fromLTWH(
          MornyePlayer.contentInset,
          8,
          MornyePlayer.compactCover,
          MornyePlayer.compactCover,
        );
        return ValueListenableBuilder<double>(
          valueListenable: _pageProgress,
          builder: (context, progress, _) {
            // p = 0 en portada, 1 en letra, 2 en cola. Antes el
            // clamp era 0..1: la opacidad de la cola
            // `(p - 1).clamp(0, 1)` siempre era 0 y su IgnorePointer
            // (`p < 1.5`) siempre bloqueaba — la cola era
            // inalcanzable. El morph portada→compacto solo vive de
            // 0 a 1; de 1 a 2 la portada ya es el header compacto.
            final p = progress.clamp(0.0, 2.0);
            final morph = p.clamp(0.0, 1.0);
            final coverRect = Rect.lerp(fullRect, compactRect, morph)!;
            return Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                // El PageView ES la superficie de arrastre: sus
                // páginas son transparentes; el contenido visible
                // (morph + panel de letra/cola) vive encima y sigue
                // este mismo progreso. Sin él, `_pageController`
                // nunca se attacha a ningún scroll view y
                // `_goToPage` no mueve nada (el tap moría en
                // release). La letra y la cola viven montadas en el
                // Stack (no como páginas del PageView) para que el
                // timer de letra y su scroll sobrevivan al cambiar
                // de página — y para que el morph de la portada se
                // vea durante el arrastre en vez de deslizar fuera.
                Positioned.fill(
                  child: PageView(
                    controller: _pageController,
                    children: const <Widget>[
                      SizedBox.expand(),
                      SizedBox.expand(),
                      SizedBox.expand(),
                    ],
                  ),
                ),
                // Panel de letra / cola (debajo del header compacto).
                // Las dos páginas viven montadas y hacen crossfade con
                // el progreso: cambiar de letra a cola no desmonta la
                // letra (su timer y su scroll sobreviven).
                Positioned(
                  left: 0,
                  right: 0,
                  top: 8 + MornyePlayer.compactCover + 16,
                  bottom: 0,
                  child: IgnorePointer(
                    ignoring: p < 0.5,
                    child: Opacity(
                      // 5.6: el panel entra con retraso suave para
                      // no encimarse con el título/artista mientras
                      // el header todavía viaja a su sitio compacto
                      // (se veían duplicados/encimados a mitad del
                      // morph).
                      opacity: ((morph - 0.35) / 0.65).clamp(0.0, 1.0),
                      child: Transform.translate(
                        offset: Offset(0, 24 * (1 - morph)),
                        child: Stack(
                          children: <Widget>[
                            Opacity(
                              opacity: 1 - (p - 1).clamp(0.0, 1.0),
                              child: IgnorePointer(
                                ignoring: p >= 1.5,
                                child: RepaintBoundary(
                                  child: SyncedLyricsView(
                                    videoId: player.videoId,
                                    title: player.title ?? '',
                                    artist: player.channel ?? '',
                                    durationMs: player.durationMs,
                                  ),
                                ),
                              ),
                            ),
                            Opacity(
                              opacity: (p - 1).clamp(0.0, 1.0),
                              child: IgnorePointer(
                                ignoring: p < 1.5,
                                child: RepaintBoundary(
                                  child: UpNextPage(
                                    player: player,
                                    onPlayAt: (index) => ref
                                        .read(hostChannelProvider)
                                        .playAt(index),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Portada con morph + escala 0.73 al pausar.
                Positioned.fromRect(
                  rect: coverRect,
                  child: GestureDetector(
                    // En letra/cola, tocar la carátula chiquita regresa
                    // a la portada en grande con el morph (Mornye):
                    // `_goToPage` anima el `PageView` y la portada
                    // vuelve a su tamaño. En portada no hace nada.
                    onTap: () {
                      if (progress >= 0.5) {
                        _goToPage(PlayerPanel.cover);
                      }
                    },
                    onVerticalDragStart: (_) => _startDrag(),
                    onVerticalDragUpdate: (details) {
                      _dragAnim.value = (_dragAnim.value + details.delta.dy)
                          .clamp(0.0, 600.0);
                    },
                    onVerticalDragEnd: (details) =>
                        _endDrag(details.primaryVelocity ?? 0),
                    onVerticalDragCancel: () => _endDrag(0),
                    child: Hero(
                      tag: 'now-playing-artwork',
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(
                          end: player.isPlaying
                              ? 1.0
                              : MornyePlayer.coverPausedScale,
                        ),
                        duration: _panelMotion.duration,
                        curve: _panelMotion.curve,
                        builder: (context, scale, child) {
                          return Transform.scale(scale: scale, child: child);
                        },
                        child: Opacity(
                          // En portada manda el fondo a pantalla
                          // completa; el cuadrado solo aparece al
                          // morphar a header compacto.
                          opacity: morph.clamp(0.0, 1.0),
                          child: RepaintBoundary(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  MornyePlayer.coverRadius,
                                ),
                                boxShadow: const <BoxShadow>[
                                  BoxShadow(
                                    color: Colors.black38,
                                    blurRadius: 24,
                                    offset: Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  MornyePlayer.coverRadius,
                                ),
                                child: Container(
                                  color: PocoyiColors.darkSurfaceVariant,
                                  child: MixingCoverImage(
                                    url: player.thumbnailUrl,
                                    videoId: player.videoId,
                                    iconSize: 96,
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
                // Header (título + estrella + ⋯): abajo de la portada
                // en p=0 (left 28), junto al header compacto en p=1
                // (left 28 + 72 + 12 = 120); la tira de letra se
                // desvanece al abrir el panel.
                Positioned(
                  left:
                      28 +
                      (MornyePlayer.contentInset +
                              MornyePlayer.compactCover +
                              12 -
                              28) *
                          morph,
                  right: 28,
                  top:
                      fullRect.bottom +
                      20 +
                      (20 - (fullRect.bottom + 20)) * morph,
                  child: _buildHeader(
                    player: player,
                    lyrics: lyrics,
                    progress: morph,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Reproductor de PC: dos columnas con aire, no la hoja de
  /// teléfono estirada. Izquierda: portada grande, título/artista
  /// y controles centrados en una columna de 560 máx. Derecha:
  /// panel fijo de letra o cola con pestañas (hover + clic).
  /// Atajos: espacio, ←/→, L letra, Q cola, Esc cerrar.
  Widget _buildDesktopBody({
    required PlayerState player,
    required LyricsResult? lyrics,
  }) {
    final size = MediaQuery.sizeOf(context);
    // Tarjeta alta tipo referencia, sin estirar la portada.
    final coverSize = (size.height * 0.34).clamp(220.0, 380.0);
    final showQueue = _page >= 1.5;
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final host = ref.read(hostChannelProvider);
        switch (event.logicalKey) {
          case LogicalKeyboardKey.escape:
            _minimize();
          case LogicalKeyboardKey.space:
            host.togglePlay();
          case LogicalKeyboardKey.arrowRight:
            host.next();
          case LogicalKeyboardKey.arrowLeft:
            host.previous();
          case LogicalKeyboardKey.keyL:
            _goToPage(PlayerPanel.lyrics);
          case LogicalKeyboardKey.keyQ:
            _goToPage(PlayerPanel.queue);
          default:
            return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          size.width >= 1100 ? 56 : 28,
          4,
          size.width >= 1100 ? 56 : 28,
          28,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              flex: 5,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Hero(
                          tag: 'now-playing-artwork',
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(
                              end: player.isPlaying
                                  ? 1.0
                                  : MornyePlayer.coverPausedScale,
                            ),
                            duration: _panelMotion.duration,
                            curve: _panelMotion.curve,
                            builder: (context, scale, child) {
                              return Transform.scale(
                                scale: scale,
                                child: child,
                              );
                            },
                            child: RepaintBoundary(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  boxShadow: const <BoxShadow>[
                                    BoxShadow(
                                      color: Colors.black45,
                                      blurRadius: 36,
                                      offset: Offset(0, 14),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: SizedBox(
                                    width: coverSize,
                                    height: coverSize * 1.2,
                                    child: Container(
                                      color: PocoyiColors.darkSurfaceVariant,
                                      child: MixingCoverImage(
                                        url: player.thumbnailUrl,
                                        videoId: player.videoId,
                                        iconSize: 96,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        _buildHeader(player: player, lyrics: null, progress: 0),
                        const SizedBox(height: 12),
                        Consumer(
                          builder: (context, ref, _) => _buildBottomCluster(
                            player: ref.watch(playerStateProvider),
                            desktop: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 48),
            Expanded(
              flex: 5,
              child: Container(
                key: const ValueKey('desktop-player-panel'),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                        child: Row(
                          children: <Widget>[
                            _desktopPanelTab(
                              label: context.s.lyrics,
                              selected: !showQueue,
                              onTap: () => _goToPage(PlayerPanel.lyrics),
                            ),
                            const SizedBox(width: 8),
                            _desktopPanelTab(
                              label: context.s.upNext,
                              selected: showQueue,
                              onTap: () => _goToPage(PlayerPanel.queue),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Stack(
                          children: <Widget>[
                            Opacity(
                              opacity: showQueue ? 0.0 : 1.0,
                              child: IgnorePointer(
                                ignoring: showQueue,
                                child: RepaintBoundary(
                                  child: SyncedLyricsView(
                                    videoId: player.videoId,
                                    title: player.title ?? '',
                                    artist: player.channel ?? '',
                                    durationMs: player.durationMs,
                                  ),
                                ),
                              ),
                            ),
                            Opacity(
                              opacity: showQueue ? 1.0 : 0.0,
                              child: IgnorePointer(
                                ignoring: !showQueue,
                                child: RepaintBoundary(
                                  child: UpNextPage(
                                    player: player,
                                    onPlayAt: (index) => ref
                                        .read(hostChannelProvider)
                                        .playAt(index),
                                  ),
                                ),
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
          ],
        ),
      ),
    );
  }

  Widget _desktopPanelTab({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: _panelMotion.duration,
          curve: _panelMotion.curve,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? Colors.white.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: selected ? 1 : 0.65),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  /// Apaisado: dos columnas sobre la continuación con blur.
  /// Izquierda la portada cuadrada centrada, acotada al alto real
  /// disponible; derecha header, letra/cola y los controles en su
  /// columna. Antes la portada nítida de fondo se agrandaba a todo
  /// el ancho, la tarjeta quedaba chica arriba y el cluster inferior
  /// cruzaba toda la pantalla sobre la imagen.
  Widget _buildLandscapeBody({
    required PlayerState player,
    required LyricsResult? lyrics,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final leftWidth = constraints.maxWidth * 0.42;
        final coverSize = (leftWidth - 40)
            .clamp(0.0, constraints.maxHeight - 24)
            .clamp(0.0, 340.0);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(
              width: leftWidth,
              child: Center(
                child: Hero(
                  tag: 'now-playing-artwork',
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(
                      end: player.isPlaying
                          ? 1.0
                          : MornyePlayer.coverPausedScale,
                    ),
                    duration: _panelMotion.duration,
                    curve: _panelMotion.curve,
                    builder: (context, scale, child) {
                      return Transform.scale(scale: scale, child: child);
                    },
                    child: RepaintBoundary(
                      child: SizedBox(
                        key: const ValueKey('landscape-player-artwork'),
                        width: coverSize,
                        height: coverSize,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            MornyePlayer.coverRadius,
                          ),
                          child: Container(
                            color: PocoyiColors.darkSurfaceVariant,
                            child: MixingCoverImage(
                              url: player.thumbnailUrl,
                              videoId: player.videoId,
                              iconSize: 96,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 20, 8),
                child: Column(
                  children: <Widget>[
                    // Header compacto y sin tira de letra: en
                    // apaisado cada dp cuenta para que el panel
                    // de letra/cola tenga alto real.
                    _buildHeader(player: player, lyrics: null, progress: 1),
                    // Letra/cola en el hueco entre header y
                    // controles; en portada queda libre y los
                    // controles no se mueven al cambiar de página.
                    Expanded(
                      key: const ValueKey('landscape-player-panel'),
                      child: Stack(
                        children: <Widget>[
                          Opacity(
                            opacity: _page >= 0.5 && _page < 1.5 ? 1.0 : 0.0,
                            child: IgnorePointer(
                              ignoring: _page < 0.5 || _page >= 1.5,
                              child: RepaintBoundary(
                                child: SyncedLyricsView(
                                  videoId: player.videoId,
                                  title: player.title ?? '',
                                  artist: player.channel ?? '',
                                  durationMs: player.durationMs,
                                ),
                              ),
                            ),
                          ),
                          Opacity(
                            opacity: _page >= 1.5 ? 1.0 : 0.0,
                            child: IgnorePointer(
                              ignoring: _page < 1.5,
                              child: RepaintBoundary(
                                child: UpNextPage(
                                  player: player,
                                  compact: true,
                                  onPlayAt: (index) => ref
                                      .read(hostChannelProvider)
                                      .playAt(index),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Consumer(
                      builder: (context, ref, _) => KeyedSubtree(
                        key: const ValueKey('landscape-player-controls'),
                        child: _buildBottomCluster(
                          player: ref.watch(playerStateProvider),
                          compact: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Header de la rola (Mornye `_trackHeaderBuilder`): título 20 w600
  /// lineHeight 1.2 con marquee, artista 18 alfa 0.72, tira de la
  /// línea que suena debajo, estrella + ⋯ (48 dp, icono 24; compacto
  /// 28) a la derecha. En compacto los tamaños bajan a 18/16.
  ///
  /// El morph NO interpola `fontSize` por fotograma (eso vuelve a
  /// medir el texto en cada frame y tironea a 90 Hz): Mornye escala
  /// con `Transform.scale` — el título expandido (20) se encoge a
  /// 0.9 durante la transición y al reposar se cambia por el compacto
  /// (18) a tamaño nativo; los iconos crecen 24→28 con su propia
  /// escala. El mismo recorrido, sin rebotes ni re-layouts.
  Widget _buildHeader({
    required PlayerState player,
    required LyricsResult? lyrics,
    required double progress,
  }) {
    final p = progress.clamp(0.0, 1.0);
    final transitioning = p > 0.001 && p < 0.999;
    final compact = p >= 0.999;
    final titleSize = compact ? 18.0 : MornyePlayer.titleFontSize;
    final artistSize = compact ? 16.0 : MornyePlayer.artistFontSize;
    final iconSize = compact ? MornyePlayer.compactIconSize : 24.0;
    final textScale = transitioning ? (20 - 2 * p) / 20 : 1.0;
    final iconScale = transitioning ? (24 + 4 * p) / 24 : 1.0;
    final channel = player.channel ?? '';
    final artists = channel
        .split(RegExp(r'\s*,\s*|\s+&\s+|\s+ft\.?\s+|\s+feat\.?\s+'))
        .where((a) => a.isNotEmpty)
        .toList();
    final multiArtist = artists.length > 1;
    final artistText = _artistsExpanded || !multiArtist
        ? channel
        : '${artists.first} …';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(
              child: Transform.scale(
                scale: textScale,
                alignment: Alignment.centerLeft,
                filterQuality: transitioning ? FilterQuality.low : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    // Tocar el nombre de la rola en el encabezado
                    // compacto (letra/cola) regresa a la portada en
                    // grande con el morph (Mornye), igual que la
                    // carátula. En portada no hace nada; la estrella
                    // y el ⋯ son botones aparte y no se ven afectados.
                    GestureDetector(
                      onTap: p >= 0.5
                          ? () => _goToPage(PlayerPanel.cover)
                          : null,
                      child: _MarqueeText(
                        player.title ?? context.s.noTrack,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontSize: titleSize,
                          height: MornyePlayer.headerLineHeight,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                        explicit: player.explicit,
                        playing: player.isPlaying,
                      ),
                    ),
                    const SizedBox(height: 2),
                    GestureDetector(
                      onTap: multiArtist
                          ? () => setState(
                              () => _artistsExpanded = !_artistsExpanded,
                            )
                          : () => _openArtistSmoothly(_currentItem(player)),
                      child: Text(
                        artistText,
                        maxLines: _artistsExpanded ? null : 1,
                        overflow: _artistsExpanded
                            ? TextOverflow.visible
                            : TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontSize: artistSize,
                          height: MornyePlayer.headerLineHeight,
                          color: Colors.white.withValues(
                            alpha: MornyePlayer.artistAlpha,
                          ),
                        ),
                      ),
                    ),
                    if (multiArtist)
                      GestureDetector(
                        onTap: () => setState(
                          () => _artistsExpanded = !_artistsExpanded,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            _artistsExpanded
                                ? context.s.viewLess
                                : context.s.viewMore,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            // Estrella de favorito (Mornye `PlayerFavoriteSlot`).
            Transform.scale(
              scale: iconScale,
              filterQuality: transitioning ? FilterQuality.low : null,
              child: SizedBox.square(
                dimension: MornyePlayer.headerButtonSize,
                child: IconButton(
                  iconSize: iconSize,
                  color: Colors.white,
                  tooltip: _isFavorite(player)
                      ? context.s.removeFavorite
                      : context.s.favorite,
                  icon: Icon(
                    _isFavorite(player)
                        ? CupertinoIcons.star_fill
                        : CupertinoIcons.star,
                  ),
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    _toggleFavorite(player);
                  },
                ),
              ),
            ),
            // Descargar (4.1): botón VISIBLE en el reproductor, abre la
            // hoja directo. Solo para rolas de streaming (videoId real
            // de YouTube); un archivo local ya está descargado.
            if (looksLikeYoutubeVideoId(player.videoId))
              Transform.scale(
                scale: iconScale,
                filterQuality: transitioning ? FilterQuality.low : null,
                child: SizedBox.square(
                  dimension: MornyePlayer.headerButtonSize,
                  child: IconButton(
                    iconSize: iconSize,
                    color: Colors.white,
                    tooltip: context.s.download,
                    icon: const Icon(CupertinoIcons.arrow_down_circle),
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      showDownloadSheet(
                        context,
                        ref,
                        track: MediaItem(
                          id: player.videoId,
                          title: player.title ?? '',
                          channel: player.channel ?? '',
                          thumbnailUrl: player.thumbnailUrl,
                          webpageUrl:
                              'https://music.youtube.com/watch?v=${player.videoId}',
                          durationMs: player.durationMs,
                          isVideo: player.isVideo,
                          explicit: player.explicit,
                          artistBrowseId: player.artistBrowseId,
                          albumBrowseId: player.albumBrowseId,
                          albumTitle: player.albumTitle,
                        ),
                      );
                    },
                  ),
                ),
              ),
            // ⋯ más acciones (Mornye `MornyeMenuReturn` + menú anclado).
            Transform.scale(
              scale: iconScale,
              filterQuality: transitioning ? FilterQuality.low : null,
              child: _MenuReturn(
                key: _menuReturnKey,
                child: SizedBox.square(
                  dimension: MornyePlayer.headerButtonSize,
                  child: Builder(
                    builder: (buttonContext) => IconButton(
                      iconSize: iconSize,
                      color: Colors.white,
                      tooltip: context.s.moreOptions,
                      icon: const Icon(CupertinoIcons.ellipsis),
                      onPressed: () => _showActionsSheet(buttonContext, player),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        // Tira de la línea que suena (Mornye `PlayerLyricPreview`):
        // se desvanece al abrir letra/cola.
        if (lyrics != null)
          Opacity(
            opacity: (1.0 - p * 2.5).clamp(0.0, 1.0),
            child: Consumer(
              builder: (context, ref, _) => _LyricsStrip(
                lyrics: lyrics,
                positionMs: ref.watch(
                  playerStateProvider.select((s) => s.positionMs),
                ),
                onTap: () => _goToPage(PlayerPanel.lyrics),
              ),
            ),
          ),
      ],
    );
  }

  /// Cluster inferior (Mornye `PlayerPlaybackControls` + fila
  /// inferior de `now_playing_screen.dart`): seek + tiempos con
  /// pastilla, transporte, volumen, fila inferior y "Playing on".
  /// Se auto-oculta a los 5 s en letra/cola.
  Widget _buildBottomCluster({
    required PlayerState player,
    bool desktop = false,
    bool compact = false,
  }) {
    final host = ref.read(hostChannelProvider);
    final screenHeight = MediaQuery.sizeOf(context).height;
    final sliderValue = _seeking
        ? _seekValue
        : (player.durationMs > 0
              ? (player.positionMs / player.durationMs).clamp(0.0, 1.0)
              : 0.0);
    final remainingMs = (player.durationMs - player.positionMs).clamp(
      0,
      1 << 31,
    );
    final onLyricsPage = _page >= 0.5;
    final qualityLabel = player.formatInfo?.qualityLabel ?? '';
    final showTempoBadge = player.playbackSpeed != 1.0;
    final volumeGap = 8 + (screenHeight - 440).clamp(0.0, 24.0);
    final transportShift = ((volumeGap - 16) / 2).clamp(0.0, 8.0);

    return AnimatedOpacity(
      opacity: _controlsVisible || !onLyricsPage ? 1 : 0,
      duration: _panelMotion.duration,
      child: AnimatedSlide(
        offset: _controlsVisible || !onLyricsPage
            ? Offset.zero
            : const Offset(0, 0.2),
        duration: _panelMotion.duration,
        curve: _panelMotion.curve,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // Seek + tiempos con pastilla de formato.
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MornyePlayer.timelinePadding,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  MornyeSeekSlider(
                    value: sliderValue,
                    onChangeStart: (_) {
                      if (!_seeking) setState(() => _seeking = true);
                    },
                    onChanged: (value) => setState(() => _seekValue = value),
                    onChangeEnd: (value) {
                      setState(() => _seeking = false);
                      host.seekTo((value * player.durationMs).toInt());
                    },
                  ),
                  // Tiempos levantados -12 dp bajo la pista, con la
                  // pastilla de formato en el centro.
                  Transform.translate(
                    offset: const Offset(0, -MornyePlayer.timelineLineLift),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            _formatDuration(
                              _seeking
                                  ? (_seekValue * player.durationMs).toInt()
                                  : player.positionMs,
                            ),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                          Expanded(
                            child: Center(
                              child: player.isMixing
                                  ? _MixingBadge(
                                      label: context.s.mixing,
                                      nextTitle: player.mixingNextTitle,
                                    )
                                  : player.isSeeking
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        if (qualityLabel.isNotEmpty)
                                          _QualityBadge(label: qualityLabel),
                                        if (showTempoBadge) ...<Widget>[
                                          if (qualityLabel.isNotEmpty)
                                            const SizedBox(width: 6),
                                          _TempoBadge(
                                            speed: player.playbackSpeed,
                                          ),
                                        ],
                                      ],
                                    ),
                            ),
                          ),
                          Text(
                            '-${_formatDuration(remainingMs)}',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Transporte (Mornye `player_playback_controls.dart`):
            // en teléfono SOLO anterior / play-pausa / siguiente,
            // spaceEvenly, padding 32. Shuffle y repeat viven en la
            // cola (Up Next), no aquí: la 3.3 los puso en el transporte
            // y el vídeo los desmiente. Play 60 dp sonando / 54 en
            // pausa, objetivo táctil 68; saltos 40 dp.
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MornyePlayer.transportPaddingH,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  _SkipButton(
                    icon: CupertinoIcons.backward_fill,
                    tooltip: context.s.previous,
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      host.previous();
                    },
                  ),
                  SizedBox(
                    width: MornyePlayer.playTouchTarget,
                    height: MornyePlayer.playTouchTarget,
                    child: Center(
                      child: player.isLoadingStream
                          ? const SizedBox(
                              width: 32,
                              height: 32,
                              child: CircularProgressIndicator(
                                strokeWidth: 3,
                                color: Colors.white,
                              ),
                            )
                          : _PlayPauseButton(
                              isPlaying: player.isPlaying,
                              onPressed: () {
                                HapticFeedback.heavyImpact();
                                host.togglePlay();
                              },
                            ),
                    ),
                  ),
                  _SkipButton(
                    icon: CupertinoIcons.forward_fill,
                    tooltip: context.s.next,
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      host.next();
                    },
                  ),
                ],
              ),
            ),
            // Volumen del reproductor (Mornye).
            if (_showVolume && !compact) ...<Widget>[
              SizedBox(
                height:
                    volumeGap - transportShift + MornyePlayer.controlsHeadroom,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MornyePlayer.timelinePadding,
                ),
                child: MornyeVolumeSlider(
                  value: player.volume.clamp(0.0, 1.0),
                  onChanged: (value) => host.setVolume(value),
                ),
              ),
              const SizedBox(height: 4),
            ] else
              const SizedBox(height: 8),
            // Fila inferior 72% del ancho: [letra] [salida] [cola].
            // En PC no va: letra/cola son el panel derecho fijo.
            if (!desktop)
              FractionallySizedBox(
                widthFactor: MornyePlayer.bottomRowWidthFactor,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    IconButton(
                      tooltip: _page >= 0.5 && _page < 1.5
                          ? context.s.backToPlayer
                          : context.s.lyrics,
                      color: Colors.white,
                      style: IconButton.styleFrom(
                        backgroundColor: _page >= 0.5 && _page < 1.5
                            ? Colors.white.withValues(alpha: 0.16)
                            : Colors.transparent,
                      ),
                      icon: const Icon(CupertinoIcons.quote_bubble),
                      onPressed: () => _goToPage(
                        _page >= 0.5 && _page < 1.5
                            ? PlayerPanel.cover
                            : PlayerPanel.lyrics,
                      ),
                    ),
                    IconButton(
                      tooltip: context.s.audioOutput,
                      color: Colors.white,
                      // Mornye `AudioOutputButton`: icono de grupo de
                      // bocinas. Fase 4.0: abre la hoja dentro de la app
                      // (teléfono/Bluetooth con nombres reales + Cast a
                      // TV); el diálogo del sistema queda como "Más
                      // opciones…" dentro de la hoja.
                      icon: const Icon(Icons.speaker_group_outlined),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        showAudioOutputSheet(context, ref);
                      },
                    ),
                    IconButton(
                      tooltip: context.s.karaoke,
                      color: Colors.white,
                      style: IconButton.styleFrom(
                        backgroundColor: _karaokeVocal < 0.999
                            ? Colors.white.withValues(alpha: 0.16)
                            : Colors.transparent,
                      ),
                      icon: const Icon(CupertinoIcons.mic),
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        _showKaraokeSheet(context);
                      },
                    ),
                    IconButton(
                      tooltip: context.s.upNext,
                      color: Colors.white,
                      style: IconButton.styleFrom(
                        backgroundColor: _page >= 1.5
                            ? Colors.white.withValues(alpha: 0.16)
                            : Colors.transparent,
                      ),
                      icon: const Icon(CupertinoIcons.list_bullet),
                      onPressed: () => _goToPage(
                        _page >= 1.5 ? PlayerPanel.cover : PlayerPanel.queue,
                      ),
                    ),
                  ],
                ),
              ),
            // Fila "Playing on" reservada (36 dp, solo si alto ≥ 720
            // dp). Mornye la reserva VACÍA mientras no hay un receptor
            // o una fuente de red que nombrar (`PlaybackSourceLabel`
            // devuelve vacío en reposo): el vídeo no muestra texto
            // aquí, solo el hueco que mantiene los controles en su
            // sitio. Sin texto inventado ("Archivo local" /
            // "YouTube Music" se fueron).
            if (!desktop && screenHeight >= MornyePlayer.playingOnMinHeight)
              const SizedBox(height: MornyePlayer.playingOnRowHeight),
          ],
        ),
      ),
    );
  }

  MediaItem _currentItem(PlayerState player) => MediaItem(
    id: player.videoId,
    title: player.title ?? '',
    channel: player.channel ?? '',
    thumbnailUrl: player.thumbnailUrl,
    webpageUrl: player.videoId.isEmpty
        ? null
        : 'https://music.youtube.com/watch?v=${player.videoId}',
    durationMs: player.durationMs,
    isVideo: player.isVideo,
    explicit: player.explicit,
    artistBrowseId: player.artistBrowseId,
    albumBrowseId: player.albumBrowseId,
    albumTitle: player.albumTitle,
  );

  bool _isFavorite(PlayerState player) =>
      ref.watch(userLibraryProvider).isFavorite(_currentItem(player)) ||
      player.isLiked;

  bool _isFavoriteRead(PlayerState player) =>
      ref.read(userLibraryProvider).isFavorite(_currentItem(player)) ||
      player.isLiked;

  Future<void> _toggleFavorite(PlayerState player) async {
    final item = _currentItem(player);
    final library = ref.read(userLibraryProvider.notifier);
    final wasFavorite = _isFavoriteRead(player);
    if (ref.read(userLibraryProvider).isFavorite(item) == wasFavorite) {
      library.toggleFavorite(item);
    }
    await ref
        .read(hostChannelProvider)
        .setLiked(
          title: item.title,
          channel: item.channel,
          liked: !wasFavorite,
        );
  }

  /// Menú ⋯ (Mornye `MornyePlayerActionsSheet`): menú contextual de
  /// vidrio ANCLADO al botón (no hoja inferior), denso, con atajos
  /// compactos arriba (Favorito, Compartir) y grupos separados. Solo
  /// con acciones REALES, en el orden de Mornye:
  ///
  /// * Atajos: Favorito (like real) y Compartir (copia el enlace real
  ///   de YT Music; no hay share de sistema en la app todavía).
  /// * Grupo 1: Detalles (hoja Audio info del frente 2) y Share
  ///   lyrics (solo si hay letra cargada).
  /// * Grupo 2: Tempo (real), Mostrar/Ocultar volumen (real) y Sleep
  ///   timer (real).
  ///
  /// NO están: Añadir a lista (no existe ninguna lista), Ir al álbum
  /// (la página existe pero el estado del reproductor no trae el
  /// álbum: ni nombre ni browseId; Mornye solo muestra el ítem
  /// cuando el álbum no está vacío), Ir al artista (no hay pantalla
  /// de artista), Equalizer ni Speed and pitch (no existen). Al
  /// cerrarse el menú, el botón ⋯ vuelve a su sitio
  /// (`MornyeMenuReturn`).
  Future<void> _showActionsSheet(
    BuildContext buttonContext,
    PlayerState player,
  ) async {
    final host = ref.read(hostChannelProvider);
    final box = buttonContext.findRenderObject();
    final anchor = box is RenderBox
        ? box.localToGlobal(box.size.center(Offset.zero))
        : Offset.zero;
    final lyrics = ref
        .read(
          lyricsProvider((
            videoId: player.videoId,
            title: player.title ?? '',
            artist: player.channel ?? '',
            durationMs: player.durationMs,
          )),
        )
        .value;
    final hasLyrics = lyrics != null && lyrics.lines.isNotEmpty;
    final messenger = ScaffoldMessenger.of(context);
    await showMornyeContextMenu<void>(
      context,
      anchor: anchor,
      dense: true,
      width: 320,
      quickActions: <MornyeMenuAction>[
        MornyeMenuAction(
          icon: CupertinoIcons.arrow_down_circle,
          label: context.s.download,
          onPressed: () =>
              showDownloadSheet(context, ref, track: _currentItem(player)),
        ),
        MornyeMenuAction(
          icon: _isFavoriteRead(player)
              ? CupertinoIcons.star_fill
              : CupertinoIcons.star,
          label: context.s.favorite,
          selected: _isFavoriteRead(player),
          onPressed: () => _toggleFavorite(player),
        ),
        MornyeMenuAction(
          icon: CupertinoIcons.share_solid,
          label: context.s.share,
          onPressed: () => shareMediaItem(context, ref, _currentItem(player)),
        ),
      ],
      groups: <List<MornyeMenuAction>>[
        <MornyeMenuAction>[
          MornyeMenuAction(
            icon: CupertinoIcons.square_stack,
            label: context.s.goToAlbum,
            onPressed: () =>
                openAlbumForSong(context, ref, _currentItem(player)),
          ),
          MornyeMenuAction(
            icon: CupertinoIcons.music_note_list,
            label: context.s.addToPlaylist,
            onPressed: () => showAddToPlaylistSheet(context, ref, <MediaItem>[
              _currentItem(player),
            ]),
          ),
          MornyeMenuAction(
            icon: CupertinoIcons.heart,
            label:
                ref.read(userLibraryProvider).isWishlisted(_currentItem(player))
                ? context.s.removeFromWishlist
                : context.s.addToWishlist,
            onPressed: () async {
              final added = ref
                  .read(userLibraryProvider.notifier)
                  .toggleWishlist(_currentItem(player));
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    added
                        ? context.s.addedToWishlist
                        : context.s.removedFromWishlist,
                  ),
                ),
              );
            },
          ),
          MornyeMenuAction(
            icon: CupertinoIcons.doc_on_doc,
            label: context.s.copyTrackName,
            onPressed: () {
              Clipboard.setData(ClipboardData(text: player.title ?? ''));
              messenger.showSnackBar(SnackBar(content: Text(context.s.copied)));
            },
          ),
          MornyeMenuAction(
            icon: CupertinoIcons.mic,
            label: context.s.goToArtist,
            onPressed: () => _openArtistSmoothly(_currentItem(player)),
          ),
          MornyeMenuAction(
            icon: CupertinoIcons.doc_on_clipboard,
            label: context.s.copySongAndArtist,
            onPressed: () {
              Clipboard.setData(
                ClipboardData(
                  text: '${player.title ?? ''} - ${player.channel ?? ''}',
                ),
              );
              messenger.showSnackBar(SnackBar(content: Text(context.s.copied)));
            },
          ),
          MornyeMenuAction(
            icon: CupertinoIcons.link,
            label: context.s.copyLink,
            onPressed: () async {
              final link = await resolveYoutubeMusicLink(
                ref,
                _currentItem(player),
              );
              if (link == null || !mounted) return;
              final copiedLabel = context.s.linkCopied;
              await Clipboard.setData(ClipboardData(text: link));
              messenger.showSnackBar(SnackBar(content: Text(copiedLabel)));
            },
          ),
        ],
        <MornyeMenuAction>[
          MornyeMenuAction(
            icon: CupertinoIcons.info,
            label: context.s.details,
            onPressed: () => showAudioInfoSheet(
              context,
              player: player,
              host: host,
              glassEnabled: ref.read(glassActuallyEnabledProvider),
            ),
          ),
          if (hasLyrics)
            MornyeMenuAction(
              icon: CupertinoIcons.quote_bubble,
              label: context.s.shareLyrics,
              onPressed: () => _shareLyrics(context, player),
            ),
        ],
        <MornyeMenuAction>[
          MornyeMenuAction(
            icon: CupertinoIcons.gauge,
            label: context.s.tempo,
            subtitle: '${player.playbackSpeed}×',
            onPressed: () => _showTempoMenu(context, player),
          ),
          MornyeMenuAction(
            icon: _showVolume
                ? CupertinoIcons.speaker_slash
                : CupertinoIcons.speaker_2,
            label: _showVolume ? context.s.hideVolume : context.s.showVolume,
            onPressed: () => setState(() => _showVolume = !_showVolume),
          ),
          MornyeMenuAction(
            icon: CupertinoIcons.moon_zzz,
            label: context.s.sleepTimer,
            subtitle: _sleepMinutes == null ? null : '$_sleepMinutes min',
            onPressed: () => _showSleepMenu(context),
          ),
        ],
      ],
    );
    _menuReturnKey.currentState?.push();
  }

  void _shareLyrics(BuildContext context, PlayerState player) {
    final messenger = ScaffoldMessenger.of(context);
    final lyrics = ref
        .read(
          lyricsProvider((
            videoId: player.videoId,
            title: player.title ?? '',
            artist: player.channel ?? '',
            durationMs: player.durationMs,
          )),
        )
        .value;
    if (lyrics == null || lyrics.lines.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(context.s.noLyrics)));
      return;
    }
    final text = lyrics.lines.map((l) => l.text).join('\n');
    final copiedLabel = context.s.lyricsCopied;
    ref.read(hostChannelProvider).shareText(text).then((shared) {
      if (!shared) {
        Clipboard.setData(ClipboardData(text: text));
        messenger.showSnackBar(SnackBar(content: Text(copiedLabel)));
      }
    });
  }

  /// Karaoke (1.0.8): hoja con el nivel de voz en tiempo real.
  /// La letra sincronizada sigue igual; al bajar la voz se abre
  /// la página de letra para cantar encima.
  Future<void> _showKaraokeSheet(BuildContext context) async {
    final host = ref.read(hostChannelProvider);
    String phase = '';
    var percent = 0;
    var goLyricsWhenReady = false;
    StreamSubscription<({String phase, int percent})>? sub;
    await showMornyeSheet<void>(
      context,
      glassEnabled: ref.read(glassActuallyEnabledProvider),
      child: StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          sub ??= host.karaokeProgressStream.listen((event) {
            phase = event.phase;
            percent = event.percent;
            if ((phase == 'original' || phase == 'automix') &&
                _karaokeVocal < 0.999) {
              setState(() => _karaokeVocal = 1);
            }
            if (sheetContext.mounted) setSheetState(() {});
            if (phase == 'listo' && goLyricsWhenReady) {
              goLyricsWhenReady = false;
              if (sheetContext.mounted) {
                Navigator.of(sheetContext).pop();
              }
              _goToPage(PlayerPanel.lyrics);
            }
          });
          void setLevel(double level) {
            setSheetState(() {});
            setState(() => _karaokeVocal = level.clamp(0.0, 1.0));
            host.setKaraokeVocalLevel(_karaokeVocal);
          }

          final separating =
              phase.isNotEmpty &&
              phase != 'listo' &&
              phase != 'original' &&
              phase != 'automix' &&
              !phase.startsWith('error:');
          final phaseText = switch (phase) {
            'modelo' => 'Descargando el modelo de karaoke (una vez)…',
            'descargando' => 'Bajando la rola para separarla…',
            'decodificando' => 'Preparando el audio…',
            'separando' => 'Separando por delante, ya casi suena…',
            'retraso' =>
              'La separación se atrasó, suena la original un momento…',
            'automix' => 'Karaoke pausado por la mezcla AutoMix.',
            'listo' => 'Ya suena separado. A cantar.',
            _ when phase.startsWith('error:') => phase.substring(6),
            _ => '',
          };
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(CupertinoIcons.mic, color: Colors.white),
                    const SizedBox(width: 10),
                    Text(
                      sheetContext.s.karaoke,
                      style: Theme.of(sheetContext).textTheme.titleLarge
                          ?.copyWith(color: Colors.white),
                    ),
                    const Spacer(),
                    Text(
                      '${sheetContext.s.karaokeVoice} '
                      '${(_karaokeVocal * 100).round()}%',
                      style: Theme.of(sheetContext).textTheme.bodyMedium
                          ?.copyWith(
                            color: Colors.white.withValues(alpha: 0.72),
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  sheetContext.s.karaokeHint,
                  style: Theme.of(sheetContext).textTheme.bodySmall
                      ?.copyWith(color: Colors.white.withValues(alpha: 0.6)),
                ),
                if (phaseText.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      if (separating) ...<Widget>[
                        const CupertinoActivityIndicator(color: Colors.white),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Text(
                          separating ? '$phaseText $percent%' : phaseText,
                          style: Theme.of(sheetContext).textTheme.bodySmall
                              ?.copyWith(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                  if (separating) ...<Widget>[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: percent / 100,
                        minHeight: 5,
                        backgroundColor: Colors.white.withValues(alpha: 0.18),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 14),
                MornyeVolumeSlider(value: _karaokeVocal, onChanged: setLevel),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: MornyeMenuRow(
                        icon: CupertinoIcons.mic_slash,
                        label: sheetContext.s.karaokeInstrumental,
                        selected: _karaokeVocal <= 0.001,
                        onTap: () {
                          goLyricsWhenReady = true;
                          setLevel(0);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: MornyeMenuRow(
                        icon: CupertinoIcons.music_note,
                        label: sheetContext.s.karaokeOriginal,
                        selected: _karaokeVocal >= 0.999,
                        onTap: () => setLevel(1),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
    await sub?.cancel();
  }

  Future<void> _showTempoMenu(BuildContext context, PlayerState player) async {
    final host = ref.read(hostChannelProvider);
    const speeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    await showMornyeSheet<void>(
      context,
      glassEnabled: ref.read(glassActuallyEnabledProvider),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final speed in speeds)
            MornyeMenuRow(
              icon: CupertinoIcons.gauge,
              label: '$speed×',
              selected: player.playbackSpeed == speed,
              onTap: () {
                Navigator.of(context).pop();
                host.setPlaybackSpeed(speed);
              },
            ),
        ],
      ),
    );
  }

  Future<void> _showSleepMenu(BuildContext context) async {
    const options = <int?>[null, 15, 30, 60];
    await showMornyeSheet<void>(
      context,
      glassEnabled: ref.read(glassActuallyEnabledProvider),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final minutes in options)
            MornyeMenuRow(
              icon: CupertinoIcons.moon_zzz,
              label: minutes == null
                  ? context.s.timerOff
                  : context.s.minutes(minutes),
              selected: _sleepMinutes == minutes,
              onTap: () {
                Navigator.of(context).pop();
                _setSleepTimer(minutes);
              },
            ),
        ],
      ),
    );
  }
}

/// Tira de la línea que suena (Mornye `PlayerLyricPreview`): hueco
/// 40 dp, `titleMedium` 16 sp w600; picarla abre la letra.
class _LyricsStrip extends StatelessWidget {
  const _LyricsStrip({
    required this.lyrics,
    required this.positionMs,
    required this.onTap,
  });

  final LyricsResult? lyrics;
  final int positionMs;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    String? currentLine;
    final lines = lyrics?.lines;
    if (lines != null) {
      for (final line in lines) {
        if (line.startMs <= positionMs) {
          currentLine = line.text;
        } else {
          break;
        }
      }
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: 40,
        child: Align(
          alignment: Alignment.centerLeft,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 340),
            transitionBuilder: (child, animation) {
              final slide = Tween<Offset>(
                begin: const Offset(0, 0.33),
                end: Offset.zero,
              ).animate(animation);
              return SlideTransition(
                position: slide,
                child: FadeTransition(opacity: animation, child: child),
              );
            },
            child: Text(
              currentLine ?? '',
              key: ValueKey<String?>(currentLine),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                height: 20 / 16,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Título con marquee (Mornye `OverflowMarquee`): si el texto no cabe,
/// se desplaza solo en un bucle sin costura; si cabe, queda fijo.
///
/// El original, sin atajos: hueco de 32 dp entre copias, pausa de 3 s
/// antes de cada pasada, 28 dp/s lineal, y al terminar la pasada el
/// offset vuelve a 0 sin que se note (la segunda copia queda donde
/// estaba la primera). En pausa termina la pasada en curso y descansa
/// al inicio. El badge E (si lo hay) rueda con el título y cuenta en
/// la medida del desborde.
class _MarqueeText extends StatefulWidget {
  const _MarqueeText(
    this.text, {
    required this.style,
    this.explicit = false,
    this.playing = true,
  });

  final String text;
  final TextStyle? style;

  /// Badge E de explícito, pegado al título (Mornye
  /// `ExplicitTrackTitle`, hueco 6).
  final bool explicit;

  /// En pausa descansa al inicio; sonando, rueda.
  final bool playing;

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText> {
  static const _gap = 32.0;

  final ScrollController _controller = ScrollController();
  final GlobalKey _contentKey = GlobalKey();
  Timer? _pause;
  int _generation = 0;
  bool _overflows = false;
  bool _passInFlight = false;
  double? _lastWidth;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(_MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.explicit != widget.explicit ||
        oldWidget.style?.fontSize != widget.style?.fontSize) {
      _restart();
    } else if (oldWidget.playing != widget.playing) {
      _pause?.cancel();
      if (widget.playing && _overflows && !_passInFlight) {
        _scheduleCycle(_generation);
      }
    }
  }

  @override
  void dispose() {
    _pause?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _restart() {
    _pause?.cancel();
    _generation++;
    _passInFlight = false;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !mounted) return;
    _lastWidth = box.size.width;
    final content =
        _contentKey.currentContext?.findRenderObject() as RenderBox?;
    if (content == null || !content.hasSize) return;
    final overflows = content.size.width > box.size.width + 0.5;
    if (overflows != _overflows) setState(() => _overflows = overflows);
    if (_controller.hasClients && _controller.offset != 0) {
      _controller.jumpTo(0);
    }
    if (overflows && widget.playing) _scheduleCycle(_generation);
  }

  /// El morph portada↔compacto estrecha el hueco del título: si el
  /// ancho cambió desde la última medida, se vuelve a medir (Mornye
  /// reinicia el marquee al cambiar el ancho). Solo mide cuando el
  /// ancho cambia, para no reiniciar la pausa de 3 s en cada tick
  /// del reproductor.
  void _checkWidth() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !mounted) return;
    if (_lastWidth != box.size.width) _measure();
  }

  void _scheduleCycle(int generation) {
    _pause?.cancel();
    if (!widget.playing) return;
    _pause = Timer(const Duration(seconds: 3), () => _cycle(generation));
  }

  Future<void> _cycle(int generation) async {
    if (!mounted || generation != _generation || !_controller.hasClients) {
      return;
    }
    final content =
        _contentKey.currentContext?.findRenderObject() as RenderBox?;
    if (content == null || !content.hasSize) return;
    final distance = content.size.width + _gap;
    _passInFlight = true;
    await _controller.animateTo(
      distance,
      duration: Duration(milliseconds: (distance / 28 * 1000).round()),
      curve: Curves.linear,
    );
    if (!mounted || generation != _generation || !_controller.hasClients) {
      return;
    }
    _passInFlight = false;
    _controller.jumpTo(0);
    _scheduleCycle(generation);
  }

  Widget _contentRow({Key? key}) => Row(
    key: key,
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Text(
        widget.text,
        maxLines: 1,
        overflow: TextOverflow.visible,
        style: widget.style,
      ),
      if (widget.explicit) ...<Widget>[
        const SizedBox(width: 6),
        const _ExplicitBadge(),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkWidth());
    // Como Mornye: el scroll view vive siempre (así la medida del
    // desborde existe aunque el título quepa); la segunda copia solo
    // se añade cuando desborda, y si cabe no rueda nada.
    return SingleChildScrollView(
      controller: _controller,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: RepaintBoundary(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _contentRow(key: _contentKey),
            if (_overflows) ...<Widget>[
              const SizedBox(width: _gap),
              ExcludeSemantics(child: IgnorePointer(child: _contentRow())),
            ],
          ],
        ),
      ),
    );
  }
}

/// Badge E de explícito (Mornye `ExplicitBadge` en
/// `audio_quality_badges.dart`): mínimo 18×18, fondo onSurfaceVariant
/// 0.85, radio del tema, "E" w700 con el color de la superficie.
class _ExplicitBadge extends StatelessWidget {
  const _ExplicitBadge();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: context.s.explicit,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                'E',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.surface,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pastilla de formato (Mornye `_QualityBadge`:
/// `player_playback_controls.dart:909`).
///
/// Radio 6, padding horizontal 8 / vertical 3, fondo onSurface alpha
/// 0.10, icono `graphic_eq` 13, texto labelSmall 12 pt w500,
/// onSurfaceVariant, una línea con elipsis. Oculta si el texto es null
/// o vacío (aquí ya se filtra en el padre).

/// Pastilla "Mezclando…" durante la transición AutoMix, como
/// BitChord: se ve que las rolas se están mezclando y hacia cuál.
class _MixingBadge extends StatelessWidget {
  const _MixingBadge({required this.label, this.nextTitle});

  final String label;
  final String? nextTitle;

  @override
  Widget build(BuildContext context) {
    final text = nextTitle == null || nextTitle!.isEmpty
        ? label
        : '$label $nextTitle';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(
            CupertinoIcons.waveform_path,
            size: 14,
            color: Colors.white,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _QualityBadge extends StatelessWidget {
  const _QualityBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.colorScheme.onSurface.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.graphic_eq,
            size: 13,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: theme.colorScheme.onSurfaceVariant,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Badge de tempo (Mornye `PlaybackTempoBadge`): visible solo cuando el
/// tempo ≠ 1×.
class _TempoBadge extends StatelessWidget {
  const _TempoBadge({required this.speed});

  final double speed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.colorScheme.onSurface.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$speed×',
        style: theme.textTheme.labelSmall?.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: theme.colorScheme.onSurfaceVariant,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

/// Play-pausa (Mornye `MornyePlaybackButton`): glifos `pause_fill` /
/// `play_fill`, 60 dp sonando / 54 en pausa, objetivo táctil 68.
///
/// El cambio de glifo NO es el morph de `AnimatedIcons.play_pause`
/// (eso era la 3.3): el glifo viejo se encoge en 100 ms y el nuevo
/// crece con el spring de reemplazo (480 ms / rebote 0.38). Al
/// presionar, el glifo se encoge a 0.95 y se atenúa a 0.72 con el
/// spring rápido (250 ms / 0); al soltar vuelve. La animación es la
/// original; la ejecución es la pulida (un solo `AnimatedSwitcher`,
/// sin reconstruir el transporte).
class _PlayPauseButton extends StatefulWidget {
  const _PlayPauseButton({required this.isPlaying, required this.onPressed});

  final bool isPlaying;
  final VoidCallback onPressed;

  @override
  State<_PlayPauseButton> createState() => _PlayPauseButtonState();
}

class _PlayPauseButtonState extends State<_PlayPauseButton> {
  // Curvas construidas una sola vez: `SpringCurve.of` corre la
  // simulación de asentamiento y no debe repetirse en cada build.
  static final SpringCurve _replaceCurve = SpringCurve.of(
    const MornyeSpring(480, 0.38).description,
  );
  static final SpringCurve _fastCurve = SpringCurve.of(
    MornyeSprings.fast.description,
  );
  static final SpringCurve _dimCurve = SpringCurve.of(
    MornyeSprings.effectsFast.description,
  );

  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final iconSize = widget.isPlaying
        ? MornyePlayer.playIconPlaying
        : MornyePlayer.playIconPaused;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onPressed,
      child: SizedBox.square(
        dimension: MornyePlayer.playTouchTarget,
        child: Center(
          child: AnimatedScale(
            scale: _pressed ? 0.95 : 1.0,
            duration: _fastCurve.duration,
            curve: _fastCurve,
            child: AnimatedOpacity(
              opacity: _pressed ? 0.72 : 1.0,
              duration: _dimCurve.duration,
              curve: _dimCurve,
              child: SizedBox.square(
                dimension: iconSize,
                child: AnimatedSwitcher(
                  duration: _replaceCurve.duration,
                  reverseDuration: const Duration(milliseconds: 100),
                  switchInCurve: _replaceCurve,
                  switchOutCurve: Curves.easeOut,
                  transitionBuilder: (child, animation) {
                    // switchInCurve ya aplicó la curva spring al
                    // valor; transformarla otra vez pasaba de 1 y
                    // tronaba el assert de ParametricCurve.
                    final scale = animation.value;
                    return Opacity(
                      opacity: scale.clamp(0.0, 1.0),
                      child: Transform.scale(scale: scale, child: child),
                    );
                  },
                  child: Icon(
                    widget.isPlaying
                        ? CupertinoIcons.pause_fill
                        : CupertinoIcons.play_fill,
                    key: ValueKey<bool>(widget.isPlaying),
                    size: iconSize,
                    color: Colors.white,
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

/// Salto anterior/siguiente (Mornye `MornyePlaybackButton`): glifo
/// `backward_fill` / `forward_fill` 40 dp, mismo press (0.95 + 0.72)
/// y, al soltar, el estirón vertical de hasta 7.9% que se asienta en
/// 370 ms (el pico a la quinta parte del recorrido).
class _SkipButton extends StatefulWidget {
  const _SkipButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  State<_SkipButton> createState() => _SkipButtonState();
}

class _SkipButtonState extends State<_SkipButton>
    with SingleTickerProviderStateMixin {
  static final SpringCurve _fastCurve = SpringCurve.of(
    MornyeSprings.fast.description,
  );
  static final SpringCurve _dimCurve = SpringCurve.of(
    MornyeSprings.effectsFast.description,
  );

  late final AnimationController _stretch;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _stretch = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 370),
    );
  }

  @override
  void dispose() {
    _stretch.dispose();
    super.dispose();
  }

  double get _stretchAmount {
    if (!_stretch.isAnimating) return 0;
    final t = _stretch.value;
    return t < 0.18 ? 0.78 + 0.22 * t / 0.18 : 1 - (t - 0.18) / 0.82;
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) {
          setState(() => _pressed = false);
          _stretch.forward(from: 0);
        },
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onPressed,
        child: SizedBox.square(
          dimension: MornyePlayer.playTouchTarget,
          child: Center(
            child: AnimatedScale(
              scale: _pressed ? 0.95 : 1.0,
              duration: _fastCurve.duration,
              curve: _fastCurve,
              child: AnimatedBuilder(
                animation: _stretch,
                builder: (context, child) {
                  // El estirón solo mueve el eje vertical; el press
                  // (0.95) lo lleva el AnimatedScale de arriba.
                  final stretch = 1 + 0.079 * _stretchAmount;
                  return Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.diagonal3Values(1.0, stretch, 1.0),
                    child: child,
                  );
                },
                child: AnimatedOpacity(
                  opacity: _pressed ? 0.72 : 1.0,
                  duration: _dimCurve.duration,
                  curve: _dimCurve,
                  child: Icon(
                    widget.icon,
                    size: MornyePlayer.skipIconSize,
                    color: Colors.white,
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

/// El botón ⋯ vuelve a su sitio cuando el menú se cierra (Mornye
/// `MornyeMenuReturn`): se comprime a 0.78 y rebota en 420 ms
/// (28% de bajada con easeOut, 72% de vuelta con easeOutBack).
class _MenuReturn extends StatefulWidget {
  const _MenuReturn({super.key, required this.child});

  final Widget child;

  @override
  State<_MenuReturn> createState() => _MenuReturnState();
}

class _MenuReturnState extends State<_MenuReturn>
    with SingleTickerProviderStateMixin {
  static const _pressedScale = 0.78;

  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
    _scale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: _pressedScale,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 28,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: _pressedScale,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 72,
      ),
    ]).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Comprima el control y déjelo rebotar a su sitio.
  void push() {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    _controller
      ..duration = const Duration(milliseconds: 420)
      ..forward(from: 0);
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}
