import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassBackdropGroup;

import '../core/l10n/app_strings.dart';
import '../core/providers/providers.dart';
import '../core/providers/runtime_profile_provider.dart';
import '../core/theme/mornye_motion.dart';
import '../core/theme/mornye_theme.dart';
import '../core/theme/mornye_tokens.dart';
import '../features/player/mini_player.dart';
import 'mornye_chrome.dart';
import 'mornye_glass_press.dart';
import 'mornye_selection_pill.dart';

/// Controlador del scroll de la barra (Mornye `MornyeChromeController`).
///
/// Solo scroll vertical; la distancia se resetea al iniciar/terminar el
/// scroll. Se expande cuando el scroll está en `≤ minScrollExtent + 12`
/// o tras 28 px hacia arriba; colapsa a ≥ 28 px hacia abajo. Ignora el
/// scroll fuera de rango o sin arrastre del usuario.
class MornyeChrome {
  MornyeChrome(this.onCollapsedChanged);

  final ValueChanged<bool> onCollapsedChanged;

  bool _collapsed = false;
  double _down = 0;
  double _up = 0;

  /// 1.0.8+92 fluidez: tras voltear (colapsar/expandir) se ignora
  /// el volteo inverso por scroll durante 350 ms. Sin esto, ir y
  /// venir con scrolls cortos en Inicio/Biblioteca/Buscar
  /// redisparaba el morph completo en cadena, cada uno con sus
  /// rebuilds de vidrio en pleno scroll: el lag que se sentía al
  /// dividirse secciones y reproductor. Llegar arriba y expandir a
  /// mano siguen siendo inmediatos.
  // Sin arrancar: el primer volteo tras crear el cromo no debe
  // caer en cooldown (solo los volteos siguientes).
  final Stopwatch _sinceFlip = Stopwatch();
  static const int _flipCooldownMs = 350;

  bool get _coolingDown =>
      _sinceFlip.isRunning && _sinceFlip.elapsedMilliseconds < _flipCooldownMs;

  bool get collapsed => _collapsed;

  /// Expande a mano (picar la bolita de la sección actual en
  /// compacto): el menú completo vuelve sin cambiar de sección, y
  /// al deslizar hacia abajo se hace chiquita otra vez como siempre
  /// (los acumuladores arrancan de cero).
  void expand() {
    _down = 0;
    _up = 0;
    _sinceFlip
      ..reset()
      ..start();
    _set(false);
  }

  void _set(bool value) {
    if (_collapsed == value) return;
    _collapsed = value;
    onCollapsedChanged(value);
  }

  bool handleScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    if (notification is ScrollStartNotification) {
      _down = 0;
      _up = 0;
      return false;
    }
    if (notification is ScrollUpdateNotification) {
      if (metrics.pixels <= metrics.minScrollExtent + 12) {
        if (_collapsed) {
          _sinceFlip
            ..reset()
            ..start();
        }
        _set(false);
        _down = 0;
        _up = 0;
        return false;
      }
      // Solo arrastre del usuario y dentro del rango.
      if (notification.dragDetails == null) return false;
      if (metrics.pixels >= metrics.maxScrollExtent) return false;
      final delta = notification.scrollDelta ?? 0;
      if (delta > 0) {
        _down += delta;
        _up = 0;
        if (_down >= MornyeBarSizes.foldThresholdDp && !_coolingDown) {
          _sinceFlip
            ..reset()
            ..start();
          _set(true);
        }
      } else if (delta < 0) {
        _up += -delta;
        _down = 0;
        if (_up >= MornyeBarSizes.foldThresholdDp && !_coolingDown) {
          _sinceFlip
            ..reset()
            ..start();
          _set(false);
        }
      }
    }
    return false;
  }
}

/// Fases del morph de la barra (pedido 2026-12-17): primero se
/// convierten/viajan los iconos y después se estira/desestira la
/// base de vidrio. En reversa igual: el progreso se mide hacia el
/// destino, así los iconos vuelven primero y la base se abre después.
/// Devuelve compacidad de iconos y de base (0 expandido, 1 compacto).
double _smootherStep(double t) {
  final x = t.clamp(0.0, 1.0);
  return x * x * x * (x * (x * 6 - 15) + 10);
}

