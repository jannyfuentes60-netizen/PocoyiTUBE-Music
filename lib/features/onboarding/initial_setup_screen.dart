import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../core/settings/app_settings.dart';
import '../../widgets/material_color_picker.dart';
import '../../widgets/material_shapes.dart';
import '../../widgets/pocoyi_icon.dart';
import '../settings/settings_controls.dart';
import '../settings/settings_layout.dart';

/// Configuración inicial de una sola vez (5.4).
///
/// Aparece al instalar por primera vez y, para quien actualiza sin
/// la bandera, una sola vez al actualizar. Pasos: bienvenida +
/// idioma, permiso de multimedia, permiso de notificaciones y
/// descargas (carpeta + formato/calidad por defecto) y bienvenida
/// final vacilona. Ningún paso bloquea: se puede continuar sin dar
/// un permiso y sin elegir carpeta. Al terminar se guarda la
/// bandera y no vuelve; todo queda editable en Ajustes.
///
/// Presentación premium Material 3 Expressive (+139), rediseño
/// completo frente al +137: escenario en degradado súper llamativo
/// por paso con rueda dentada gigante girando y número fantasma,
/// idioma en carrusel 3D con dial que gira y saludo que cambia al
/// deslizar, configuración en tickets con talón, perforación y
/// código de barras que entran inclinados y se enderezan, diseño
/// en tarjetas-forma lado a lado, progreso ondulado con cabezal en
/// un muelle inferior y transiciones direccionales con resorte.
/// Solo cambia la presentación: pasos, textos y lógica son los
/// mismos de siempre.
class InitialSetupScreen extends ConsumerStatefulWidget {
  const InitialSetupScreen({super.key});

  @override
  ConsumerState<InitialSetupScreen> createState() => _InitialSetupScreenState();
}

class _InitialSetupScreenState extends ConsumerState<InitialSetupScreen> {
  static const _totalSteps = 6;
  int _step = 0;

  /// Sentido del último cambio de paso, para que la transición
  /// entre por el lado correcto al avanzar y al regresar.
  int _direction = 1;
  bool _finishing = false;
  bool _designPreselected = false;

  Future<void> _useDefaults() async {
    if (_finishing) return;
    setState(() => _finishing = true);
    await ref.read(appLanguageProvider.notifier).set(AppLanguage.system);
    await ref.read(downloadDefaultsProvider.notifier).reset();
    try {
      await ref.read(downloadFolderProvider.notifier).useDefault();
    } catch (_) {
      // Ni volver a la predeterminada puede atrapar al usuario en
      // esta pantalla: sigue a la bienvenida y se ajusta en Ajustes.
    }
    if (!mounted) return;
    _preselectMaterial();
    setState(() {
      _finishing = false;
      _direction = 1;
      _step = _totalSteps - 2; // valores por defecto, pero el diseño se elige
    });
  }

  Future<void> _finish() async {
    if (_finishing) return;
    setState(() => _finishing = true);
    await ref.read(initialSetupCompletedProvider.notifier).complete();
  }

  void _preselectMaterial() {
    if (_designPreselected) return;
    _designPreselected = true;
    ref.read(designStyleProvider.notifier).set(DesignStyle.materialExpressive);
  }

  void _next() {
    if (_step == _totalSteps - 3) _preselectMaterial();
    if (_step >= _totalSteps - 1) {
      unawaited(_finish());
    } else {
      setState(() {
        _direction = 1;
        _step++;
      });
    }
  }

