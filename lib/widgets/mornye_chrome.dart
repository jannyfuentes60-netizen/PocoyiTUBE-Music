// Copyright 2026 zarzet — SPDX-License-Identifier: LGPL-3.0-only
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocoyitube_music/core/providers/runtime_profile_provider.dart';

import '../core/perf/adaptive_perf.dart';

import 'package:pocoyitube_music/core/theme/material_expressive_theme.dart';
import 'package:pocoyitube_music/core/theme/mornye_theme.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:pocoyitube_music/widgets/desktop_platform.dart';
import 'package:pocoyitube_music/widgets/mornye_glass_press.dart';
import 'package:pocoyitube_music/widgets/mornye_selection_pill.dart';
import 'package:pocoyitube_music/widgets/mornye_liquid_backdrop.dart';
import 'package:pocoyitube_music/widgets/mornye_squircle_border.dart';
import 'package:pocoyitube_music/widgets/native_ios_glass.dart';

import 'pocoyi_icon.dart';

class MornyeSegmentedControl extends ConsumerWidget {
  const MornyeSegmentedControl({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.samplesBackdrop = true,
    this.compact = false,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  /// See [MornyeGlass.samplesBackdrop].
  final bool samplesBackdrop;

  /// A pointer-sized control for a desktop toolbar, 36 tall.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    // At least 56 so each segment keeps a 48 dp target inside the pill inset.
    final height = compact
        ? scaler.scale(36)
        : (scaler.scale(15) + 36).clamp(56.0, double.infinity);
    final contrastBlocked = ref.watch(
      mornyeGlassContrastBlockedProvider(MediaQuery.highContrastOf(context)),
    );
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 0 : 8),
      child: SizedBox(
        height: height,
        child: MornyeGlassPress(
          radius: height / 2,
          child: MornyeGlass.navigation(
            blurEnabled: ref.watch(mornyeBlurEnabledProvider),
            radius: height / 2,
            samplesBackdrop: samplesBackdrop,
            child: MornyeSelectionPill(
              contrastBlocked: contrastBlocked,
              // The held lens follows a finger. A click never holds it, and
              // over an opaque toolbar it only refracts a flat fill, so desktop
              // skips it.
              liquidInteraction:
                  !isDesktopPlatform &&
                  ref.watch(mornyeBlurEnabledProvider) &&
                  MornyeTheme.glassClarityOf(context) > 0.2,
              labels: labels,
              selectedIndex: selectedIndex,
              onChanged: onChanged,
              padding: EdgeInsets.all(compact ? 3 : 4),
              itemBuilder: (context, index, selected) => Center(
                child: Text(
                  labels[index],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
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

/// Shared material for panels, menus, dialogs and floating sheets.
class MornyeGlassPanel extends ConsumerWidget {
  const MornyeGlassPanel({
    super.key,
    required this.child,
    this.radius = 32,
    this.firstInGroup = true,
    this.lastInGroup = true,
    this.strongTint = false,
    this.tintOpacity,
    this.tintColor,
    this.blurEnabled = true,
    this.samplesBackdrop = true,
    this.refracts = true,
    this.highlightBorder = false,
    this.smoothCorners = false,
    this.highlightIntensity = 1,
    this.glassProgress = 1,
    this.darkVeil = 0.35,
  });

  const MornyeGlassPanel.overlay({
    super.key,
    required this.child,
    this.radius = 32,
    this.firstInGroup = true,
    this.lastInGroup = true,
    this.tintOpacity = 0.52,
    this.tintColor,
    this.blurEnabled = true,
    this.samplesBackdrop = true,
    this.refracts = true,
    this.highlightBorder = false,
    this.smoothCorners = false,
    this.highlightIntensity = 1,
    this.glassProgress = 1,
    // 1.0.6+61: menús flotantes con MÁS vidrio y menos opacos
    // (antes tinte 0.78 + velo negro 0.35 = casi sólido). Tinte
    // 0.52 y velo 0.12: se ve el fondo desenfocado a través del
    // menú, como el vidrio de navegación de Mornye (0.36 oscuro),
    // sin perder legibilidad del texto.
    this.darkVeil = 0.12,
  }) : strongTint = true;

  /// A computer's panel: tinted nearly solid and without the lens, which
  /// lets the page through whatever its tint, so its text reads over a
  /// colorful page.
  const MornyeGlassPanel.desktopPanel({
    super.key,
    required this.child,
    this.radius = 28,
  }) : firstInGroup = true,
       lastInGroup = true,
       strongTint = true,
       tintOpacity = desktopPanelTint,
       tintColor = null,
       blurEnabled = true,
       samplesBackdrop = true,
       refracts = false,
       highlightBorder = false,
       smoothCorners = false,
       highlightIntensity = 1,
       glassProgress = 1,
       darkVeil = 0.35;

  /// The [tintOpacity] of a computer's panel.
  static const double desktopPanelTint = 1;

  final Widget child;
  final double radius;
  final bool firstInGroup;
  final bool lastInGroup;
  final bool strongTint;
  final double? tintOpacity;
  final Color? tintColor;
  final bool blurEnabled;

  /// See [MornyeGlass.samplesBackdrop].
  final bool samplesBackdrop;

  /// See [MornyeGlass.refracts].
  final bool refracts;
  final bool highlightBorder;
  final bool smoothCorners;
  final double highlightIntensity;
  final double glassProgress;

  /// Velo negro bajo el tinte en tema oscuro (ver MornyeGlass).
  final double darkVeil;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MornyeGlass.navigation(
      refracts: refracts,
      radius: radius,
      firstInGroup: firstInGroup,
      lastInGroup: lastInGroup,
      strongTint: strongTint,
      tintOpacity: tintOpacity,
      tintColor: tintColor,
      blurEnabled: blurEnabled && ref.watch(mornyeBlurEnabledProvider),
      samplesBackdrop: samplesBackdrop,
      highlightBorder: highlightBorder,
      smoothCorners: smoothCorners,
      highlightIntensity: highlightIntensity,
      glassProgress: glassProgress,
      darkVeil: darkVeil,
      // Tile ink must paint above the glass tint rather than beneath it.
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// Bounded glass: Impeller lenses refract a blurred backdrop, while frosted
/// surfaces share ordinary blur passes. Foreground content stays above glass.
class MornyeGlass extends ConsumerWidget {
  const MornyeGlass.navigation({
    super.key,
    required this.child,
    required this.blurEnabled,
    this.radius = 32,
    this.firstInGroup = true,
    this.lastInGroup = true,
    this.strongTint = false,
    this.tintOpacity,
    this.tintColor,
    this.samplesBackdrop = true,
    this.refracts = true,
    this.highlightBorder = false,
    this.refractionDepth = 0.30,
    this.smoothCorners = false,
    this.highlightIntensity = 1,
    this.glassProgress = 1,
    this.darkVeil = 0.35,
    this.nativeOnIos = false,
  });

  // Quantized and shared across surfaces. Avoid composed color filters and
  // rebuilding a Gaussian filter for each clarity-slider animation frame.
  // Sigmas exactos de Mornye (mornye_chrome.dart): [2, 3, 6, 16].
  // [claridad alta, FROST, liquid sin lente, claridad baja]
  static const _blurSigmas = [2.0, 3.0, 6.0, 16.0];
  static final _blurs = [
    for (final sigma in _blurSigmas)
      ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
  ];

  // The lens softens the backdrop with its frost; this blur adds to it as the
  // clarity setting falls below its default.
  static const _tintedLensBlur = 6.0;

  // The clearest setting drops the material's frost. This plain blur stands
  // in for it, so text passing under a bar does not print through its labels.
  static const _clearLensBlur = 3.0;

  // How much of the material's own color the clearest setting keeps.
  static const _clearVeil = 0.6;

  // A colored tint is a meaning, such as a state, and stays at every clarity.
  // A neutral one is only density, which the material sets by itself.
  static bool _isColored(Color? tint) {
    if (tint == null) return false;
    final channels = [tint.r, tint.g, tint.b]..sort();
    return channels.last - channels.first > 0.08;
  }

  /// Host tests cannot run shader filters; this lets them build the lens.
  @visibleForTesting
  static bool? debugShaderFilterSupport;

  /// Whether this device can draw a lens, honoring the test override.
  static bool get shaderFiltersSupported =>
      debugShaderFilterSupport ?? ImageFilter.isShaderFilterSupported;

  final Widget child;
  final bool blurEnabled;
  final double radius;
  final bool firstInGroup;
  final bool lastInGroup;
  final bool strongTint;
  final double? tintOpacity;
  final Color? tintColor;

  /// Paint the edge above the fill so tinted popovers retain a visible rim.
  final bool highlightBorder;
  final double refractionDepth;
  final bool smoothCorners;
  final double highlightIntensity;

  /// Reveal glass through its tint, without isolating the backdrop in opacity.
  final double glassProgress;

  /// Alfa del velo negro que acota fondos claros en tema oscuro.
  /// 0.35 por defecto (chrome); los menús flotantes pasan 0.12 para
  /// que se vea más el vidrio y menos una placa opaca (1.0.6+61).
  final double darkVeil;

  /// iPhone: usar el Liquid Glass nativo de Apple (UIGlassEffect,
  /// iOS 26+) en esta superficie clave en vez del vidrio Mornye.
  final bool nativeOnIos;

  /// Plain-page surfaces keep their tint without filtering a uniform backdrop.
  final bool samplesBackdrop;

  /// False for a surface as large as a sheet, which blurs its backdrop
  /// instead: the lens costs by the pixel on every frame.
  final bool refracts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // +120 Material: toda superficie que en vidrio era glass pasa
    // a contenedor tonal Material (sin blur, borde ni sombra de
    // vidrio), con radio expressive según tamaño.
    if (isMaterialExpressive(context)) {
      final scheme = Theme.of(context).colorScheme;
      return Material(
        color: tintColor ?? scheme.surfaceContainerHigh,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: firstInGroup
                ? Radius.circular(radius.clamp(0, 28))
                : Radius.zero,
            bottom: lastInGroup
                ? Radius.circular(radius.clamp(0, 28))
                : Radius.zero,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final clarity = MornyeTheme.glassClarityOf(context);
    final level = ref.watch(mornyeGlassLevelProvider);
    final reveal = glassProgress.clamp(0.0, 1.0);
    final translucent =
        reveal > 0 &&
        blurEnabled &&
        level != MornyeGlassLevel.flat &&
        clarity > 0 &&
        !ref.watch(
          mornyeGlassContrastBlockedProvider(
            MediaQuery.highContrastOf(context),
          ),
        );
    final dark = scheme.brightness == Brightness.dark;
    final outlines = MornyeTheme.glassOutlinesOf(context);
    final shape = BorderRadius.vertical(
      top: firstInGroup ? Radius.circular(radius) : Radius.zero,
      bottom: lastInGroup ? Radius.circular(radius) : Radius.zero,
    );
    var tint = scheme.surfaceContainerHigh;
    if (translucent) {
      final artworkTint = Theme.of(context)
          .extension<MornyeTheme>()
          ?.chromeSurface;
      var tintSource =
          tintColor ?? (dark ? scheme.surfaceContainerHigh : Colors.white);
      var opacity = tintOpacity ?? (strongTint ? 0.80 : 0.60);
      if (tintColor == null && artworkTint != null) {
        // The artwork color is already known; retain its hue with a richer
        // tint instead of a saturation filter over changing page content.
        final hsl = HSLColor.fromColor(scheme.surfaceContainerHigh);
        final coverTint = hsl
            .withSaturation((hsl.saturation * 1.6).clamp(0, 1))
            .toColor();
        tintSource = dark
            ? coverTint
            : Color.lerp(Colors.white, coverTint, 0.15)!;
        opacity = opacity.clamp(0.60, 1.0);
      }
      // Light glass needs a white veil over saturated or dark artwork.
      // Keep this in the existing fill so whitening adds no backdrop pass.
      var baseTint = tintSource.withValues(
        alpha: dark ? opacity * 0.82 : (opacity * 0.88).clamp(0.50, 1.0),
      );
      if (dark) {
        // Bound bright artwork with paint instead of filtering backdrop luma.
        baseTint = Color.alphaBlend(
          baseTint,
          Colors.black.withValues(alpha: darkVeil),
        );
      }
      // Let the upper end of the clarity slider reveal more of the page. Keep
      // the tinted endpoint opaque and the single-pass blur budget unchanged.
      final tintStrength = (1 - clarity) * (1 - clarity);
      tint = Color.alphaBlend(
        scheme.surfaceContainerHigh.withValues(alpha: tintStrength),
        baseTint,
      );
    }
    final insideGlass =
        context.dependOnInheritedWidgetOfExactType<_GlassBackdropScope>() !=
        null;
    // At low clarity the tint obscures almost all detail. In particular, 10%
    // must not suddenly enable backdrop sampling on a mid-range GPU.
    final blurThreshold = level == MornyeGlassLevel.frosted ? 0.5 : 0.2;
    // +143 capas: en equilibrado/ahorro las superficies agrupadas
    // (filas de una lista, no la focal) dejan de muestrear el
    // fondo: conservan tinte, borde y sombra, pero ya no pagan
    // una pasada de blur por superficie sobre contenido que se
    // desliza. Una sola capa compartida (la focal) muestrea.
    final perfLevel = ref.watch(
      adaptivePerfProvider.select((stats) => stats.level),
    );
    final focalSurface = firstInGroup && lastInGroup;
    final rasterMode = glassRasterMode(
      perfLevel,
      focal: focalSurface,
      interaction: false,
    );
    final sampleBackdrop =
        translucent &&
        samplesBackdrop &&
        !insideGlass &&
        clarity > blurThreshold &&
        rasterMode != GlassRasterMode.tintOnly;
    // 1.0.3: el vidrio NO se degrada al deslizar. Antes, mientras
    // había scroll, la lente premium se apagaba y quedaba un blur
    // plano sin borde 3D; al soltar volvía la lente y el brillo
    // saltaba ("se ve feo así"). Mornye no cambia el material con
    // el gesto: la lente, su borde y su brillo son los mismos
    // deslizando y en reposo, con los valores exactos de Mornye.
    final useLens =
        rasterMode == GlassRasterMode.lens &&
        refracts &&
        sampleBackdrop &&
        firstInGroup &&
        lastInGroup &&
        level == MornyeGlassLevel.liquid &&
        shaderFiltersSupported;
    // Clear glass softens the backdrop less. Keep the mid-range fallback at
    // its small blur budget, and reuse these filters in the lens renderer too.
    final filterIndex =
        perfLevel == PerfLevel.saver || level == MornyeGlassLevel.frosted
        ? 1
        : clarity >= 0.9
        ? 0
        : clarity >= 0.6
        ? 2
        : 3;
    // At the default clarity the lens is the glass package's iOS 27 material
    // untouched. Lower clarity lays Mornye's tint into it, higher thins it.
    final material = MornyeLiquidBackdrop.material(scheme.brightness);
    const rest = kDefaultMornyeGlassClarity;
    final tinted = ((rest - clarity) / (rest - 0.2)).clamp(0.0, 1.0);
    final thinned = ((clarity - rest) / (1 - rest)).clamp(0.0, 1.0);
    final ownMaterial = useLens && !strongTint && !_isColored(tintColor);
    final cleared = ownMaterial ? thinned : 0.0;
    final fill = Color.lerp(
      scheme.surfaceContainerHigh,
      ownMaterial ? Color.lerp(material.glassColor, tint, tinted) : tint,
      reveal,
    )!;
    final squircle = smoothCorners && firstInGroup && lastInGroup;
    // Child controls paint on this surface; never re-blur their parent.
    final content = _GlassBackdropScope(child: child);
    final surface = DecoratedBox(
      decoration: squircle
          ? ShapeDecoration(color: fill, shape: MornyeSquircleBorder(radius))
          : BoxDecoration(color: fill, borderRadius: shape),
      child: content,
    );
    // Sombra exacta de Mornye: negro 0.14 oscuro / 0.08 claro,
    // blur 8, offset (0, 2).
    // +146: sombra outer con blur por superficie es raster puro;
    // en Ahorro se apaga y en Equilibrado se acorta. El borde
    // rim conserva la definición premium.
    final ownShadows = perfLevel == PerfLevel.saver
        ? const <BoxShadow>[]
        : [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.14 : 0.08),
              blurRadius: perfLevel == PerfLevel.balanced ? 4 : 8,
              blurStyle: BlurStyle.outer,
              offset: const Offset(0, 2),
            ),
          ];
    // The lens takes its material's shadow, which the dark material lacks.
    final shadows = !firstInGroup || !lastInGroup
        ? null
        : !useLens
        ? ownShadows
        : BoxShadow.lerpList(ownShadows, [
            for (final shadow in material.shadow ?? const <BoxShadow>[])
              BoxShadow(
                color: shadow.color,
                blurRadius: shadow.blurRadius,
                blurStyle: BlurStyle.outer,
                offset: shadow.offset,
              ),
          ], reveal);
    // The lens tints, blurs and clips by itself, and reads the backdrop with
    // its group (`GlassBackdropGroup`) or alone.
    final lens = useLens
        ? MornyeLiquidBackdrop(
            borderRadius: shape,
            tint: ownMaterial && tinted == 0 && reveal == 1 ? null : fill,
            // 5.7: material exacto de Mornye, sin los desvíos de la
            // 5.5 (blur x0.75, densidad 0.85, índice 1.30, franja
            // 0.015): blur/frost/índice/franja del preset iOS 27.
            blurSigma: tinted > 0
                ? lerpDouble(material.blur, _tintedLensBlur, tinted)
                : lerpDouble(material.blur, _clearLensBlur, cleared),
            density: 1 - cleared,
            veil: lerpDouble(1, _clearVeil, cleared)!,
            refractionDepth: refractionDepth * reveal,
            smoothCorners: squircle,
            highlightIntensity: highlightIntensity * reveal,
            child: content,
          )
        : null;
    final backdrop =
        lens ??
        (sampleBackdrop
            ? BackdropFilter.grouped(
                filter: _blurs[filterIndex],
                child: surface,
              )
            : surface);
    // iPhone + superficie clave: Liquid Glass nativo de Apple
    // (UIGlassEffect en iOS 26+, material del sistema antes). El
    // contenido Flutter va encima; la vista nativa no toca gestos.
    if (nativeOnIos && useNativeIosGlass && translucent && reveal > 0.5) {
      return DecoratedBox(
        decoration: BoxDecoration(borderRadius: shape, boxShadow: shadows),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: NativeIosGlass(radius: radius, dark: dark),
            ),
            content,
          ],
        ),
      );
    }
    return DecoratedBox(
      decoration: squircle
          ? ShapeDecoration(
              shape: MornyeSquircleBorder(radius),
              shadows: shadows,
            )
          : BoxDecoration(borderRadius: shape, boxShadow: shadows),
      child: CustomPaint(
        // The optical lens already draws its own rim. Avoid a second dark
        // contact stroke on top, particularly visible against light pages.
        foregroundPainter: outlines && (!useLens || highlightBorder)
            ? _MornyeGlassRim(
                shape: shape,
                firstInGroup: firstInGroup,
                lastInGroup: lastInGroup,
                illuminated: translucent && (!useLens || highlightBorder),
                emphasized: highlightBorder,
                dark: dark,
                smoothCorners: squircle,
                highlightIntensity: highlightIntensity * reveal,
              )
            : null,
        // +146: la lente ya recorta su forma; un ClipRRect encima
        // forzaba saveLayer por superficie y por frame.
        child: lens != null
            ? backdrop
            : squircle
            ? ClipPath.shape(
                shape: MornyeSquircleBorder(radius),
                child: backdrop,
              )
            : ClipRRect(borderRadius: shape, child: backdrop),
      ),
    );
  }
}

class _GlassBackdropScope extends InheritedWidget {
  const _GlassBackdropScope({required super.child});

  @override
  bool updateShouldNotify(_GlassBackdropScope oldWidget) => false;
}

/// Subtle edge definition without another offscreen layer or backdrop read.
class _MornyeGlassRim extends CustomPainter {
  const _MornyeGlassRim({
    required this.shape,
    required this.firstInGroup,
    required this.lastInGroup,
    required this.illuminated,
    required this.emphasized,
    required this.dark,
    required this.smoothCorners,
    required this.highlightIntensity,
  });

  final BorderRadius shape;
  final bool firstInGroup;
  final bool lastInGroup;
  final bool illuminated;
  final bool emphasized;
  final bool dark;
  final bool smoothCorners;
  final double highlightIntensity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final bounds = Offset.zero & size;
    final outline = shape.toRRect(
      Rect.fromLTRB(
        0,
        firstInGroup ? 0 : -2,
        size.width,
        lastInGroup ? size.height : size.height + 2,
      ),
    );
    canvas.save();
    canvas.clipRect(bounds);
    void stroke(double inset, Paint paint) {
      if (smoothCorners) {
        canvas.drawPath(
          MornyeSquircleBorder(
            (shape.topLeft.x - inset).clamp(0, double.infinity),
          ).getOuterPath(bounds.deflate(inset)),
          paint,
        );
      } else {
        canvas.drawRRect(outline.deflate(inset), paint);
      }
    }

    stroke(
      0.25,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        // A thin contact edge must not paint a shadow under the whole glass.
        ..color = Colors.black.withValues(alpha: dark ? 0.5 : 0.16),
    );
    if (illuminated) {
      stroke(
        0.8,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = emphasized ? 1.1 : 0.8
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 0.14, 0.5, 0.86, 1],
            colors:
                [
                      firstInGroup
                          ? Color(emphasized ? 0x99ffffff : 0x55ffffff)
                          : Colors.transparent,
                      Color(emphasized ? 0x26ffffff : 0x0dffffff),
                      const Color(0x0a000000),
                      Color(emphasized ? 0x20ffffff : 0x0dffffff),
                      lastInGroup
                          ? Color(emphasized ? 0x66ffffff : 0x33ffffff)
                          : Colors.transparent,
                    ]
                    .map(
                      (color) =>
                          color.withValues(alpha: color.a * highlightIntensity),
                    )
                    .toList(),
          ).createShader(bounds),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MornyeGlassRim oldDelegate) =>
      shape != oldDelegate.shape ||
      firstInGroup != oldDelegate.firstInGroup ||
      lastInGroup != oldDelegate.lastInGroup ||
      illuminated != oldDelegate.illuminated ||
      emphasized != oldDelegate.emphasized ||
      smoothCorners != oldDelegate.smoothCorners ||
      highlightIntensity != oldDelegate.highlightIntensity ||
      dark != oldDelegate.dark;
}

/// A searchable category chip; callers supply any glass around it.
class MornyeFilterChip extends StatelessWidget {
  const MornyeFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.tonal = true,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    if (isMaterialExpressive(context)) {
      return FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: onTap == null ? null : (_) => onTap!(),
        avatar: icon == null ? null : PocoyiIcon(icon, size: 18),
        showCheckmark: true,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final content = Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      child: Material(
        color: !tonal
            ? Colors.transparent
            : selected
            ? scheme.primary.withValues(alpha: 0.12)
            : MornyeTheme.controlFill(context, enabled: onTap != null),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  PocoyiIcon(icon, size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                ],
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: selected ? scheme.primary : scheme.onSurface,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return MornyeGlassPress(
      radius: 24,
      enabled: onTap != null,
      child: ClipRRect(borderRadius: BorderRadius.circular(24), child: content),
    );
  }
}

/// Stub local de Mornye `AnimatedBadge` (`widgets/animation_utils.dart`,
/// no vendoreado): muestra el contador sin la animación de rebote.
/// Android only; el resto del icono es el de Mornye.
class AnimatedBadge extends StatelessWidget {
  const AnimatedBadge({super.key, required this.count, required this.child});

  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Badge(isLabelVisible: count > 0, label: Text('$count'), child: child);
}

class MornyeNavigationIcon extends StatelessWidget {
  const MornyeNavigationIcon({
    super.key,
    required this.icon,
    required this.badgeCount,
  });

  final IconData icon;
  final int badgeCount;

  @override
  Widget build(BuildContext context) => AnimatedBadge(
    count: badgeCount,
    child: Badge(
      isLabelVisible: badgeCount > 0,
      label: Text('$badgeCount'),
      child: MornyeSelectionForeground(child: PocoyiIcon(icon)),
    ),
  );
}

class MornyeTabBar extends ConsumerWidget {
  const MornyeTabBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    required this.blurEnabled,
    this.liquidGlass = true,
    this.hiddenIconIndices = const {},
    this.contentOpacity = const AlwaysStoppedAnimation(1),
    this.fold = const AlwaysStoppedAnimation(0),
  });

  /// Side of the circle the glass folds into.
  static const double foldedSize = 52;

  final List<NavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool blurEnabled;
  final bool liquidGlass;
  final Set<int> hiddenIconIndices;

  /// Fade only the foreground so the backdrop can keep sampling the page.
  final Animation<double> contentOpacity;

  /// From 0, the full bar, to 1, the glass narrowed into a leading circle of
  /// [foldedSize]. It may overshoot, which makes the shape wobble as it lands.
  final Animation<double> fold;

  /// The floating layout also supplies the coordinates for collapsing icons.
  static bool usesLiquidGlass(
    BuildContext context, {
    required bool blurEnabled,
    required bool liquidGlass,
    required bool contrastBlocked,
  }) =>
      blurEnabled &&
      liquidGlass &&
      MornyeTheme.glassClarityOf(context) > 0 &&
      !MediaQuery.disableAnimationsOf(context) &&
      !contrastBlocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    // La pestaña activa es ROJA en el video (acento rojo de Mornye),
    // no el primary blanco/negro de la paleta Pocoyi.
    final accent = MornyeRed.redOf(context);
    final contrastBlocked = ref.watch(
      mornyeGlassContrastBlockedProvider(MediaQuery.highContrastOf(context)),
    );
    final floating = usesLiquidGlass(
      context,
      blurEnabled: blurEnabled,
      liquidGlass: liquidGlass,
      contrastBlocked: contrastBlocked,
    );
    return Padding(
      padding: EdgeInsets.symmetric(vertical: floating ? 8 : 0),
      child: MornyeSelectionPill(
        contrastBlocked: contrastBlocked,
        selectionColor: accent,
        // A dark well keeps the accent glyph readable on dark glass.
        restingFill: scheme.brightness == Brightness.dark
            ? Colors.black.withValues(alpha: 0.42)
            : null,
        maskItemForeground: false,
        liquidInteraction:
            blurEnabled && MornyeTheme.glassClarityOf(context) > 0.2,
        labels: [for (final destination in destinations) destination.label],
        selectedIndex: selectedIndex,
        onChanged: onSelected,
        padding: EdgeInsets.symmetric(
          horizontal: floating ? 6 : 5,
          vertical: 5,
        ),
        interactionBuilder: (context, progress, child) => Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              // Only the capsule projects forward. Icons, labels and touch
              // coordinates stay fixed, and collapse never fades the backdrop.
              child: Transform.scale(
                scaleX: 1 + 0.025 * progress,
                scaleY: 1 + 0.06 * progress,
                child: LayoutBuilder(
                  builder: (context, constraints) => AnimatedBuilder(
                    animation: fold,
                    builder: (context, _) {
                      final amount = fold.value;
                      return Align(
                        alignment: AlignmentDirectional.bottomStart,
                        child: SizedBox(
                          width: lerpDouble(
                            constraints.maxWidth,
                            foldedSize,
                            amount,
                          ),
                          height: lerpDouble(
                            constraints.maxHeight,
                            foldedSize,
                            amount,
                          ),
                          child: MornyeGlass.navigation(
                            blurEnabled: blurEnabled,
                            tintOpacity: MornyeTheme.navigationOpacity(context),
                            refractionDepth: 0.45 + 0.15 * progress,
                            radius: lerpDouble(32, foldedSize / 2, amount)!,
                            child: const SizedBox.expand(),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            // The selection lens can swell beyond the capsule's clip.
            FadeTransition(opacity: contentOpacity, child: child),
          ],
        ),
        itemBuilder: (context, index, selected) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: floating ? 0 : 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconTheme(
                  data: IconThemeData(
                    size: 25,
                    color: selected ? accent : scheme.onSurface,
                  ),
                  child: Opacity(
                    opacity: hiddenIconIndices.contains(index) ? 0 : 1,
                    child: destinations[index].icon is MornyeNavigationIcon
                        ? destinations[index].icon
                        : MornyeSelectionForeground(
                            child: destinations[index].icon,
                          ),
                  ),
                ),
                const SizedBox(height: 2),
                MornyeSelectionForeground(
                  child: Text(
                    destinations[index].label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontSize: floating ? 11 : null,
                      fontWeight: FontWeight.w600,
                      color: selected ? accent : scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Switch estilo iOS 27 (BitChord `IosSwitch.kt`, GPL-3.0 — valores de
/// diseño copiados, código reescrito en Flutter; no es el
/// `CupertinoSwitch` de Flutter, que mide 51×31 y no calca el de
/// BitChord).
///
/// * Pista (track): cápsula de 64 × 28; pulgar (thumb): píldora blanca
///   de 40 × 24 con 2 de margen y sombra de 2.
/// * Encendido: verde iOS fijo, haga lo que haga el acento del tema —
///   claro `#34C759`, oscuro `#30D158`. Apagado: gris `#8E8E93` con
///   alfa 0.22 (claro) / 0.36 (oscuro).
/// * El pulgar recorre 20 dp (64 − 40 − 2·2) con el spring de posición
///   de BitChord (damping 0.78, stiffness 700, masa 1) y al presionarlo
///   se estira 1.18 en X desde el borde que abandona.
/// * Área táctil mínima de 48 de alto alrededor de la cápsula, como el
///   Switch de Material 3. Deshabilitado: alfa 0.45.
Widget _maybeOpacity(double opacity, Widget child) =>
    opacity >= 0.999 ? child : Opacity(opacity: opacity, child: child);

class Ios27Switch extends StatefulWidget {
  const Ios27Switch({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;

  @override
  State<Ios27Switch> createState() => _Ios27SwitchState();
}

class _Ios27SwitchState extends State<Ios27Switch>
    with SingleTickerProviderStateMixin {
  static const double _trackWidth = 64;
  static const double _trackHeight = 28;
  static const double _thumbWidth = 40;
  static const double _thumbHeight = 24;
  static const double _thumbPadding = 2;
  // Recorrido del pulgar: 64 − 40 − 2·2 = 20.
  static const double _travel = _trackWidth - _thumbWidth - _thumbPadding * 2;

  late final AnimationController _position;
  bool _pressed = false;
  bool _dragging = false;
  double _releaseVelocity = 0;

  @override
  void initState() {
    super.initState();
    _position = AnimationController.unbounded(vsync: this)
      ..value = widget.value ? 1.0 : 0.0;
  }

  @override
  void didUpdateWidget(Ios27Switch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) {
      _position.animateWith(
        SpringSimulation(
          SpringDescription.withDampingRatio(
            mass: 1,
            stiffness: 700,
            ratio: 0.78,
          ),
          _position.value,
          widget.value ? 1.0 : 0.0,
          _releaseVelocity,
        ),
      );
      _releaseVelocity = 0;
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  void _toggle() {
    if (widget.enabled && widget.onChanged != null) {
      widget.onChanged!(!widget.value);
    }
  }

  void _animateTo(bool value, double velocity) {
    _position.animateWith(
      SpringSimulation(
        SpringDescription.withDampingRatio(
          mass: 1,
          stiffness: 700,
          ratio: 0.78,
        ),
        _position.value,
        value ? 1.0 : 0.0,
        velocity,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isMaterialExpressive(context)) {
      return Switch(
        value: widget.value,
        onChanged: widget.enabled ? widget.onChanged : null,
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ltr = Directionality.of(context) == TextDirection.ltr;
    final onColor = dark ? const Color(0xFF30D158) : const Color(0xFF34C759);
    final offColor = const Color(0xFF8E8E93)
        .withValues(alpha: dark ? 0.36 : 0.22);
    // El estiramiento crece desde el borde que el pulgar abandona:
    // encendido → derecha; apagado → izquierda (espejo en RTL).
    final checkedAtEnd = widget.value == ltr;
    final origin = checkedAtEnd ? Alignment.centerRight : Alignment.centerLeft;
    final track = AnimatedBuilder(
      animation: _position,
      builder: (context, child) {
        final t = _position.value.clamp(0.0, 1.0);
        return Container(
          width: _trackWidth,
          height: _trackHeight,
          decoration: BoxDecoration(
            color: Color.lerp(offColor, onColor, t),
            borderRadius: BorderRadius.circular(_trackHeight / 2),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Positioned(
                // Sin clamp: el overshoot del spring (~2%) mueve el
                // pulgar un poco más allá sin salirse de la pista.
                left: _thumbPadding + _travel * _position.value,
                top: _thumbPadding,
                width: _thumbWidth,
                height: _thumbHeight,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(
                    end: _dragging
                        ? 1.22
                        : _pressed
                        ? 1.18
                        : 1.0,
                  ),
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOut,
                  builder: (context, stretch, child) => Transform(
                    transform: Matrix4.diagonal3Values(stretch, 1, 1),
                    alignment: origin,
                    child: child,
                  ),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.all(
                        Radius.circular(_thumbHeight / 2),
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Color(0x40000000),
                          blurRadius: 2,
                          offset: Offset(0, 1),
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
    return Semantics(
      toggled: widget.value,
      enabled: widget.enabled,
      onTap: widget.enabled ? _toggle : null,
      child: _maybeOpacity(
        widget.enabled ? 1.0 : 0.45,
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          // Arrastre 1:1 como iOS/BitChord: el pulgar sigue el dedo
          // y al soltar decide por posición + velocidad, no solo tap.
          onHorizontalDragStart: widget.enabled
              ? (_) {
                  _dragging = true;
                  _position.stop();
                  setState(() => _pressed = true);
                }
              : null,
          onHorizontalDragUpdate: widget.enabled
              ? (details) {
                  final direction = ltr ? 1.0 : -1.0;
                  _position.value =
                      (_position.value + details.delta.dx * direction / _travel)
                          .clamp(-0.08, 1.08);
                }
              : null,
          onHorizontalDragEnd: widget.enabled
              ? (details) {
                  _dragging = false;
                  setState(() => _pressed = false);
                  final velocity =
                      details.velocity.pixelsPerSecond.dx *
                      (ltr ? 1.0 : -1.0) /
                      _travel;
                  final projected = _position.value + velocity * 0.12;
                  final target = projected >= 0.5;
                  if (target != widget.value && widget.onChanged != null) {
                    _releaseVelocity = velocity;
                    widget.onChanged!(target);
                  } else {
                    _animateTo(widget.value, velocity);
                  }
                }
              : null,
          onHorizontalDragCancel: widget.enabled
              ? () {
                  _dragging = false;
                  setState(() => _pressed = false);
                  _animateTo(widget.value, 0);
                }
              : null,
          // Área táctil mínima de 48 de alto (BitChord / M3).
          child: SizedBox(
            width: _trackWidth,
            height: 48,
            // +116: el spring del pulgar repinta solo su capa, no
            // la lista de Ajustes que lo contiene.
            child: Center(child: RepaintBoundary(child: track)),
          ),
        ),
      ),
    );
  }
}
