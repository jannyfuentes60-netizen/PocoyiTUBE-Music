import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/media.dart';
import '../../core/models/navigation_args.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/player/sleep_timer.dart';
import '../../core/providers/providers.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../core/theme/mornye_motion.dart';
import '../../core/theme/mornye_tokens.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/desktop_platform.dart';
import '../../widgets/mornye_menu.dart';
import '../../widgets/mornye_sheet.dart';
import '../../widgets/artists_line.dart';
import '../../widgets/song_actions.dart';
import '../downloads/download_sheet.dart';
import '../dj/dj_session.dart';
import 'animated_artwork.dart';
import 'mixing_cover.dart';
import 'audio_info_sheet.dart';
import 'audio_output_sheet.dart';
import 'equalizer_screen.dart';
import 'sleep_timer_sheet.dart';
import 'synced_lyrics_view.dart';
import 'video_mode.dart';
import 'thin_slider.dart';
import 'up_next_sheet.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/pocoyi_icon.dart';
import '../../widgets/pocoyi_pressable.dart';

/// Fade sin capa en los extremos: en 1 pinta directo y en 0 el panel
/// queda Offstage (conserva estado/scroll, no pinta ni rasteriza).
/// Solo durante el crossfade existe Opacity.
Widget _fadePanel({required double opacity, required Widget child}) {
  final value = opacity.clamp(0.0, 1.0);
  // 1.0.8+92 fluidez: estructura CONSTANTE. Antes el tipo cambiaba
  // por umbral (child / Opacity / Offstage) y al cruzar 0.001/0.999
  // durante el swipe el subárbol entero (letra/cola/portada) se
  // desmontaba y remontaba: tirón justo a media animación. Ahora
  // siempre Offstage+Opacity; en 1 la opacidad no crea capa
  // (Opacity con alpha 1 pinta directo) y en 0 Offstage no pinta.
  return Offstage(
    offstage: value <= 0.001,
    child: Opacity(opacity: value, child: child),
  );
}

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

/// Opacidades de letra/cola según el progreso de página y el
/// viaje en curso (1.0.9+103). Ir directo de portada a
/// A continuación (0→2) o volver (2→0) NO debe destellar la
/// letra al pasar por la página 1: la letra queda en 0 todo el
/// tránsito y la cola entra/sale en un solo movimiento continuo.
/// Los viajes que sí pasan por la letra (0→1, 1→2 y vueltas) y
/// el arrastre con el dedo conservan su crossfade normal.
({double lyrics, double queue}) playerPanelOpacities(
  double progress, {
  int? transitFrom,
  int? transitTo,
}) {
  final p = progress.clamp(0.0, 2.0);
  final skippingLyrics =
      (transitFrom == 0 && transitTo == 2) ||
      (transitFrom == 2 && transitTo == 0);
  if (skippingLyrics) {
    // La cola sigue el viaje completo 0..2 con el mismo retraso
    // suave de entrada del panel, sin salto a mitad.
    final journey = ((p / 2 - 0.175) / 0.825).clamp(0.0, 1.0);
    return (lyrics: 0.0, queue: journey);
  }
  return (lyrics: 1 - (p - 1).clamp(0.0, 1.0), queue: (p - 1).clamp(0.0, 1.0));
}