  void _back() {
    setState(() {
      _direction = -1;
      _step--;
    });
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final palette = _palettes[_step];
    // El degradado, el texto y el botón se funden de un paso al
    // siguiente en vez de cortar en seco.
    return TweenAnimationBuilder<_StepPalette>(
      tween: _PaletteTween(end: palette),
      duration: reduced ? Duration.zero : const Duration(milliseconds: 700),
      curve: Curves.easeInOutCubic,
      builder: (context, colors, _) {
        return Scaffold(
          backgroundColor: colors.backgroundA,
          body: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[colors.backgroundA, colors.backgroundB],
              ),
            ),
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: AnimatedSwitcher(
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 550),
                    switchInCurve: Curves.easeOutBack,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween<double>(
                          begin: 0.9,
                          end: 1,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: _StageDecor(
                      key: ValueKey<int>(_step),
                      palette: palette,
                      step: _step,
                    ),
                  ),
                ),
                SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          _topBar(context, colors),
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: reduced
                                  ? Duration.zero
                                  : const Duration(milliseconds: 280),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (child, animation) {
                                final slide = Tween<Offset>(
                                  begin: Offset(0.14 * _direction, 0.03),
                                  end: Offset.zero,
                                ).animate(animation);
                                return FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: slide,
                                    child: ScaleTransition(
                                      scale: Tween<double>(
                                        begin: 0.96,
                                        end: 1,
                                      ).animate(animation),
                                      child: child,
                                    ),
                                  ),
                                );
                              },
                              layoutBuilder: (current, previous) => Stack(
                                alignment: Alignment.topCenter,
                                children: <Widget>[
                                  // El paso saliente no recibe toques.
                                  for (final child in previous)
                                    IgnorePointer(child: child),
                                  ?current,
                                ],
                              ),
                              child: SingleChildScrollView(
                                key: ValueKey<int>(_step),
                                padding: const EdgeInsets.only(
                                  top: 6,
                                  bottom: 24,
                                ),
                                child: _stepContent(context, colors),
                              ),
                            ),
                          ),
                          _dock(context, colors),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _topBar(BuildContext context, _StepPalette colors) {
    final s = context.s;
    final en = s.languageCode == 'en';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Row(
        children: <Widget>[
          if (_step > 0)
            IconButton(
              tooltip: s.back,
              onPressed: _finishing ? null : _back,
              style: IconButton.styleFrom(
                backgroundColor: colors.foreground.withValues(alpha: 0.16),
                foregroundColor: colors.foreground,
              ),
              icon: const PocoyiIcon(CupertinoIcons.back),
            )
          else
            const SizedBox(width: 48, height: 48),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                for (var i = 0; i < _totalSteps; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutBack,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _step ? 30 : 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: i <= _step
                          ? colors.foreground
                          : colors.foreground.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
              ],
            ),
          ),
          if (_step < _totalSteps - 1)
            Tooltip(
              message: s.useDefaultsAndContinue,
              child: TextButton(
                onPressed: _finishing ? null : () => unawaited(_useDefaults()),
                style: TextButton.styleFrom(
                  backgroundColor: colors.foreground.withValues(alpha: 0.16),
                  foregroundColor: colors.foreground,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: Text(en ? 'Skip' : 'Omitir'),
              ),
            )
          else
            const SizedBox(width: 48, height: 48),
        ],
      ),
    );
  }

  /// Muelle inferior: paso, progreso ondulado y botón grande.
  Widget _dock(BuildContext context, _StepPalette colors) {
    final s = context.s;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
        decoration: BoxDecoration(
          color: colors.foreground.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(34),
          border: Border.all(color: colors.foreground.withValues(alpha: 0.2)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: colors.foreground,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    s.stepOf(_step + 1, _totalSteps),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: colors.backgroundA,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: MaterialWavyProgress(
                    value: (_step + 1) / _totalSteps,
                    color: colors.foreground,
                    trackColor: colors.foreground.withValues(alpha: 0.3),
                    height: 16,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _nextButton(context, colors),
          ],
        ),
      ),
    );
  }

  Widget _nextButton(BuildContext context, _StepPalette colors) {
    final s = context.s;
    final last = _step >= _totalSteps - 1;
    return FilledButton(
      onPressed: _finishing ? null : _next,
      style: FilledButton.styleFrom(
        backgroundColor: colors.buttonBackground,
        foregroundColor: colors.buttonForeground,
        disabledBackgroundColor: colors.buttonBackground.withValues(
          alpha: 0.55,
        ),
        disabledForegroundColor: colors.buttonForeground,
        minimumSize: const Size.fromHeight(62),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.2,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Flexible(
            child: Text(
              last ? s.enterApp : s.continueLabel,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: colors.buttonForeground,
              shape: BoxShape.circle,
            ),
            child: _finishing
                ? Padding(
                    padding: const EdgeInsets.all(9),
                    child: CircularProgressIndicator(
                      strokeWidth: 2.6,
                      color: colors.buttonBackground,
                    ),
                  )
                : Icon(
                    last
                        ? Icons.play_arrow_rounded
                        : Icons.arrow_forward_rounded,
                    size: 22,
                    color: colors.buttonBackground,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _stepContent(BuildContext context, _StepPalette colors) {
    final s = context.s;
    switch (_step) {
      case 0:
        return _LanguageCarouselStep(colors: colors);
      case 1:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _Hero(
              step: _step,
              icon: CupertinoIcons.music_note_list,
              title: s.mediaPermissionTitle,
              hint: s.mediaPermissionHint,
              colors: colors,
              badgeKind: MaterialShapeKind.cookie,
            ),
            const SizedBox(height: 24),
            _Entrance(
              delay: const Duration(milliseconds: 180),
              tilt: -0.022,
              child: _Ticket(
                colors: colors,
                stubIcon: CupertinoIcons.music_note_list,
                stubLabel: s.permissions,
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: PermissionsControls(
                    mediaOnly: true,
                    showTitles: false,
                  ),
                ),
              ),
            ),
          ],
        );
      case 2:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _Hero(
              step: _step,
              icon: CupertinoIcons.bell,
              title: s.notificationsPermissionTitle,
              hint: s.notificationsPermissionHint,
              colors: colors,
              badgeKind: MaterialShapeKind.star,
            ),
            const SizedBox(height: 24),
            _Entrance(
              delay: const Duration(milliseconds: 180),
              tilt: 0.022,
              child: _Ticket(
                colors: colors,
                stubIcon: CupertinoIcons.bell,
                stubLabel: s.permissions,
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: PermissionsControls(
                    notificationsOnly: true,
                    showTitles: false,
                  ),
                ),
              ),
            ),
          ],
        );
      case 3:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _Hero(
              step: _step,
              icon: CupertinoIcons.arrow_down_circle,
              title: s.downloadsSetupTitle,
              hint: s.downloadsSetupHint,
              colors: colors,
              badgeKind: MaterialShapeKind.diamond,
            ),
            const SizedBox(height: 24),
            _Entrance(
              delay: const Duration(milliseconds: 160),
              tilt: -0.018,
              child: _Ticket(
                colors: colors,
                stubIcon: CupertinoIcons.folder,
                stubLabel: s.downloadFolder,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SizedBox(height: 12),
                    const DownloadFolderControl(),
                    SettingsNote(text: s.folderNote),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            _Entrance(
              delay: const Duration(milliseconds: 260),
              tilt: 0.018,
              child: _Ticket(
                colors: colors,
                stubIcon: CupertinoIcons.arrow_down_circle,
                stubLabel: s.downloadsSetupTitle,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const DownloadDefaultsControls(),
                    SettingsNote(text: s.defaultsNote),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ),
          ],
        );
      case 4:
        return _DesignChoiceStep(colors: colors, step: _step);
      default:
        return _FinalStep(colors: colors);
    }
  }
}

