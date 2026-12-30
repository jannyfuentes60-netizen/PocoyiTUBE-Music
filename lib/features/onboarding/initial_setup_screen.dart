import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../core/settings/app_settings.dart';
import '../../widgets/material_color_picker.dart';
import '../../widgets/material_shapes.dart';
import '../settings/settings_controls.dart';
import '../settings/settings_layout.dart';
import '../../widgets/pocoyi_icon.dart';

/// Configuración inicial de una sola vez (5.4).
///
/// Aparece al instalar por primera vez y, para quien actualiza sin
/// la bandera, una sola vez al actualizar. Pasos: bienvenida +
/// idioma, permiso de multimedia, permiso de notificaciones y
/// descargas (carpeta + formato/calidad por defecto) y bienvenida
/// final vacilona. Ningún paso
/// bloquea: se puede continuar sin dar un permiso y sin elegir
/// carpeta. Al terminar se guarda la bandera y no vuelve; todo
/// queda editable en Ajustes.
///
/// Presentación Material 3 Expressive a pantalla completa (+137):
/// cada paso tiene su color (morado bienvenida, amarillo
/// multimedia, rosa notificaciones, naranja descargas, azul
/// diseño/color, negro final), formas orgánicas flotando, título
/// grande a la izquierda, controles en tarjeta tipo ticket,
/// progreso ondulado abajo, botón pastilla con flecha y Omitir
/// arriba a la derecha. Solo cambia la presentación: pasos,
/// textos y lógica son los mismos.
class InitialSetupScreen extends ConsumerStatefulWidget {
  const InitialSetupScreen({super.key});

  @override
  ConsumerState<InitialSetupScreen> createState() => _InitialSetupScreenState();
}