@visibleForTesting
({double icon, double base}) mornyeBarMorphPhases(
  double amount,
  double target,
) {
  final a = amount.clamp(0.0, 1.0);
  if (target >= 0.5) {
    return (
      icon: _smootherStep((a / 0.36).clamp(0.0, 1.0)),
      base: _smootherStep(((a - 0.36) / 0.64).clamp(0.0, 1.0)),
    );
  }
  final progress = 1 - a;
  return (
    icon: 1 - _smootherStep((progress / 0.36).clamp(0.0, 1.0)),
    base: 1 - _smootherStep(((progress - 0.36) / 0.64).clamp(0.0, 1.0)),
  );
}

/// El primer plano de pestañas se desvanece durante la fase de
/// iconos, antes de que la base empiece a estrecharse.
class _TabOpacity extends Animatable<double> {
  const _TabOpacity(this.target);

  final double Function() target;

  @override
  double transform(double t) => 1 - mornyeBarMorphPhases(t, target()).icon;
}

/// Barra inferior de Mornye (`mornye_bottom_bar.dart`, head 70418916).
///
/// Estructura real, no una aproximación:
///
/// * Un solo `GlassBackdropGroup` envuelve toda la barra: las lentes de
///   la pastilla, la barra y los círculos comparten un lote de fondo.
///   La columna (pestañas + reproductor) va en un `BackdropGroup` con
///   su propia clave, como en Mornye.
/// * La barra de pestañas es vidrio de 64 (5 pad + 54 ítem + 5) SIN el
///   pad exterior de 8+8 de MornyeTabBar (decisión del usuario, fase
///   3.3: 80 se veía exagerada; Mornye real mide 80). Encima va la
///   pastilla del reproductor de 48 con un hueco de 8: total normal
///   120. Compacto: 52.
/// * Al plegar, el vidrio de la barra SE ESTRECHA (ancho y alto) hasta
///   convertirse en el círculo izquierdo de 52, y los iconos de casa y
///   lupa VIAJAN desde su pestaña hasta su círculo con la caída de gota
///   de Mornye (crece como `pow(t, 0.6)`, se estira con la velocidad).
///   El círculo izquierdo toma el vidrio de la barra al llegar a 1;
///   el derecho lleva su propia superficie desde que empieza el pliegue.
/// * **Un solo `MiniPlayer` cacheado sobrevive la transición**: la misma
///   instancia (misma key) se reposiciona y cambia a compacta; el Hero
///   de la portada y los gestos no se pierden. La fila del reproductor
///   solo existe si hay rola (`hasPlayer`); sin rola la barra son solo
///   las pestañas, como en Mornye.
/// * Pestaña activa en ROJO iOS (`MornyeRed.redDark/Light`, los
///   valores de `mornye_theme.dart:88-91`): el video muestra la
///   etiqueta y el icono activos en rojo, no en el primary blanco/negro
///   de la paleta Pocoyi.
/// * El pliegue se anima con `glassMorph` (480 ms / 0.22). El layout se
///   detiene en los extremos; solo las cápsulas toman el overshoot del
///   spring.
class MornyeBottomBar extends ConsumerStatefulWidget {
  const MornyeBottomBar({
    super.key,
    required this.collapsed,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    required this.onHome,
    required this.onSearch,
    required this.glassEnabled,
    this.onExpand,
  });

  final bool collapsed;
  final List<({String label, IconData icon, IconData activeIcon})> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback onHome;
  final VoidCallback onSearch;
  final bool glassEnabled;

  /// Picar la bolita de la sección ACTUAL en compacto: expandir el
  /// menú completo sin cambiar de sección.
  final VoidCallback? onExpand;

  @override
  ConsumerState<MornyeBottomBar> createState() => _MornyeBottomBarState();
}