/// Paleta de un paso: degradado de escenario, texto sobre él,
/// botón, insignia y colores de las formas decorativas.
class _StepPalette {
  const _StepPalette({
    required this.backgroundA,
    required this.backgroundB,
    required this.foreground,
    required this.buttonBackground,
    required this.buttonForeground,
    required this.badge,
    required this.badgeForeground,
    required this.shapes,
  });

  final Color backgroundA;
  final Color backgroundB;
  final Color foreground;
  final Color buttonBackground;
  final Color buttonForeground;
  final Color badge;
  final Color badgeForeground;
  final List<Color> shapes;

  static _StepPalette lerp(_StepPalette a, _StepPalette b, double t) {
    Color mix(Color x, Color y) => Color.lerp(x, y, t)!;
    return _StepPalette(
      backgroundA: mix(a.backgroundA, b.backgroundA),
      backgroundB: mix(a.backgroundB, b.backgroundB),
      foreground: mix(a.foreground, b.foreground),
      buttonBackground: mix(a.buttonBackground, b.buttonBackground),
      buttonForeground: mix(a.buttonForeground, b.buttonForeground),
      badge: mix(a.badge, b.badge),
      badgeForeground: mix(a.badgeForeground, b.badgeForeground),
      // Las formas entran con pop en cada paso; no necesitan fundirse.
      shapes: b.shapes,
    );
  }
}

class _PaletteTween extends Tween<_StepPalette> {
  _PaletteTween({required _StepPalette end}) : super(end: end);

  @override
  _StepPalette lerp(double t) => _StepPalette.lerp(begin!, end!, t);
}

const _ink = Color(0xFF1D1B20);
const _cream = Color(0xFFFFF3DF);
const _lavender = Color(0xFFC9B8FF);
const _mint = Color(0xFF3DF2B6);
const _yellow = Color(0xFFFFD84D);
const _pink = Color(0xFFFF9EC7);
const _orange = Color(0xFFFF8A3D);
const _purple = Color(0xFF5B3DF0);
const _blue = Color(0xFF2E6BF0);

