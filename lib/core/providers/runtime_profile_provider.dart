// Copyright 2026 zarzet — SPDX-License-Identifier: LGPL-3.0-only
//
// Providers de runtime de Mornye (`providers/runtime_profile_provider.dart`,
// commit a5ee06b1), adaptados a esta app.
//
// El original lee `settingsProvider` (forceBackdropBlur) y un perfil de
// runtime resuelto en `main.dart` (lowEndDevice, deviceSupports*). Aquí el
// perfil es el ajuste de vidrio del usuario (`glassModeProvider`,
// Ajustes → FULL / FROST / OFF) + `glassArmedProvider` (el vidrio solo se
// prende tras el primer frame, lección de la v1.12.0 Kotlin):
//   FULL  → liquid   (lente Impeller + blur)
//   FROST → frosted  (un blur de fondo, sin shader)
//   OFF   → flat     (tinte opaco, sin blur ni lente)
//
// `lowEndDeviceProvider` es false: el A07 no es arm32 y el modo OFF ya
// existe para quien quiera apagar el vidrio a mano.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/app_settings.dart';
import 'providers.dart';

/// True en hardware de gama baja (poca RAM; override desde main.dart).
final lowEndDeviceProvider = Provider<bool>((ref) => false);

/// Capacidad bruta del dispositivo (sin contar el ajuste del usuario).
final deviceSupportsBackdropBlurProvider = Provider<bool>((ref) => true);

/// Si la GPU aguanta el vidrio líquido (lente + artwork animado).
final deviceSupportsLiquidGlassProvider = Provider<bool>((ref) => true);

/// Si debe renderizarse blur de fondo: el default del dispositivo, o el
/// ajuste manual del usuario (aquí, el modo de vidrio).
final backdropBlurEnabledProvider = Provider<bool>(
  (ref) => ref.watch(mornyeBlurEnabledProvider),
);

/// Flutter también reporta el contraste medio de Android como contraste
/// alto. Se respeta salvo que el usuario fuerce el vidrio (modo FULL).
/// Solo controla superficies decorativas, nunca el texto.
final mornyeGlassContrastBlockedProvider = Provider.family<bool, bool>(
  (ref, highContrast) =>
      highContrast && ref.watch(glassModeProvider) != GlassMode.full,
);

/// Cuánto vidrio de Mornye renderiza el dispositivo.
enum MornyeGlassLevel {
  /// Superficies opacas; sin muestreo de fondo.
  flat,

  /// Superficies translúcidas sobre un blur de fondo; sin pases de shader.
  frosted,

  /// Refracción de fondo con Impeller, con blur como fallback.
  liquid,
}

final mornyeGlassLevelProvider = Provider<MornyeGlassLevel>((ref) {
  if (ref.watch(effectiveMaterialProvider)) {
    return MornyeGlassLevel.flat;
  }
  return switch (ref.watch(glassModeProvider)) {
    GlassMode.full => MornyeGlassLevel.liquid,
    GlassMode.frost => MornyeGlassLevel.frosted,
    GlassMode.off => MornyeGlassLevel.flat,
  };
});

/// Blur de fondo para superficies Mornye (frosted o liquid).
final mornyeBlurEnabledProvider = Provider<bool>(
  (ref) => ref.watch(mornyeGlassLevelProvider) != MornyeGlassLevel.flat,
);

/// Vidrio de mayor calidad (lente + efectos continuos).
final mornyeLiquidGlassProvider = Provider<bool>(
  (ref) => ref.watch(mornyeGlassLevelProvider) == MornyeGlassLevel.liquid,
);
