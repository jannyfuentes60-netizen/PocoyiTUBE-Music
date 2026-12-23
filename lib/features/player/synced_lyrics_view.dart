import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/media.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/mornye_tokens.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/mornye_sheet.dart';
import 'lyrics_display.dart';
import '../../widgets/pocoyi_icon.dart';

/// Letra sincronizada — PORT FIEL de Mornye fase 3.3
/// (`player_lyrics.dart`, `player_lyrics_word_sweep.dart`,
/// `player_lyrics_line_style.dart`, `synced_lyrics_scroll.dart`).
///
/// Tipografía Mornye: **34 sp Bold (w700), lineHeight 1.3**
/// (tema Mornye `lyricsLineHeight: 1.3`; el token nuestro
/// `MornyePlayer.lyricLineHeight` dice 1.4 y está mal, pero no es de
/// este frente — aquí va la constante local `_lyricLineHeight`),
/// padding vertical **10 dp** por fila (`lyricsLinePaddingV`), lista
/// con inset horizontal **36 dp** (28 + 8) y arriba `focusInset` = 6%
/// de la altura clamped 16–48. Línea vacía: hueco de 24 dp. Activa
/// **1.0**, inactiva **0.48** con escala **0.96** (`_LyricFocusScale` +
/// `AnimatedOpacity`); sin tiempos (letra plana) todas a 1.0 — en
/// Mornye el 0.48 solo tiene sentido cuando hay una línea activa.
///
/// El 0.48 lo pone SOLO el padre (`AnimatedOpacity`): la línea
/// inactiva pinta a alfa 1.0 por dentro. La 3.3 ponía 0.45 dentro
/// además del 0.48 del padre (0.48 × 0.45 ≈ 0.22 efectivo) y la
/// letra quedaba casi ilegible; Mornye pone 0.48 plano
/// (`player_lyrics.dart:1499`).
///
/// Desenfoque por distancia (Mornye `LyricBlur`, solo con vidrio
/// FULL): la activa y la de foco (lead) no se desenfocan; las demás
/// sigma 2.4 (distancia 1) / 3.6 (distancia 2) / 4.8 (≥3 o sin línea
/// activa), fuerza 1.0, animado 420 ms easeInOutCubic al cambiar el
/// foco. Ese desenfoque —no la opacidad— es el "atenuado progresivo"
/// que se ve en el vídeo.
///
/// Mecanismo de letra (Mornye, `player_lyrics.dart:504-730`):
/// * **Timer en el límite** (`_scheduleNextLine`): dispara en el
///   inicio/fin de la siguiente línea (ajustado por la velocidad),
///   no por frame. Al disparar **vuelve a leer la posición viva**
///   (`_clock`) y **se rearma siempre**, aunque la línea no haya
///   cambiado: un timer perdido no congela la letra.
/// * **Re-arme en cada reporte del host** (`ref.listen` de
///   `playerStateProvider`, ~250 ms): aunque un timer se pierda,
///   el siguiente reporte del motor lo repone. Esa es la garantía
///   contra el bug de la 3.2 ("la letra se queda colgada"): antes el
///   timer solo se rearmaba cuando la línea cambiaba o en saltos
///   >1500 ms, así que si disparaba en pausa —o en una línea larga—
///   moría y nadie lo volvía a armar.
/// * **Índice estable** (`steadySyncedLyricsIndex`): un reporte de
///   posición tardío no retrocede la línea un momento; solo un seek
///   hacia atrás de ≥750 ms mueve a la línea anterior.
/// * **Lead line hold** (`_focusFor`): si la siguiente línea empieza
///   mientras la anterior se sigue cantando, el foco se queda en la
///   anterior hasta su fin, para que ambas se vean completas.
/// * **Líneas activas en CONJUNTO (fase 3.11, dueto)**: las activas
///   son TODAS las líneas cuyo `[start, end)` contiene la posición.
///   Antes era una sola y el fin de la primera se recortaba al
///   inicio de la siguiente (el host lo hacía en
///   `normalizeLyricLines`), así que el barrido apuraba la primera
///   para pasar a la otra. Ahora el host respeta el `end` del
///   proveedor aunque se solape con la siguiente, y la vista muestra
///   las dos activas a la vez, cada una con su propio barrido según
///   sus tiempos. En huecos, ninguna (-1), salvo el hold del índice
///   estable (ver abajo): la última línea se queda un momento.
/// * **Lado por artista (fase 3.11)**: si el proveedor trae cantante
///   por línea (TTML `ttm:agent`, p. ej. "v1"/"v2" — un
///   identificador de voz, NO un nombre: ningún proveedor trae el
///   nombre del cantante por línea), cada voz va de un lado (primera
///   voz a la izquierda, segunda a la derecha, alternando). Si NO
///   trae cantante (LRC/YTM/LRCLIB), no se inventa: el lado solo
///   cambia en líneas simultáneas (la segunda voz va al lado
///   opuesto; si la primera estaba centrada, pasa a la izquierda).
///   Las demás líneas van centradas (alineación Mornye de siempre).
/// * **Puntitos de cuenta regresiva en música (fase 3.11)**: en los
///   huecos sin letra de ≥3 s (intro, interludio, outro) la lista
///   trae una fila de música (nota + 5 puntitos) que se van llenando
///   conforme se acerca el siguiente verso, con los segundos
///   restantes. Fuera de su hueco la fila queda atenuada con los
///   puntos vacíos: se ve que ahí hay música sin letra, no una línea
///   vacía ni un error. El outro no tiene siguiente verso: solo la
///   nota, sin cuenta.
/// * **Paréntesis = voces traseras (fase 3.11)**: el texto entre
///   paréntesis de cada línea se quita de la línea principal y se
///   muestra justo debajo, más chiquito (20 sp) y más opaco (alfa
///   0.60, estático, sin barrido). La línea principal queda sin el
///   paréntesis y su barrido por palabra NO se rompe: las palabras
///   del paréntesis se quitan de la lista de palabras (por offset
///   de carácter) y el texto principal se reconstruye con las que
///   quedan. El proveedor también trae voces traseras por su lado
///   (TTML `ttm:role="x-bg"`, que antes se tiraba en el host): van
///   al mismo subrenglón. Una línea que es SOLO paréntesis se
///   pliega como subrenglón de la línea anterior (o como línea
///   atenuada sola si no hay anterior). Las líneas sin paréntesis
///   no se tocan.
/// * **Un solo timer**: `_lineBoundaryTimer` vive en el estado, se
///   crea solo en `_scheduleNextLine`, se cancela al rearmar y en
///   `dispose`; nunca se crea en `build`. El barrido por palabra lo
///   alimenta un `Ticker` a vsync (un `ValueNotifier`), no la línea
///   activa: el barrido corre a la frecuencia del display (hasta
///   120 Hz), no a 20 fps de un timer de 50 ms.
/// * **Barrido por palabra con clip** (no máscara de gradiente): UNA
///   sola maquetación de la línea (el mismo `TextPainter` que el texto
///   base, con el estilo brillante) pintada por encima, recortada a las
///   cajas de las palabras cuyo tiempo ya pasó. Nada de pintores por
///   palabra: cada palabra pintada suelta con su propio `TextPainter`
///   se desalineaba del texto base cuando la palabra se partía entre
///   dos renglones visuales (el coro de "La Matraca": la palabra
///   compuesta "matraca-traca-traca," abarca 3 renglones y su rectángulo
///   unión empezaba en x=0 con el ancho de toda la fila, así que el
///   barrido pintaba "traca" encimada al inicio de la línea — bug de
///   la 3.6). Con una sola capa, el barrido no se puede desalinear por
///   construcción: los glifos brillantes son los mismos glifos del
///   texto base, en la misma posición. La palabra en curso se recorta
///   a la fracción cantada, avanzando caja por caja si se parte entre
///   renglones. Los rangos de palabra son por OFFSET de carácter
///   (line.text es words.join(' ') en las fuentes con tiempos por
///   palabra), nunca por búsqueda de texto: "traca" repetida 4 veces
///   no se casa con la ocurrencia equivocada. Envolventes de Mornye
///   (`syncedLyricSegmentLift` / `syncedLyricSegmentGlow`): lift base
///   **fontSize × 0.05** (1.7 px a 34 sp) con subida suave (empieza
///   180 ms antes, completa a los 540 ms) y empuje extra en palabras
///   largas que se asienta al final; glow solo en palabras largas
///   (fuerza **(duración − 900) / 1100**, sigma **fontSize × 0.2**,
///   alfa **0.55**), sube a los 250 ms y se apaga 500 ms tras la
///   palabra. Fin de palabra si falta: inicio de la siguiente
///   palabra, fin de la línea, o inicio + 650 ms.
/// * Auto-scroll al foco; antelación: si la siguiente empieza en
///   ≤400 ms, el scroll ya apunta a ella; **salto directo sin animar
///   si el destino está lejos** (>3 ítems). 1.0.8+84: la fila
///   activa (o la cuenta regresiva del hueco) queda SIEMPRE en
///   pantalla — cambio de rola/AutoMix, seek, reapertura, letra
///   tardía, pausa/buffering y cambio de altura fuerzan el salto;
///   el gesto manual se respeta mientras el dedo/inercia manda y
///   al soltar vuelve a la activa en 1.5 s.
/// * **Tap en línea → seek** a su tiempo; long-press → háptico +
///   copiar esa línea.
/// * El crédito "Lyrics by …" NO va aquí: va encima del scrubber en
///   el reproductor (Mornye lo pone ahí).
/// * Botón ⋯ flotante de opciones de letra (círculo de vidrio 44 dp):
///   se auto-oculta a los **5 s** y queda un **punto mínimo** (28 dp);
///   menú solo con acciones reales: **Copiar letra / Compartir letra**.

/// Altura de línea de la letra (Mornye tema `lyricsLineHeight: 1.3`).
/// El token `MornyePlayer.lyricLineHeight` dice 1.4 y está mal, pero
/// no es de este frente: aquí va esta constante local.
const _lyricLineHeight = 1.3;

class SyncedLyricsView extends ConsumerStatefulWidget {
  const SyncedLyricsView({
    super.key,
    required this.videoId,
    required this.title,
    required this.artist,
    required this.durationMs,
    this.visible = true,
  });

  final String videoId;
  final String title;
  final String artist;
  final int durationMs;

  /// ¿El panel de letra está a la vista? Al volver a verse, la
  /// línea activa se centra de nuevo (1.0.8+84).
  final bool visible;

  @override
  ConsumerState<SyncedLyricsView> createState() => _SyncedLyricsViewState();
}