/// Un escenario por paso, en el orden de nuestros pasos.
const _palettes = <_StepPalette>[
  // Bienvenida + idioma: morado eléctrico a magenta.
  _StepPalette(
    backgroundA: Color(0xFF4A1FD6),
    backgroundB: Color(0xFFB537F2),
    foreground: Colors.white,
    buttonBackground: Colors.white,
    buttonForeground: Color(0xFF3D249E),
    badge: _mint,
    badgeForeground: Color(0xFF06382A),
    shapes: <Color>[_mint, _yellow, _pink, _lavender],
  ),
  // Permiso de multimedia: amarillo a naranja.
  _StepPalette(
    backgroundA: Color(0xFFFFC400),
    backgroundB: Color(0xFFFF8A00),
    foreground: Color(0xFF2A1A00),
    buttonBackground: _ink,
    buttonForeground: Colors.white,
    badge: _purple,
    badgeForeground: Colors.white,
    shapes: <Color>[_purple, _pink, Color(0xFFFF5C39), _cream],
  ),
  // Permiso de notificaciones: rosa a magenta.
  _StepPalette(
    backgroundA: Color(0xFFFF5C9E),
    backgroundB: Color(0xFFE91E7F),
    foreground: Colors.white,
    buttonBackground: Colors.white,
    buttonForeground: Color(0xFF8F0F4C),
    badge: _yellow,
    badgeForeground: Color(0xFF4A3800),
    shapes: <Color>[_yellow, _mint, _lavender, _cream],
  ),
  // Descargas / carpeta: naranja a rojo.
  _StepPalette(
    backgroundA: Color(0xFFFF7A1A),
    backgroundB: Color(0xFFFF3D00),
    foreground: Colors.white,
    buttonBackground: Colors.white,
    buttonForeground: Color(0xFF8F2400),
    badge: _cream,
    badgeForeground: Color(0xFF7A3A00),
    shapes: <Color>[_yellow, _cream, _purple, _pink],
  ),
  // Diseño y color: azul a cian.
  _StepPalette(
    backgroundA: Color(0xFF1D4FE0),
    backgroundB: Color(0xFF00A3FF),
    foreground: Colors.white,
    buttonBackground: Colors.white,
    buttonForeground: Color(0xFF173F96),
    badge: _yellow,
    badgeForeground: Color(0xFF4A3800),
    shapes: <Color>[_mint, _yellow, _pink, _lavender],
  ),
  // Final: tinta a morado, fiesta de formas.
  _StepPalette(
    backgroundA: Color(0xFF16121C),
    backgroundB: Color(0xFF3A1470),
    foreground: Colors.white,
    buttonBackground: _yellow,
    buttonForeground: _ink,
    badge: _yellow,
    badgeForeground: Color(0xFF4A3800),
    shapes: <Color>[_mint, _yellow, _pink, _lavender],
  ),
];

/// Escenario del paso: rueda dentada gigante girando despacio
/// arriba a la derecha, galleta abajo a la izquierda y formas
/// chicas flotando. Cada paso rota la composición.
class _StageDecor extends StatelessWidget {
  const _StageDecor({super.key, required this.palette, required this.step});

  final _StepPalette palette;
  final int step;

  @override
  Widget build(BuildContext context) {
    final c = palette.shapes;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        return Stack(
          children: <Widget>[
            Positioned(
              right: -w * 0.34,
              top: -h * 0.1,
              child: _SlowSpin(
                period: const Duration(seconds: 46),
                child: MaterialShape(
                  kind: MaterialShapeKind.gear,
                  color: c[0].withValues(alpha: 0.34),
                  size: w * 0.78,
                ),
              ),
            ),
            Positioned(
              left: -w * 0.3,
              bottom: h * 0.04,
              child: _SlowSpin(
                period: const Duration(seconds: 38),
                reverse: true,
                child: MaterialShape(
                  kind: MaterialShapeKind.cookie,
                  color: c[1].withValues(alpha: 0.3),
                  size: w * 0.62,
                ),
              ),
            ),
            Positioned(
              left: w * 0.06,
              top: h * (0.14 + (step % 3) * 0.07),
              child: FloatingMaterialShape(
                kind: MaterialShapeKind.star,
                color: c[2].withValues(alpha: 0.9),
                size: 46,
                rotation: 0.3,
                floatDistance: 8,
              ),
            ),
            Positioned(
              right: w * 0.08,
              top: h * (0.52 + (step % 2) * 0.1),
              child: FloatingMaterialShape(
                kind: MaterialShapeKind.heart,
                color: c[3].withValues(alpha: 0.85),
                size: 40,
                rotation: -0.2,
                delay: const Duration(milliseconds: 120),
                floatDistance: 7,
              ),
            ),
            Positioned(
              left: w * 0.14,
              bottom: h * 0.2,
              child: FloatingMaterialShape(
                kind: MaterialShapeKind.diamond,
                color: c[1].withValues(alpha: 0.8),
                size: 34,
                rotation: 0.5,
                delay: const Duration(milliseconds: 220),
                floatDistance: 6,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Giro continuo y lento para las formas grandes del escenario.
class _SlowSpin extends StatefulWidget {
  const _SlowSpin({
    required this.child,
    required this.period,
    this.reverse = false,
  });

  final Widget child;
  final Duration period;
  final bool reverse;

  @override
  State<_SlowSpin> createState() => _SlowSpinState();
}

class _SlowSpinState extends State<_SlowSpin>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: widget.period,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) == true;
    if (reduced) {
      _spin.stop();
    } else if (!_spin.isAnimating) {
      _spin.repeat();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _spin,
        builder: (context, child) => Transform.rotate(
          angle: _spin.value * math.pi * 2 * (widget.reverse ? -1 : 1),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Entrada escalonada con resorte: sube, se endereza desde una
/// inclinación y se asienta con un leve rebote expresivo.
class _Entrance extends StatelessWidget {
  const _Entrance({
    required this.child,
    this.delay = Duration.zero,
    this.tilt = 0,
  });

  final Widget child;
  final Duration delay;

  /// Inclinación inicial en radianes; termina en cero.
  final double tilt;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final totalMs = reduced ? 0 : 420 + delay.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: totalMs),
      curve: Curves.linear,
      builder: (context, t, child) {
        final start = totalMs == 0 ? 0.0 : delay.inMilliseconds / totalMs;
        final raw = t <= start ? 0.0 : (t - start) / (1 - start);
        final spring = Curves.easeOutBack.transform(raw.clamp(0.0, 1.0));
        return Opacity(
          opacity: Curves.easeOut.transform(raw.clamp(0.0, 1.0)),
          child: Transform.translate(
            offset: Offset(0, 34 * (1 - spring)),
            child: Transform.rotate(
              angle: tilt * (1 - spring),
              child: Transform.scale(scale: 0.95 + 0.05 * spring, child: child),
            ),
          ),
        );
      },
      child: child,
    );
  }
}

/// Icono del paso dentro de una forma Material que flota.
class _ShapeBadge extends StatelessWidget {
  const _ShapeBadge({
    required this.icon,
    required this.kind,
    required this.colors,
  });

  final IconData icon;
  final MaterialShapeKind kind;
  final _StepPalette colors;
  static const double size = 92;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          FloatingMaterialShape(
            kind: kind,
            color: colors.badge,
            size: size,
            floatDistance: 5,
            spin: 0.1,
          ),
          PocoyiIcon(icon, size: size * 0.44, color: colors.badgeForeground),
        ],
      ),
    );
  }
}

