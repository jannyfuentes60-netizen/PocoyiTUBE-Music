// Copyright 2026 zarzet — SPDX-License-Identifier: LGPL-3.0-only
import 'package:flutter/foundation.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocoyitube_music/core/perf/adaptive_perf.dart';
import 'package:pocoyitube_music/core/theme/mornye_theme.dart';
import 'package:pocoyitube_music/widgets/glass_window_space.dart';

/// One bounded surface of the glass package at its premium quality. Callers
/// decide whether the device and the user's settings allow it.
class MornyeLiquidBackdrop extends ConsumerWidget {
  const MornyeLiquidBackdrop({
    super.key,
    required this.borderRadius,
    required this.child,
    this.tint,
    this.blurSigma,
    this.density = 1,
    this.veil = 1,
    this.interaction = false,
    this.progress = 1,
    this.refractionDepth = 0.30,
    this.refractiveIndex,
    this.chromaticAberration,
    this.pinch = 0,
    this.smoothCorners = false,
    this.highlightIntensity = 1,
  });

  /// The package's material for resting glass, calibrated against iOS 27.
  static LiquidGlassSettings material(Brightness brightness) =>
      brightness == Brightness.dark ? _dark : LiquidGlassSettings.ios27Light;

  // iOS turns the labels on dark glass dark over a bright backdrop. Mornye's
  // stay white, so its dark glass pulls a bright backdrop down further.
  static final _dark = LiquidGlassSettings.ios27Dark.copyWith(bodyShade: 0.55);

  /// The package keeps Windows and Linux off its refracting shaders, which
  /// their graphics layers compile slowly or not at all.
  ///
  /// +143: en Android el nivel adaptativo manda. Premium solo si
  /// los frames sobran para el presupuesto del panel; equilibrado
  /// y ahorro usan el shader ligero, que el paquete mide 5-10x
  /// más barato. La lente de interacción (chica, bajo el dedo)
  /// conserva premium: es la superficie focal.
  static GlassQuality qualityFor(PerfLevel level, {required bool interaction}) {
    if (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux) {
      return GlassQuality.standard;
    }
    if (interaction || level == PerfLevel.premium) {
      return GlassQuality.premium;
    }
    return GlassQuality.standard;
  }

  final BorderRadius borderRadius;

  /// Mornye's own color for the glass, laid over the backdrop exactly as
  /// given. Null keeps the material's color and body.
  final Color? tint;

  /// Null keeps the material's blur.
  final double? blurSigma;

  /// How much of the material's frost stays: 1 is the material as calibrated,
  /// less is clearer glass and 0 is glass with no frost at all.
  final double density;

  /// How much of the material's own color stays when there is no [tint].
  final double veil;
  final Widget child;

  /// A lens held over other glass, such as a selection under a finger. It
  /// comes in with [progress] and is absent at zero.
  final bool interaction;
  final double progress;
  final double refractionDepth;

  /// Null keeps the material's refractive index.
  final double? refractiveIndex;

  /// Colour fringes along the bend of a lens. Null keeps the material's.
  final double? chromaticAberration;

  /// How far a held lens draws its backdrop in from its ends, from 0 to 1.
  final double pinch;
  final bool smoothCorners;
  final double highlightIntensity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (interaction && progress <= 0) return child;
    final perfLevel = ref.watch(
      adaptivePerfProvider.select((stats) => stats.level),
    );
    final effect = interaction ? progress.clamp(0.0, 1.0) : 1.0;
    final base = interaction
        ? LiquidGlassSettings.ios27Indicator
        : material(Theme.of(context).brightness);
    final rim = MornyeTheme.glassOutlinesOf(context) ? highlightIntensity : 0.0;
    final tint = this.tint;
    return GlassWindowSpace(
      builder: (context, scale) {
        final radius = borderRadius.topLeft.x * scale;
        final settings = base.copyWith(
          visibility: effect,
          glassColor:
              tint ??
              (veil < 1
                  ? base.glassColor.withValues(alpha: base.glassColor.a * veil)
                  : null),
          // The adaptive body keeps the backdrop's brightness under a
          // tint, which would undo the dimming that keeps labels readable.
          bodyMode: tint == null ? base.bodyMode : GlassBodyMode.clear,
          blur:
              (blurSigma ?? base.blur) *
              scale *
              (perfLevel == PerfLevel.saver && !interaction ? 0.6 : 1),
          frost: base.frost * density * scale,
          thickness: base.thickness * scale * refractionDepth / 0.30,
          refractiveIndex: refractiveIndex,
          chromaticAberration: perfLevel == PerfLevel.saver && !interaction
              ? 0
              : chromaticAberration,
          rimLight: base.rimLight * rim,
          rimShade: base.rimShade * rim,
          // The caller draws one shadow for every glass level.
          shadow: const [],
        );
        // The caller has already weighed contrast against the user's settings.
        return GlassAccessibilityScope(
          reduceMotion: MornyeTheme.glassReduceMotionOf(context),
          reduceTransparency: false,
          child: AdaptiveGlass(
            quality: qualityFor(perfLevel, interaction: interaction),
            shape: smoothCorners
                ? LiquidRoundedSuperellipse(borderRadius: radius)
                : LiquidRoundedRectangle(borderRadius: radius),
            // The package's own switch pinches its lens the same way.
            settings: pinch > 0 ? settings.copyWithPinch(pinch) : settings,
            child: GlassWindowSpace.content(child: child),
          ),
        );
      },
    );
  }
}