class _MornyeBottomBarState extends ConsumerState<MornyeBottomBar>
    with SingleTickerProviderStateMixin {
  /// Pasa de 0 y 1 por el overshoot sutil del spring de morph.
  late final AnimationController _controller = AnimationController.unbounded(
    vsync: this,
    value: widget.collapsed ? 1 : 0,
  );
  late double _target = widget.collapsed ? 1 : 0;
  late final _tabOpacity = _controller.drive(_TabOpacity(() => _target));
  static const double _compactSize = MornyeBarSizes.compactCircle;
  // Las cápsulas laterales se mueven entre lotes de fondo; sus lentes
  // se mantienen montadas con estas claves.
  final _leadingSurfaceKey = GlobalKey();
  final _searchSurfaceKey = GlobalKey();
  final _frostedBackdropKey = BackdropKey();
  Widget? _player;
  bool? _playerCompact;

  /// 1.0.8+92 fluidez: subárbol del morph memoizado por amount.
  /// Tras el snap (amount = 1, ~300 ms) el spring sigue corriendo
  /// ~400 ms más solo para el wobble de las cápsulas; sin esto el
  /// AnimatedBuilder reconstruía TODO el árbol (vidrios incluidos)
  /// cada tick con la geometría ya idéntica. El wobble vive ahora
  /// en su propio AnimatedBuilder dentro de cada cápsula. La caché
  /// se limpia en cada build() (cambios de pestaña/descargas/
  /// vidrio), nunca entre ticks.
  Widget? _cachedMorphTree;
  double? _cachedMorphAmount;
  double? _cachedMorphTarget;
  bool? _cachedMorphHasPlayer;
  Widget? _cachedTabStack;
  double? _cachedTabBase;
  String? _cachedLabelText;
  TextStyle? _cachedLabelStyle;
  TextDirection? _cachedLabelDirection;
  TextScaler? _cachedLabelScaler;
  double _cachedLabelHeight = 0;

  double _measureLabelHeight(
    String text,
    TextStyle style,
    TextDirection direction,
    TextScaler scaler,
  ) {
    if (_cachedLabelText == text &&
        _cachedLabelStyle == style &&
        _cachedLabelDirection == direction &&
        _cachedLabelScaler == scaler) {
      return _cachedLabelHeight;
    }
    final labelPainter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final height = labelPainter.height;
    labelPainter.dispose();
    _cachedLabelText = text;
    _cachedLabelStyle = style;
    _cachedLabelDirection = direction;
    _cachedLabelScaler = scaler;
    _cachedLabelHeight = height;
    return height;
  }

  void _updateCollapse() {
    final target = widget.collapsed ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _target = target;
      _controller.value = target;
      return;
    }
    if (target == _target) return;
    _target = target;
    _controller.animateWith(
      MornyeMotion.spring(
        spring: MornyeSprings.glassMorph,
        from: _controller.value,
        to: target,
        velocity: _controller.velocity,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateCollapse();
  }

  @override
  void didUpdateWidget(MornyeBottomBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.collapsed != widget.collapsed) _updateCollapse();
  }

  @override
  void reassemble() {
    super.reassemble();
    _player = null;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final collapsed = widget.collapsed;
    final destinations = widget.destinations;
    final selectedIndex = widget.selectedIndex;
    final onSelected = widget.onSelected;
    final onHome = widget.onHome;
    final onSearch = widget.onSearch;
    final blurEnabled = widget.glassEnabled;
    // Solo el pliegue cambia la pastilla; un cambio de pestaña la deja
    // como está. La fila solo existe si hay rola sonando.
    final hasPlayer = ref.watch(
      playerStateProvider.select((state) => state.hasTrack),
    );
    final liquidGlass = ref.watch(mornyeLiquidGlassProvider);
    final glassLevel = ref.watch(mornyeGlassLevelProvider);
    _cachedMorphTree = null;
    _cachedTabStack = null;
    // Insignia de Biblioteca (5.5): solo el CONTEO de descargas
    // activas, con select: los ticks de progreso no reconstruyen
    // la barra, solo cambia cuando entra/sale una descarga activa.
    final activeDownloads = ref.watch(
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
    final contrastBlocked = ref.watch(
      mornyeGlassContrastBlockedProvider(MediaQuery.highContrastOf(context)),
    );
    final glassTabs = MornyeTabBar.usesLiquidGlass(
      context,
      blurEnabled: blurEnabled,
      liquidGlass: liquidGlass,
      contrastBlocked: contrastBlocked,
    );
    // Estos contenidos no dependen del progreso de la animación. Se
    // conservan sus instancias para que el pliegue solo actualice
    // geometría y opacidad del primer plano.
    Widget sideSurface(Key key) => RepaintBoundary(
      key: key,
      child: MornyeGlass.navigation(
        blurEnabled: blurEnabled,
        tintOpacity: MornyeTheme.navigationOpacity(context),
        radius: 27,
        child: const SizedBox.expand(),
      ),
    );
    final leadingSurface = sideSurface(_leadingSurfaceKey);
    final searchSurface = sideSurface(_searchSurfaceKey);
    final searchSelected = selectedIndex == destinations.length - 1;
    final leadingIndex = searchSelected ? 0 : selectedIndex;
    final leadingSelected = leadingIndex == selectedIndex;
    final scheme = Theme.of(context).colorScheme;
    final accent = MornyeRed.redOf(context);
    final inactiveIconColor = scheme.onSurface;
    // 1.0.8+92: el MiniPlayer cambia a compacto a mitad del morph
    // (baseAmount > 0.5, dentro del builder), no en el frame en
    // que el scroll dispara la división: ese frame ya viene
    // cargado con el scroll y recrear la fila ahí era un hitch.
    // Insignia rosa con el número (captura 5.5), sobre el icono de
    // Biblioteca. Sin descargas activas no existe.
    Widget libraryBadge({required double top, required double end}) {
      if (activeDownloads <= 0) return const SizedBox.shrink();
      return Positioned(
        top: top,
        right: end,
        child: Semantics(
          label: context.s.activeDownloadsSemantics(activeDownloads),
          child: Container(
            constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
            padding: const EdgeInsets.symmetric(horizontal: 5),
            decoration: const BoxDecoration(
              color: PocoyiDesign.badgeBackground,
              borderRadius: BorderRadius.all(Radius.circular(9)),
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                '$activeDownloads',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: PocoyiDesign.badgeForeground,
                  height: 1,
                ),
              ),
            ),
          ),
        ),
      );
    }

    // La pastilla de pestañas, con y sin los iconos que viajan: en
    // reposo la barra pinta su propio icono activo; al plegar, los
    // iconos los llevan los overlays móviles, en las mismas coordenadas.
    Widget tabs({required bool hideMovingIcons}) {
      final hidden = hideMovingIcons
          ? {leadingIndex, destinations.length - 1}
          : const <int>{};
      return TickerMode(
        enabled: !collapsed,
        child: RepaintBoundary(
          child: FadeTransition(
            opacity: _tabOpacity,
            child: MornyeSelectionPill(
              contrastBlocked: contrastBlocked,
              // Pozo oscuro en el que descansa la pastilla deslizante
              // (MornyeTabBar): negro 0.42 en oscuro.
              restingFill: scheme.brightness == Brightness.dark
                  ? Colors.black.withValues(alpha: 0.42)
                  : null,
              // 5.7: la lente de Mornye también en FROST (A07). Antes
              // solo FULL (liquidGlass) y en el A07 la pastilla quedaba
              // pintada. Valores de la lente: los exactos de Mornye en
              // mornye_selection_pill.dart / mornye_liquid_backdrop.dart.
              liquidInteraction:
                  blurEnabled && MornyeTheme.glassClarityOf(context) > 0.2,
              labels: <String>[for (final dest in destinations) dest.label],
              selectedIndex: selectedIndex,
              onChanged: onSelected,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              itemBuilder: (context, index, selected) {
                final dest = destinations[index];
                final color = selected ? accent : scheme.onSurface;
                return ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: MornyeBarSizes.minItemHeight,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Stack(
                        clipBehavior: Clip.none,
                        children: <Widget>[
                          Visibility(
                            visible: !hidden.contains(index),
                            maintainSize: true,
                            maintainAnimation: true,
                            maintainState: true,
                            child: Icon(
                              selected ? dest.activeIcon : dest.icon,
                              size: MornyeBarSizes.iconSize,
                              color: color,
                            ),
                          ),
                          // La insignia queda en la pastilla aunque el
                          // icono viaje (1.0.8+92: siempre foldingTabs,
                          // sin swap que reconstruya los ítems); si
                          // Biblioteca es el círculo izquierdo, su
                          // insignia también viaja y esta se desvanece
                          // con el primer plano.
                          if (index == 1) libraryBadge(top: -7, end: -11),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        dest.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontSize: glassTabs ? MornyeBarSizes.labelSize : null,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    // 1.0.8+92: SIEMPRE la variante con iconos viajeros. Antes se
    // construían ambas y al cruzar iconAmount == 0 se intercambiaban:
    // el itemBuilder nuevo invalidaba los ítems de la píldora
    // (_items = null) y la fila entera se reconstruía en el primer
    // frame de colapsar y en el último de expandir. En reposo los
    // iconos viajeros quedan exactamente sobre su pestaña (mismo
    // glifo y color), sin tocar (IgnorePointer) y fuera de
    // semántica: visual idéntico, cero swap.
    final foldingTabs = tabs(hideMovingIcons: true);
    // Los botones compactos se mantienen durante el pliegue; solo su
    // lugar, tamaño y vidrio siguen la animación, así cada frame
    // conserva el botón ya hecho.
    final compactButtons = <(bool, bool), Widget>{};
    Widget compactButton({required bool leading, required bool shown}) {
      final index = leading ? leadingIndex : destinations.length - 1;
      final dest = destinations[index];
      return Material(
        color: Colors.transparent,
        child: IconButton(
          key: ValueKey(
            leading ? 'mornye-compact-leading' : 'mornye-compact-search',
          ),
          tooltip: leading
              ? destinations[leadingIndex].label
              : destinations.last.label,
          iconSize: MornyeBarSizes.iconSize,
          constraints: const BoxConstraints.tightFor(
            width: _compactSize,
            height: _compactSize,
          ),
          color: index == selectedIndex ? accent : inactiveIconColor,
          icon: Visibility(
            visible: shown,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Icon(
                  leading
                      ? (leadingSelected ? dest.activeIcon : dest.icon)
                      : CupertinoIcons.search,
                ),
                // Compacto: la insignia viaja con el círculo de
                // Biblioteca cuando es el botón izquierdo.
                if (leading && index == 1) libraryBadge(top: -7, end: -11),
              ],
            ),
          ),
          onPressed: () {
            // La bolita de la sección actual ya se ve seleccionada
            // (Biblioteca en Biblioteca, Inicio en Inicio, Buscar a
            // la derecha en Buscar): picarla expande el menú
            // completo. La otra bolita navega como siempre (en
            // Buscar, la izquierda es Inicio).
            if (index == selectedIndex && widget.onExpand != null) {
              widget.onExpand!();
            } else if (leading) {
              if (leadingIndex == 0) {
                onHome();
              } else {
                onSelected(leadingIndex);
              }
            } else {
              onSearch();
            }
          },
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // La altura real de la etiqueta, con escalado de accesibilidad.
        final labelStyle = Theme.of(context).textTheme.labelSmall!.copyWith(
          fontSize: glassTabs ? MornyeBarSizes.labelSize : null,
          fontWeight: FontWeight.w600,
        );
        final labelHeight = _measureLabelHeight(
          destinations.first.label,
          labelStyle,
          Directionality.of(context),
          MediaQuery.textScalerOf(context),
        );
        // Centro del icono de pestaña medido desde abajo de la barra:
        // mitad de la píldora (64) + mitad de etiqueta y hueco.
        final fullIconBottom =
            math.max(MornyeBarSizes.tabBarHeight, 39 + labelHeight) / 2 +
            (labelHeight + 2) / 2;
        const tabInset = 6.0;
        double fullIconStart(int index) =>
            tabInset +
            (constraints.maxWidth - tabInset * 2) /
                destinations.length *
                (index + 0.5);
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final fold = _controller.value;
            // El layout se detiene en los extremos; solo las cápsulas
            // toman el overshoot. El snap evita que el rebote reabra la
            // barra al llegar a 1.
            final clamped = fold.clamp(0.0, 1.0);
            final amount = clamped > 0.995
                ? 1.0
                : clamped < 0.005
                ? 0.0
                : clamped;
            // 1.0.8+92: amount idéntico = árbol idéntico. Tras el
            // snap el spring sigue ~400 ms para el wobble; devolver
            // la misma instancia evita reconstruir vidrios y filas
            // cada tick (el wobble anima en su propio builder).
            if (_cachedMorphTree != null &&
                _cachedMorphAmount == amount &&
                _cachedMorphTarget == _target &&
                _cachedMorphHasPlayer == hasPlayer) {
              return _cachedMorphTree!;
            }
            final phases = mornyeBarMorphPhases(amount, _target);
            final iconAmount = phases.icon;
            final baseAmount = phases.base;

            // MiniPlayer compacto a mitad del morph, no en el
            // frame del disparo (ver build()).
            final wantCompact = baseAmount > 0.5;
            if (_player == null || _playerCompact != wantCompact) {
              _playerCompact = wantCompact;
              _player = RepaintBoundary(
                child: MiniPlayer(
                  key: const ValueKey<String>('mornye-mini-player'),
                  compact: wantCompact,
                  bare: false,
                ),
              );
            }
            final player = _player!;

            Widget movingIcon({
              required bool leading,
              required Widget surface,
            }) {
              final index = leading ? leadingIndex : destinations.length - 1;
              final origin = fullIconStart(index);
              final offset =
                  ((leading ? origin : constraints.maxWidth - origin) - 27) *
                  (1 - iconAmount);
              const size = _compactSize;
              const shown = true;
              // 1.0.8+92: el icono viaja por Transform.translate
              // desde su destino final (paint), no animando
              // start/end/bottom del Positioned (layout del Stack
              // cada frame). El wobble de gota (overshoot +
              // estiramiento por velocidad) corre en su propio
              // AnimatedBuilder con la superficie cacheada: sigue
              // vivo tras el snap sin reconstruir la barra.
              return PositionedDirectional(
                start: leading ? 0 : null,
                end: leading ? null : 0,
                bottom: 0,
                width: size,
                height: size,
                child: Transform.translate(
                  offset: Offset(
                    leading ? offset : -offset,
                    -(fullIconBottom - 27) * (1 - iconAmount),
                  ),
                  child: IgnorePointer(
                    ignoring: iconAmount < 0.5,
                    child: ExcludeSemantics(
                      excluding: iconAmount < 0.5,
                      child: MornyeGlassPress(
                        radius: size / 2,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Positioned.fill(
                              child: Offstage(
                                // El vidrio de la barra se convierte en el
                                // círculo izquierdo y cede solo cuando ya
                                // lo es; el derecho lleva su superficie
                                // desde que empieza el pliegue.
                                offstage: leading
                                    ? baseAmount < 1
                                    : baseAmount == 0,
                                child: AnimatedBuilder(
                                  animation: _controller,
                                  child: surface,
                                  builder: (context, child) {
                                    final f = _controller.value;
                                    final c = f.clamp(0.0, 1.0);
                                    final a = c > 0.995
                                        ? 1.0
                                        : c < 0.005
                                        ? 0.0
                                        : c;
                                    final base = mornyeBarMorphPhases(
                                      a,
                                      _target,
                                    ).base;
                                    final grown =
                                        math.pow(base, 0.6) *
                                        (1 + (f - c).abs() * 2);
                                    final stretch =
                                        (_controller.velocity.abs() * 0.045)
                                            .clamp(0.0, 0.28);
                                    return Transform(
                                      alignment: Alignment.center,
                                      transform: Matrix4.diagonal3Values(
                                        grown * (1 + stretch),
                                        grown * (1 - stretch * 0.6),
                                        1,
                                      ),
                                      transformHitTests: false,
                                      // 1.0.8+92: wrapper de backdrop
                                      // CONSTANTE por nivel de vidrio,
                                      // no por fase. Antes la cápsula
                                      // iba en su propio grupo durante
                                      // el morph y cambiaba de tipo de
                                      // wrapper justo al aterrizar
                                      // (baseAmount == 1): pase de
                                      // backdrop separado + registro
                                      // rehecho en el frame final. En
                                      // frost se une al lote compartido
                                      // de la columna; en liquid hereda
                                      // el grupo externo de la barra.
                                      child:
                                          glassLevel == MornyeGlassLevel.liquid
                                          ? child
                                          : BackdropGroup(
                                              backdropKey: _frostedBackdropKey,
                                              child: child!,
                                            ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            compactButtons[(leading, shown)] ??= compactButton(
                              leading: leading,
                              shown: shown,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }

            // La barra de pestañas con su vidrio: el vidrio se estrecha
            // (ancho y alto) hasta el círculo izquierdo mientras el
            // primer plano se desvanece. El vidrio abraza la píldora sin
            // pad exterior: 64 de alto, radio 32 → 26.
            // 1.0.8+92: cacheado por baseAmount — durante la fase de
            // iconos (base = 0) y tras el snap (base = 1) la
            // geometría no cambia y no se reconstruye el vidrio.
            Widget tabStack() {
              if (_cachedTabStack != null && _cachedTabBase == baseAmount) {
                return _cachedTabStack!;
              }
              final built = Stack(
                children: [
                  Align(
                    alignment: AlignmentDirectional.bottomStart,
                    child: SizedBox(
                      width: lerpDouble(
                        constraints.maxWidth,
                        _compactSize,
                        baseAmount,
                      ),
                      height: lerpDouble(
                        MornyeBarSizes.tabBarHeight,
                        _compactSize,
                        baseAmount,
                      ),
                      child: MornyeGlass.navigation(
                        blurEnabled: blurEnabled,
                        tintOpacity: MornyeTheme.navigationOpacity(context),
                        radius: lerpDouble(33, 27, baseAmount)!,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                  foldingTabs,
                ],
              );
              _cachedTabStack = built;
              _cachedTabBase = baseAmount;
              return built;
            }

            // Mantener estable el grupo de blur de la pastilla y las
            // pestañas durante el pliegue. Las cápsulas laterales se
            // unen cuando ya están fuera del reproductor.
            final tree = GlassBackdropGroup(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  BackdropGroup(
                    backdropKey: _frostedBackdropKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      // De arriba a abajo, pero pintado al revés: el
                      // reproductor queda delante de la barra que se
                      // encoge.
                      verticalDirection: VerticalDirection.up,
                      children: [
                        Offstage(
                          // Conserva el estado de las pestañas, pero
                          // suelta sus capas de fondo solo tras el
                          // último frame visible del pliegue.
                          offstage: baseAmount == 1,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            heightFactor: 1 - baseAmount,
                            child: IgnorePointer(
                              ignoring: baseAmount > 0.5,
                              child: ExcludeSemantics(
                                excluding: baseAmount > 0.5,
                                child: tabStack(),
                              ),
                            ),
                          ),
                        ),
                        if (hasPlayer || baseAmount > 0)
                          Align(
                            alignment: Alignment.bottomCenter,
                            // Sin rola, meter la fila a altura completa
                            // haría saltar la barra en el primer frame
                            // de la animación.
                            heightFactor: hasPlayer ? 1 : baseAmount,
                            child: Padding(
                              // El hueco de 8 entre pastilla y barra se
                              // cierra al plegar; en compacto la fila va
                              // pegada abajo (el margen de 8 lo pone el
                              // shell).
                              padding: EdgeInsets.only(
                                bottom:
                                    MornyeBarSizes.playerGap * (1 - baseAmount),
                              ),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 62 * baseAmount,
                                    height: hasPlayer
                                        ? MornyeBarSizes.playerRowHeight +
                                              2 * baseAmount
                                        : MornyeBarSizes.compactCircle,
                                  ),
                                  Expanded(child: player),
                                  SizedBox(
                                    width: 62 * baseAmount,
                                    height: hasPlayer
                                        ? MornyeBarSizes.playerRowHeight +
                                              2 * baseAmount
                                        : MornyeBarSizes.compactCircle,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  movingIcon(leading: true, surface: leadingSurface),
                  movingIcon(leading: false, surface: searchSurface),
                ],
              ),
            );
            _cachedMorphTree = tree;
            _cachedMorphAmount = amount;
            _cachedMorphTarget = _target;
            _cachedMorphHasPlayer = hasPlayer;
            return tree;
          },
        );
      },
    );
  }
}