/// Encabezado del paso: insignia-forma, número fantasma gigante,
/// título grande y explicación.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.step,
    required this.icon,
    required this.title,
    required this.hint,
    required this.colors,
    required this.badgeKind,
  });

  final int step;
  final IconData icon;
  final String title;
  final String hint;
  final _StepPalette colors;
  final MaterialShapeKind badgeKind;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _Entrance(
                child: _ShapeBadge(icon: icon, kind: badgeKind, colors: colors),
              ),
              const Spacer(),
              _Entrance(
                delay: const Duration(milliseconds: 60),
                child: Text(
                  '0${step + 1}',
                  style: TextStyle(
                    fontSize: 76,
                    height: 0.95,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -3,
                    color: colors.foreground.withValues(alpha: 0.24),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _Entrance(
            delay: const Duration(milliseconds: 90),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 42,
                height: 1.06,
                fontWeight: FontWeight.w900,
                letterSpacing: -1,
                color: colors.foreground,
              ),
            ),
          ),
          const SizedBox(height: 12),
          _Entrance(
            delay: const Duration(milliseconds: 160),
            child: Text(
              hint,
              style: TextStyle(
                fontSize: 17.5,
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: colors.foreground.withValues(alpha: 0.85),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ticket de configuración: talón con forma e icono, etiqueta y
/// código de barras decorativo, perforación punteada con muescas
/// y los controles reales del paso debajo.
class _Ticket extends StatelessWidget {
  const _Ticket({
    required this.colors,
    required this.stubIcon,
    required this.stubLabel,
    required this.child,
  });

  final _StepPalette colors;
  final IconData stubIcon;
  final String stubLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(36),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 28,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(36),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 42,
                        height: 42,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            MaterialShape(
                              kind: MaterialShapeKind.cookie,
                              color: colors.badge,
                              size: 42,
                            ),
                            PocoyiIcon(
                              stubIcon,
                              size: 20,
                              color: colors.badgeForeground,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          stubLabel.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.6,
                            color: scheme.onSurface.withValues(alpha: 0.72),
                          ),
                        ),
                      ),
                      const _Barcode(),
                    ],
                  ),
                ),
                _Perforation(notchColor: colors.backgroundA),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Código de barras decorativo del talón del ticket.
class _Barcode extends StatelessWidget {
  const _Barcode();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.5);
    const widths = <double>[3, 1.5, 4.5, 1.5, 2.5, 1.5, 3.5, 1.5, 2];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final width in widths)
          Container(
            width: width,
            height: 24,
            margin: const EdgeInsets.only(left: 2),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
      ],
    );
  }
}

/// Línea de perforación: punteado con muescas semicirculares en
/// los bordes, como un ticket para arrancar.
class _Perforation extends StatelessWidget {
  const _Perforation({required this.notchColor});

  final Color notchColor;

