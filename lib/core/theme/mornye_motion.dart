import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart' show Ticker, TickerCallback;
import 'package:flutter/widgets.dart'
    show
        AnimationController,
        BuildContext,
        CurvedAnimation,
        Offset,
        PageRouteBuilder,
        SlideTransition,
        State,
        StatefulWidget,
        TickerProvider,
        Tween,
        Widget,
        WidgetsBinding;

import 'mornye_tokens.dart';

/// Ayudas para animar con los springs de Mornye.
///
/// Los springs viven en [MornyeSprings] como duración + rebote estilo
/// SwiftUI; aquí se convierten en [SpringSimulation] para
/// `AnimationController.animateWith` (con `snapToEnd: true`, como hace
/// Mornye en la barra y en la píldora de selección).
///
/// Las hojas usan duraciones exactas, no springs: entran con slow
/// (500 ms) y salen con fast (250 ms) — `surfaceEntrance` de Mornye
/// (`app_motion.dart:414`). La curva es easeOut (un spring
/// críticamente amortiguado se ve igual); Flutter no deja inyectar
/// una SpringSimulation en el controlador que maneja el navegador.
abstract final class MornyeMotion {
  static SpringSimulation spring({
    required MornyeSpring spring,
    required double from,
    required double to,
    double velocity = 0,
  }) =>
      SpringSimulation(spring.description, from, to, velocity, snapToEnd: true);

  /// Entrada de hojas y menús (surfaceEntrance, Mornye).
  static const Duration sheetEnter = Duration(milliseconds: 420);

  /// Salida de hojas y menús (surfaceEntrance, Mornye).
  static const Duration sheetExit = Duration(milliseconds: 220);

  /// Cierre del reproductor sin arrastre (reverseTransitionDuration).
  static const Duration playerClose = Duration(milliseconds: 300);

  /// Descripciones de spring para el vidrio vendoreado (Mornye
  /// `MornyeMotion.fastSpring` / `carrySpring` / `glassPressSpring` en
  /// `app_motion.dart`): la píldora de selección y el press de vidrio
  /// las usan directamente en `SpringSimulation`.
  ///
  /// La conversión duración+rebote → rigidez/amortiguación es la del
  /// scaffold (`MornyeSpring.description`), no
  /// `SpringDescription.withDurationAndBounce` de Mornye.
  static SpringDescription get fastSpring => MornyeSprings.fast.description;
  static SpringDescription get standardSpring =>
      MornyeSprings.standard.description;
  static SpringDescription get slowSpring => MornyeSprings.slow.description;
  static SpringDescription get snappySpring => MornyeSprings.snappy.description;
  static SpringDescription get carrySpring => MornyeSprings.carry.description;
  static SpringDescription get landingSpring =>
      MornyeSprings.landing.description;
  static SpringDescription get glassPressSpring =>
      MornyeSprings.glassPress.description;
  static SpringDescription get glassMorphSpring =>
      MornyeSprings.glassMorph.description;

  /// Motion de panel del reproductor Mornye
  /// (`mornyePlayerPanelMotion` en `mornye_player_background.dart`):
  /// standard spring 350 ms / 0. Mueve el cambio de página del
  /// reproductor (portada ↔ letra ↔ cola), el morph del header y el
  /// fondo. La duración es el tiempo de asentamiento del spring.
  static ({Duration duration, Curve curve}) get panelMotion =>
      (duration: standardCurve.duration, curve: standardCurve);

  /// Curvas spring construidas UNA sola vez (1.0.6+58, fluidez):
  /// `SpringCurve.of` corre la simulación de asentamiento paso a
  /// paso (miles de iteraciones); crearla en cada apertura de hoja
  /// o en cada tick de una transición (reproductor, secciones de
  /// Inicio) robaba frames justo al animar. Mornye cachea sus
  /// specs igual (`app_motion.dart`: specs `static final`).
  static final SpringCurve fastCurve = SpringCurve.of(
    MornyeSprings.fast.description,
  );
  static final SpringCurve standardCurve = SpringCurve.of(
    MornyeSprings.standard.description,
  );
  static final SpringCurve slowCurve = SpringCurve.of(
    MornyeSprings.slow.description,
  );
  static final SpringCurve glassMorphCurve = SpringCurve.of(
    MornyeSprings.glassMorph.description,
  );
}

/// Ticks que no cuentan el tiempo de los primeros frames pesados
/// de una transición (concepto de Mornye `SteadyStartTicks`,
/// `app_motion.dart`, código propio): el primer frame de una ruta
/// nueva es el más caro (build + layout + primer raster del
/// vidrio); sin esto el siguiente frame ya muestra la animación
/// avanzada y se pierde el arranque. Un frame tardío entre los
/// primeros cuenta como un solo frame: la transición arranca
/// tarde pero se reproduce entera, a la tasa del panel
/// (90/120/144 Hz, sin tope).
class SteadyStartTicks implements TickerProvider {
  const SteadyStartTicks(this.vsync);

  final TickerProvider vsync;

