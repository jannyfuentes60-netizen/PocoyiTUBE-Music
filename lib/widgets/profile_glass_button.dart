import 'dart:async';

import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/app_strings.dart';
import '../core/providers/providers.dart';
import '../core/theme/mornye_motion.dart';
import '../features/settings/connections_screen.dart';
import '../features/settings/settings_screen.dart';
import 'desktop_platform.dart';
import 'mornye_chrome.dart';
import 'mornye_glass_press.dart';

/// Etiqueta Hero compartida entre la personita pegada arriba en
/// Inicio/Biblioteca/Buscar y la pastilla compartir+••• de
/// playlist/álbum/artista: al entrar, la personita se estira a la
/// pastilla de dos botones; al salir, el botón de regresar se va
/// con la página y la pastilla se encoge de vuelta a la personita.
const String topProfileHeroTag = 'top-profile-actions';

/// Cara de destino del morph de arriba: declara qué iconos lleva
/// el botón/pastilla para que el vuelo pueda convertirlos ANTES de
/// estirar la base de vidrio (pedido 2026-12-17). Sin esta marca el
/// shuttle no sabe qué iconos pintar durante la primera fase.
class MorphingTopActionsFace extends StatelessWidget {
  const MorphingTopActionsFace({
    super.key,
    required this.icons,
    required this.child,
  });

  final List<IconData> icons;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Fases del morph de botones que se convierten: primero los
/// iconos (0→0.36 del vuelo, base todavía sin estirar/desestirar)
/// y después la base liquid glass (0.36→1). En reversa el progreso
/// se mide hacia el destino, así que también convierten primero
/// los iconos y la base se mueve después.
double _smootherStep(double t) {
  final x = t.clamp(0.0, 1.0);
  return x * x * x * (x * (x * 6 - 15) + 10);
}

@visibleForTesting
({double icon, double base}) topProfileMorphPhases(double progress) {
  final p = progress.clamp(0.0, 1.0);
  return (
    icon: _smootherStep((p / 0.36).clamp(0.0, 1.0)),
    base: _smootherStep(((p - 0.36) / 0.64).clamp(0.0, 1.0)),
  );
}

class _MorphEndpoint {
  const _MorphEndpoint({
    required this.profile,
    required this.icons,
    required this.width,
  });

  final bool profile;
  final List<IconData> icons;
  final double width;
}

_MorphEndpoint _endpointOf(BuildContext heroContext) {
  final widget = heroContext.widget;
  final child = widget is Hero ? widget.child : null;
  final box = heroContext.findRenderObject();
  final measured = box is RenderBox && box.hasSize ? box.size.width : null;
  if (child is ProfileGlassFace) {
    return _MorphEndpoint(
      profile: true,
      icons: const [],
      width: measured ?? 48,
    );
  }
  if (child is MorphingTopActionsFace) {
    return _MorphEndpoint(
      profile: false,
      icons: child.icons,
      width: measured ?? child.icons.length * 48.0,
    );
  }
  return _MorphEndpoint(profile: false, icons: const [], width: measured ?? 48);
}

/// Vuelo del Hero de arriba: solo se convierte en personita cuando
/// un extremo ES la personita (pestaña ↔ detalle). Entre menús
/// anidados (artista → álbum/single/EP y de regreso) los dos
/// extremos ya son botones pegados: se quedan los botones, sin
/// pasar por la foto de perfil en medio.
///
/// Orden pedido por Linejaque: los iconos se convierten primero,
/// dentro de la base todavía sin estirar/desestirar; después la
/// base liquid glass se estira o desestira. El rectángulo del Hero
/// se interpola solo, así que la base se pinta con ancho propio en
/// un OverflowBox anclado a la derecha para no heredar ese estirón
/// antes de tiempo.
Widget topProfileFlightShuttle(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection flightDirection,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final from = _endpointOf(fromHeroContext);
  final to = _endpointOf(toHeroContext);
  if (!from.profile && !to.profile) {
    final toWidget = toHeroContext.widget;
    if (toWidget is Hero) return RepaintBoundary(child: toWidget.child);
  }
  if ((!from.profile && from.icons.isEmpty) ||
      (!to.profile && to.icons.isEmpty)) {
    final toWidget = toHeroContext.widget;
    if (toWidget is Hero) return RepaintBoundary(child: toWidget.child);
  }
  return RepaintBoundary(
    child: _TopProfileMorphShuttle(
      animation: animation,
      direction: flightDirection,
      from: from,
      to: to,
    ),
  );
}

class _TopProfileMorphShuttle extends ConsumerWidget {
  const _TopProfileMorphShuttle({
    required this.animation,
    required this.direction,
    required this.from,
    required this.to,
  });