class _InitialSetupScreenState extends ConsumerState<InitialSetupScreen> {
  static const _totalSteps = 6;
  int _step = 0;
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
      setState(() => _step++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final palette = _palettes[_step];
    // El color de fondo, el texto y el botón se funden de un paso
    // al siguiente en vez de cortar en seco.
    return TweenAnimationBuilder<_StepPalette>(
      tween: _PaletteTween(end: palette),
      duration: reduced ? Duration.zero : const Duration(milliseconds: 650),
      curve: Curves.easeInOutCubic,
      builder: (context, colors, _) {
        return Scaffold(
          backgroundColor: colors.background,
          body: Stack(
            children: <Widget>[
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 500),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(
                        begin: 0.94,
                        end: 1,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: _StepShapes(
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
                                : const Duration(milliseconds: 480),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) {
                              final slide = Tween<Offset>(
                                begin: const Offset(0.07, 0.02),
                                end: Offset.zero,
                              ).animate(animation);
                              return FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: slide,
                                  child: child,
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
                                top: 10,
                                bottom: 28,
                              ),
                              child: _stepContent(context, colors),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
                          child: MaterialWavyProgress(
                            value: (_step + 1) / _totalSteps,
                            color: colors.foreground,
                            trackColor: colors.foreground.withValues(
                              alpha: 0.28,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 14, 24, 22),
                          child: Row(
                            children: <Widget>[
                              Text(
                                s.stepOf(_step + 1, _totalSteps),
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: colors.foreground.withValues(
                                    alpha: 0.75,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Flexible(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: _nextButton(context, colors),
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
        );
      },
    );
  }

  Widget _topBar(BuildContext context, _StepPalette colors) {
    final s = context.s;
    final en = s.languageCode == 'en';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        children: <Widget>[
          if (_step > 0)
            IconButton(
              tooltip: s.back,
              onPressed: _finishing ? null : () => setState(() => _step--),
              style: IconButton.styleFrom(
                backgroundColor: colors.foreground.withValues(alpha: 0.14),
                foregroundColor: colors.foreground,
              ),
              icon: const PocoyiIcon(CupertinoIcons.back),
            )
          else
            const SizedBox(width: 48, height: 48),
          const Spacer(),
          if (_step < _totalSteps - 1)
            Tooltip(
              message: s.useDefaultsAndContinue,
              child: TextButton(
                onPressed: _finishing ? null : () => unawaited(_useDefaults()),
                style: TextButton.styleFrom(
                  backgroundColor: colors.foreground.withValues(alpha: 0.14),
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
            const SizedBox(height: 48),
        ],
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
        minimumSize: const Size(0, 60),
        padding: const EdgeInsets.symmetric(horizontal: 30),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.2,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(last ? s.enterApp : s.continueLabel),
          const SizedBox(width: 10),
          if (_finishing)
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.6,
                color: colors.buttonForeground,
              ),
            )
          else
            Icon(
              last ? Icons.play_arrow_rounded : Icons.arrow_forward_rounded,
              size: 22,
            ),
        ],
      ),
    );
  }

  Widget _stepContent(BuildContext context, _StepPalette colors) {
    final s = context.s;
    switch (_step) {
      case 0:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _StepTitle(
              icon: CupertinoIcons.music_note,
              title: s.welcome,
              hint: s.welcomeHint,
              colors: colors,
              badgeKind: MaterialShapeKind.scallop,
            ),
            const SizedBox(height: 22),
            _Entrance(
              delay: const Duration(milliseconds: 160),
              child: _Ticket(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    SettingsSectionHeader(title: s.language),
                    const LanguageChoices(),
                    SettingsNote(text: s.languageNote),
                  ],
                ),
              ),
            ),
          ],
        );
      case 1:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _StepTitle(
              icon: CupertinoIcons.music_note_list,
              title: s.mediaPermissionTitle,
              hint: s.mediaPermissionHint,
              colors: colors,
              badgeKind: MaterialShapeKind.blob,
            ),
            const SizedBox(height: 22),
            _Entrance(
              delay: const Duration(milliseconds: 160),
              child: const _Ticket(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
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
            _StepTitle(
              icon: CupertinoIcons.bell,
              title: s.notificationsPermissionTitle,
              hint: s.notificationsPermissionHint,
              colors: colors,
              badgeKind: MaterialShapeKind.star,
            ),
            const SizedBox(height: 22),
            _Entrance(
              delay: const Duration(milliseconds: 160),
              child: const _Ticket(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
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
            _StepTitle(
              icon: CupertinoIcons.arrow_down_circle,
              title: s.downloadsSetupTitle,
              hint: s.downloadsSetupHint,
              colors: colors,
              badgeKind: MaterialShapeKind.diamond,
            ),
            const SizedBox(height: 22),
            _Entrance(
              delay: const Duration(milliseconds: 160),
              child: _Ticket(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const SizedBox(height: 14),
                    const DownloadFolderControl(),
                    SettingsNote(text: s.folderNote),
                    const DownloadDefaultsControls(),
                    SettingsNote(text: s.defaultsNote),
                  ],
                ),
              ),
            ),
          ],
        );
      case 4:
        return _DesignChoiceStep(colors: colors);
      default:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const SizedBox(height: 18),
              _Entrance(
                child: _ShapeBadge(
                  icon: CupertinoIcons.sparkles,
                  kind: MaterialShapeKind.star,
                  colors: colors,
                  size: 92,
                ),
              ),
              const SizedBox(height: 26),
              _Entrance(
                delay: const Duration(milliseconds: 90),
                child: Text(
                  s.finalWelcomeTitle,
                  style: TextStyle(
                    fontSize: 46,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                    color: colors.foreground,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _Entrance(
                delay: const Duration(milliseconds: 170),
                child: Text(
                  s.finalWelcomeMessage,
                  style: TextStyle(
                    fontSize: 22,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                    color: colors.foreground.withValues(alpha: 0.92),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _Entrance(
                delay: const Duration(milliseconds: 250),
                child: Text(
                  s.finalWelcomeHint,
                  style: TextStyle(
                    fontSize: 17,
                    height: 1.4,
                    color: colors.foreground.withValues(alpha: 0.72),
                  ),
                ),
              ),
            ],
          ),
        );
    }
  }
}

/// Paleta de un paso: fondo a pantalla completa, texto sobre ese
/// fondo, botón pastilla y colores de las formas decorativas.
class _StepPalette {
  const _StepPalette({
    required this.background,
    required this.foreground,
    required this.buttonBackground,
    required this.buttonForeground,
    required this.badge,
    required this.badgeForeground,
    required this.shapes,
  });

  final Color background;
  final Color foreground;
  final Color buttonBackground;
  final Color buttonForeground;

  /// Forma que lleva el icono del paso y su icono encima.
  final Color badge;
  final Color badgeForeground;
  final List<Color> shapes;

  static _StepPalette lerp(_StepPalette a, _StepPalette b, double t) {
    Color mix(Color x, Color y) => Color.lerp(x, y, t)!;
    return _StepPalette(
      background: mix(a.background, b.background),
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
const _cream = Color(0xFFF7EBD7);
const _lavender = Color(0xFFC9B8FF);
const _mint = Color(0xFF7CF2C8);
const _yellow = Color(0xFFFFD84D);
const _pink = Color(0xFFFF9EC7);
const _orange = Color(0xFFFF8A3D);
const _purple = Color(0xFF5B3DF0);
const _blue = Color(0xFF2E6BF0);

/// Un color por paso, en el orden de nuestros pasos.
const _palettes = <_StepPalette>[
  // Bienvenida + idioma: morado, formas menta/amarillo/rosa/lavanda.
  _StepPalette(
    background: _purple,
    foreground: Colors.white,
    buttonBackground: Colors.white,
    buttonForeground: Color(0xFF3D249E),
    badge: _mint,
    badgeForeground: Color(0xFF06382A),
    shapes: <Color>[_mint, _yellow, _pink, _lavender],
  ),
  // Permiso de multimedia: amarillo tipo ticket.
  _StepPalette(
    background: _yellow,
    foreground: Color(0xFF2A2200),
    buttonBackground: _ink,
    buttonForeground: Colors.white,
    badge: _purple,
    badgeForeground: Colors.white,
    shapes: <Color>[_purple, _pink, _orange, _cream],
  ),
  // Permiso de notificaciones: rosa.
  _StepPalette(
    background: Color(0xFFFFB3D1),
    foreground: Color(0xFF3A1024),
    buttonBackground: _ink,
    buttonForeground: Colors.white,
    badge: _purple,
    badgeForeground: Colors.white,
    shapes: <Color>[_purple, _yellow, _mint, _cream],
  ),
  // Descargas / carpeta: naranja.
  _StepPalette(
    background: _orange,
    foreground: Color(0xFF331A00),
    buttonBackground: _ink,
    buttonForeground: Colors.white,
    badge: _cream,
    badgeForeground: Color(0xFF7A3A00),
    shapes: <Color>[_yellow, _cream, _purple, _pink],
  ),
  // Diseño y color: azul.
  _StepPalette(
    background: _blue,
    foreground: Colors.white,
    buttonBackground: Colors.white,
    buttonForeground: Color(0xFF173F96),
    badge: _yellow,
    badgeForeground: Color(0xFF4A3800),
    shapes: <Color>[_mint, _yellow, _pink, _lavender],
  ),
  // Final: negro con formas de colores, como fiesta.
  _StepPalette(
    background: Color(0xFF16121C),
    foreground: Colors.white,
    buttonBackground: Colors.white,
    buttonForeground: _ink,
    badge: _yellow,
    badgeForeground: Color(0xFF4A3800),
    shapes: <Color>[_mint, _yellow, _pink, _lavender],
  ),
];

/// Formas decorativas del paso, pegadas a los bordes y asomando
/// por detrás del contenido. Cada paso rota la composición.
class _StepShapes extends StatelessWidget {
  const _StepShapes({super.key, required this.palette, required this.step});

  final _StepPalette palette;
  final int step;

  @override
  Widget build(BuildContext context) {
    final c = palette.shapes;
    // (tipo, color, tamaño, rotación) en orden de entrada.
    final shapes = <(MaterialShapeKind, Color, double, double)>[
      (MaterialShapeKind.blob, c[0], 190, 0.4),
      (MaterialShapeKind.scallop, c[1], 120, -0.3),
      (MaterialShapeKind.star, c[2], 74, 0.2),
      (MaterialShapeKind.heart, c[3], 64, -0.18),
      (MaterialShapeKind.diamond, c[1], 52, 0.5),
      (MaterialShapeKind.blob, c[2], 44, -0.6),
    ];
    // Posiciones (izquierda, arriba) en fracción de pantalla; el
    // paso desplaza la composición para que no se repita igual.
    final spots = <(double, double)>[
      (0.78, -0.06),
      (-0.10, 0.16),
      (0.86, 0.34),
      (0.06, 0.62),
      (0.88, 0.72),
      (-0.04, 0.86),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          children: <Widget>[
            for (var i = 0; i < shapes.length; i++)
              Positioned(
                left:
                    constraints.maxWidth * spots[(i + step) % spots.length].$1,
                top:
                    constraints.maxHeight * spots[(i + step) % spots.length].$2,
                child: FloatingMaterialShape(
                  kind: shapes[i].$1,
                  color: shapes[i].$2.withValues(alpha: 0.9),
                  size: shapes[i].$3,
                  rotation: shapes[i].$4,
                  delay: Duration(milliseconds: 70 * i),
                  floatDistance: 7 + i * 1.6,
                  period: Duration(milliseconds: 3000 + i * 420),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Entrada escalonada: sube, aparece y se asienta con resorte.
class _Entrance extends StatelessWidget {
  const _Entrance({required this.child, this.delay = Duration.zero});

  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) == true;
    final totalMs = reduced ? 0 : 560 + delay.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: totalMs),
      curve: Curves.linear,
      builder: (context, t, child) {
        final start = totalMs == 0 ? 0.0 : delay.inMilliseconds / totalMs;
        final eased = t <= start
            ? 0.0
            : Curves.easeOutCubic.transform((t - start) / (1 - start));
        return Opacity(
          opacity: eased.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, 26 * (1 - eased)),
            child: child,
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
    this.size = 84,
  });

  final IconData icon;
  final MaterialShapeKind kind;
  final _StepPalette colors;
  final double size;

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
            spin: 0.08,
          ),
          PocoyiIcon(icon, size: size * 0.44, color: colors.badgeForeground),
        ],
      ),
    );
  }
}

/// Título grande a la izquierda con su forma e icono encima.
class _StepTitle extends StatelessWidget {
  const _StepTitle({
    required this.icon,
    required this.title,
    required this.hint,
    required this.colors,
    required this.badgeKind,
  });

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
          _Entrance(
            child: _ShapeBadge(icon: icon, kind: badgeKind, colors: colors),
          ),
          const SizedBox(height: 20),
          _Entrance(
            delay: const Duration(milliseconds: 80),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 40,
                height: 1.08,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
                color: colors.foreground,
              ),
            ),
          ),
          const SizedBox(height: 12),
          _Entrance(
            delay: const Duration(milliseconds: 150),
            child: Text(
              hint,
              style: TextStyle(
                fontSize: 17.5,
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: colors.foreground.withValues(alpha: 0.8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tarjeta tipo ticket donde viven los controles reales del paso:
/// superficie del tema sobre el color del paso, radio grande.
class _Ticket extends StatelessWidget {
  const _Ticket({required this.child, this.margin = 16});

  final Widget child;
  final double margin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: margin),
      child: Material(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(32),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// Último paso real: elegir diseño. La configuración inicial vino en
/// Material 3; aquí se guarda Material 3 o Liquid Glass, y si es
/// Material, su color. Editable después en Ajustes → Apariencia.
class _DesignChoiceStep extends ConsumerWidget {
  const _DesignChoiceStep({required this.colors});

  final _StepPalette colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final en = s.languageCode == 'en';
    final theme = Theme.of(context);
    final design = ref.watch(designStyleProvider);
    Widget option(
      DesignStyle style,
      IconData icon,
      MaterialShapeKind kind,
      Color badgeColor,
      String title,
      String sub,
    ) {
      final selected = design == style;
      return Card(
        margin: EdgeInsets.zero,
        color: selected
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(
            color: selected ? theme.colorScheme.primary : Colors.transparent,
            width: 2,
          ),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 10,
          ),
          leading: SizedBox(
            width: 52,
            height: 52,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                MaterialShape(kind: kind, color: badgeColor, size: 52),
                Icon(icon, size: 26, color: _ink),
              ],
            ),
          ),
          title: Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(sub),
          trailing: selected ? const Icon(Icons.check_circle) : null,
          onTap: () => ref.read(designStyleProvider.notifier).set(style),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _StepTitle(
          icon: CupertinoIcons.paintbrush,
          title: en ? 'Choose your design' : 'Elige tu diseño',
          hint: en
              ? 'You can change it later in Settings → Appearance.'
              : 'Puedes cambiarlo después en Ajustes → Apariencia.',
          colors: colors,
          badgeKind: MaterialShapeKind.heart,
        ),
        const SizedBox(height: 22),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _Entrance(
                delay: const Duration(milliseconds: 160),
                child: option(
                  DesignStyle.materialExpressive,
                  Icons.palette_outlined,
                  MaterialShapeKind.scallop,
                  _mint,
                  'Material 3 Expressive',
                  en
                      ? 'Chosen color, tonal surfaces'
                      : 'Color elegible, superficies tonales',
                ),
              ),
              const SizedBox(height: 12),
              _Entrance(
                delay: const Duration(milliseconds: 230),
                child: option(
                  DesignStyle.glass,
                  Icons.water_drop_outlined,
                  MaterialShapeKind.blob,
                  _lavender,
                  'Liquid Glass',
                  en ? 'Glass design' : 'Diseño de vidrio',
                ),
              ),
              if (design == DesignStyle.materialExpressive) ...<Widget>[
                const SizedBox(height: 14),
                _Entrance(
                  delay: const Duration(milliseconds: 300),
                  child: _Ticket(
                    margin: 0,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            en ? 'Material color' : 'Color Material',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const MaterialColorPicker(),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