  @override
  Widget build(BuildContext context) {
    final dash = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.3);
    return SizedBox(
      height: 22,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: CustomPaint(
              size: const Size(double.infinity, 2),
              painter: _DashPainter(color: dash),
            ),
          ),
          Positioned(
            left: -11,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: notchColor,
                shape: BoxShape.circle,
              ),
            ),
          ),
          Positioned(
            right: -11,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: notchColor,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  const _DashPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    const dash = 7.0;
    const gap = 6.0;
    for (var x = 0.0; x < size.width; x += dash + gap) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(math.min(x + dash, size.width), size.height / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

/// Paso de idioma: carrusel 3D que se desliza, dial dentado que
/// gira con el carrusel y saludo que cambia en vivo al girar.
/// Elegir aplica el idioma al momento, igual que antes.
class _LanguageCarouselStep extends ConsumerStatefulWidget {
  const _LanguageCarouselStep({required this.colors});

  final _StepPalette colors;

  @override
  ConsumerState<_LanguageCarouselStep> createState() =>
      _LanguageCarouselStepState();
}

class _LanguageCarouselStepState extends ConsumerState<_LanguageCarouselStep> {
  static const _languages = <AppLanguage>[
    AppLanguage.system,
    AppLanguage.spanish,
    AppLanguage.english,
  ];

  late final PageController _controller;
  late int _shown;

  @override
  void initState() {
    super.initState();
    final selected = ref.read(appLanguageProvider);
    _shown = math.max(0, _languages.indexOf(selected));
    _controller = PageController(viewportFraction: 0.46, initialPage: _shown);
    _controller.addListener(_onScroll);
  }

  @override
  void dispose() {
    _controller.removeListener(_onScroll);
    _controller.dispose();
    super.dispose();
  }

  /// El saludo sigue al carrusel mientras se arrastra, antes de
  /// que la tarjeta se asiente y se guarde la elección.
  void _onScroll() {
    if (!_controller.hasClients || _controller.page == null) return;
    final index = _controller.page!.round().clamp(0, _languages.length - 1);
    if (index != _shown) {
      setState(() => _shown = index);
      HapticFeedback.selectionClick();
    }
  }

  void _pick(int index) {
    final language = _languages[index];
    if (ref.read(appLanguageProvider) != language) {
      HapticFeedback.selectionClick();
      unawaited(ref.read(appLanguageProvider.notifier).set(language));
    }
  }

  void _goTo(int index) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) == true;
    if (reduced) {
      _controller.jumpToPage(index);
    } else {
      unawaited(
        _controller.animateToPage(
          index,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutBack,
        ),
      );
    }
  }

  String _greeting(AppLanguage language, AppStrings s) => switch (language) {
    AppLanguage.spanish => '¡Hola!',
    AppLanguage.english => 'Hello!',
    AppLanguage.system => s.languageCode == 'en' ? 'Hello!' : '¡Hola!',
  };

  double get _page {
    if (!_controller.hasClients || _controller.page == null) {
      return _shown.toDouble();
    }
    return _controller.page!;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final colors = widget.colors;
    final selected = ref.watch(appLanguageProvider);
    final options =
        <
          ({
            AppLanguage language,
            String name,
            String sub,
            Color color,
            IconData icon,
          })
        >[
          (
            language: AppLanguage.system,
            name: s.deviceLanguage,
            sub: s.languageSubtitle,
            color: _mint,
            icon: CupertinoIcons.device_phone_portrait,
          ),
          (
            language: AppLanguage.spanish,
            name: s.spanish,
            sub: '¡Hola!',
            color: _yellow,
            icon: CupertinoIcons.globe,
          ),
          (
            language: AppLanguage.english,
            name: s.english,
            sub: 'Hello!',
            color: _pink,
            icon: CupertinoIcons.globe,
          ),
        ];
    final greeting = _greeting(_languages[_shown], s);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Entrance(
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
              decoration: BoxDecoration(
                color: colors.foreground.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: colors.foreground.withValues(alpha: 0.25),
                ),
              ),
              child: Text(
                s.language.toUpperCase(),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                  color: colors.foreground,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _Entrance(
          delay: const Duration(milliseconds: 80),
          child: Center(child: _dial(colors, greeting)),
        ),
        const SizedBox(height: 10),
        _Entrance(
          delay: const Duration(milliseconds: 150),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              children: <Widget>[
                Text(
                  s.welcome,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 24,
                    height: 1.1,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.8,
                    color: colors.foreground,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  s.welcomeHint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16.5,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                    color: colors.foreground.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        _Entrance(
          delay: const Duration(milliseconds: 230),
          child: SizedBox(
            height: 154,
            child: PageView.builder(
              controller: _controller,
              itemCount: options.length,
              onPageChanged: _pick,
              itemBuilder: (context, index) {
                final option = options[index];
                return AnimatedBuilder(
                  animation: _controller,
                  builder: (context, child) {
                    final delta = (_page - index).clamp(-1.0, 1.0);
                    final distance = delta.abs();
                    return Transform.translate(
                      offset: Offset(0, 20 * distance),
                      child: Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.0012)
                          ..rotateY(delta * -0.55)
                          ..scaleByDouble(
                            1 - 0.15 * distance,
                            1 - 0.15 * distance,
                            1,
                            1,
                          ),
                        child: Opacity(
                          opacity: 1 - 0.38 * distance,
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: _languageCard(
                    option: option,
                    isSelected: selected == option.language,
                    onTap: () {
                      _pick(index);
                      _goTo(index);
                    },
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 16),
        _Entrance(
          delay: const Duration(milliseconds: 300),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              s.languageNote,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: colors.foreground.withValues(alpha: 0.75),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Dial dentado que gira con el carrusel, con dos ruedas
  /// satélite en contrarrotación y el saludo al centro.
  Widget _dial(_StepPalette colors, String greeting) {
    return SizedBox(
      width: 168,
      height: 138,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final turn = _page * 0.85;
          return Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Positioned(
                left: 2,
                top: 6,
                child: MaterialShape(
                  kind: MaterialShapeKind.gear,
                  color: _yellow,
                  size: 74,
                  rotation: -turn * 1.7 + 0.4,
                ),
              ),
              Positioned(
                right: 0,
                bottom: 2,
                child: MaterialShape(
                  kind: MaterialShapeKind.gear,
                  color: _pink,
                  size: 62,
                  rotation: -turn * 2.1,
                ),
              ),
              MaterialShape(
                kind: MaterialShapeKind.gear,
                color: colors.badge,
                size: 138,
                rotation: turn,
              ),
              Container(
                width: 98,
                height: 98,
                decoration: const BoxDecoration(
                  color: _cream,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 380),
                  switchInCurve: Curves.easeOutBack,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(
                        begin: 0.6,
                        end: 1,
                      ).animate(animation),
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.35),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                  ),
                  child: Text(
                    greeting,
                    key: ValueKey<String>(greeting),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 37,
                      height: 1.05,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1,
                      color: _ink,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _languageCard({
    required ({
      AppLanguage language,
      String name,
      String sub,
      Color color,
      IconData icon,
    })
    option,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      child: Material(
        color: option.color,
        borderRadius: BorderRadius.circular(34),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: <Widget>[
              Positioned(
                right: -34,
                bottom: -40,
                child: MaterialShape(
                  kind: MaterialShapeKind.cookie,
                  color: Colors.white.withValues(alpha: 0.35),
                  size: 118,
                  rotation: 0.4,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        SizedBox(
                          width: 38,
                          height: 38,
                          child: Stack(
                            alignment: Alignment.center,
                            children: <Widget>[
                              const MaterialShape(
                                kind: MaterialShapeKind.scallop,
                                color: _cream,
                                size: 38,
                              ),
                              PocoyiIcon(option.icon, size: 19, color: _ink),
                            ],
                          ),
                        ),
                        const Spacer(),
                        AnimatedScale(
                          scale: isSelected ? 1 : 0,
                          duration: const Duration(milliseconds: 360),
                          curve: Curves.easeOutBack,
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: const BoxDecoration(
                              color: _ink,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.check_rounded,
                              size: 20,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      option.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 21,
                        height: 1.08,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.5,
                        color: _ink,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      option.sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: _ink.withValues(alpha: 0.68),
                      ),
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
}

/// Último paso real: elegir diseño. La configuración inicial vino
/// en Material 3; aquí se guarda Material 3 o Liquid Glass, y si
/// es Material, su color. Editable después en Ajustes →
/// Apariencia. Tarjetas-forma lado a lado; la elegida crece.
class _DesignChoiceStep extends ConsumerWidget {
  const _DesignChoiceStep({required this.colors, required this.step});

  final _StepPalette colors;
  final int step;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final en = s.languageCode == 'en';
    final design = ref.watch(designStyleProvider);

    Widget option({
      required DesignStyle style,
      required IconData icon,
      required MaterialShapeKind kind,
      required Color cardColor,
      required String title,
      required String sub,
    }) {
      final selected = design == style;
      return AnimatedScale(
        scale: selected ? 1 : 0.94,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(36),
            border: Border.all(
              color: selected ? Colors.white : Colors.transparent,
              width: 3,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: selected ? 0.28 : 0.14),
                blurRadius: selected ? 30 : 16,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(36),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                ref.read(designStyleProvider.notifier).set(style);
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
                child: Column(
                  children: <Widget>[
                    SizedBox(
                      width: 84,
                      height: 84,
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          FloatingMaterialShape(
                            kind: kind,
                            color: _cream,
                            size: 84,
                            floatDistance: 4,
                            spin: 0.08,
                          ),
                          Icon(icon, size: 38, color: _ink),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 19,
                        height: 1.15,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.3,
                        color: _ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      sub,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: _ink.withValues(alpha: 0.66),
                      ),
                    ),
                    const SizedBox(height: 12),
                    AnimatedScale(
                      scale: selected ? 1 : 0,
                      duration: const Duration(milliseconds: 360),
                      curve: Curves.easeOutBack,
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: const BoxDecoration(
                          color: _ink,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          size: 21,
                          color: Colors.white,
                        ),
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _Hero(
          step: step,
          icon: CupertinoIcons.paintbrush,
          title: en ? 'Choose your design' : 'Elige tu diseño',
          hint: en
              ? 'You can change it later in Settings → Appearance.'
              : 'Puedes cambiarlo después en Ajustes → Apariencia.',
          colors: colors,
          badgeKind: MaterialShapeKind.heart,
        ),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: _Entrance(
                    delay: const Duration(milliseconds: 170),
                    tilt: -0.02,
                    child: option(
                      style: DesignStyle.materialExpressive,
                      icon: Icons.palette_outlined,
                      kind: MaterialShapeKind.scallop,
                      cardColor: _mint,
                      title: 'Material 3 Expressive',
                      sub: en
                          ? 'Chosen color, tonal surfaces'
                          : 'Color elegible, superficies tonales',
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: _Entrance(
                    delay: const Duration(milliseconds: 250),
                    tilt: 0.02,
                    child: option(
                      style: DesignStyle.glass,
                      icon: Icons.water_drop_outlined,
                      kind: MaterialShapeKind.blob,
                      cardColor: _lavender,
                      title: 'Liquid Glass',
                      sub: en ? 'Glass design' : 'Diseño de vidrio',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 480),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: design == DesignStyle.materialExpressive
              ? Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: _Entrance(
                    delay: const Duration(milliseconds: 120),
                    tilt: -0.012,
                    child: _Ticket(
                      colors: colors,
                      stubIcon: CupertinoIcons.paintbrush,
                      stubLabel: en ? 'Material color' : 'Color Material',
                      child: const Padding(
                        padding: EdgeInsets.fromLTRB(20, 14, 20, 12),
                        child: MaterialColorPicker(),
                      ),
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// Cierre: estrella girando con confeti de formas y el texto
/// final de siempre, centrado como celebración.
class _FinalStep extends StatelessWidget {
  const _FinalStep({required this.colors});

  final _StepPalette colors;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final confetti = <(MaterialShapeKind, Color, double, double, double)>[
      (MaterialShapeKind.heart, _pink, 44, -96, -58),
      (MaterialShapeKind.cookie, _mint, 52, 92, -66),
      (MaterialShapeKind.diamond, _lavender, 38, -104, 52),
      (MaterialShapeKind.scallop, _orange, 46, 100, 58),
      (MaterialShapeKind.blob, _blue, 36, -52, -96),
      (MaterialShapeKind.star, _cream, 34, 58, 96),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        children: <Widget>[
          const SizedBox(height: 16),
          _Entrance(
            child: SizedBox(
              width: 280,
              height: 250,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  for (var i = 0; i < confetti.length; i++)
                    Transform.translate(
                      offset: Offset(confetti[i].$4, confetti[i].$5),
                      child: FloatingMaterialShape(
                        kind: confetti[i].$1,
                        color: confetti[i].$2,
                        size: confetti[i].$3,
                        rotation: i * 0.35,
                        delay: Duration(milliseconds: 90 * i),
                        floatDistance: 8,
                      ),
                    ),
                  _SlowSpin(
                    period: const Duration(seconds: 26),
                    child: MaterialShape(
                      kind: MaterialShapeKind.star,
                      color: colors.badge,
                      size: 168,
                    ),
                  ),
                  PocoyiIcon(
                    CupertinoIcons.sparkles,
                    size: 66,
                    color: colors.badgeForeground,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          _Entrance(
            delay: const Duration(milliseconds: 140),
            child: Text(
              s.finalWelcomeTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 54,
                height: 1.04,
                fontWeight: FontWeight.w900,
                letterSpacing: -1.4,
                color: colors.foreground,
              ),
            ),
          ),
          const SizedBox(height: 16),
          _Entrance(
            delay: const Duration(milliseconds: 220),
            child: Text(
              s.finalWelcomeMessage,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                height: 1.3,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: colors.foreground.withValues(alpha: 0.94),
              ),
            ),
          ),
          const SizedBox(height: 20),
          _Entrance(
            delay: const Duration(milliseconds: 300),
            tilt: -0.015,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: colors.foreground.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: colors.foreground.withValues(alpha: 0.2),
                ),
              ),
              child: Text(
                s.finalWelcomeHint,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.4,
                  color: colors.foreground.withValues(alpha: 0.85),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