class _SyncedLyricsViewState extends ConsumerState<SyncedLyricsView>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();

  /// Reloj del barrido por palabra a vsync: un `Ticker` (hasta 120 Hz
  /// según el display; el A07 es 90 Hz) que escribe la posición en un
  /// ValueNotifier, no un setState por frame. La línea activa NO
  /// depende de este reloj. Antes era un Timer de 50 ms (20 fps) y el
  /// barrido se veía a tirones; el ticker corre al ritmo del display
  /// y solo repinta la línea activa (su `ValueListenableBuilder`).
  final ValueNotifier<int> _clock = ValueNotifier<int>(0);
  late final Ticker _sweepTicker;

  /// El ÚNICO timer de límite de línea (Mornye `_lineBoundaryTimer`).
  Timer? _lineBoundaryTimer;
  Timer? _optionsTimer;

  List<GlobalKey> _rowKeys = <GlobalKey>[];
  List<LyricLine> _lines = const <LyricLine>[];
  LyricsResult? _lastResult;
  // Fase 3.11: filas tal como se muestran (líneas con lado y
  // subrenglón + huecos de música) y el mapa línea cruda → fila.
  List<LyricDisplayLine> _displayLines = const <LyricDisplayLine>[];
  List<int> _displayIndexOfLine = const <int>[];
  // Fase 3.11 (dueto): el CONJUNTO de líneas activas (todas las
  // que contienen la posición). La primera del conjunto (la menor)
  // es la que manda el foco y el índice estable.
  Set<int> _activeSet = <int>{};
  int _focusIndex = -1;
  int _lastScrolledIndex = -1;
  bool _hasStarted = false;
  bool _userScrolling = false;
  bool _optionsVisible = true;
  // 1.0.8+84: invariante "activa en pantalla". _pendingForce no se
  // pierde si el intento llega sin filas/clientes todavía;
  // _returnTimer devuelve el scroll a la activa tras el gesto
  // manual; _scrollGeneration invalida saltos de la rola anterior.
  bool _pendingForce = true;
  Timer? _returnTimer;
  int _scrollGeneration = 0;
  bool _programmaticScroll = false;
  // 1.0.9+100: destino del scroll animado en vuelo y último
  // watchdog, para no reiniciar la animación a cada reporte.
  int _scrollAnimTarget = -1;
  DateTime? _lastWatchdogAt;

  /// +133 anti-convulsión: destino lejano/que retrocede en
  /// confirmación y su timer. Si el host oscila de vuelta antes
  /// de confirmarse, el salto nunca se ejecuta.
  int _pendingStableTarget = -1;
  Timer? _stableTargetTimer;
  int? _lastPositionMs;
  Size? _viewportSize;

  int _anchorMs = 0;
  DateTime _anchorTime = DateTime.now();
  bool _anchorPlaying = false;
  double _anchorSpeed = 1.0;

  /// 5.7 barrido súper fluido: posición mostrada continua (double).
  /// Cada reporte del host (~250 ms) reancla la verdad, pero el
  /// barrido NO salta a ella de golpe: se acerca suave en cada tick
  /// de vsync (90/120/144 Hz) y nunca retrocede mientras suena.
  /// Solo un seek/pausa (salto grande) lo mueve de golpe.
  double _shownMs = 0;
  Duration? _lastTick;

  @override
  void initState() {
    super.initState();
    _sweepTicker = createTicker(_onSweepTick);
    _armOptionsTimer();
  }

  /// Un tick de vsync: la posición viva desde el ancla (misma cuenta
  /// que el timer de 50 ms de antes, solo que a ritmo de display). Si
  /// no cambió el milisegundo, no se notifica a nadie.
  void _onSweepTick(Duration elapsed) {
    if (!_anchorPlaying) return;
    final dtMs = _lastTick == null
        ? 16.0
        : (elapsed - _lastTick!).inMicroseconds / 1000.0;
    _lastTick = elapsed;
    final hostElapsed = DateTime.now().difference(_anchorTime).inMilliseconds;
    final target = _anchorMs + hostElapsed * _anchorSpeed;
    // Acercamiento exponencial (~90 ms): continuo a vsync, sin el
    // micro-salto de cada reancla del host y sin inventar tiempos
    // (la meta es siempre la posición real de reproducción).
    final blend = 1 - math.exp(-dtMs / 90.0);
    var next = _shownMs + (target - _shownMs) * blend;
    if (next < _shownMs) next = _shownMs; // nunca retrocede sonando
    _shownMs = next;
    final rounded = next.round();
    if (rounded != _clock.value) _clock.value = rounded;
  }

  @override
  void didUpdateWidget(SyncedLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoId != widget.videoId ||
        oldWidget.title != widget.title ||
        oldWidget.artist != widget.artist ||
        oldWidget.durationMs != widget.durationMs) {
      _resetForSong();
    } else if (!oldWidget.visible && widget.visible) {
      // +133: reabrir no recentra de golpe si la activa ya está
      // en pantalla (ese brinco era la convulsión al entrar en
      // horizontal); solo se corrige si quedó fuera o hay un
      // forzado pendiente.
      if (_pendingForce || !_isRowOnScreen(_targetRow)) {
        _forceToActive(immediate: true);
      }
    }
  }

  @override
  void dispose() {
    _sweepTicker.dispose();
    _lineBoundaryTimer?.cancel();
    _returnTimer?.cancel();
    _optionsTimer?.cancel();
    _stableTargetTimer?.cancel();
    _scrollController.dispose();
    _clock.dispose();
    super.dispose();
  }

  void _resetForSong() {
    _lineBoundaryTimer?.cancel();
    _returnTimer?.cancel();
    _stableTargetTimer?.cancel();
    _pendingStableTarget = -1;
    _scrollGeneration++;
    _lines = const <LyricLine>[];
    _lastResult = null;
    _rowKeys = <GlobalKey>[];
    _displayLines = const <LyricDisplayLine>[];
    _displayIndexOfLine = const <int>[];
    _activeSet = <int>{};
    _focusIndex = -1;
    _lastScrolledIndex = -1;
    _hasStarted = false;
    _userScrolling = false;
    _pendingForce = true;
    _lastPositionMs = null;
    _anchorMs = 0;
    _anchorPlaying = false;
    _shownMs = 0;
    _lastTick = null;
    _clock.value = 0;
    // La letra anterior pudo quedar hasta abajo: la nueva entra
    // arriba desde ya, aunque su letra todavía no llegue.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _programmaticScroll = true;
      _scrollController.jumpTo(0);
      _programmaticScroll = false;
    });
  }

  /// Fuerza la fila activa en pantalla ya (cambio de rola, seek,
  /// reapertura, letra tardía): cancela el bloqueo manual y deja
  /// pendiente si aún no hay filas que mostrar.
  void _forceToActive({bool immediate = false}) {
    _returnTimer?.cancel();
    _userScrolling = false;
    _pendingForce = true;
    _maybeAutoScroll(immediate: immediate, force: true);
  }

  void _armOptionsTimer() {
    _optionsTimer?.cancel();
    _optionsTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() => _optionsVisible = false);
    });
  }

  void _anchor(int positionMs, bool playing, double speed) {
    _anchorMs = positionMs;
    _anchorTime = DateTime.now();
    _anchorPlaying = playing;
    // La velocidad nunca es 0 en el host (0.5–2.0), pero sin esta
    // guarda una división por cero tumbaría el timer de líneas.
    _anchorSpeed = speed <= 0 ? 1.0 : speed;
    // El reloj de la letra lleva la posición del proveedor tal cual
    // (fase 3.9: sin acomodos de tiempo). El seek por tap usa el
    // tiempo real de la línea. 5.7: sonando, una corrección chica
    // del host no salta el barrido (lo acerca el ticker); solo
    // pausa o salto grande (seek/cambio de rola) mueve de golpe.
    if (!playing || (positionMs - _shownMs).abs() > 500) {
      _shownMs = positionMs.toDouble();
      _clock.value = positionMs;
    }
    // El ticker del barrido solo corre mientras suena: en pausa no
    // hay nada que barrer y no se gasta CPU a 120 Hz en vano.
    if (playing) {
      if (!_sweepTicker.isActive) _sweepTicker.start();
    } else {
      if (_sweepTicker.isActive) _sweepTicker.stop();
    }
  }

  /// ¿La letra trae tiempos? (alguna línea con startMs > 0). Sin
  /// tiempos no hay línea activa ni barrido.
  bool? _hasTimingCache;
  List<LyricLine>? _hasTimingLines;

  bool _hasTiming(List<LyricLine> lines) {
    // 1.0.8+92: any() O(n) en cada reporte/build; cache por lista.
    if (identical(lines, _hasTimingLines)) return _hasTimingCache ?? false;
    _hasTimingLines = lines;
    return _hasTimingCache = lines.any((line) => line.startMs > 0);
  }

  /// Líneas activas (fase 3.11, dueto): TODAS las líneas cuyo
  /// `[start, end)` contiene la posición. Dos voces a la vez son dos
  /// activas; el barrido no apura la primera para pasar a la otra.
  /// En huecos, ninguna (vacío): no se hereda la última.
  Set<int> _activeIndicesFor(List<LyricLine> lines, int positionMs) {
    final active = <int>{};
    // 1.0.8+92: búsqueda binaria del último inicio <= posición y
    // escaneo hacia atrás solo mientras la línea pueda seguir
    // activa (fin > posición o sin fin con inicio cercano). Antes
    // O(n líneas) en cada reporte del host (~250 ms) y cada límite.
    // Si la lista no viene ordenada por inicio, cae al escaneo total.
    if (!_linesSortedByStart(lines)) {
      for (int i = 0; i < lines.length; i++) {
        final line = lines[i];
        final end = line.endMs;
        if (positionMs >= line.startMs && (end == null || positionMs < end)) {
          active.add(i);
        }
      }
      return active;
    }
    var lo = 0;
    var hi = lines.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (lines[mid].startMs <= positionMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    for (var i = lo - 1; i >= 0; i--) {
      final line = lines[i];
      final end = line.endMs;
      if (end != null && positionMs < end) {
        active.add(i);
      } else if (end == null && i == lo - 1) {
        active.add(i);
      }
      // Una línea que terminó hace más de 30 s no puede contener la
      // posición, y las anteriores empezaron antes: si además su
      // fin ya pasó, seguir solo importa para duetos largos; el
      // corte de 30 s cubre cualquier línea real.
      if (line.startMs < positionMs - 30000) break;
    }
    return active;
  }

  List<LyricLine>? _sortedLinesCache;
  bool _sortedCache = false;

  bool _linesSortedByStart(List<LyricLine> lines) {
    if (identical(lines, _sortedLinesCache)) return _sortedCache;
    var sorted = true;
    for (var i = 1; i < lines.length; i++) {
      if (lines[i].startMs < lines[i - 1].startMs) {
        sorted = false;
        break;
      }
    }
    _sortedLinesCache = lines;
    return _sortedCache = sorted;
  }

  /// Índice estable (Mornye `steadySyncedLyricsIndex`), en versión
  /// conjunto: un reporte tardío no retrocede la letra un momento.
  /// Solo un seek atrás de ≥750 ms mueve a la línea anterior. Si la
  /// tanda nueva perdió la primera línea que se mostraba pero esa
  /// línea empezó hace <750 ms según la posición reportada, se queda
  /// la tanda vieja (un reporte que llegó tarde, no un salto real).
  /// Si la línea mostrada terminó y la posición avanzó a un hueco, la
  /// tanda vieja también se queda hasta que empiece la siguiente
  /// línea (el comportamiento de la 3.3: la última línea no se
  /// apaga en el hueco).
  Set<int> _steadyActiveSet(Set<int> active, int positionMs) {
    final shown = _activeSet;
    if (!_anchorPlaying || shown.isEmpty || _lines.isEmpty) {
      return active;
    }
    final shownFirst = shown.reduce(math.min);
    if (shownFirst >= _lines.length) return active;
    if (active.contains(shownFirst)) return active;
    final movedBack = active.isEmpty || active.reduce(math.min) < shownFirst;
    if (movedBack) {
      final shownStart = _lines[shownFirst].startMs;
      if (shownStart - positionMs < 750) return shown;
    }
    return active;
  }

  /// Foco con lead line hold (Mornye `_focusFor`): si la línea
  /// anterior se sigue cantando cuando empieza la siguiente, el foco
  /// se queda en la anterior hasta su fin.
  int _focusFor(int active, int positionMs) {
    if (active < 0) return -1;
    if (active == 0) return 0;
    final previous = _lines[active - 1];
    final end = previous.endMs;
    if (previous.text.trim().isEmpty) return active;
    if (end != null && end > positionMs) return active - 1;
    return active;
  }

  void _setActiveLines(Set<int> active, int positionMs) {
    if (!mounted) return;
    final steady = _steadyActiveSet(active, positionMs);
    final first = steady.isEmpty ? -1 : steady.reduce(math.min);
    final focus = _focusFor(first, positionMs);
    if (steady.length == _activeSet.length &&
        steady.containsAll(_activeSet) &&
        focus == _focusIndex) {
      if (_pendingForce) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _maybeAutoScroll(immediate: true, force: true);
        });
      }
      return;
    }
    final focusChanged = focus != _focusIndex;
    setState(() {
      _activeSet = steady;
      _focusIndex = focus;
    });
    if (focusChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _maybeAutoScroll();
      });
    }
  }

  /// Timer en el límite (Mornye `_scheduleNextLine`).
  ///
  /// Se rearma SIEMPRE: el callback vuelve a leer la posición viva y
  /// se llama a sí mismo, y el listener del host lo rearma en cada
  /// reporte (~250 ms). Un timer perdido se recupera solo.
  void _scheduleNextLine(int positionMs) {
    _lineBoundaryTimer?.cancel();
    final lines = _lines;
    if (lines.isEmpty) return;
    // Activas: las líneas cuyo [start, end) contiene la posición;
    // en huecos, ninguna. Se calcula también en pausa/buffering
    // (1.0.8+84): reapertura en pausa y letra tardía necesitan
    // destino aunque no suene. El timer solo se arma sonando.
    _setActiveLines(_activeIndicesFor(lines, positionMs), positionMs);
    if (!_anchorPlaying) return;
    // Próximo límite: el próximo inicio de línea, o el fin de una
    // línea que termine antes.
    int? boundary;
    if (_linesSortedByStart(lines)) {
      var lo = 0;
      var hi = lines.length;
      while (lo < hi) {
        final mid = (lo + hi) ~/ 2;
        if (lines[mid].startMs <= positionMs) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      if (lo < lines.length) boundary = lines[lo].startMs;
      for (var i = lo - 1; i >= 0; i--) {
        final end = lines[i].endMs;
        if (end != null && end > positionMs) {
          boundary = boundary == null ? end : math.min(boundary, end);
        }
        if (lines[i].startMs < positionMs - 30000) break;
      }
    } else {
      for (final line in lines) {
        if (line.startMs > positionMs) {
          boundary = boundary == null
              ? line.startMs
              : math.min(boundary, line.startMs);
        }
        final end = line.endMs;
        if (end != null && end > positionMs) {
          boundary = boundary == null ? end : math.min(boundary, end);
        }
      }
    }
    if (boundary == null) return;
    final delayMs = ((boundary - positionMs) / _anchorSpeed).round().clamp(
      0,
      1 << 31,
    );
    _lineBoundaryTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted) return;
      // El callback atrasado se pone al día con el reloj, no trata
      // su límite programado como la posición actual.
      _scheduleNextLine(_clock.value);
    });
  }

  void _adoptLines(LyricsResult result) {
    _lastResult = result;
    _lines = result.lines;
    // Fase 3.11: filas para mostrar (lados, subrenglones, huecos)
    // y el mapa línea cruda → fila para el auto-scroll.
    final built = buildLyricDisplayLines(result.lines, widget.durationMs);
    _displayLines = built.rows;
    _displayIndexOfLine = built.indexOfLine;
    _rowKeys = List<GlobalKey>.generate(
      _displayLines.length,
      (_) => GlobalKey(),
    );
    _activeSet = <int>{};
    _focusIndex = -1;
    _lastScrolledIndex = -1;
    _hasStarted = false;
    _userScrolling = false;
    _returnTimer?.cancel();
    _stableTargetTimer?.cancel();
    _pendingStableTarget = -1;
    _pendingForce = true;
    _scrollGeneration++;
    _lineBoundaryTimer?.cancel();
    // Posición de ESTA rola: el reloj puede traer la de la anterior
    // si la letra llegó antes que el primer reporte del host.
    final player = ref.read(playerStateProvider);
    final positionMs =
        (player.videoId == widget.videoId || widget.videoId.isEmpty)
        ? player.positionMs
        : 0;
    _anchor(positionMs, player.isPlaying, player.playbackSpeed);
    _lastPositionMs = positionMs;
    _scheduleNextLine(positionMs);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _maybeAutoScroll(immediate: true, force: true);
    });
  }

  int get _targetRow => lyricScrollTargetRow(
    rows: _displayLines,
    indexOfLine: _displayIndexOfLine,
    lines: _lines,
    focusIndex: _focusIndex,
    positionMs: _clock.value,
  );

  void _maybeAutoScroll({bool immediate = false, bool force = false}) {
    if (_userScrolling && !force) return;
    // 1.0.9+100: en portada/cola la letra está offstage; scrollear
    // ahí dejaba la lista a mitad de camino y al volver se veía el
    // catch-up convulsionando. Queda pendiente y al hacerse
    // visible se centra una sola vez.
    if (!widget.visible) {
      _pendingForce = true;
      return;
    }
    if (_displayLines.isEmpty || !_scrollController.hasClients) {
      if (force) _pendingForce = true;
      return;
    }
    final target = _targetRow;
    if (target < 0) {
      if (force) _pendingForce = true;
      return;
    }
    _pendingForce = false;
    _scrollToIndex(target, immediate: immediate, force: force);
  }

  /// Watchdog de visibilidad (1.0.8+84): si la fila destino no está
  /// COMPLETA en pantalla y nadie está scrolleando, se corrige.
  /// Tapa cualquier trigger perdido: altura, backing vocals,
  /// reapertura, letra tardía.
  void _ensureTargetVisible() {
    if (_userScrolling || _programmaticScroll || !widget.visible) return;
    if (_displayLines.isEmpty || !_scrollController.hasClients) return;
    final now = DateTime.now();
    if (_lastWatchdogAt != null &&
        now.difference(_lastWatchdogAt!).inMilliseconds < 600) {
      return;
    }
    final target = _targetRow;
    // 1.0.9+100: antes bastaba que la fila no estuviera COMPLETA
    // para re-disparar el scroll en cada reporte del host: la
    // animación se reiniciaba sin asentarse (convulsión). El
    // watchdog solo corrige si el destino quedó FUERA de pantalla;
    // centrar es trabajo del cambio de foco.
    if (target < 0 || _isRowOnScreen(target)) return;
    _lastWatchdogAt = now;
    _scrollToIndex(target);
  }

  bool _isRowOnScreen(int displayIndex) {
    if (displayIndex < 0 || displayIndex >= _rowKeys.length) return false;
    final rowContext = _rowKeys[displayIndex].currentContext;
    if (rowContext == null) return false;
    final rowBox = rowContext.findRenderObject();
    if (rowBox is! RenderBox || !rowBox.hasSize) return false;
    final scrollBox = Scrollable.of(rowContext).context.findRenderObject();
    if (scrollBox is! RenderBox || !scrollBox.hasSize) return false;
    final rowTop = rowBox.localToGlobal(Offset.zero).dy;
    final rowBottom = rowTop + rowBox.size.height;
    final viewTop = scrollBox.localToGlobal(Offset.zero).dy;
    final viewBottom = viewTop + scrollBox.size.height;
    return rowBottom > viewTop && rowTop < viewBottom;
  }

  void _scrollToIndex(
    int target, {
    bool immediate = false,
    bool force = false,
  }) {
    if (target < 0 || target >= _rowKeys.length) return;
    if (!_scrollController.hasClients) {
      _pendingForce = true;
      return;
    }
    // +133 anti-convulsión: destino que retrocede o salta más de
    // 3 filas sin ser seek (force/immediate) se confirma solo si
    // sigue vigente 900 ms después; si el host oscila de vuelta
    // (buffering/deck al arrancar, video en horizontal) el salto
    // nunca pasa y la letra se queda quieta.
    if (!force &&
        !immediate &&
        lyricScrollNeedsStability(
          lastRow: _lastScrolledIndex,
          targetRow: target,
        )) {
      if (_pendingStableTarget != target) {
        _pendingStableTarget = target;
        _stableTargetTimer?.cancel();
        _stableTargetTimer = Timer(const Duration(milliseconds: 900), () {
          if (!mounted || _pendingStableTarget != target) return;
          _pendingStableTarget = -1;
          if (_targetRow == target && widget.visible && !_userScrolling) {
            _scrollToIndex(target, force: true);
          }
        });
      }
      return;
    }
    _stableTargetTimer?.cancel();
    _pendingStableTarget = -1;
    // 1.0.9+100: ya no se espera a que la activa llegue al borde
    // para saltar centrándola de golpe (eso era el brinco que se
    // veía convulsionando): cada foco nuevo se centra suave. Solo
    // se omite si ya es el destino en vuelo o ya está centrada.
    if (_programmaticScroll && _scrollAnimTarget == target && !immediate) {
      return;
    }
    if (target == _lastScrolledIndex &&
        _isRowFullyVisible(target) &&
        !immediate) {
      return;
    }
    // Fase 4.0 (auto-scroll al abrir, letra que llega tarde): el
    // ListView.builder solo construye las filas visibles, así que la
    // fila activa de una rola avanzada NO tiene contexto y el
    // `ensureVisible` de antes no hacía nada. Primero se salta por
    // OFFSET estimado para que la fila se construya, y luego
    // `ensureVisible` la centra de verdad (alineación 0.5).
    // 1.0.8+84: la estimación incluye el padding superior, los
    // reintentos buscan en la dirección correcta (antes solo
    // bajaban y se alejaban si el estimado se pasaba) y cada salto
    // lleva generación: un salto de la rola anterior no toca la
    // nueva ni lee claves fuera de rango.
    // Alto real medido de las filas construidas (líneas partidas en
    // dos renglones, backing vocals y textScaler hacen que el
    // estimado fijo se quede corto y el salto no llegue).
    var measuredTotal = 0.0;
    var measuredCount = 0;
    for (final key in _rowKeys) {
      final box = key.currentContext?.findRenderObject();
      if (box is RenderBox && box.hasSize && box.size.height > 0) {
        measuredTotal += box.size.height;
        measuredCount++;
      }
    }
    final rowHeight = measuredCount >= 3
        ? measuredTotal / measuredCount
        : MornyePlayer.lyricFontSize * _lyricLineHeight +
              MornyePlayer.lyricPaddingV * 2;
    final controller = _scrollController;
    final generation = ++_scrollGeneration;
    _scrollAnimTarget = target;
    final far =
        _lastScrolledIndex >= 0 && (target - _lastScrolledIndex).abs() > 3;
    _programmaticScroll = true;
    if (far || immediate) {
      final viewport = controller.position.viewportDimension;
      final estimated = target * rowHeight - viewport / 2 + rowHeight / 2;
      controller.jumpTo(
        estimated.clamp(0.0, controller.position.maxScrollExtent),
      );
    }
    var attempts = 0;
    void tryEnsureVisible() {
      if (!mounted || generation != _scrollGeneration) return;
      if (target >= _rowKeys.length) return;
      attempts++;
      final context = _rowKeys[target].currentContext;
      if (context == null) {
        if (attempts >= 24) {
          _programmaticScroll = false;
          _scrollAnimTarget = -1;
          _pendingForce = true;
          return;
        }
        // 1.0.9+100: dirección según las filas construidas, no
        // según el estimado: si la fila construida más cercana
        // está antes del destino se baja, si está después se
        // sube. Antes, con offset == estimado, el paso era hacia
        // arriba y el salto se alejaba del destino (seek en pausa
        // no centraba).
        final viewport = controller.position.viewportDimension;
        final estimated = target * rowHeight - viewport / 2 + rowHeight / 2;
        var nearestBuilt = -1;
        var nearestDistance = 1 << 30;
        for (var i = 0; i < _rowKeys.length; i++) {
          if (_rowKeys[i].currentContext == null) continue;
          final distance = (i - target).abs();
          if (distance < nearestDistance) {
            nearestDistance = distance;
            nearestBuilt = i;
          }
        }
        final double next;
        if (attempts == 1 && (controller.offset - estimated).abs() > 1) {
          next = estimated;
        } else if (nearestBuilt >= 0 && nearestBuilt > target) {
          next = controller.offset - viewport * 0.9;
        } else {
          next = controller.offset + viewport * 0.9;
        }
        controller.jumpTo(next.clamp(0.0, controller.position.maxScrollExtent));
        WidgetsBinding.instance.addPostFrameCallback((_) => tryEnsureVisible());
        return;
      }
      _lastScrolledIndex = target;
      if (far || immediate) {
        Scrollable.ensureVisible(
          context,
          duration: Duration.zero,
          alignment: 0.5,
        ).whenComplete(() {
          if (generation == _scrollGeneration) {
            _programmaticScroll = false;
            _scrollAnimTarget = -1;
          }
        });
        return;
      }
      // Offset exacto para centrar la fila: animateTo con curva
      // corta y sin rebote (el spring de panel reiniciado por
      // línea rápida se veía a tirones en el A07).
      final rowBox = context.findRenderObject();
      final scrollBox = Scrollable.of(context).context.findRenderObject();
      if (rowBox is RenderBox &&
          rowBox.hasSize &&
          scrollBox is RenderBox &&
          scrollBox.hasSize) {
        final rowCenter =
            rowBox.localToGlobal(Offset.zero).dy + rowBox.size.height / 2;
        final viewCenter =
            scrollBox.localToGlobal(Offset.zero).dy + scrollBox.size.height / 2;
        final destination = (controller.offset + rowCenter - viewCenter).clamp(
          0.0,
          controller.position.maxScrollExtent,
        );
        if ((destination - controller.offset).abs() < 1.0) {
          _programmaticScroll = false;
          _scrollAnimTarget = -1;
          return;
        }
        controller
            .animateTo(
              destination,
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() {
              if (generation == _scrollGeneration) {
                _programmaticScroll = false;
                _scrollAnimTarget = -1;
              }
            });
      } else {
        _programmaticScroll = false;
        _scrollAnimTarget = -1;
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => tryEnsureVisible());
  }

  /// ¿La fila está COMPLETA a la vista? (antes bastaba 1 px y la
  /// activa podía quedar recortada en el borde).
  bool _isRowFullyVisible(int displayIndex) {
    if (displayIndex < 0 || displayIndex >= _rowKeys.length) return false;
    final rowContext = _rowKeys[displayIndex].currentContext;
    if (rowContext == null) return false;
    final rowBox = rowContext.findRenderObject();
    if (rowBox is! RenderBox || !rowBox.hasSize) return false;
    final scrollable = Scrollable.of(rowContext);
    final scrollBox = scrollable.context.findRenderObject();
    if (scrollBox is! RenderBox || !scrollBox.hasSize) return false;
    final rowTop = rowBox.localToGlobal(Offset.zero).dy;
    final rowBottom = rowTop + rowBox.size.height;
    final viewTop = scrollBox.localToGlobal(Offset.zero).dy;
    final viewBottom = viewTop + scrollBox.size.height;
    // Fila más alta que el viewport: basta que lo llene.
    if (rowBox.size.height >= scrollBox.size.height) {
      return rowTop <= viewTop + 1 && rowBottom >= viewBottom - 1;
    }
    return rowTop >= viewTop - 1 && rowBottom <= viewBottom + 1;
  }

  /// Sigma de desenfoque por distancia (Mornye `LyricBlur`): 0 en la
  /// activa y en la de foco (lead), 2.4 / 3.6 / 4.8 según la distancia
  /// al foco, 4.8 si no hay foco. Solo con vidrio FULL y letra con
  /// tiempos; fuerza 1.0 (la de Mornye por defecto). Los índices son
  /// de FILA de la lista (fase 3.11: trae huecos de música además de
  /// líneas); el hueco de música no se desenfoca por distancia: su
  /// propio atenuado lo lleva por dentro.
  double _distanceBlurSigma(
    int displayIndex,
    bool isActive,
    bool glassFull,
    int focusDisplay,
  ) {
    if (!glassFull) return 0;
    if (isActive || displayIndex == focusDisplay) return 0;
    if (focusDisplay < 0) return 4.8;
    final distance = (displayIndex - focusDisplay).abs();
    if (distance == 1) return 2.4;
    if (distance == 2) return 3.6;
    return 4.8;
  }

  @override
  Widget build(BuildContext context) {
    // Ancla del reloj + re-arme del timer en CADA reporte del host
    // (~250 ms): la garantía contra la letra colgada. Un salto grande
    // (seek/cambio de rola) reprograma además la línea activa.
    ref.listen(playerStateProvider, (previous, next) {
      // Reporte de OTRA rola (transición AutoMix): no ancla ni
      // mueve esta letra.
      if (widget.videoId.isNotEmpty &&
          next.videoId.isNotEmpty &&
          next.videoId != widget.videoId) {
        return;
      }
      // Discontinuidad de posición (seek, Next a la misma rola,
      // repeat, entrega AutoMix): la activa se centra ya, aunque
      // hubiera gesto manual o el salto caiga en la misma línea.
      final predicted = _anchorPlaying
          ? _anchorMs +
                (DateTime.now().difference(_anchorTime).inMilliseconds *
                        _anchorSpeed)
                    .round()
          : _anchorMs;
      final jumped =
          _lastPositionMs != null && (next.positionMs - predicted).abs() > 1000;
      _anchor(next.positionMs, next.isPlaying, next.playbackSpeed);
      _lastPositionMs = next.positionMs;
      if (!_hasTiming(_lines)) return;
      _hasStarted = _hasStarted || next.isPlaying || next.positionMs > 0;
      // Fase 3.9: el timer de líneas y la línea activa usan la
      // posición del proveedor tal cual, igual que el reloj del
      // barrido. Sin acomodos de tiempo.
      // 1.0.9+100: buffering NO apaga la letra. Cerca del final /
      // rellenando radio el host alterna buffering y la activa se
      // apagaba y prendía (convulsión del video). Sonando, el
      // timer sigue con la posición real.
      if (next.isPlaying) {
        _scheduleNextLine(next.positionMs);
      } else {
        // En pausa/cargando no hay timer, pero la activa SÍ se
        // recalcula (1.0.8+84): seek en pausa y reapertura en
        // posición avanzada ya tienen destino.
        _lineBoundaryTimer?.cancel();
        _setActiveLines(
          _activeIndicesFor(_lines, next.positionMs),
          next.positionMs,
        );
      }
      if (jumped) {
        _forceToActive(immediate: true);
      } else if (widget.visible) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _ensureTargetVisible();
        });
      }
    });
    final lyricsAsync = ref.watch(
      lyricsProvider((
        videoId: widget.videoId,
        title: widget.title,
        artist: widget.artist,
        durationMs: widget.durationMs,
      )),
    );
    return lyricsAsync.when(
      loading: () =>
          const Center(child: CupertinoActivityIndicator(radius: 13)),
      error: (error, _) => _NoLyrics(
        onRetry: () => ref.refresh(
          lyricsProvider((
            videoId: widget.videoId,
            title: widget.title,
            artist: widget.artist,
            durationMs: widget.durationMs,
          )),
        ),
      ),
      data: (result) {
        if (result == null || result.lines.isEmpty) {
          return _NoLyrics(
            searchedIn: result?.source,
            onRetry: () => ref.refresh(
              lyricsProvider((
                videoId: widget.videoId,
                title: widget.title,
                artist: widget.artist,
                durationMs: widget.durationMs,
              )),
            ),
          );
        }
        // Primera adopción al cargar la letra (una sola vez por
        // resultado; fuera del camino de cada build).
        if (!identical(result, _lastResult)) {
          final expectedVideoId = widget.videoId;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || widget.videoId != expectedVideoId) return;
            _adoptLines(result);
          });
        }
        final lines = result.lines;
        // Rebuild acotado: el ticker del reproductor (~250 ms) solo
        // reconstruye la letra cuando cambia uno de estos tres
        // booleanos (cargando / buffering / empezó a sonar). La
        // posición viva la lleva el ticker a vsync (`_clock`) y el
        // timer de límite de línea, no este watch: antes el watch
        // entero reconstruía toda la lista en cada reporte.
        final hasPosition = ref.watch(
          playerStateProvider.select((p) => p.positionMs > 0),
        );
        final glassFull = ref.watch(glassModeProvider) == GlassMode.full;
        final hasTiming = _hasTiming(lines);
        // Mientras carga/buffering, ninguna activa; tampoco empieza
        // hasta que suena o la posición > 0.
        // 1.0.9+100: sin apagar la activa por buffering/carga una
        // vez que la rola ya empezó (ver listener).
        final activeSet = !hasTiming || (!_hasStarted && !hasPosition)
            ? const <int>{}
            : _activeSet;
        // Fase 3.11: filas para mostrar. Si el resultado es nuevo y
        // aún no se adoptó (el post-frame de _adoptLines no ha
        // corrido), se construyen aquí sin tocar el estado: la lista
        // nunca muestra las líneas crudas sin lado/subrenglón/hueco.
        final displayLines = identical(result, _lastResult)
            ? _displayLines
            : buildLyricDisplayLines(lines, widget.durationMs).rows;
        // Foco en filas (para el desenfoque por distancia).
        final focusDisplay =
            _focusIndex >= 0 && _focusIndex < _displayIndexOfLine.length
            ? _displayIndexOfLine[_focusIndex]
            : -1;
        // Filas activas: las líneas activas traducidas a filas. Una
        // línea de solo paréntesis plegada enciende la fila en la
        // que se plegó (su índice apunta a esa fila).
        final activeDisplayRows = activeSet
            .map(
              (raw) => raw < _displayIndexOfLine.length
                  ? _displayIndexOfLine[raw]
                  : -1,
            )
            .where((row) => row >= 0)
            .toSet();
        final viewportHeight = MediaQuery.sizeOf(context).height;
        // Mornye `_focusInset`: 6% de la altura, entre 16 y 48 dp.
        final focusInset = (viewportHeight * 0.06).clamp(16.0, 48.0);
        // Abajo: lo bastante para que la última línea llegue al mismo
        // foco que las demás (Mornye).
        final bottomPadding =
            (viewportHeight -
                    (MornyePlayer.lyricFontSize * _lyricLineHeight +
                        MornyePlayer.lyricPaddingV * 2) -
                    focusInset)
                .clamp(focusInset, double.infinity);
        return LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            if (_viewportSize != null && _viewportSize != size) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && widget.visible) _ensureTargetVisible();
              });
            }
            _viewportSize = size;
            return Stack(
              children: <Widget>[
                NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification is ScrollStartNotification &&
                        notification.dragDetails != null) {
                      // Solo el gesto real bloquea; el scroll
                      // programático ya no se marca como usuario.
                      _returnTimer?.cancel();
                      _userScrolling = true;
                      _scrollGeneration++;
                    } else if (notification is ScrollEndNotification &&
                        _userScrolling) {
                      // 1.0.8+84: al soltar (con inercia incluida) la
                      // activa vuelve a pantalla en 1.5 s, a la línea
                      // vigente en ese momento. Mientras el dedo o la
                      // inercia mandan, no se pelea con el gesto.
                      _returnTimer?.cancel();
                      _returnTimer = Timer(
                        const Duration(milliseconds: 1500),
                        () {
                          if (!mounted) return;
                          _userScrolling = false;
                          _maybeAutoScroll(force: true);
                        },
                      );
                    }
                    return false;
                  },
                  child: ListView.builder(
                    addAutomaticKeepAlives: false,
                    controller: _scrollController,
                    padding: EdgeInsets.fromLTRB(
                      MornyePlayer.lyricListInset,
                      focusInset,
                      MornyePlayer.lyricListInset,
                      bottomPadding,
                    ),
                    itemCount: displayLines.length,
                    itemBuilder: (context, index) {
                      final display = displayLines[index];
                      // Fase 3.11: hueco de música (intro/interludio/
                      // outro). La fila lleva su propio atenuado por
                      // dentro (según el reloj): no pasa por opacidad ni
                      // desenfoque de línea. Tap → saltar al siguiente
                      // verso (o al inicio del hueco si es el outro).
                      if (display.isGap) {
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            final seekMs =
                                display.nextStartMs ?? display.gapStartMs;
                            ref.read(hostChannelProvider).seekTo(seekMs);
                            _anchor(seekMs, _anchorPlaying, _anchorSpeed);
                            _lastPositionMs = seekMs;
                            _scheduleNextLine(seekMs);
                            _forceToActive(immediate: true);
                          },
                          child: Padding(
                            key: _rowKeys.length > index
                                ? _rowKeys[index]
                                : null,
                            padding: const EdgeInsets.symmetric(
                              vertical: MornyePlayer.lyricPaddingV,
                            ),
                            child: _MusicGapRow(
                              gapStartMs: display.gapStartMs,
                              nextStartMs: display.nextStartMs,
                              clock: _clock,
                            ),
                          ),
                        );
                      }
                      final line = display.line!;
                      final isActive = activeDisplayRows.contains(index);
                      // Línea vacía: hueco de 24 dp (Mornye), mismo
                      // padding vertical que las demás filas. Una línea
                      // con solo voces traseras (sin texto principal)
                      // NO es vacía: va su subrenglón atenuado.
                      final background = line.background?.trim() ?? '';
                      final row = line.text.trim().isEmpty && background.isEmpty
                          ? const SizedBox(height: 24)
                          : _LyricLineRow(
                              line: line,
                              isActive: isActive,
                              side: display.side,
                              clock: _clock,
                              glassFull: glassFull,
                              onHeightChanged: isActive
                                  ? () {
                                      if (mounted && widget.visible) {
                                        _ensureTargetVisible();
                                      }
                                    }
                                  : null,
                            );
                      final paddedRow = Padding(
                        key: _rowKeys.length > index ? _rowKeys[index] : null,
                        padding: const EdgeInsets.symmetric(
                          vertical: MornyePlayer.lyricPaddingV,
                        ),
                        child: row,
                      );
                      // Desenfoque por distancia (Mornye `LyricBlur`): la
                      // activa y la de foco van nítidas; las demás se
                      // desenfocan según lo lejos que estén del foco.
                      // Solo con vidrio FULL y letra con tiempos.
                      final blurredRow = _LyricDistanceBlur(
                        animate:
                            isActive ||
                            focusDisplay < 0 ||
                            (index - focusDisplay).abs() <= 1,
                        sigma: hasTiming
                            ? _distanceBlurSigma(
                                index,
                                isActive,
                                glassFull,
                                focusDisplay,
                              )
                            : 0,
                        child: paddedRow,
                      );
                      // Opacidad Mornye: activa 1, inactiva 0.48, escala
                      // 0.96; sin tiempos todas a 1.0. La opacidad la
                      // pone SOLO este padre: la fila pinta a alfa 1.0
                      // por dentro (doble atenuado corregido, ver
                      // `_LyricLineRow`). Tap en línea → seek;
                      // long-press → copiar esa línea.
                      final opacity = !hasTiming
                          ? 1.0
                          : isActive
                          ? 1.0
                          : MornyePlayer.lyricInactiveAlpha;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          ref.read(hostChannelProvider).seekTo(line.startMs);
                          _anchor(line.startMs, _anchorPlaying, _anchorSpeed);
                          _lastPositionMs = line.startMs;
                          _scheduleNextLine(line.startMs);
                          _forceToActive(immediate: true);
                        },
                        onLongPress: () async {
                          HapticFeedback.mediumImpact();
                          await Clipboard.setData(
                            ClipboardData(text: line.text),
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(context.s.lineCopied)),
                          );
                        },
                        child: AnimatedOpacity(
                          opacity: opacity,
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          child: AnimatedScale(
                            scale: !hasTiming || isActive
                                ? 1.0
                                : MornyePlayer.lyricInactiveScale,
                            // La escala pivota del lado de la voz.
                            alignment: display.side == 1
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOutCubic,
                            child: blurredRow,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                // Botón ⋯ de opciones de letra: círculo de vidrio 44 dp,
                // auto-oculta a los 5 s y queda un punto mínimo de 28 dp.
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: _optionsVisible
                      ? GestureDetector(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            _armOptionsTimer();
                            _showLyricsOptions(context);
                          },
                          child: MornyeGlass.navigation(
                            radius: 22,
                            blurEnabled: ref.watch(
                              glassActuallyEnabledProvider,
                            ),
                            child: const SizedBox(
                              width: 44,
                              height: 44,
                              child: Center(
                                child: PocoyiIcon(Icons.more_horiz, size: 22),
                              ),
                            ),
                          ),
                        )
                      : GestureDetector(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            setState(() => _optionsVisible = true);
                            _armOptionsTimer();
                          },
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withValues(alpha: 0.25),
                            ),
                          ),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showLyricsOptions(BuildContext context) {
    final strings = context.s;
    final messenger = ScaffoldMessenger.of(context);
    final result = _lastResult;
    showMornyeSheet<void>(
      context,
      glassEnabled: ref.read(glassActuallyEnabledProvider),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          MornyeMenuRow(
            icon: Icons.copy,
            label: strings.copyLyrics,
            onTap: () async {
              Navigator.of(context).pop();
              if (result == null || result.lines.isEmpty) {
                messenger.showSnackBar(
                  SnackBar(content: Text(strings.noLyricsToCopy)),
                );
                return;
              }
              final text = result.lines.map((l) => l.text).join('\n');
              await Clipboard.setData(ClipboardData(text: text));
              messenger.showSnackBar(
                SnackBar(content: Text(strings.lyricsCopied)),
              );
            },
          ),
          MornyeMenuRow(
            icon: Icons.share,
            label: strings.shareLyrics,
            onTap: () async {
              Navigator.of(context).pop();
              if (result == null || result.lines.isEmpty) {
                messenger.showSnackBar(
                  SnackBar(content: Text(strings.noLyricsToShare)),
                );
                return;
              }
              final text = result.lines.map((l) => l.text).join('\n');
              await Clipboard.setData(ClipboardData(text: text));
              messenger.showSnackBar(
                SnackBar(content: Text(strings.lyricsCopied)),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _NoLyrics extends StatelessWidget {
  const _NoLyrics({this.searchedIn, required this.onRetry});

  final String? searchedIn;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            PocoyiIcon(
              Icons.lyrics_outlined,
              size: 48,
              color: theme.colorScheme.secondary,
            ),
            const SizedBox(height: 12),
            Text(context.s.noLyricsForSong),
            if (searchedIn != null && searchedIn!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                context.s.searchedIn(searchedIn!),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.secondary,
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextButton(onPressed: onRetry, child: Text(context.s.searchAgain)),
          ],
        ),
      ),
    );
  }
}

/// Desenfoque por distancia de una línea (Mornye `LyricBlur`,
/// simplificado): el sigma objetivo se anima 420 ms easeInOutCubic
/// al cambiar el foco (`TweenAnimationBuilder` arranca desde el
/// valor actual, así que no salta). Mientras el valor es 0 no hay
/// filtro: la línea pinta directa. Con sigma > 0 el `ImageFiltered`
/// vive dentro de un `RepaintBoundary`, así el desenfoque no vuelve
/// a correrse al hacer scroll (Mornye rasteriza al asentarse; aquí
/// el límite lo ponen el boundary y que el sigma solo cambia al
/// cambiar de foco).
class _LyricDistanceBlur extends StatelessWidget {
  const _LyricDistanceBlur({
    required this.sigma,
    required this.child,
    this.animate = true,
  });

  static final Map<double, ui.ImageFilter> _blurFilters =
      <double, ui.ImageFilter>{};

  final double sigma;
  final Widget child;

  /// Falso lejos del foco (1.0.8+92): sigma fijo sin tween; antes
  /// TODA fila visible animaba su blur 420 ms en cada cambio de
  /// línea, junto al auto-scroll.
  final bool animate;

  @override
  Widget build(BuildContext context) {
    if (!animate) {
      if (sigma <= 0.01) return RepaintBoundary(child: child);
      return ImageFiltered(
        imageFilter: _blurFilters.putIfAbsent(
          sigma,
          () => ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        ),
        child: RepaintBoundary(child: child),
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(end: sigma),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeInOutCubic,
      child: RepaintBoundary(child: child),
      builder: (context, value, child) {
        if (value <= 0.01) return child!;
        // Sigma cuantizado + filtro cacheado: animar un blur nuevo
        // por frame en ~10 filas castiga la Mali-G57; a pasos de
        // 0.5 el ojo no nota el escalón y el filtro se reutiliza.
        final quantized = (value * 2).round() / 2;
        return ImageFiltered(
          imageFilter: _blurFilters.putIfAbsent(
            quantized,
            () => ui.ImageFilter.blur(sigmaX: quantized, sigmaY: quantized),
          ),
          child: child!,
        );
      },
    );
  }
}

/// Una línea de letra: **34 sp Bold, lineHeight 1.3** (Mornye
/// `_primaryLyricStyle`, tema `lyricsLineHeight: 1.3`). La activa se
/// distingue por alfa y barrido, no por tamaño. La opacidad la pone
/// el padre (0.48 en inactivas); aquí la inactiva pinta a alfa 1.0 —
/// el 0.45 de la 3.3 duplicaba el atenuado. La activa con barrido
/// lleva base tenue a 0.40 (Mornye) y las palabras cantadas a 1.0.
///
/// Fase 3.11: `side` (-1 izquierda, 0 centro, 1 derecha) alinea el
/// texto y el barrido del lado de la voz; el subrenglón de voces
/// traseras (`line.background`: paréntesis o `x-bg` del proveedor)
/// va justo debajo, más chiquito (20 sp) y más opaco (alfa 0.60),
/// estático y del mismo lado. Si la línea es solo voces traseras
/// (texto principal vacío), va solo el subrenglón.
class _LyricLineRow extends StatelessWidget {
  const _LyricLineRow({
    required this.line,
    required this.isActive,
    required this.side,
    required this.clock,
    required this.glassFull,
    this.onHeightChanged,
  });

  final LyricLine line;
  final bool isActive;
  final int side;
  final ValueListenable<int> clock;
  final bool glassFull;

  /// Al terminar de crecer/encoger el subrenglón de voces traseras
  /// (la fila activa puede quedar recortada si no se reasegura).
  final VoidCallback? onHeightChanged;

  TextStyle _baseStyle(BuildContext context, {required double alpha}) {
    final theme = Theme.of(context);
    return (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
      fontSize: MornyePlayer.lyricFontSize,
      color: theme.colorScheme.onSurface.withValues(alpha: alpha),
      fontWeight: FontWeight.w700,
      height: _lyricLineHeight,
    );
  }

  /// Estilo del subrenglón de voces traseras: más chiquito y más
  /// opaco que la línea principal, mismo peso de letra Mornye.
  TextStyle _subStyle(BuildContext context) {
    final theme = Theme.of(context);
    return (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
      fontSize: 20,
      color: theme.colorScheme.onSurface.withValues(alpha: 0.60),
      fontWeight: FontWeight.w600,
      height: _lyricLineHeight,
    );
  }

  @override
  Widget build(BuildContext context) {
    final textAlign = side == 1 ? TextAlign.right : TextAlign.left;
    final background = line.background?.trim() ?? '';
    final Widget main;
    if (line.text.trim().isEmpty) {
      // Solo voces traseras: sin línea principal ni barrido.
      main = const SizedBox.shrink();
    } else if (!isActive || line.words.isEmpty) {
      // Inactiva: alfa 1.0 por dentro; el 0.48 lo pone el padre.
      main = Text(
        line.text,
        style: _baseStyle(context, alpha: 1.0),
        textAlign: textAlign,
      );
    } else {
      // UNA sola capa (2026-12-15): el barrido se pinta en un solo
      // CustomPaint que dibuja el texto tenue y encima, recortado,
      // el brillante con LA MISMA maquetación. Antes el tenue era
      // un Text y el brillante un pintor encima: dos capas que se
      // desalineaban en líneas de la derecha y la línea se veía
      // doble/desfasada (Azótame).
      main = ValueListenableBuilder<int>(
        valueListenable: clock,
        builder: (context, positionMs, _) {
          return _SweepText(
            line: line,
            positionMs: positionMs,
            dimStyle: _baseStyle(context, alpha: 0.40),
            brightStyle: _baseStyle(context, alpha: 1.0),
            glassFull: glassFull,
            textAlign: textAlign,
          );
        },
      );
    }
    // Ancho completo SIEMPRE: sin esto el Text se encogía a su
    // contenido pegado a la izquierda y una línea de la derecha
    // se veía (y se barría) a la izquierda.
    final fullMain = SizedBox(width: double.infinity, child: main);
    if (background.isEmpty) return fullMain;
    // 1.0.8+92: inactiva no se suscribe al reloj a vsync. Antes
    // cada fila visible con voces traseras recalculaba
    // map/reduce/join y creaba LyricLine en cada tick (90 Hz)
    // aunque su subrenglón ni se mostrara.
    if (!isActive) return fullMain;
    // Voces traseras: solo salen cuando el proveedor indica esa
    // parte (tiempos de backgroundWords; sin tiempos, mientras la
    // línea está activa), subiendo la línea al aparecer, con su
    // propio barrido, y se quitan al terminar esa parte.
    return ValueListenableBuilder<int>(
      valueListenable: clock,
      builder: (context, positionMs, _) {
        final bgWords = line.backgroundWords;
        final bgStart = bgWords.isNotEmpty
            ? bgWords.map((w) => w.startMs).reduce((a, b) => a < b ? a : b)
            : line.startMs;
        final bgEnd = bgWords.isNotEmpty
            ? bgWords.map((w) => w.endMs).reduce((a, b) => a > b ? a : b)
            : (line.endMs ?? line.startMs);
        final showBg =
            isActive &&
            positionMs >= bgStart - 150 &&
            positionMs <= bgEnd + 350;
        final bgLine = LyricLine(
          text: bgWords.isNotEmpty
              ? bgWords.map((w) => w.text).join(' ')
              : background,
          startMs: bgStart,
          endMs: bgEnd,
          words: bgWords,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            fullMain,
            AnimatedSize(
              onEnd: onHeightChanged,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: AnimatedOpacity(
                opacity: showBg ? 1 : 0,
                duration: const Duration(milliseconds: 220),
                child: showBg
                    ? Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: bgWords.isEmpty
                            ? Text(
                                stripParenMarks(background),
                                style: _subStyle(context),
                                textAlign: textAlign,
                              )
                            : _SweepText(
                                line: bgLine,
                                positionMs: positionMs,
                                dimStyle: _subStyle(context),
                                brightStyle: _subStyle(context).copyWith(
                                  color: Theme.of(context).colorScheme.onSurface
                                      .withValues(alpha: 1.0),
                                ),
                                glassFull: glassFull,
                                textAlign: textAlign,
                              ),
                      )
                    : const SizedBox(width: double.infinity, height: 0),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Texto con barrido en UNA sola capa: un solo `CustomPaint` sin
/// Text debajo. El pintor dibuja el texto tenue completo y encima,
/// recortado a lo cantado, el brillante — ambos con la misma
/// maquetación, el mismo `textScaler` y la misma alineación, así
/// no hay dos capas que se desalineen ni texto duplicado encima.
/// La altura sale de la misma maquetación cacheada.
class _SweepText extends StatelessWidget {
  const _SweepText({
    required this.line,
    required this.positionMs,
    required this.dimStyle,
    required this.brightStyle,
    required this.glassFull,
    required this.textAlign,
  });

  final LyricLine line;
  final int positionMs;
  final TextStyle dimStyle;
  final TextStyle brightStyle;
  final bool glassFull;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 600.0;
        final painter = _WordSweepPainter(
          line: line,
          positionMs: positionMs,
          dimStyle: dimStyle,
          brightStyle: brightStyle,
          glassFull: glassFull,
          textAlign: textAlign,
          textScaler: textScaler,
          locale: locale,
        );
        return Semantics(
          label: line.text,
          child: CustomPaint(
            size: Size(width, painter.layoutHeight(width)),
            painter: painter,
          ),
        );
      },
    );
  }
}

/// Envolventes de Mornye (`syncedLyricSegmentLift` /
/// `syncedLyricSegmentGlow` en `lib/utils/synced_lyrics_scroll.dart`):
/// subida suave de la palabra (empieza 180 ms antes, completa a los
/// 540 ms) con empuje extra en palabras largas que se asienta al
/// final; glow solo en palabras largas, con subida a los 250 ms y
/// apagado 500 ms tras la palabra.
double _smoothstep(double value) {
  final t = value.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// Factor de lift (0–~2.3) de una palabra según su duración y cuánto
/// lleva sonando. `elapsedMs` puede ser negativo (palabra futura).
double _wordLiftFactor(int elapsedMs, int durationMs) {
  if (durationMs <= 0) return 0;
  final normalLift = _smoothstep((elapsedMs + 180) / 720);
  final heldStrength = ((durationMs - 1000) / 1500).clamp(0.0, 1.0);
  if (heldStrength == 0) return normalLift;
  final rise = _smoothstep(
    (elapsedMs - 400) / math.min(1200, (durationMs - 400) * 0.6),
  );
  final settle = _smoothstep((durationMs - elapsedMs) / 600);
  return normalLift + 1.3 * heldStrength * rise * settle;
}

/// Fuerza del glow (0–1) de una palabra según su duración y cuánto
/// lleva sonando. Palabras de ≤900 ms nunca brillan.
double _wordGlowStrength(int elapsedMs, int durationMs) {
  final strength = ((durationMs - 900) / 1100).clamp(0.0, 1.0);
  if (strength == 0) return 0;
  final rise = _smoothstep((elapsedMs - 250) / math.min(900, durationMs * 0.5));
  final fade = _smoothstep((durationMs + 500 - elapsedMs) / 500);
  return strength * rise * fade;
}

/// Pinta las palabras ya cantadas con el estilo brillante, recortadas
/// a sus cajas (clip por palabra, no máscara de gradiente). UNA sola
/// maquetación de la línea entera con el estilo brillante — los mismos
/// glifos del texto base — así el barrido no se puede desalinear: la
/// unidad en curso se recorta a la fracción cantada, caja por caja si
/// se parte entre renglones. Cada unidad cantada se levanta según su
/// envolvente de lift (base fontSize × 0.05) y las largas llevan glow
/// (sigma fontSize × 0.2, alfa 0.55, solo vidrio FULL) según su
/// envolvente. Los rangos son por OFFSET de carácter (ver
/// `_unitRanges`): nunca se busca el texto dentro de la línea, así
/// "traca" repetida no se casa con la ocurrencia equivocada. Fin de
/// unidad si falta (Mornye `_segmentEnd`): inicio de la siguiente
/// unidad, fin de la línea, o inicio + 650 ms.
///
/// Fase 4.0 (barrido por sílaba): la UNIDAD del barrido es la sílaba
/// cuando el proveedor da su timing (TTML de Apple: "Fuerza regida"
/// 1:12–1:29 con 6 sílabas Fu-er-za re-gi-da); si solo da por palabra,
/// la unidad es la palabra; si solo por línea, la línea completa se
/// resalta (sin palabras no hay unidades). NUNCA se inventan tiempos
/// por sílaba: una palabra solo se parte si sus sílabas pegadas forman
/// la palabra exacta.
///
/// Por qué una sola capa (bug de la 3.6, coro de "La Matraca"): antes
/// cada palabra se pintaba con su propio `TextPainter` suelto en el
/// rectángulo unión de sus cajas (`getBoxesForSelection` +
/// `expandToInclude`). La palabra compuesta "matraca-traca-traca,"
/// abarca 3 renglones visuales, así que su rectángulo unión empezaba
/// en x=0 con el ancho de toda la fila y el pintor suelto (680 px de
/// ancho en una fila de 288) pintaba "traca" encimada al inicio de la
/// línea. Con una sola maquetación, los glifos brillantes son los
/// mismos glifos del texto base, en la misma posición: no hay nada que
/// se pueda desalinear.
class _WordSweepPainter extends CustomPainter {
  _WordSweepPainter({
    required this.line,
    required this.positionMs,
    required this.dimStyle,
    required this.brightStyle,
    required this.glassFull,
    this.textAlign = TextAlign.left,
    this.textScaler = TextScaler.noScaling,
    this.locale,
  });

  final LyricLine line;
  final int positionMs;
  final TextStyle dimStyle;
  final TextStyle brightStyle;
  final bool glassFull;

  /// Escala de fuente del sistema: la misma que usaría un Text.
  /// Sin esto el pintor maquetaba a otro tamaño que el texto base
  /// y las dos capas se desfasaban.
  final TextScaler textScaler;
  final Locale? locale;

  /// Altura de la maquetación a este ancho (para dimensionar el
  /// CustomPaint sin un Text hijo que lo mida).
  double layoutHeight(double width) => _layoutFor(width).brightPainter.height;

  /// Alineación del lado de la voz (fase 3.11): la maquetación
  /// brillante y la de glow llevan el MISMO textAlign que el texto
  /// base, así el barrido cae exacto sobre los glifos también en
  /// las líneas de la derecha (sin esto el barrido se maquetaba a
  /// la izquierda y las cajas no coincidían con el texto).
  final TextAlign textAlign;

  /// Unidades del barrido (fase 4.0): sílabas con SU timing del
  /// proveedor cuando las hay (TTML de Apple), si no la palabra.
  /// Una palabra solo se parte en sílabas si sus sílabas pegadas
  /// forman la palabra exacta (sin inventar ni reordenar): si no,
  /// la palabra entera es la unidad.
  List<LyricWord> _sweepUnits() {
    final units = <LyricWord>[];
    for (final word in line.words) {
      final syllables = word.syllables;
      if (syllables.length >= 2 &&
          syllables.map((s) => s.text).join('') == word.text) {
        units.addAll(syllables);
      } else {
        units.add(word);
      }
    }
    return units;
  }

  /// Fin efectivo de la unidad i (ms).
  int _unitEndMs(int i, List<LyricWord> units) {
    final unit = units[i];
    if (unit.endMs > unit.startMs) return unit.endMs;
    if (i + 1 < units.length) {
      final next = units[i + 1].startMs;
      if (next > unit.startMs) return next;
    }
    final lineEnd = line.endMs;
    if (lineEnd != null && lineEnd > unit.startMs) return lineEnd;
    return unit.startMs + 650;
  }

  /// Rangos [start, end) de cada unidad dentro de `line.text`, por
  /// OFFSET, nunca por búsqueda de texto.
  ///
  /// Las fuentes con tiempos por palabra (TTML de Apple y LRC mejorado)
  /// construyen `line.text` como `words.join(' ')` en el host, así que
  /// el offset de la palabra i es la suma de las longitudes anteriores
  /// más un espacio por unión: exacto por construcción, también con
  /// palabras repetidas ("traca" 4 veces) o compuestas con guión
  /// ("matraca-traca-traca,"). Dentro de una palabra, las sílabas van
  /// pegadas (`syllables.join('') == word.text`), así que su offset es
  /// el de la palabra más las longitudes anteriores. Si el texto no es
  /// el join (otra fuente), se cae al walk por indexOf de antes; una
  /// unidad que no se encuentra queda con rango vacío y no se barre
  /// (nunca se inventa).
  List<({int start, int end})> _unitRanges(List<LyricWord> units) {
    final ranges = <({int start, int end})>[];
    final joined = line.words.map((w) => w.text).join(' ');
    if (joined == line.text) {
      var offset = 0;
      for (final word in line.words) {
        final syllables = word.syllables;
        if (syllables.length >= 2 &&
            syllables.map((s) => s.text).join('') == word.text) {
          for (final syllable in syllables) {
            ranges.add((start: offset, end: offset + syllable.text.length));
            offset += syllable.text.length;
          }
        } else {
          ranges.add((start: offset, end: offset + word.text.length));
          offset += word.text.length;
        }
        offset += 1; // el espacio entre palabras
      }
      return ranges;
    }
    final text = line.text;
    var cursor = 0;
    for (final unit in units) {
      final start = unit.text.isEmpty ? -1 : text.indexOf(unit.text, cursor);
      if (start < 0) {
        ranges.add((start: -1, end: -1));
        continue;
      }
      ranges.add((start: start, end: start + unit.text.length));
      cursor = start + unit.text.length;
    }
    return ranges;
  }

  /// Caché LRU chica de layouts (4 entradas): dueto con dos líneas
  /// activas o línea + subrenglón con barrido alternan cada tick;
  /// con una sola entrada se desalojaban entre sí y re-maquetaban
  /// 3 TextPainter por fotograma a 90 Hz.
  static final List<_SweepLayout> _cachedLayouts = <_SweepLayout>[];

  _SweepLayout _layoutFor(double width) {
    final key = _lineKey;
    for (var i = 0; i < _cachedLayouts.length; i++) {
      final cached = _cachedLayouts[i];
      if (cached.lineKey == key &&
          cached.width == width &&
          cached.dimStyle == dimStyle &&
          cached.brightStyle == brightStyle &&
          cached.textAlign == textAlign &&
          cached.textScaler == textScaler &&
          cached.locale == locale) {
        if (i > 0) {
          _cachedLayouts.removeAt(i);
          _cachedLayouts.insert(0, cached);
        }
        return cached;
      }
    }
    final layout = _buildLayout(width);
    _cachedLayouts.insert(0, layout);
    if (_cachedLayouts.length > 4) {
      _cachedLayouts.removeRange(4, _cachedLayouts.length);
    }
    return layout;
  }

  /// Clave de contenido de la línea (el subrenglón se reconstruye
  /// en cada tick, así que la identidad no sirve de clave).
  static final Expando<String> _lineKeys = Expando<String>('lyricLineKey');
  String? _lineKeyCache;

  String get _lineKey {
    // 1.0.8+92: join de todas las palabras en cada paint/
    // shouldRepaint/layoutHeight (varias veces por tick a 90 Hz).
    // Cache por identidad de línea + por instancia (subrenglón).
    final cached = _lineKeyCache ?? _lineKeys[line];
    if (cached != null) return _lineKeyCache = cached;
    final key =
        '${line.text}|${line.startMs}|${line.endMs}|'
        '${line.words.map((w) => '${w.text}@${w.startMs}-${w.endMs}').join(',')}';
    _lineKeys[line] = key;
    return _lineKeyCache = key;
  }

  _SweepLayout _buildLayout(double width) {
    final text = line.text;
    // La misma maquetación que el texto base (mismo texto, mismo
    // ancho, mismo tamaño/peso/altura; solo cambia el color): los
    // glifos brillantes caen EXACTO sobre los tenues.
    final brightPainter = TextPainter(
      text: TextSpan(text: text, style: brightStyle),
      textDirection: TextDirection.ltr,
      textAlign: textAlign,
      textScaler: textScaler,
      locale: locale,
      maxLines: 10,
    )..layout(maxWidth: width);
    // Tenue: MISMA maquetación que el brillante, solo cambia el
    // color. Es la única capa: se pinta primero completo y el
    // brillante va recortado encima, glifo sobre glifo exacto.
    final dimPainter = TextPainter(
      text: TextSpan(text: text, style: dimStyle),
      textDirection: TextDirection.ltr,
      textAlign: textAlign,
      textScaler: textScaler,
      locale: locale,
      maxLines: 10,
    )..layout(maxWidth: width);
    // Glow: misma maquetación, texto transparente con sombra blanca.
    final glowPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: brightStyle.copyWith(
          color: Colors.transparent,
          shadows: <Shadow>[
            Shadow(
              color: Colors.white.withValues(alpha: 0.55),
              blurRadius: MornyePlayer.lyricFontSize * 0.2,
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: textAlign,
      textScaler: textScaler,
      locale: locale,
      maxLines: 10,
    )..layout(maxWidth: width);
    // Cajas de cada unidad, SIN unirlas: una unidad que se parte
    // entre renglones tiene una caja por renglón, y el recorte avanza
    // caja por caja. Unirlas en un solo rectángulo (reduce con
    // expandToInclude) era el bug de la 3.6: el rectángulo unión
    // empezaba en x=0 con el ancho de toda la fila.
    final units = _sweepUnits();
    final ranges = _unitRanges(units);
    final unitBoxes = <List<Rect>>[];
    final unitEnds = <int>[];
    for (int i = 0; i < units.length; i++) {
      final range = ranges[i];
      if (range.start < 0) {
        unitBoxes.add(const <Rect>[]);
        unitEnds.add(_unitEndMs(i, units));
        continue;
      }
      final boxes = brightPainter.getBoxesForSelection(
        TextSelection(baseOffset: range.start, extentOffset: range.end),
      );
      unitBoxes.add(boxes.map((b) => b.toRect()).toList());
      unitEnds.add(_unitEndMs(i, units));
    }
    return _SweepLayout(
      lineKey: _lineKey,
      width: width,
      dimStyle: dimStyle,
      brightStyle: brightStyle,
      textAlign: textAlign,
      textScaler: textScaler,
      locale: locale,
      dimPainter: dimPainter,
      brightPainter: brightPainter,
      glowPainter: glowPainter,
      units: units,
      unitBoxes: unitBoxes,
      unitEnds: unitEnds,
    );
  }

  /// Lift asentado de una palabra ya cantada (Mornye: base fontSize ×
  /// 0.05, que es a lo que se asienta la envolvente al terminar la
  /// palabra). Todas las palabras cantadas quedan 1.7 px arriba del
  /// texto base; la palabra en curso lleva su lift del momento.
  double get _settledLift => MornyePlayer.lyricFontSize * 0.05;

  /// Recortes de las cajas de una palabra hasta la fracción cantada:
  /// avanza caja por caja en orden de lectura, así el barrido cruza el
  /// salto de renglón sin saltos. El recorte se expande ±4 px en
  /// vertical para que el lift no se corte.
  List<Rect> _sungRects(List<Rect> boxes, double frac) {
    if (boxes.isEmpty || frac <= 0) return const <Rect>[];
    final totalWidth = boxes.fold<double>(0, (sum, b) => sum + b.width);
    var remaining = totalWidth * frac.clamp(0.0, 1.0);
    final rects = <Rect>[];
    for (final box in boxes) {
      if (remaining <= 0) break;
      final take = math.min(box.width, remaining);
      rects.add(Rect.fromLTWH(box.left, box.top - 4, take, box.height + 8));
      remaining -= take;
    }
    return rects;
  }

  /// Pinta [painter] (la línea entera) recortada a [rects] y desplazada
  /// [offset] (el lift). Un solo clipPath + un solo paint por pasada.
  void _paintClipped(
    Canvas canvas,
    TextPainter painter,
    List<Rect> rects,
    Offset offset,
  ) {
    if (rects.isEmpty) return;
    final path = Path();
    for (final rect in rects) {
      path.addRect(rect);
    }
    canvas.save();
    canvas.clipPath(path);
    if (offset != Offset.zero) canvas.translate(offset.dx, offset.dy);
    painter.paint(canvas, Offset.zero);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final sweep = _layoutFor(size.width);
    // 0) Texto tenue completo, en esta misma capa y maquetación.
    sweep.dimPainter.paint(canvas, Offset.zero);
    final units = sweep.units;
    final unitBoxes = sweep.unitBoxes;
    final unitEnds = sweep.unitEnds;
    // 1) Glow: halo detrás de las unidades largas que se están
    // cantando (o hasta 500 ms después), solo vidrio FULL. La fuerza
    // por unidad solo decide SI brilla (el alfa es fijo 0.55): el
    // barrido a 120 Hz no re-maqueta un pintor por unidad y tick.
    if (glassFull) {
      final glowRects = <Rect>[];
      for (int i = 0; i < units.length; i++) {
        final boxes = unitBoxes[i];
        if (boxes.isEmpty) continue;
        final unit = units[i];
        final endMs = unitEnds[i];
        final durationMs = endMs - unit.startMs;
        final elapsedMs = positionMs - unit.startMs;
        if (elapsedMs < 0) continue;
        if (_wordGlowStrength(elapsedMs, durationMs) <= 0.01) continue;
        final frac = durationMs <= 0
            ? 1.0
            : (elapsedMs / durationMs).clamp(0.0, 1.0);
        glowRects.addAll(_sungRects(boxes, frac));
      }
      _paintClipped(canvas, sweep.glowPainter, glowRects, Offset.zero);
    }
    // 2) Barrido brillante: unidades cantadas con el lift asentado;
    // la unidad en curso, recortada a su fracción y con su lift.
    final settledRects = <Rect>[];
    List<Rect> currentRects = const <Rect>[];
    double currentLift = 0;
    for (int i = 0; i < units.length; i++) {
      final boxes = unitBoxes[i];
      if (boxes.isEmpty) continue;
      final unit = units[i];
      final endMs = unitEnds[i];
      final durationMs = endMs - unit.startMs;
      final elapsedMs = positionMs - unit.startMs;
      if (elapsedMs < 0) continue;
      if (elapsedMs >= durationMs) {
        settledRects.addAll(_sungRects(boxes, 1.0));
      } else {
        final frac = durationMs <= 0
            ? 1.0
            : (elapsedMs / durationMs).clamp(0.0, 1.0);
        currentRects = _sungRects(boxes, frac);
        currentLift =
            MornyePlayer.lyricFontSize *
            0.05 *
            _wordLiftFactor(elapsedMs, durationMs);
      }
    }
    _paintClipped(
      canvas,
      sweep.brightPainter,
      settledRects,
      Offset(0, -_settledLift),
    );
    if (currentRects.isNotEmpty) {
      _paintClipped(
        canvas,
        sweep.brightPainter,
        currentRects,
        Offset(0, -currentLift),
      );
    }
  }

  @override
  bool shouldRepaint(_WordSweepPainter oldDelegate) {
    return oldDelegate.positionMs != positionMs ||
        oldDelegate._lineKey != _lineKey ||
        oldDelegate.dimStyle != dimStyle ||
        oldDelegate.brightStyle != brightStyle ||
        oldDelegate.textAlign != textAlign ||
        oldDelegate.textScaler != textScaler ||
        oldDelegate.glassFull != glassFull;
  }
}

/// Layout cacheado del barrido: la maquetación brillante de la línea
/// entera (y su gemela de glow), las unidades del barrido (sílabas con
/// su timing cuando las hay, si no palabras), sus cajas y sus fines
/// efectivos. La clave es (línea por identidad, ancho, estilos): si
/// cambia la línea, el ancho o el estilo, se reconstruye una sola vez.
class _SweepLayout {
  _SweepLayout({
    required this.lineKey,
    required this.width,
    required this.dimStyle,
    required this.brightStyle,
    required this.textAlign,
    required this.textScaler,
    required this.locale,
    required this.dimPainter,
    required this.brightPainter,
    required this.glowPainter,
    required this.units,
    required this.unitBoxes,
    required this.unitEnds,
  });

  final String lineKey;
  final double width;
  final TextStyle dimStyle;
  final TextStyle brightStyle;
  final TextAlign textAlign;
  final TextScaler textScaler;
  final Locale? locale;
  final TextPainter dimPainter;
  final TextPainter brightPainter;
  final TextPainter glowPainter;
  final List<LyricWord> units;
  final List<List<Rect>> unitBoxes;
  final List<int> unitEnds;
}

/// Hueco de música sin letra (intro, interludio, outro): una nota de
/// música + 5 puntitos que se van llenando conforme se acerca el
/// siguiente verso, con los segundos restantes. Fuera de su hueco la
/// fila queda atenuada con los puntos vacíos: se ve que ahí hay
/// música sin letra, no una línea vacía ni un error. El outro no
/// tiene siguiente verso: solo la nota, sin cuenta. Los puntos se
/// actualizan con el reloj a vsync (como el barrido).
class _MusicGapRow extends StatefulWidget {
  const _MusicGapRow({
    required this.gapStartMs,
    required this.nextStartMs,
    required this.clock,
  });

  final int gapStartMs;
  final int? nextStartMs;
  final ValueListenable<int> clock;

  @override
  State<_MusicGapRow> createState() => _MusicGapRowState();
}

class _MusicGapRowState extends State<_MusicGapRow> {
  int _bucket = -1;

  int get gapStartMs => widget.gapStartMs;
  int? get nextStartMs => widget.nextStartMs;

  int _bucketFor(int positionMs) {
    final next = nextStartMs;
    final inGap =
        positionMs >= gapStartMs && (next == null || positionMs < next);
    if (!inGap) return positionMs < gapStartMs ? 0 : 100;
    if (next == null) return 50;
    final total = (next - gapStartMs).clamp(1, 1 << 31);
    final filled = (((positionMs - gapStartMs) / total).clamp(0.0, 1.0) * 5)
        .floor()
        .clamp(0, 5);
    final remaining = ((next - positionMs) / 1000).ceil();
    return 10 + filled * 1000 + remaining;
  }

  void _onClock() {
    // 1.0.8+92: solo repinta cuando cambia lo visible (punto
    // lleno, segundo restante o entrar/salir del hueco), no en
    // cada tick a vsync de cada hueco visible.
    final bucket = _bucketFor(widget.clock.value);
    if (bucket != _bucket && mounted) {
      _bucket = bucket;
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    _bucket = _bucketFor(widget.clock.value);
    widget.clock.addListener(_onClock);
  }

  @override
  void didUpdateWidget(_MusicGapRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clock != widget.clock) {
      oldWidget.clock.removeListener(_onClock);
      widget.clock.addListener(_onClock);
    }
    _bucket = _bucketFor(widget.clock.value);
  }

  @override
  void dispose() {
    widget.clock.removeListener(_onClock);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final positionMs = widget.clock.value;
    {
      // Local para que el compilador promueva el nullable (el
      // campo no se promueve dentro del closure del builder).
      // Local para que el compilador promueva el nullable (el
      // campo no se promueve dentro del closure del builder).
      final next = nextStartMs;
      final inGap =
          positionMs >= gapStartMs && (next == null || positionMs < next);
      final total = next == null ? 0 : (next - gapStartMs).clamp(1, 1 << 31);
      final progress = next == null || !inGap
          ? 0.0
          : ((positionMs - gapStartMs) / total).clamp(0.0, 1.0);
      final filled = (progress * 5).floor().clamp(0, 5);
      final remainingSec = next == null || !inGap
          ? null
          : ((next - positionMs) / 1000).ceil();
      return Opacity(
        opacity: inGap ? 1.0 : 0.45,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            PocoyiIcon(Icons.music_note, size: 18, color: onSurface),
            const SizedBox(width: 10),
            ...List<Widget>.generate(5, (i) {
              final isFilled = i < filled;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isFilled
                        ? onSurface
                        : onSurface.withValues(alpha: 0.25),
                  ),
                ),
              );
            }),
            if (remainingSec != null) ...<Widget>[
              const SizedBox(width: 10),
              Text(
                '$remainingSec s',
                style: (theme.textTheme.bodyMedium ?? const TextStyle())
                    .copyWith(color: onSurface, fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
      );
    }
  }
}