/// Capa del cuerpo apaisado (+133): opacidad y desplazamiento
/// horizontal según el progreso continuo 0=controles, 1=letra,
/// 2=a continuación. Entrar y salir usan el MISMO recorrido al
/// revés: la capa que entra viene de la derecha desvaneciéndose
/// y la que sale se va a la izquierda, sin intercambio seco.
({double opacity, double dx}) landscapePanelLayer(double progress, int index) {
  final distance = (index - progress).clamp(-1.0, 1.0);
  return (opacity: 1 - distance.abs(), dx: distance * 28);
}

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key});

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen>
    with TickerProviderStateMixin {
  // El panel motion se construye una sola vez: el getter
  // `_panelMotion` corre la simulación de asentamiento
  // del spring en cada acceso, y el cover lo lee en cada fotograma
  // del arrastre de página.
  static final _panelMotion = MornyeMotion.panelMotion;

  late final PageController _pageController;
  late final AnimationController _dragAnim;

  /// Progreso continuo del panel apaisado (+133): 0 controles,
  /// 1 letra, 2 a continuación. Cada botón anima este valor con
  /// el panel motion y salir es el mismo viaje al revés.
  late final AnimationController _landscapePanelAnim;

  /// Salida de audio abierta: su botón también se enciende con
  /// transición mientras la hoja está arriba (+133).
  bool _outputSheetOpen = false;

  /// +134: modo video. La pista actual se convierte a su video
  /// oficial/visualizer oficial (o de vuelta a la canción) en el
  /// mismo segundo; [_songBeforeVideo] guarda la canción original
  /// para volver a ella, no a una copia.
  bool _videoMode = false;
  bool _switchingVideo = false;
  MediaItem? _songBeforeVideo;
  String _videoModeTrackId = '';

  /// El botón ⋯ vuelve a su sitio cuando el menú se cierra (Mornye
  /// `MornyeMenuReturn`: se comprime a 0.78 y rebota en 420 ms).
  final GlobalKey<_MenuReturnState> _menuReturnKey =
      GlobalKey<_MenuReturnState>();

  /// Progreso de página 0..2 (el dedo lo mueve por frames; los
  /// estados redondeados van por `_page`).
  final ValueNotifier<double> _pageProgress = ValueNotifier<double>(0);
  double _page = 0;

  /// Viaje programático en curso (toque en letra/A continuación):
  /// el destino manda desde el primer frame —el botón de abajo se
  /// activa ya en su destino, no al pasar por la letra— y el
  /// tránsito directo portada↔cola no destella la letra. Al
  /// llegar se limpia y manda el arrastre con el dedo.
  int? _transitFrom;
  int? _transitTo;

  /// Panel activo para los botones de abajo: el destino del viaje
  /// en curso, o la página asentada si no hay viaje.
  int get _activePanel => _transitTo ?? _page.round();
  bool _seeking = false;
  double _seekValue = 0;
  bool _showVolume = true;

  /// Controles visibles (auto-ocultado a los 5 s en letra/cola, Mornye).
  bool _controlsVisible = true;
  Timer? _idleTimer;

  /// 1.0.8+92 fluidez: letra y cola se montan la primera vez que el
  /// progreso de página se acerca a ellas, no en el primer frame de
  /// apertura (antes SyncedLyricsView+UpNextPage se construían y
  /// medían invisibles tras Offstage al abrir el reproductor).
  /// Una vez montadas quedan vivas (scroll/timer sobreviven).
  bool _lyricsMounted = false;
  bool _queueMounted = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _dragAnim = AnimationController.unbounded(vsync: this);
    _landscapePanelAnim = AnimationController(
      vsync: this,
      lowerBound: 0,
      upperBound: 2,
      value: _page,
    );
    _pageController.addListener(() {
      final page = _pageController.page;
      if (page == null) return;
      final skippingLyrics =
          (_transitFrom == 0 && _transitTo == 2) ||
          (_transitFrom == 2 && _transitTo == 0);
      // En el tránsito directo a A continuación la letra ni se
      // monta: montarla a mitad de camino era el destello y el
      // tirón. La cola se monta desde que arranca el viaje.
      if (page > 0.01 && !skippingLyrics) _lyricsMounted = true;
      if (page > 1.01 || _transitTo == 2) _queueMounted = true;
      _pageProgress.value = page;
      final rounded = page.roundToDouble();
      if (_transitTo != null && (page - _transitTo!).abs() < 0.01) {
        _transitFrom = null;
        _transitTo = null;
      }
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
    _landscapePanelAnim.dispose();
    _pageProgress.dispose();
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
      if (!mounted) return;
      // Al girar a apaisado la capa derecha ya nace en su panel,
      // sin reproducir la transición de entrada (+133).
      if (MediaQuery.orientationOf(context) == Orientation.landscape &&
          !_landscapePanelAnim.isAnimating) {
        _landscapePanelAnim.value = _page;
      }
      if (!_pageController.hasClients) return;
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
  Future<void> _openArtistSmoothly(
    MediaItem item, [
    ArtistRef? specific,
  ]) async {
    final router = GoRouter.of(context);
    final host = ref.read(hostChannelProvider);
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    final errorMessage = context.s.couldNotOpenArtist;
    final artistLabel = context.s.artist;
    _minimize();
    await Future<void>.delayed(MornyeMotion.playerClose);
    final directId = specific?.browseId ?? item.artistBrowseId;
    final artist = directId != null && directId.isNotEmpty
        ? MediaItem(
            id: directId,
            title: specific?.name ?? item.channel,
            channel: artistLabel,
            browseId: directId,
            kind: 'artist',
            pageType: 'MUSIC_PAGE_TYPE_ARTIST',
          )
        : await resolveArtistItem(
            host,
            specific == null ? item : item.copyWith(channel: specific.name),
          );
    if (artist == null || (artist.browseId?.isEmpty ?? true)) {
      if (rootContext.mounted) {
        ScaffoldMessenger.of(rootContext)
            .showSnackBar(SnackBar(content: Text(errorMessage)));
      }
      return;
    }
    router.push('/artist', extra: ArtistPageArgs(item: artist));
  }

  void _goToPage(PlayerPanel panel) {
    final motion = _panelMotion;
    if (_pageController.hasClients) {
      // Destino fijado desde el toque: el botón de abajo se activa
      // ya en A continuación/letra/portada y el tránsito directo
      // no destella el panel intermedio.
      setState(() {
        _transitFrom = (_pageController.page ?? _page).round();
        _transitTo = panel.index;
        if (panel == PlayerPanel.lyrics) _lyricsMounted = true;
        if (panel == PlayerPanel.queue) _queueMounted = true;
      });
      _pageController
          .animateToPage(
            panel.index,
            duration: motion.duration,
            curve: motion.curve,
          )
          .whenComplete(() {
            if (!mounted) return;
            if (_transitTo == panel.index) {
              setState(() {
                _transitFrom = null;
                _transitTo = null;
              });
            }
          });
      return;
    }
    // Apaisado: no hay PageView montado (el controlador no tiene
    // clientes y `animateToPage` tiraría). +133: el destino se
    // fija ya (botón activo desde el toque) y el progreso
    // continuo viaja con el panel motion; salir del menú es el
    // mismo viaje al revés, interrumpible a mitad.
    setState(() {
      _page = panel.index.toDouble();
      if (panel == PlayerPanel.lyrics) _lyricsMounted = true;
      if (panel == PlayerPanel.queue) _queueMounted = true;
      _pageProgress.value = _page;
    });
    _landscapePanelAnim.animateTo(
      panel.index.toDouble(),
      duration: motion.duration,
      curve: motion.curve,
    );
    _resetIdleTimer();
  }

  /// Superficie de video Android (PlayerView nativa enganchada al
  /// mismo ExoPlayer que suena: video con su audio). En iPhone/PC
  /// el stream ya va con audio y se queda la portada.
  Widget _videoSurface({double radius = 16}) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const SizedBox.expand();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: const ColoredBox(
        color: Colors.black,
        child: AndroidView(viewType: 'djfaraon.pocoyitube.music/video_surface'),
      ),
    );
  }

  Future<void> _toggleVideoMode() async {
    if (_switchingVideo) return;
    final player = ref.read(playerStateProvider);
    if (!looksLikeYoutubeVideoId(player.videoId)) return;
    final host = ref.read(hostChannelProvider);
    final positionMs = player.positionMs;
    final strings = context.s;
    void snack(String message) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }

    setState(() => _switchingVideo = true);
    try {
      if (_videoMode) {
        // De vuelta a la canción original, mismo segundo.
        final song =
            _songBeforeVideo ??
            _currentItem(player).copyWith(isVideo: false, kind: 'song');
        final ok = await host.switchCurrentTrack(
          song,
          isVideo: false,
          positionMs: switchPositionMs(
            positionMs: positionMs,
            targetDurationMs: song.durationMs ?? 0,
          ),
        );
        if (!mounted) return;
        if (ok) {
          setState(() {
            _videoMode = false;
            _songBeforeVideo = null;
          });
        } else {
          snack(strings.officialVideoNotFound);
        }
        return;
      }
      if (player.isVideo) {
        // Ya es un video (p. ej. desde Buscar → Videos): solo se
        // muestra, sin re-resolver ni perder el segundo.
        setState(() => _videoMode = true);
        return;
      }
      final song = _currentItem(player);
      snack(strings.searchingOfficialVideo);
      MediaItem? official;
      // +135: consultas de la simple a la específica; con solo
      // «official video» videos reales no salían en Videos.
      final firstArtist = song.artists.isNotEmpty
          ? song.artists.first.name
          : song.channel.split(',').first.trim();
      final queries = <String>{
        '${song.channel} ${song.title}',
        '${song.title} ${song.channel} video oficial',
        '${song.channel} ${song.title} official video',
        '$firstArtist ${song.title} official video',
        '${song.channel} ${song.title} visualizer',
        '${song.title} visualizer oficial',
      };
      for (final query in queries) {
        final results = await host.searchYtmusicCategorized(query, limit: 40);
        official = pickOfficialVideo(song, results.videos);
        if (official != null) break;
      }
      if (!mounted) return;
      if (official == null) {
        snack(strings.officialVideoNotFound);
        return;
      }
      final ok = await host.switchCurrentTrack(
        official,
        isVideo: true,
        positionMs: switchPositionMs(
          positionMs: positionMs,
          targetDurationMs: official.durationMs ?? 0,
        ),
      );
      if (!mounted) return;
      if (ok) {
        setState(() {
          _songBeforeVideo = song;
          _videoMode = true;
        });
        _goToPage(PlayerPanel.cover);
      } else {
        snack(strings.officialVideoNotFound);
      }
    } catch (_) {
      snack(strings.officialVideoNotFound);
    } finally {
      if (mounted) setState(() => _switchingVideo = false);
    }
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
    final realPlayer = ref.read(playerStateProvider);
    // +134: un video picado en Buscar se ve como video al abrir;
    // al cambiar de pista el modo se reevalúa (una canción nueva
    // no hereda el video de la anterior).
    if (realPlayer.videoId != _videoModeTrackId) {
      _videoModeTrackId = realPlayer.videoId;
      if (!_switchingVideo) {
        _videoMode = realPlayer.isVideo;
        if (!realPlayer.isVideo) _songBeforeVideo = null;
      }
    }
    // +114 DJ Pocoyin IA en el reproductor NORMAL: mientras habla
    // es la pista actual (título DJ Pocoyin IA, guion como artista)
    // y la bola verde pulsa en el lugar de la portada; al terminar
    // sigue la canción normal en este mismo reproductor.
    final dj = ref.watch(djSessionProvider);
    final player = dj.speaking
        ? realPlayer.copyWith(title: 'DJ Pocoyin IA', channel: dj.script)
        : realPlayer;
    final screenSize = MediaQuery.sizeOf(context);
    final isLandscape = screenSize.width > screenSize.height;

    // 1.0.8+92: fuera el cálculo de color fuente: bajaba y
    // decodificaba la portada y hacía setState de todo el
    // reproductor, pero el color ya no se pintaba en ningún lado
    // (el fondo es la portada a pantalla completa). Trabajo muerto
    // en el primer frame de apertura y en cada cambio de rola.

    final lyricsAsync = ref.watch(
      lyricsProvider((
        videoId: realPlayer.videoId,
        title: realPlayer.title ?? '',
        artist: realPlayer.channel ?? '',
        durationMs: realPlayer.durationMs,
      )),
    );
    final lyrics = lyricsAsync.value;

    // Material de verdad (Mornye 5.6): el reproductor conserva el
    // tema Material de la app (semilla, superficies, slider grueso,
    // botones expresivos). Antes se forzaba el tema oscuro de
    // vidrio y todo lo Material de adentro ni se activaba: era el
    // reproductor iOS con iconos cambiados. El vidrio sigue con
    // su tema oscuro intacto.
    final material = isMaterialExpressive(context);
    final scheme = Theme.of(context).colorScheme;
    return Theme(
      data: material ? Theme.of(context) : PocoyiTheme.dark,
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
              // 1.0.8+92: ClipRRect SIEMPRE, radio interpolado
              // 0→28. Antes al cruzar 0.5 el tipo cambiaba y todo el
              // Scaffold del reproductor se remontaba en el primer
              // frame del arrastre (y al volver), incluido el video
              // de portada animada.
              child: ClipRRect(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(
                    (_dragAnim.value / 28).clamp(0.0, 1.0) * 28,
                  ),
                ),
                clipBehavior: _dragAnim.value > 0.5
                    ? Clip.antiAlias
                    : Clip.none,
                child: child,
              ),
            );
          },
          child: Scaffold(
            backgroundColor: material ? scheme.surface : Colors.transparent,
            body: Stack(
              children: <Widget>[
                // 1.0.4: portada a pantalla completa como la
                // referencia: imagen arriba y colores que continúan
                // abajo con blur; animada si el álbum tiene. En
                // letra/cola la capa nítida baja para leer el texto,
                // y en PC queda el blur de fondo sin estirar.
                if (material)
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: _MaterialPlayerBackdrop(
                        thumbnailUrl: player.thumbnailUrl,
                        videoId: player.videoId,
                      ),
                    ),
                  )
                else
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
                              // +135: en video, fondo desenfocado sin
                              // portada nítida atrás del video.
                              sharpOpacity:
                                  isDesktopPlatform ||
                                      isLandscape ||
                                      (_videoMode && player.isVideo)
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
                if (dj.speaking)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 180),
                          child: DjOrb(amplitude: dj.amplitude),
                        ),
                      ),
                    ),
                  ),
                SafeArea(
                  child: Column(
                    children: <Widget>[
                      _buildHandleRow(
                        player: player,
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
                              child: _buildBottomClusterLive(lyrics: lyrics),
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
  Widget _buildHandleRow({
    required PlayerState player,
    bool landscape = false,
  }) {
    final material = isMaterialExpressive(context);
    final scheme = Theme.of(context).colorScheme;
    if (isDesktopPlatform) {
      return SizedBox(
        height: 56,
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: material
                ? IconButton.filledTonal(
                    key: const ValueKey('player-close-x'),
                    tooltip: context.s.close,
                    onPressed: _minimize,
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: const Icon(Icons.close, size: 24),
                  )
                : IconButton(
                    key: const ValueKey('player-close-x'),
                    tooltip: context.s.close,
                    onPressed: _minimize,
                    style: IconButton.styleFrom(
                      hoverColor: Colors.white.withValues(alpha: 0.12),
                      backgroundColor: Colors.white.withValues(alpha: 0.08),
                    ),
                    icon: const PocoyiIcon(
                      Icons.close,
                      color: Colors.white,
                      size: 28,
                    ),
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
        height: landscape ? (material ? 48 : 32) : 56,
        child: material
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: <Widget>[
                    IconButton(
                      key: const ValueKey('player-minimize'),
                      tooltip: context.s.minimize,
                      onPressed: _minimize,
                      icon: Icon(
                        Icons.keyboard_arrow_down,
                        size: 28,
                        color: scheme.onSurface,
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: Container(
                          width: 36,
                          height: 5,
                          decoration: BoxDecoration(
                            color: scheme.onSurface.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                    Builder(
                      builder: (buttonContext) => IconButton(
                        tooltip: context.s.moreOptions,
                        onPressed: () =>
                            _showActionsSheet(buttonContext, player),
                        icon: Icon(
                          Icons.more_vert,
                          size: 24,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : Center(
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
    final material = isMaterialExpressive(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final coverMax = MediaQuery.sizeOf(context).shortestSide >= 600
            ? MornyePlayer.coverMaxLarge
            : MornyePlayer.coverMaxPhone;
        // Material Mornye 5.6: portada tarjeta con 32 dp de aire
        // por lado, dejando sitio al título debajo.
        final coverSize = material
            ? (width - 64).clamp(0.0, (height - 116).clamp(0.0, coverMax))
            : (width - 48).clamp(0.0, (height - 8).clamp(0.0, coverMax));
        // 1.0.4: ya no hay cuadrado simple en la página de portada
        // (la imagen llena el fondo). El rect grande solo ancla el
        // header abajo, sobre la continuación con blur, y el morph
        // a la carátula compacta de letra/cola.
        final fullRect = Rect.fromLTWH(
          (width - coverSize) / 2,
          material
              ? ((height - 116 - coverSize) / 2).clamp(8.0, height)
              : (height - 132 - coverSize).clamp(8.0, height),
          coverSize,
          coverSize,
        );
        final compactRect = material
            ? const Rect.fromLTWH(20, 8, 64, 64)
            : const Rect.fromLTWH(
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
                // +134: video oficial en el sitio de la portada
                // (16:9 centrado en su rect), con su audio. Al
                // abrir letra/cola se recoge con el morph.
                if (_videoMode && player.isVideo && p < 0.5)
                  Positioned(
                    left: fullRect.left,
                    width: fullRect.width,
                    top:
                        fullRect.top +
                        (fullRect.height - fullRect.width * 9 / 16) / 2,
                    height: fullRect.width * 9 / 16,
                    child: IgnorePointer(
                      child: _videoSurface(radius: material ? 32 : 16),
                    ),
                  ),
                // Panel de letra / cola (debajo del header compacto).
                // Las dos páginas viven montadas y hacen crossfade con
                // el progreso: cambiar de letra a cola no desmonta la
                // letra (su timer y su scroll sobreviven).
                Positioned(
                  left: 0,
                  right: 0,
                  top: 8 + (material ? 64 : MornyePlayer.compactCover) + 16,
                  bottom: 0,
                  child: IgnorePointer(
                    ignoring: p < 0.5,
                    child: _fadePanel(
                      // 5.6: el panel entra con retraso suave para
                      // no encimarse con el título/artista mientras
                      // el header todavía viaja a su sitio compacto
                      // (se veían duplicados/encimados a mitad del
                      // morph).
                      opacity: ((morph - 0.35) / 0.65).clamp(0.0, 1.0),
                      child: Transform.translate(
                        offset: Offset(0, (material ? 16 : 24) * (1 - morph)),
                        child: Stack(
                          children: <Widget>[
                            _fadePanel(
                              opacity: playerPanelOpacities(
                                p,
                                transitFrom: _transitFrom,
                                transitTo: _transitTo,
                              ).lyrics,
                              child: IgnorePointer(
                                ignoring: _activePanel != 1,
                                child: RepaintBoundary(
                                  child: !_lyricsMounted
                                      ? const SizedBox.expand()
                                      : SyncedLyricsView(
                                          videoId: player.videoId,
                                          title: player.title ?? '',
                                          artist: player.channel ?? '',
                                          durationMs: player.durationMs,
                                          visible: p >= 0.5 && p < 1.5,
                                        ),
                                ),
                              ),
                            ),
                            _fadePanel(
                              opacity: playerPanelOpacities(
                                p,
                                transitFrom: _transitFrom,
                                transitTo: _transitTo,
                              ).queue,
                              child: IgnorePointer(
                                ignoring: _activePanel != 2,
                                child: RepaintBoundary(
                                  child: !_queueMounted
                                      ? const SizedBox.expand()
                                      : UpNextPage(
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
                              : (material
                                    ? 0.9
                                    : MornyePlayer.coverPausedScale),
                        ),
                        duration: _panelMotion.duration,
                        curve: _panelMotion.curve,
                        builder: (context, scale, child) {
                          return Transform.scale(scale: scale, child: child);
                        },
                        child: _fadePanel(
                          // En vidrio manda el fondo a pantalla
                          // completa y el cuadrado aparece al
                          // morphar; en Material la portada tarjeta
                          // se ve siempre y viaja al header compacto.
                          opacity: material ? 1 : morph.clamp(0.0, 1.0),
                          child: RepaintBoundary(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  material
                                      ? (player.isPlaying ? 32 : 40) *
                                                (1 - morph) +
                                            16 * morph
                                      : MornyePlayer.coverRadius,
                                ),
                                boxShadow: <BoxShadow>[
                                  BoxShadow(
                                    color: material
                                        ? Theme.of(context).colorScheme.shadow
                                              .withValues(alpha: 0.28)
                                        : Colors.black38,
                                    blurRadius: material ? 32 : 24,
                                    offset: Offset(0, material ? 12 : 8),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  material
                                      ? (player.isPlaying ? 32 : 40) *
                                                (1 - morph) +
                                            16 * morph
                                      : MornyePlayer.coverRadius,
                                ),
                                child: Container(
                                  color: material
                                      ? Theme.of(context)
                                            .colorScheme
                                            .surfaceContainerHighest
                                      : PocoyiColors.darkSurfaceVariant,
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
                      (material ? 28 : 28) +
                      ((material
                                  ? 100
                                  : MornyePlayer.contentInset +
                                        MornyePlayer.compactCover +
                                        12) -
                              28) *
                          morph,
                  right: material ? 20 : 28,
                  top:
                      fullRect.bottom +
                      (material ? 24 : 20) +
                      ((material ? 16 : 20) -
                              (fullRect.bottom + (material ? 24 : 20))) *
                          morph,
                  child: _buildHeader(player: player, progress: morph),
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
                                  borderRadius: BorderRadius.circular(
                                    isMaterialExpressive(context) ? 32 : 16,
                                  ),
                                  boxShadow: <BoxShadow>[
                                    BoxShadow(
                                      color: isMaterialExpressive(context)
                                          ? Theme.of(context).colorScheme.shadow
                                                .withValues(alpha: 0.28)
                                          : Colors.black45,
                                      blurRadius: 36,
                                      offset: const Offset(0, 14),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(
                                    isMaterialExpressive(context) ? 32 : 16,
                                  ),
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
                        _buildHeader(player: player, progress: 0),
                        const SizedBox(height: 12),
                        _buildBottomClusterLive(desktop: true),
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
                  color: isMaterialExpressive(context)
                      ? Theme.of(context).colorScheme.surfaceContainerLow
                      : Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(
                    isMaterialExpressive(context) ? 28 : 24,
                  ),
                  border: isMaterialExpressive(context)
                      ? null
                      : Border.all(color: Colors.white.withValues(alpha: 0.10)),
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
                            if (isMaterialExpressive(context)) ...<Widget>[
                              const Spacer(),
                              _ModeToolbar(
                                segmentWidth: 56,
                                shuffle: player.shuffle,
                                repeatMode: player.repeatMode,
                                shuffleTooltip: player.shuffle
                                    ? context.s.shuffleOn
                                    : context.s.shuffleOff,
                                repeatTooltip: switch (player.repeatMode) {
                                  1 => context.s.repeatAll,
                                  2 => context.s.repeatOne,
                                  _ => context.s.repeatOff,
                                },
                                onShuffle: () {
                                  HapticFeedback.lightImpact();
                                  ref.read(hostChannelProvider).toggleShuffle();
                                },
                                onRepeat: () {
                                  HapticFeedback.lightImpact();
                                  ref
                                      .read(hostChannelProvider)
                                      .cycleRepeatMode();
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                      Expanded(
                        child: Stack(
                          children: <Widget>[
                            _fadePanel(
                              opacity: showQueue ? 0.0 : 1.0,
                              child: IgnorePointer(
                                ignoring: showQueue,
                                child: RepaintBoundary(
                                  child: SyncedLyricsView(
                                    videoId: player.videoId,
                                    title: player.title ?? '',
                                    artist: player.channel ?? '',
                                    durationMs: player.durationMs,
                                    visible: !showQueue,
                                  ),
                                ),
                              ),
                            ),
                            _fadePanel(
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
    if (isMaterialExpressive(context)) {
      final scheme = Theme.of(context).colorScheme;
      return Semantics(
        button: true,
        selected: selected,
        label: label,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: selected ? 1 : 0),
          duration: MaterialMotion.reduced(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) => Material(
            color: Color.lerp(
              scheme.onSurface.withValues(alpha: 0.08),
              scheme.primary.withValues(alpha: 0.4),
              t,
            ),
            borderRadius: BorderRadius.circular(999),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: Color.lerp(
                      scheme.onSurfaceVariant,
                      scheme.onSurface,
                      t,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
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
            .clamp(0.0, constraints.maxHeight - 110)
            .clamp(0.0, 340.0);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(
              width: leftWidth,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Hero(
                    tag: 'now-playing-artwork',
                    child: RepaintBoundary(
                      child: SizedBox(
                        key: const ValueKey('landscape-player-artwork'),
                        width: _videoMode && player.isVideo
                            ? leftWidth - 40
                            : coverSize,
                        height: _videoMode && player.isVideo
                            ? (leftWidth - 40) * 9 / 16
                            : coverSize,
                        child: _videoMode && player.isVideo
                            ? _videoSurface(
                                radius: isMaterialExpressive(context)
                                    ? 32
                                    : MornyePlayer.coverRadius,
                              )
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  isMaterialExpressive(context)
                                      ? 32
                                      : MornyePlayer.coverRadius,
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
                  const SizedBox(height: 12),
                  // +132: salida / letra / a continuación bajo la
                  // portada en horizontal. +133: cada botón se
                  // enciende/apaga con transición (fondo + escala),
                  // también al salir de su menú.
                  Row(
                    key: const ValueKey('landscape-panel-buttons'),
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      _LandscapePanelButton(
                        tooltip: context.s.audioOutput,
                        icon: Icons.speaker_group_outlined,
                        active: _outputSheetOpen,
                        onPressed: () async {
                          HapticFeedback.lightImpact();
                          setState(() => _outputSheetOpen = true);
                          await showAudioOutputSheet(context, ref);
                          if (mounted) {
                            setState(() => _outputSheetOpen = false);
                          }
                        },
                      ),
                      const SizedBox(width: 24),
                      _LandscapePanelButton(
                        tooltip: _activePanel == 1
                            ? context.s.backToPlayer
                            : context.s.lyrics,
                        icon: isMaterialExpressive(context)
                            ? Icons.lyrics_outlined
                            : CupertinoIcons.quote_bubble,
                        active: _activePanel == 1,
                        onPressed: () => _goToPage(
                          _activePanel == 1
                              ? PlayerPanel.cover
                              : PlayerPanel.lyrics,
                        ),
                      ),
                      const SizedBox(width: 24),
                      _LandscapePanelButton(
                        tooltip: context.s.upNext,
                        icon: isMaterialExpressive(context)
                            ? Icons.queue_music
                            : CupertinoIcons.list_bullet,
                        active: _activePanel == 2,
                        onPressed: () => _goToPage(
                          _activePanel == 2
                              ? PlayerPanel.cover
                              : PlayerPanel.queue,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 20, 8),
                // +132 como BitChord: en letra/a continuación la
                // derecha completa es el panel, sin nombre ni
                // controles de la canción. +133: las tres capas
                // viven montadas y se cruzan con fade+slide según
                // el progreso continuo; entrar y salir es el mismo
                // recorrido al revés y la letra no se remonta (su
                // scroll no salta al reabrir).
                child: AnimatedBuilder(
                  animation: _landscapePanelAnim,
                  builder: (context, _) {
                    final progress = _landscapePanelAnim.value;
                    Widget layer(int index, Widget child) {
                      final spec = landscapePanelLayer(progress, index);
                      return Positioned.fill(
                        child: IgnorePointer(
                          ignoring: _activePanel != index,
                          child: _fadePanel(
                            opacity: spec.opacity,
                            child: Transform.translate(
                              offset: Offset(spec.dx, 0),
                              child: child,
                            ),
                          ),
                        ),
                      );
                    }

                    return Stack(
                      key: const ValueKey('landscape-player-panel'),
                      children: <Widget>[
                        layer(
                          0,
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              _buildHeader(player: player, progress: 1),
                              const SizedBox(height: 16),
                              KeyedSubtree(
                                key: const ValueKey(
                                  'landscape-player-controls',
                                ),
                                child: _buildBottomClusterLive(
                                  compact: true,
                                  hidePanelRow: true,
                                  lyrics: lyrics,
                                ),
                              ),
                            ],
                          ),
                        ),
                        layer(
                          1,
                          !_lyricsMounted
                              ? const SizedBox.shrink()
                              : RepaintBoundary(
                                  child: SyncedLyricsView(
                                    videoId: player.videoId,
                                    title: player.title ?? '',
                                    artist: player.channel ?? '',
                                    durationMs: player.durationMs,
                                    visible: _activePanel == 1,
                                  ),
                                ),
                        ),
                        layer(
                          2,
                          !_queueMounted
                              ? const SizedBox.shrink()
                              : RepaintBoundary(
                                  child: UpNextPage(
                                    player: player,
                                    compact: true,
                                    onPlayAt: (index) => ref
                                        .read(hostChannelProvider)
                                        .playAt(index),
                                  ),
                                ),
                        ),
                      ],
                    );
                  },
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
  Widget _buildHeader({required PlayerState player, required double progress}) {
    if (isMaterialExpressive(context)) {
      return _buildMaterialHeader(player: player, progress: progress);
    }
    final p = progress.clamp(0.0, 1.0);
    final transitioning = p > 0.001 && p < 0.999;
    final compact = p >= 0.999;
    final titleSize = compact ? 18.0 : MornyePlayer.titleFontSize;
    final artistSize = compact ? 16.0 : MornyePlayer.artistFontSize;
    final iconSize = compact ? MornyePlayer.compactIconSize : 24.0;
    final textScale = transitioning ? (20 - 2 * p) / 20 : 1.0;
    final iconScale = transitioning ? (24 + 4 * p) / 24 : 1.0;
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
                      // 1.0.9+99: título en una línea con ellipsis
                      // limpio; la marquesina duplicada se veía
                      // encimada/desalineada en títulos largos.
                      child: Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              player.title ?? context.s.noTrack,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(
                                    fontSize: titleSize,
                                    height: MornyePlayer.headerLineHeight,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                            ),
                          ),
                          if (player.explicit) ...<Widget>[
                            const SizedBox(width: 6),
                            const _ExplicitBadge(),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    // 1.0.9+100: todos los artistas, cada uno
                    // picable a su perfil; marquesina suave solo
                    // si no caben, como BitChord.
                    ArtistsLine(
                      artists: _currentItem(player).displayArtists,
                      style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                        fontSize: artistSize,
                        height: MornyePlayer.headerLineHeight,
                        color: Colors.white.withValues(
                          alpha: MornyePlayer.artistAlpha,
                        ),
                      ),
                      onTapArtist: (artist) =>
                          _openArtistSmoothly(_currentItem(player), artist),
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
                  icon: PocoyiIcon(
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
                    icon: const PocoyiIcon(CupertinoIcons.arrow_down_circle),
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
                      icon: const PocoyiIcon(CupertinoIcons.ellipsis),
                      onPressed: () => _showActionsSheet(buttonContext, player),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Header Material Mornye 5.6: título grande en negrita (dos
  /// líneas en portada, una en compacto), artista tranquilo y
  /// acciones en pastillas velo de 56×48 (favorito se tiñe del
  /// acento). El ⋯ vive en la barra superior, como Mornye.
  Widget _buildMaterialHeader({
    required PlayerState player,
    required double progress,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final compact = progress >= 0.5;
    final favorite = _isFavorite(player);
    Widget pill({
      required String tooltip,
      required Widget icon,
      required bool selected,
      required VoidCallback onPressed,
    }) {
      return Semantics(
        button: true,
        selected: selected,
        label: tooltip,
        child: Tooltip(
          message: tooltip,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: selected ? 1 : 0),
            duration: MaterialMotion.reduced(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            builder: (context, t, _) => Material(
              color: Color.lerp(
                scheme.onSurface.withValues(alpha: 0.16),
                scheme.primary.withValues(alpha: 0.4),
                t,
              ),
              borderRadius: BorderRadius.circular(24),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onPressed,
                borderRadius: BorderRadius.circular(24),
                child: SizedBox(
                  width: 56,
                  height: 48,
                  child: Center(child: icon),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              GestureDetector(
                onTap: compact ? () => _goToPage(PlayerPanel.cover) : null,
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: AnimatedSwitcher(
                        duration: MaterialMotion.reduced(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 250),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.12),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: Text(
                          player.title ?? context.s.noTrack,
                          key: ValueKey<String>(player.videoId),
                          maxLines: compact ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style:
                              (compact
                                      ? theme.textTheme.titleLarge
                                      : theme.textTheme.headlineSmall)
                                  ?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurface,
                                  ),
                        ),
                      ),
                    ),
                    if (player.explicit) ...<Widget>[
                      const SizedBox(width: 6),
                      const _ExplicitBadge(),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 6),
              ArtistsLine(
                artists: _currentItem(player).displayArtists,
                style: theme.textTheme.bodyLarge!.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                onTapArtist: (artist) =>
                    _openArtistSmoothly(_currentItem(player), artist),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        pill(
          tooltip: favorite ? context.s.removeFavorite : context.s.favorite,
          selected: favorite,
          icon: MaterialGlyphSwap(
            child: Icon(
              favorite ? Icons.favorite : Icons.favorite_border,
              key: ValueKey<bool>(favorite),
              size: 24,
              color: scheme.onSurface,
            ),
          ),
          onPressed: () {
            HapticFeedback.lightImpact();
            _toggleFavorite(player);
          },
        ),
        if (!compact && looksLikeYoutubeVideoId(player.videoId)) ...<Widget>[
          const SizedBox(width: 8),
          pill(
            tooltip: context.s.download,
            selected: false,
            icon: Icon(
              Icons.download_for_offline_outlined,
              size: 24,
              color: scheme.onSurfaceVariant,
            ),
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
        ],
      ],
    );
  }

  /// Cluster inferior (Mornye `PlayerPlaybackControls` + fila
  /// inferior de `now_playing_screen.dart`): seek + tiempos con
  /// pastilla, transporte, volumen, fila inferior y "Playing on".
  /// Se auto-oculta a los 5 s en letra/cola.
  /// Cluster vivo sin reconstruir todo por tick de posición: el
  /// exterior solo observa campos que cambian de verdad; la posición
  /// la observa únicamente la franja de seek/tiempos de adentro.
  Widget _buildBottomClusterLive({
    bool desktop = false,
    bool compact = false,
    bool hidePanelRow = false,
    LyricsResult? lyrics,
  }) {
    return Consumer(
      builder: (context, ref, _) {
        ref.watch(
          playerStateProvider.select(
            (s) => (
              s.videoId,
              s.durationMs,
              s.isPlaying,
              s.isLoadingStream,
              s.isMixing,
              s.mixingNextTitle,
              s.isSeeking,
              s.formatInfo?.qualityLabel,
              s.radioActive,
              s.playbackSpeed,
              s.volume,
              s.shuffle,
              s.repeatMode,
            ),
          ),
        );
        return _buildBottomCluster(
          player: ref.read(playerStateProvider),
          desktop: desktop,
          compact: compact,
          hidePanelRow: hidePanelRow,
          lyrics: lyrics,
        );
      },
    );
  }

  Widget _buildBottomCluster({
    required PlayerState player,
    bool desktop = false,
    bool compact = false,
    bool hidePanelRow = false,
    LyricsResult? lyrics,
  }) {
    final host = ref.read(hostChannelProvider);
    final material = isMaterialExpressive(context);
    final scheme = Theme.of(context).colorScheme;
    final screenHeight = MediaQuery.sizeOf(context).height;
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
            // 1.0.9+103: la línea de letra va PEGADA encima del
            // tiempo de reproducción (como BitChord), ya no bajo
            // los artistas separada del seek. Al abrir letra/cola
            // se recoge con el progreso de página.
            if (lyrics != null && lyrics.lines.isNotEmpty)
              ValueListenableBuilder<double>(
                valueListenable: _pageProgress,
                builder: (context, progress, _) {
                  final visible = (1 - progress.clamp(0.0, 1.0)).clamp(
                    0.0,
                    1.0,
                  );
                  return ClipRect(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      heightFactor: visible,
                      child: Opacity(
                        opacity: visible,
                        child: Consumer(
                          builder: (context, ref, _) {
                            final playback = ref.watch(
                              playerStateProvider.select(
                                (s) => (s.positionMs, s.isPlaying),
                              ),
                            );
                            return _LyricsStrip(
                              lyrics: lyrics,
                              positionMs: playback.$1,
                              durationMs: player.durationMs,
                              isPlaying: playback.$2,
                              onTap: () => _goToPage(PlayerPanel.lyrics),
                            );
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
            // Seek + tiempos con pastilla de formato. Solo esta
            // franja observa la posición (tick ~250 ms).
            Consumer(
              builder: (context, ref, _) {
                final positionMs = ref.watch(
                  playerStateProvider.select((s) => s.positionMs),
                );
                final sliderValue = _seeking
                    ? _seekValue
                    : (player.durationMs > 0
                          ? (positionMs / player.durationMs).clamp(0.0, 1.0)
                          : 0.0);
                final remainingMs = (player.durationMs - positionMs).clamp(
                  0,
                  1 << 31,
                );
                return Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: material ? 16 : MornyePlayer.timelinePadding,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (material)
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(end: _seeking ? 22 : 16),
                          duration: MaterialMotion.reduced(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          builder: (context, trackHeight, child) => SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: trackHeight,
                              activeTrackColor: scheme.primary,
                              inactiveTrackColor: scheme.secondaryContainer,
                              thumbColor: scheme.primary,
                            ),
                            child: child!,
                          ),
                          child: MornyeSeekSlider(
                            value: sliderValue,
                            onChangeStart: (_) {
                              if (!_seeking) setState(() => _seeking = true);
                            },
                            onChanged: (value) =>
                                setState(() => _seekValue = value),
                            onChangeEnd: (value) {
                              setState(() => _seeking = false);
                              host.seekTo((value * player.durationMs).toInt());
                            },
                          ),
                        )
                      else
                        MornyeSeekSlider(
                          value: sliderValue,
                          onChangeStart: (_) {
                            if (!_seeking) setState(() => _seeking = true);
                          },
                          onChanged: (value) =>
                              setState(() => _seekValue = value),
                          onChangeEnd: (value) {
                            setState(() => _seeking = false);
                            host.seekTo((value * player.durationMs).toInt());
                          },
                        ),
                      // Tiempos levantados -12 dp bajo la pista, con la
                      // pastilla de formato en el centro.
                      Transform.translate(
                        offset: Offset(
                          0,
                          material ? 0 : -MornyePlayer.timelineLineLift,
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: material ? 12 : 8,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                _formatDuration(
                                  _seeking
                                      ? (_seekValue * player.durationMs).toInt()
                                      : positionMs,
                                ),
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                      fontFeatures: material
                                          ? const <FontFeature>[
                                              FontFeature.tabularFigures(),
                                            ]
                                          : null,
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
                                      ? SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: material
                                              ? CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                  color: scheme.primary,
                                                )
                                              : const CupertinoActivityIndicator(
                                                  radius: 7,
                                                  color: Colors.white,
                                                ),
                                        )
                                      // 1.0.9+99: sin pastilla
                                      // "Mejora DSP" (BitChord no la
                                      // dice; la mejora sigue en el
                                      // ecualizador). Formato/radio/
                                      // tempo se encogen antes que
                                      // encimarse con los tiempos.
                                      : FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: <Widget>[
                                              if (qualityLabel.isNotEmpty)
                                                _QualityBadge(
                                                  label: qualityLabel,
                                                ),
                                              if (player
                                                  .radioActive) ...<Widget>[
                                                if (qualityLabel.isNotEmpty)
                                                  const SizedBox(width: 6),
                                                _QualityBadge(
                                                  label:
                                                      context.s.radioInfinite,
                                                ),
                                              ],
                                              if (showTempoBadge) ...<Widget>[
                                                if (qualityLabel.isNotEmpty ||
                                                    player.radioActive)
                                                  const SizedBox(width: 6),
                                                _TempoBadge(
                                                  speed: player.playbackSpeed,
                                                ),
                                              ],
                                              // 1.0.13+126: cuenta
                                              // regresiva del
                                              // temporizador, solo
                                              // mientras está activo;
                                              // tocarla lo cambia o
                                              // cancela. Apagado no
                                              // deja ningún letrero.
                                              SleepTimerChip(
                                                onPlayer: true,
                                                withLeadingGap:
                                                    qualityLabel.isNotEmpty ||
                                                    player.radioActive ||
                                                    showTempoBadge,
                                              ),
                                            ],
                                          ),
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
                                      fontFeatures: material
                                          ? const <FontFeature>[
                                              FontFeature.tabularFigures(),
                                            ]
                                          : null,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            // Transporte (Mornye `player_playback_controls.dart`):
            // en teléfono SOLO anterior / play-pausa / siguiente,
            // spaceEvenly, padding 32. Shuffle y repeat viven en la
            // cola (Up Next), no aquí: la 3.3 los puso en el transporte
            // y el vídeo los desmiente. Play 60 dp sonando / 54 en
            // pausa, objetivo táctil 68; saltos 40 dp.
            if (material)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: _MaterialTransport(
                  isPlaying: player.isPlaying,
                  isLoading: player.isLoadingStream,
                  compact: compact,
                  previousTooltip: context.s.previous,
                  nextTooltip: context.s.next,
                  playTooltip: player.isPlaying ? 'Pausar' : context.s.play,
                  onPrevious: () {
                    HapticFeedback.lightImpact();
                    host.previous();
                  },
                  onPlayPause: () {
                    HapticFeedback.heavyImpact();
                    host.togglePlay();
                  },
                  onNext: () {
                    HapticFeedback.lightImpact();
                    host.next();
                  },
                ),
              )
            else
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
                                child: CupertinoActivityIndicator(
                                  radius: 14,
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
                padding: EdgeInsets.symmetric(
                  horizontal: material ? 28 : MornyePlayer.timelinePadding,
                ),
                child: SliderTheme(
                  data: material
                      ? SliderTheme.of(context).copyWith(
                          trackHeight: 10,
                          activeTrackColor: scheme.primary,
                          inactiveTrackColor: scheme.secondaryContainer,
                          thumbColor: scheme.primary,
                        )
                      : SliderTheme.of(context),
                  child: MornyeVolumeSlider(
                    value: player.volume.clamp(0.0, 1.0),
                    // +141: el host pausa en 0 y reanuda al
                    // subir; no pausar aquí o parecería manual.
                    onChanged: (value) => host.setVolume(value),
                  ),
                ),
              ),
              const SizedBox(height: 4),
            ] else
              const SizedBox(height: 8),
            // Fila inferior: en vidrio 72% [letra] [salida] [cola];
            // en Material, pastillas Mornye 5.6 de 56×48 con velo:
            // [letra] [aleatorio|repetir conectados] [cola] [salida].
            // En PC no va: letra/cola son el panel derecho fijo.
            if (!desktop && !hidePanelRow)
              if (material)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final segment = ((constraints.maxWidth - 4 * 8) / 5)
                          .clamp(0.0, 56.0);
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          _FooterPill(
                            width: segment,
                            tooltip: _activePanel == 1
                                ? context.s.backToPlayer
                                : context.s.lyrics,
                            icon: Icons.lyrics_outlined,
                            selected: _activePanel == 1,
                            onPressed: () => _goToPage(
                              _activePanel == 1
                                  ? PlayerPanel.cover
                                  : PlayerPanel.lyrics,
                            ),
                          ),
                          _ModeToolbar(
                            segmentWidth: segment,
                            shuffle: player.shuffle,
                            repeatMode: player.repeatMode,
                            shuffleTooltip: player.shuffle
                                ? context.s.shuffleOn
                                : context.s.shuffleOff,
                            repeatTooltip: switch (player.repeatMode) {
                              1 => context.s.repeatAll,
                              2 => context.s.repeatOne,
                              _ => context.s.repeatOff,
                            },
                            onShuffle: () {
                              HapticFeedback.lightImpact();
                              host.toggleShuffle();
                            },
                            onRepeat: () {
                              HapticFeedback.lightImpact();
                              host.cycleRepeatMode();
                            },
                          ),
                          _FooterPill(
                            width: segment,
                            tooltip: context.s.upNext,
                            icon: Icons.queue_music,
                            selected: _activePanel == 2,
                            onPressed: () => _goToPage(
                              _activePanel == 2
                                  ? PlayerPanel.cover
                                  : PlayerPanel.queue,
                            ),
                          ),
                          _FooterPill(
                            width: segment,
                            tooltip: context.s.audioOutput,
                            icon: Icons.speaker_group_outlined,
                            selected: _outputSheetOpen,
                            onPressed: () async {
                              HapticFeedback.lightImpact();
                              setState(() => _outputSheetOpen = true);
                              await showAudioOutputSheet(context, ref);
                              if (mounted) {
                                setState(() => _outputSheetOpen = false);
                              }
                            },
                          ),
                        ],
                      );
                    },
                  ),
                )
              else
                FractionallySizedBox(
                  widthFactor: MornyePlayer.bottomRowWidthFactor,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      IconButton(
                        tooltip: _activePanel == 1
                            ? context.s.backToPlayer
                            : context.s.lyrics,
                        color: Colors.white,
                        style: IconButton.styleFrom(
                          backgroundColor: _activePanel == 1
                              ? Colors.white.withValues(alpha: 0.16)
                              : Colors.transparent,
                        ),
                        icon: const PocoyiIcon(
                          CupertinoIcons.quote_bubble,
                          size: 27,
                        ),
                        onPressed: () => _goToPage(
                          _activePanel == 1
                              ? PlayerPanel.cover
                              : PlayerPanel.lyrics,
                        ),
                      ),
                      IconButton(
                        tooltip: context.s.audioOutput,
                        color: Colors.white,
                        icon: const PocoyiIcon(
                          Icons.speaker_group_outlined,
                          size: 27,
                        ),
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          showAudioOutputSheet(context, ref);
                        },
                      ),
                      IconButton(
                        tooltip: context.s.upNext,
                        color: Colors.white,
                        style: IconButton.styleFrom(
                          backgroundColor: _activePanel == 2
                              ? Colors.white.withValues(alpha: 0.16)
                              : Colors.transparent,
                        ),
                        icon: const PocoyiIcon(
                          CupertinoIcons.list_bullet,
                          size: 27,
                        ),
                        onPressed: () => _goToPage(
                          _activePanel == 2
                              ? PlayerPanel.cover
                              : PlayerPanel.queue,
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
            if (!desktop && material)
              const SizedBox(height: 8)
            else if (!desktop &&
                screenHeight >= MornyePlayer.playingOnMinHeight)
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
    artists: player.artists,
  );

  bool _isFavorite(PlayerState player) =>
      ref.watch(userLibraryProvider).isFavorite(_currentItem(player)) ||
      player.isLiked;

  /// 1.0.9+101: ya descargada = sin «Descargar» en el menú ⋯
  /// (misma regla que Biblioteca). Se revisa el catálogo real de
  /// descargas por videoId; un archivo local tampoco lo muestra.
  bool _isDownloaded(PlayerState player) {
    if (!looksLikeYoutubeVideoId(player.videoId)) return true;
    return ref
        .read(downloadCatalogProvider)
        .any(
          (d) =>
              d.videoId == player.videoId &&
              (d.status == 'COMPLETED' || d.filePath != null),
        );
  }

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
  /// de artista), Speed and pitch (no existe); Equalizer sí existe desde 1.0.8+95. Al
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
        if (!_isDownloaded(player))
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
          // +135: convertir va en el menú ⋯, no en la fila
          // inferior (orden de Linejaque).
          MornyeMenuAction(
            icon: _videoMode
                ? CupertinoIcons.music_note
                : CupertinoIcons.play_rectangle,
            label: _videoMode ? context.s.backToSong : context.s.watchVideo,
            selected: _videoMode,
            onPressed: () => unawaited(_toggleVideoMode()),
          ),
          MornyeMenuAction(
            icon: CupertinoIcons.antenna_radiowaves_left_right,
            label: player.radioActive
                ? context.s.exitRadio
                : context.s.startRadio,
            subtitle: player.radioActive ? player.radioTitle : null,
            onPressed: () {
              if (player.radioActive) {
                host.stopRadio();
              } else {
                host.playStream(
                  _currentItem(player),
                  radio: true,
                  radioTitle: player.channel == null || player.channel!.isEmpty
                      ? player.title
                      : '${player.title} · ${player.channel}',
                );
              }
            },
          ),
          goToAlbumAction(context, ref, _currentItem(player)),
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
          goToArtistAction(
            context,
            ref,
            _currentItem(player),
            onPick: (artist) =>
                _openArtistSmoothly(_currentItem(player), artist),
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
          if (!isDesktopPlatform)
            MornyeMenuAction(
              icon: CupertinoIcons.slider_horizontal_3,
              label: context.s.equalizer,
              subtitle: _equalizerSubtitle(context),
              onPressed: () => openEqualizerPage(context),
            ),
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
            // 1.0.13+126: cuenta regresiva real si está activo.
            subtitle: () {
              final sleep = ref.read(sleepTimerProvider);
              if (!sleep.isActive) return null;
              return sleep.remainingLabel ?? context.s.timerEndOfTrack;
            }(),
            onPressed: () => showSleepTimerSheet(context, ref),
          ),
        ],
      ],
    );
    _menuReturnKey.currentState?.push();
  }

  String _equalizerSubtitle(BuildContext context) {
    final settings = ref.read(audioProcessingProvider);
    if (!settings.equalizerEnabled && !settings.enhancementEnabled) {
      return context.s.disabled;
    }
    final mode = settings.mode == EqualizerMode.dynamic
        ? context.s.equalizerDynamic
        : context.s.equalizerPresetName(settings.presetId);
    // Sin texto "Mejora DSP" en el reproductor (1.0.9+99).
    return mode;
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

  Future<void> _showTempoMenu(BuildContext context, PlayerState player) async {
    final host = ref.read(hostChannelProvider);
    const speeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    final material = isMaterialExpressive(context);
    await showMornyeSheet<void>(
      context,
      glassEnabled: ref.read(glassActuallyEnabledProvider),
      child: material
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
                    child: Text(
                      context.s.tempo,
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  for (var i = 0; i < speeds.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(height: 2),
                    Material(
                      color: player.playbackSpeed == speeds[i]
                          ? Theme.of(context).colorScheme.secondaryContainer
                          : Theme.of(context).colorScheme.surfaceContainer,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(i == 0 ? 24 : 4),
                          bottom: Radius.circular(
                            i == speeds.length - 1 ? 24 : 4,
                          ),
                        ),
                      ),
                      child: ListTile(
                        leading: const Icon(Icons.speed, size: 24),
                        title: Text(
                          '${speeds[i]}×',
                          style: Theme.of(context).textTheme.bodyLarge
                              ?.copyWith(
                                fontWeight: player.playbackSpeed == speeds[i]
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                        ),
                        trailing: player.playbackSpeed == speeds[i]
                            ? Icon(
                                Icons.check_circle,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSecondaryContainer,
                              )
                            : null,
                        onTap: () {
                          Navigator.of(context).pop();
                          host.setPlaybackSpeed(speeds[i]);
                        },
                      ),
                    ),
                  ],
                ],
              ),
            )
          : Column(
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
}

/// Tira de letra pegada encima del tiempo de reproducción
/// (1.0.9+103, como BitChord). Con seguimiento sincronizado
/// muestra ahí mismo la línea que suena, siguiendo la canción;
/// si la línea no cabe se desliza dentro de su duración real
/// hasta leerse completa, sin «...». Sin seguimiento, la letra
/// completa se desliza según la duración de la canción para que
/// salga entera, también sin «...» aburridos. Nunca se inventan
/// tiempos por línea: el deslizamiento sin sincronizar es
/// proporcional a la duración total, como pidió Linejaque.
class _LyricsStrip extends StatelessWidget {
  const _LyricsStrip({
    required this.lyrics,
    required this.positionMs,
    required this.durationMs,
    required this.isPlaying,
    required this.onTap,
  });

  final LyricsResult lyrics;
  final int positionMs;
  final int durationMs;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final lines = lyrics.lines;
    final synced = lines.any((line) => line.startMs > 0);
    final material = isMaterialExpressive(context);
    final scheme = Theme.of(context).colorScheme;
    final style = material
        ? Theme.of(context).textTheme.bodyLarge
              ?.copyWith(color: scheme.onSurface.withValues(alpha: 0.88))
        : Theme.of(context).textTheme.titleMedium?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            height: 20 / 16,
            color: Colors.white,
          );

    final String text;
    final double fraction;
    final int spanMs;
    if (synced) {
      var index = -1;
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].startMs <= positionMs) {
          index = i;
        } else {
          break;
        }
      }
      if (index < 0) {
        text = '';
        fraction = 0;
        spanMs = 0;
      } else {
        final line = lines[index];
        final endMs =
            line.endMs ??
            (index + 1 < lines.length
                ? lines[index + 1].startMs
                : (durationMs > line.startMs
                      ? durationMs
                      : line.startMs + 4000));
        spanMs = (endMs - line.startMs).clamp(1, 1 << 31);
        fraction = ((positionMs - line.startMs) / spanMs).clamp(0.0, 1.0);
        text = line.text.trim();
      }
    } else {
      // Sin seguimiento: la letra completa, en orden, deslizándose
      // según cuánto dura la canción.
      text = lines
          .map((line) => line.text.trim())
          .where((line) => line.isNotEmpty)
          .join('   •   ');
      spanMs = durationMs > 0 ? durationMs : 0;
      fraction = spanMs > 0 ? (positionMs / spanMs).clamp(0.0, 1.0) : 0;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        // Alineada con el tiempo de la izquierda, pegada al seek.
        padding: EdgeInsets.fromLTRB(
          material ? 28 : MornyePlayer.timelinePadding + 8,
          material ? 6 : 2,
          material ? 28 : MornyePlayer.timelinePadding + 8,
          material ? 2 : 4,
        ),
        child: SizedBox(
          height: material ? 28 : 22,
          child: Align(
            alignment: Alignment.centerLeft,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.35),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: material
                  ? Row(
                      key: ValueKey<String>(synced ? text : 'plain-lyrics'),
                      children: <Widget>[
                        Expanded(
                          child: _LyricMarquee(
                            text: text,
                            fraction: fraction,
                            spanMs: spanMs,
                            isPlaying: isPlaying,
                            style: style,
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 20,
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                        ),
                      ],
                    )
                  : _LyricMarquee(
                      key: ValueKey<String>(synced ? text : 'plain-lyrics'),
                      text: text,
                      fraction: fraction,
                      spanMs: spanMs,
                      isPlaying: isPlaying,
                      style: style,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Marquesina de una línea (o de la letra completa sin
/// sincronizar): si el texto cabe se queda quieto; si no, se
/// desliza de principio a fin dentro de su duración, con una
/// pausa breve al inicio y al final para poder leerlo. El avance
/// sigue la posición real: pausa lo detiene y un salto de seek
/// lo recoloca sin convulsionar.
class _LyricMarquee extends StatefulWidget {
  const _LyricMarquee({
    super.key,
    required this.text,
    required this.fraction,
    required this.spanMs,
    required this.isPlaying,
    required this.style,
  });

  final String text;
  final double fraction;
  final int spanMs;
  final bool isPlaying;
  final TextStyle? style;

  @override
  State<_LyricMarquee> createState() => _LyricMarqueeState();
}

class _LyricMarqueeState extends State<_LyricMarquee>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _duration,
    value: widget.fraction,
  );
  TextPainter? _painter;
  String? _paintedText;
  TextStyle? _paintedStyle;

  Duration get _duration =>
      Duration(milliseconds: widget.spanMs > 0 ? widget.spanMs : 1000);

  @override
  void initState() {
    super.initState();
    if (widget.isPlaying && widget.spanMs > 0) _controller.forward();
  }

  @override
  void didUpdateWidget(covariant _LyricMarquee oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spanMs != oldWidget.spanMs) {
      _controller.duration = _duration;
    }
    // Recolocar solo si la posición real se separó del avance
    // (seek, cambio de canción): los ticks normales no pelean
    // con la animación.
    if ((widget.fraction - _controller.value).abs() > 0.02) {
      _controller.value = widget.fraction;
    }
    if (widget.isPlaying && widget.spanMs > 0) {
      if (!_controller.isAnimating && _controller.value < 1) {
        _controller.forward();
      }
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _painter?.dispose();
    super.dispose();
  }

  TextPainter _measure() {
    if (_painter == null ||
        _paintedText != widget.text ||
        _paintedStyle != widget.style) {
      _painter?.dispose();
      _paintedText = widget.text;
      _paintedStyle = widget.style;
      _painter = TextPainter(
        text: TextSpan(text: widget.text, style: widget.style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
    }
    return _painter!;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.text.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = _measure();
        final overflow = painter.width - constraints.maxWidth;
        if (overflow <= 0) {
          return Text(
            widget.text,
            maxLines: 1,
            softWrap: false,
            style: widget.style,
          );
        }
        return Semantics(
          label: widget.text.length > 200
              ? widget.text.substring(0, 200)
              : widget.text,
          child: ClipRect(
            child: CustomPaint(
              size: Size(constraints.maxWidth, 22),
              painter: _LyricMarqueePainter(
                painter: painter,
                overflow: overflow,
                progress: _controller,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LyricMarqueePainter extends CustomPainter {
  _LyricMarqueePainter({
    required this.painter,
    required this.overflow,
    required this.progress,
  }) : super(repaint: progress);

  final TextPainter painter;
  final double overflow;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    // Pausa breve al principio y al final; el resto se desliza
    // parejo para leerse completo dentro de su duración.
    final t = progress.value.clamp(0.0, 1.0);
    final slide = t < 0.08
        ? 0.0
        : t > 0.92
        ? 1.0
        : (t - 0.08) / 0.84;
    final y = (size.height - painter.height) / 2;
    painter.paint(canvas, Offset(-overflow * slide, y));
  }

  @override
  bool shouldRepaint(covariant _LyricMarqueePainter oldDelegate) =>
      oldDelegate.painter != painter || oldDelegate.overflow != overflow;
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
    final material = isMaterialExpressive(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: material
            ? scheme.primary.withValues(alpha: 0.4)
            : Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          PocoyiIcon(
            CupertinoIcons.waveform_path,
            size: 14,
            color: material ? scheme.onSurface : Colors.white,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: material ? scheme.onSurface : Colors.white,
                fontWeight: FontWeight.w600,
              ),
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
        color: theme.colorScheme.onSurface.withValues(
          alpha: isMaterialExpressive(context) ? 0.08 : 0.10,
        ),
        borderRadius: BorderRadius.circular(
          isMaterialExpressive(context) ? 999 : 6,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          PocoyiIcon(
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
        color: theme.colorScheme.onSurface.withValues(
          alpha: isMaterialExpressive(context) ? 0.08 : 0.10,
        ),
        borderRadius: BorderRadius.circular(
          isMaterialExpressive(context) ? 999 : 6,
        ),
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
    if (isMaterialExpressive(context)) {
      final scheme = Theme.of(context).colorScheme;
      return IconButton.filled(
        onPressed: widget.onPressed,
        iconSize: 40,
        style: IconButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size(80, 80),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
        ),
        icon: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Icon(
            widget.isPlaying ? Icons.pause : Icons.play_arrow,
            key: ValueKey<bool>(widget.isPlaying),
          ),
        ),
      );
    }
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
                  child: PocoyiIcon(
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
    if (isMaterialExpressive(context)) {
      return IconButton.filledTonal(
        tooltip: widget.tooltip,
        onPressed: widget.onPressed,
        iconSize: 32,
        style: IconButton.styleFrom(minimumSize: const Size(64, 64)),
        icon: PocoyiIcon(widget.icon),
      );
    }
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
                  child: PocoyiIcon(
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

/// Botón de panel apaisado (+133): el fondo activo y la escala
/// del icono se animan con el panel motion al entrar Y al salir
/// del menú, igual para salida, letra y a continuación.
class _LandscapePanelButton extends StatelessWidget {
  const _LandscapePanelButton({
    required this.tooltip,
    required this.icon,
    required this.active,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final motion = _PlayerScreenState._panelMotion;
    return Tooltip(
      message: tooltip,
      child: PocoyiPressable(
        onTap: onPressed,
        pressedScale: 0.92,
        borderRadius: BorderRadius.circular(24),
        semanticLabel: tooltip,
        child: AnimatedContainer(
          duration: motion.duration,
          curve: motion.curve,
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active
                ? Colors.white.withValues(alpha: 0.16)
                : Colors.transparent,
          ),
          child: Center(
            child: AnimatedScale(
              scale: active ? 1.1 : 1.0,
              duration: motion.duration,
              curve: motion.curve,
              child: PocoyiIcon(icon, size: 27, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fondo Material Mornye 5.6: la portada desenfocada tiñe la
/// superficie (velo 72%) y la portada nítida vive como tarjeta en
/// el escenario, no a pantalla completa.
class _MaterialPlayerBackdrop extends StatelessWidget {
  const _MaterialPlayerBackdrop({
    required this.thumbnailUrl,
    required this.videoId,
  });

  final String? thumbnailUrl;
  final String videoId;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(color: scheme.surface),
          AnimatedSwitcher(
            duration: MaterialMotion.reduced(context)
                ? Duration.zero
                : const Duration(milliseconds: 450),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: SizedBox.expand(
              key: ValueKey<String>(videoId),
              // +143 capas: bajo un velo del 72% y blur, decodificar
              // la portada a tamaño completo y desenfocarla a sigma
              // 56 era una capa de pantalla completa carísima que
              // casi no se ve. Portada chica + sigma 32, mismo look.
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 32, sigmaY: 32),
                child: Transform.scale(
                  scale: 1.25,
                  child: CoverImage(
                    url: thumbnailUrl,
                    videoId: videoId,
                    decodeLogicalSize: 96,
                  ),
                ),
              ),
            ),
          ),
          AnimatedContainer(
            duration: MaterialMotion.reduced(context)
                ? Duration.zero
                : const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
            color: scheme.surface.withValues(alpha: 0.72),
          ),
        ],
      ),
    );
  }
}

/// Transporte Material Mornye 5.6: anterior/siguiente 68×72 en
/// `secondaryContainer`, play/pausa 104×72 en `primary`, huecos de
/// 8. Al presionar un botón crece 15% y los vecinos ceden ese ancho
/// (grupo expresivo), con glifo que se intercambia escalando.
class _MaterialTransport extends StatefulWidget {
  const _MaterialTransport({
    required this.isPlaying,
    required this.isLoading,
    required this.compact,
    required this.previousTooltip,
    required this.nextTooltip,
    required this.playTooltip,
    required this.onPrevious,
    required this.onPlayPause,
    required this.onNext,
  });

  final bool isPlaying;
  final bool isLoading;
  final bool compact;
  final String previousTooltip;
  final String nextTooltip;
  final String playTooltip;
  final VoidCallback onPrevious;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;

  @override
  State<_MaterialTransport> createState() => _MaterialTransportState();
}

class _MaterialTransportState extends State<_MaterialTransport> {
  int? _pressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final height = widget.compact ? 56.0 : 72.0;
    final bases = <double>[
      widget.compact ? 56 : 68,
      widget.compact ? 80 : 104,
      widget.compact ? 56 : 68,
    ];
    final reduced = MaterialMotion.reduced(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth - 16;
        final total = bases.fold<double>(0, (sum, w) => sum + w);
        final scale = available < total ? available / total : 1.0;
        final widths = <double>[for (final w in bases) w * scale];
        if (_pressed != null && !reduced) {
          final grow = widths[_pressed!] * 0.15;
          final others =
              widths.fold<double>(0, (sum, w) => sum + w) - widths[_pressed!];
          widths[_pressed!] += grow;
          for (var i = 0; i < widths.length; i++) {
            if (i != _pressed && others > 0) {
              widths[i] -= grow * widths[i] / others;
            }
          }
        }
        Widget button(int index) {
          final isPlay = index == 1;
          final radius = isPlay
              ? (widget.isPlaying ? height * 0.39 : height / 2)
              : 20.0;
          final icon = switch (index) {
            0 => Icons.skip_previous,
            2 => Icons.skip_next,
            _ => widget.isPlaying ? Icons.pause : Icons.play_arrow,
          };
          final tooltip = switch (index) {
            0 => widget.previousTooltip,
            2 => widget.nextTooltip,
            _ => widget.playTooltip,
          };
          final onPressed = switch (index) {
            0 => widget.onPrevious,
            2 => widget.onNext,
            _ => widget.onPlayPause,
          };
          return AnimatedContainer(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 260),
            curve: Curves.easeOutBack,
            width: widths[index],
            height: height,
            child: Semantics(
              button: true,
              label: tooltip,
              child: Tooltip(
                message: tooltip,
                child: Material(
                  color: isPlay ? scheme.primary : scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(radius),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(radius),
                    onTap: onPressed,
                    onTapDown: (_) => setState(() => _pressed = index),
                    onTapUp: (_) => setState(() => _pressed = null),
                    onTapCancel: () => setState(() => _pressed = null),
                    child: Center(
                      child: isPlay && widget.isLoading
                          ? SizedBox(
                              width: 30,
                              height: 30,
                              child: CircularProgressIndicator(
                                strokeWidth: 3,
                                color: scheme.onPrimary,
                              ),
                            )
                          : MaterialGlyphSwap(
                              child: Icon(
                                icon,
                                key: ValueKey<IconData>(icon),
                                size: isPlay ? 40 : 32,
                                color: isPlay
                                    ? scheme.onPrimary
                                    : scheme.onSecondaryContainer,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            button(0),
            const SizedBox(width: 8),
            button(1),
            const SizedBox(width: 8),
            button(2),
          ],
        );
      },
    );
  }
}

/// Pastilla velo Mornye 5.6 (footer Material): 56×48, reposo velo
/// `onSurface` 16%, seleccionada velo `primary` 40%.
class _FooterPill extends StatelessWidget {
  const _FooterPill({
    required this.width,
    required this.tooltip,
    required this.icon,
    required this.selected,
    required this.onPressed,
  });

  final double width;
  final String tooltip;
  final IconData icon;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: selected ? 1 : 0),
          duration: MaterialMotion.reduced(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) => Material(
            color: Color.lerp(
              scheme.onSurface.withValues(alpha: 0.16),
              scheme.primary.withValues(alpha: 0.4),
              t,
            ),
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              borderRadius: BorderRadius.circular(24),
              child: SizedBox(
                width: width,
                height: 48,
                child: Center(
                  child: Icon(icon, size: 24, color: scheme.onSurface),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Grupo conectado aleatorio/repetir Mornye 5.6: segmentos 56×48,
/// hueco 2, extremos redondos y esquinas internas cerradas.
class _ModeToolbar extends StatelessWidget {
  const _ModeToolbar({
    required this.segmentWidth,
    required this.shuffle,
    required this.repeatMode,
    required this.shuffleTooltip,
    required this.repeatTooltip,
    required this.onShuffle,
    required this.onRepeat,
  });

  final double segmentWidth;
  final bool shuffle;
  final int repeatMode;
  final String shuffleTooltip;
  final String repeatTooltip;
  final VoidCallback onShuffle;
  final VoidCallback onRepeat;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget segment({
      required bool first,
      required bool selected,
      required String tooltip,
      required Widget icon,
      required VoidCallback onPressed,
    }) {
      final radius = BorderRadius.horizontal(
        left: Radius.circular(first ? 24 : 4),
        right: Radius.circular(first ? 4 : 24),
      );
      return Semantics(
        button: true,
        selected: selected,
        label: tooltip,
        child: Tooltip(
          message: tooltip,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: selected ? 1 : 0),
            duration: MaterialMotion.reduced(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            builder: (context, t, _) => Material(
              color: Color.lerp(
                scheme.onSurface.withValues(alpha: 0.16),
                scheme.primary.withValues(alpha: 0.4),
                t,
              ),
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onPressed,
                borderRadius: radius,
                child: SizedBox(
                  width: segmentWidth,
                  height: 48,
                  child: Center(child: icon),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        segment(
          first: true,
          selected: shuffle,
          tooltip: shuffleTooltip,
          icon: Icon(Icons.shuffle, size: 24, color: scheme.onSurface),
          onPressed: onShuffle,
        ),
        const SizedBox(width: 2),
        segment(
          first: false,
          selected: repeatMode != 0,
          tooltip: repeatTooltip,
          icon: MaterialGlyphSwap(
            child: Icon(
              repeatMode == 2 ? Icons.repeat_one : Icons.repeat,
              key: ValueKey<int>(repeatMode),
              size: 24,
              color: scheme.onSurface,
            ),
          ),
          onPressed: onRepeat,
        ),
      ],
    );
  }
}