  /// Solo estos primeros frames pueden venir tarde; si siguen
  /// lentos después, ese es el ritmo del equipo.
  static const int _firstFrames = 3;

  /// Un frame es tardío si trae más de estos frames de golpe.
  static const double _lateFactor = 2.5;

  static Duration get _frameDuration {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    final rate = views.isEmpty ? 0.0 : views.first.display.refreshRate;
    return Duration(microseconds: (1e6 / (rate > 0 ? rate : 60)).round());
  }

  @override
  Ticker createTicker(TickerCallback onTick) {
    var last = Duration.zero;
    var leftOut = Duration.zero;
    var frames = 0;
    return vsync.createTicker((elapsed) {
      if (elapsed < last) {
        // La animación volvió a empezar: cuenta desde cero.
        last = Duration.zero;
        leftOut = Duration.zero;
        frames = 0;
      }
      final step = elapsed - last;
      last = elapsed;
      if (step > Duration.zero) frames++;
      final frame = _frameDuration;
      if (frames <= _firstFrames && step > frame * _lateFactor) {
        leftOut += step - frame;
      }
      onTick(elapsed - leftOut);
    });
  }
}

/// Ruta de página cuyo controlador corre sobre [SteadyStartTicks]:
/// menús y subpáginas no pierden el arranque de su animación en
/// el frame pesado de construirlas.
class SteadyPageRoute<T> extends PageRouteBuilder<T> {
  SteadyPageRoute({
    required super.pageBuilder,
    super.transitionsBuilder,
    super.transitionDuration,
    super.reverseTransitionDuration,
    super.opaque,
    super.barrierDismissible,
    super.barrierColor,
    super.barrierLabel,
    super.maintainState,
    super.fullscreenDialog,
    super.settings,
  });

  @override
  AnimationController createAnimationController() => AnimationController(
    duration: transitionDuration,
    reverseDuration: reverseTransitionDuration,
    debugLabel: debugLabel,
    vsync: SteadyStartTicks(navigator!),
  );
}

/// Una [Curve] que sigue un spring liberado desde el reposo en 0 hacia 1.
///
/// [duration] es el tiempo de asentamiento del spring, así que las
/// animaciones implícitas que usan esta curva terminan exactamente cuando
/// termina el movimiento físico. Copia mínima de `SpringCurve` de Mornye
/// (`theme/app_motion.dart`); sin `MotionPace` (aquí no hay ajuste de
/// velocidad de animación en Ajustes).
class SpringCurve extends Curve {
  SpringCurve.of(SpringDescription spring)
    : _simulation = SpringSimulation(spring, 0, 1, 0),
      duration = _settleTime(SpringSimulation(spring, 0, 1, 0));

  final SpringSimulation _simulation;
  final Duration duration;

  static Duration _settleTime(SpringSimulation simulation) {
    const step = 1 / 1000;
    var settledSince = 0.0;
    for (var t = 0.0; t < 2; t += step) {
      final settled =
          (simulation.x(t) - 1).abs() < 0.002 && simulation.dx(t).abs() < 0.02;
      if (!settled) {
        settledSince = t + step;
      } else if (t - settledSince >= 0.05) {
        break;
      }
    }
    return Duration(microseconds: (settledSince * 1e6).round());
  }

  @override
  double transformInternal(double t) =>
      _simulation.x(t * duration.inMicroseconds / 1e6);
}

/// Transición de deslizamiento con la curva creada UNA vez
/// (1.0.8+92 fluidez).
///
/// `transitionsBuilder` de una ruta corre en cada tick de la
/// animación (el `_ModalScope` lo envuelve en un ListenableBuilder):
/// crear ahí un `CurvedAnimation` nuevo por tick registraba un
/// status listener nuevo en el controlador cada frame, sin dispose,
/// en reproductor, detalle, Biblioteca, Ajustes y Ver todo. Este
/// widget crea el suyo en `initState`, lo dispone y por tick solo
/// compone el `SlideTransition`.
class MornyeSlideTransition extends StatefulWidget {
  const MornyeSlideTransition({
    super.key,
    required this.animation,
    required this.begin,
    required this.child,
    this.curve,
    this.reverseCurve,
  });

  final Animation<double> animation;
  final Offset begin;
  final Widget child;
  final Curve? curve;
  final Curve? reverseCurve;

  @override
  State<MornyeSlideTransition> createState() => _MornyeSlideTransitionState();
}

class _MornyeSlideTransitionState extends State<MornyeSlideTransition> {
  late final CurvedAnimation _curved = CurvedAnimation(
    parent: widget.animation,
    curve: widget.curve ?? MornyeMotion.standardCurve,
    reverseCurve: widget.reverseCurve ?? MornyeMotion.fastCurve,
  );
  late final Animation<Offset> _position = Tween<Offset>(
    begin: widget.begin,
    end: Offset.zero,
  ).animate(_curved);

  @override
  void dispose() {
    _curved.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SlideTransition(position: _position, child: widget.child);
}