  final Animation<double> animation;
  final HeroFlightDirection direction;
  final _MorphEndpoint from;
  final _MorphEndpoint to;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glassEnabled = ref.watch(glassActuallyEnabledProvider);
    final account = ref.watch(youTubeAccountProvider);
    final photoUrl = account.connected ? account.photoUrl : null;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final progress = direction == HeroFlightDirection.push
            ? animation.value
            : 1 - animation.value;
        final phases = topProfileMorphPhases(progress);
        final iconT = MornyeMotion.fastCurve.transform(phases.icon);
        final baseT = MornyeMotion.standardCurve.transform(phases.base);
        final baseWidth = from.width + (to.width - from.width) * baseT;
        return OverflowBox(
          alignment: Alignment.centerRight,
          minWidth: baseWidth,
          maxWidth: baseWidth,
          minHeight: 48,
          maxHeight: 48,
          child: SizedBox(
            width: baseWidth,
            height: 48,
            child: MornyeGlass.navigation(
              radius: 24,
              blurEnabled: glassEnabled,
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  ..._iconLayer(
                    context,
                    endpoint: from,
                    baseWidth: baseWidth,
                    opacity: 1 - iconT,
                    scale: 1 - 0.25 * iconT,
                    photoUrl: photoUrl,
                  ),
                  ..._iconLayer(
                    context,
                    endpoint: to,
                    baseWidth: baseWidth,
                    opacity: iconT,
                    scale: 0.75 + 0.25 * iconT,
                    photoUrl: photoUrl,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _iconLayer(
    BuildContext context, {
    required _MorphEndpoint endpoint,
    required double baseWidth,
    required double opacity,
    required double scale,
    required String? photoUrl,
  }) {
    if (opacity <= 0) return const <Widget>[];
    final centers = _centers(endpoint, baseWidth);
    return <Widget>[
      for (var i = 0; i < centers.length; i++)
        Positioned(
          left: centers[i] - 24,
          top: 0,
          width: 48,
          height: 48,
          child: Center(
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: scale,
                child: endpoint.profile
                    ? (photoUrl != null && photoUrl.isNotEmpty
                          ? AccountAvatar(photoUrl: photoUrl, size: 40)
                          : const Icon(CupertinoIcons.person, size: 26))
                    : Icon(endpoint.icons[i], size: 23),
              ),
            ),
          ),
        ),
    ];
  }

  List<double> _centers(_MorphEndpoint endpoint, double baseWidth) {
    if (endpoint.profile || endpoint.icons.length <= 1) {
      return <double>[baseWidth / 2];
    }
    // Dos iconos: nacen comprimidos dentro del círculo (ya
    // convertidos) y se separan conforme la base se estira; al
    // volver se juntan mientras la base se desestira, después de
    // haberse convertido de vuelta a la personita.
    final separation = math.max(18.0, math.min(48.0, baseWidth - 48));
    return <double>[
      baseWidth / 2 - separation / 2,
      baseWidth / 2 + separation / 2,
    ];
  }
}

/// Icono de personita (o foto de la cuenta de YouTube si hay
/// sesión) con bordes liquid glass de Mornye: círculo de vidrio de
/// 44 con la foto adentro, para que el borde de vidrio se vea
/// alrededor de la imagen. Abre Ajustes, como siempre.
class ProfileGlassButton extends StatelessWidget {
  const ProfileGlassButton({super.key});

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: topProfileHeroTag,
      // Durante el vuelo hacia/desde la pastilla de la colección
      // se dibuja la personita misma, encogiéndose/estirándose.
      flightShuttleBuilder: topProfileFlightShuttle,
      child: const ProfileGlassFace(),
    );
  }
}

class ProfileGlassFace extends ConsumerWidget {
  const ProfileGlassFace({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glassEnabled = ref.watch(glassActuallyEnabledProvider);
    final account = ref.watch(youTubeAccountProvider);
    final photoUrl = account.connected ? account.photoUrl : null;
    return MornyeGlassPress(
      radius: 24,
      child: GestureDetector(
        onTap: () => _openSettings(context, ref),
        child: Semantics(
          button: true,
          label: context.s.settings,
          child: MornyeGlass.navigation(
            radius: 24,
            blurEnabled: glassEnabled,
            child: SizedBox.square(
              dimension: 48,
              child: Center(
                child: photoUrl != null && photoUrl.isNotEmpty
                    ? AccountAvatar(photoUrl: photoUrl, size: 40)
                    : const Icon(CupertinoIcons.person, size: 26),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openSettings(BuildContext context, WidgetRef ref) {
    HapticFeedback.selectionClick();
    // Ajustes a pantalla completa: mientras la hoja está abierta el
    // shell esconde la barra inferior y la pastilla; al cerrarse
    // vuelven.
    final settingsOpen = ref.read(settingsOpenProvider.notifier);
    settingsOpen.set(true);
    unawaited(
      Navigator.of(context, rootNavigator: true)
          .push<void>(
            // 1.0.8+92: Ajustes entra deslizando con steady-start,
            // sin fundido de pantalla completa sobre el vidrio.
            SteadyPageRoute<void>(
              transitionDuration: const Duration(milliseconds: 340),
              reverseTransitionDuration: const Duration(milliseconds: 300),
              pageBuilder: (context, animation, secondaryAnimation) =>
                  const SettingsPage(),
              transitionsBuilder:
                  (context, animation, secondaryAnimation, child) {
                    return MornyeSlideTransition(
                      animation: animation,
                      begin: const Offset(0, 0.06),
                      child: child,
                    );
                  },
            ),
          )
          .then((_) => settingsOpen.set(false)),
    );
  }
}

/// Personita pegada arriba a la derecha, flotando sobre el
/// contenido que se desliza debajo (el vidrio lo difumina). Va en
/// Inicio, Biblioteca y Buscar, en el mismo sitio donde en
/// playlist/álbum/artista queda la pastilla compartir+•••, para
/// que al salir de la colección una se convierta en la otra.
/// En PC no va: Ajustes vive en la barra lateral.
class PinnedProfileButton extends StatelessWidget {
  const PinnedProfileButton({super.key});

  @override
  Widget build(BuildContext context) {
    if (isDesktopPlatform) return const SizedBox.shrink();
    return Positioned(
      top: MediaQuery.paddingOf(context).top + 8,
      right: 16,
      child: const ProfileGlassButton(),
    );
  }
}
