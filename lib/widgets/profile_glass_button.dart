import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/app_strings.dart';
import '../core/providers/providers.dart';
import '../features/settings/connections_screen.dart';
import '../features/settings/settings_screen.dart';
import 'desktop_platform.dart';
import 'mornye_chrome.dart';
import 'mornye_glass_press.dart';
import 'mornye_sheet.dart';

/// Etiqueta Hero compartida entre la personita pegada arriba en
/// Inicio/Biblioteca/Buscar y la pastilla compartir+••• de
/// playlist/álbum/artista: al entrar, la personita se estira a la
/// pastilla de dos botones; al salir, el botón de regresar se va
/// con la página y la pastilla se encoge de vuelta a la personita.
const String topProfileHeroTag = 'top-profile-actions';

/// Vuelo del Hero de arriba: solo se convierte en personita cuando
/// un extremo ES la personita (pestaña ↔ detalle). Entre menús
/// anidados (artista → álbum/single/EP y de regreso) los dos
/// extremos ya son botones pegados: se quedan los botones, sin
/// pasar por la foto de perfil en medio.
Widget topProfileFlightShuttle(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection flightDirection,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  bool isProfile(BuildContext heroContext) {
    final widget = heroContext.widget;
    return widget is Hero && widget.child is ProfileGlassFace;
  }

  if (!isProfile(fromHeroContext) && !isProfile(toHeroContext)) {
    final toWidget = toHeroContext.widget;
    if (toWidget is Hero) return RepaintBoundary(child: toWidget.child);
  }
  return const RepaintBoundary(child: ProfileGlassFace());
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
      showMornyeSheet<void>(
        context,
        glassEnabled: ref.read(glassActuallyEnabledProvider),
        fullScreen: true,
        child: const SettingsSheet(fullScreen: true),
      ).then((_) => settingsOpen.set(false)),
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
