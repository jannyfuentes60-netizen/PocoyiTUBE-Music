import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme/material_expressive_theme.dart';
import '../../core/theme/mornye_tokens.dart';
import '../../widgets/pocoyi_icon.dart';

/// Sliders del reproductor Mornye.
///
/// Seek (`mornye_player_slider.dart` + `playback_seek_slider.dart`):
/// pista de 6 dp SIN perilla en ningún estado, banda táctil de 44 dp,
/// inset horizontal 8, activo onSurface, inactivo onSurface 0.18. El
/// vídeo lo confirma: la pista es una cápsula lisa, sin círculo. El
/// `Slider` de Material de la 3.3 (track 4 + perilla 10 dp) no era
/// Mornye: se fue.
///
/// Volumen (`player_volume_control.dart:215-278`): pista sin perilla,
/// alto 44 dp, track 6 dp, activo blanco 0.70, inactivo blanco 0.12,
/// bocinas 16 dp alfa 0.54 a los lados.
///
/// El seek confirma al soltar (`onChangeEnd`); el volumen cambia en
/// vivo (es el volumen de la app, no del sistema).
class MornyeSeekSlider extends StatelessWidget {
  const MornyeSeekSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
  });

  /// Fracción 0..1.
  final double value;

  /// Se llama en vivo mientras se arrastra o se toca.
  final ValueChanged<double> onChanged;

  /// Se llama al empezar el gesto.
  final ValueChanged<double>? onChangeStart;

  /// Se llama al soltar (confirmar el valor).
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    if (isMaterialExpressive(context)) {
      return RepaintBoundary(
        child: SizedBox(
          height: 48,
          child: Slider(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            value: value.clamp(0.0, 1.0),
            onChanged: onChanged,
            onChangeStart: onChangeStart,
            onChangeEnd: onChangeEnd,
          ),
        ),
      );
    }
    final colorScheme = Theme.of(context).colorScheme;
    // +116: la posición actualiza el slider en vivo; su capa no
    // ensucia la del reproductor (portada/vidrio).
    return RepaintBoundary(
      child: SizedBox(
        height: 44,
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 6,
            trackShape: const RoundedRectSliderTrackShape(),
            activeTrackColor: colorScheme.onSurface,
            inactiveTrackColor: colorScheme.onSurface.withValues(alpha: 0.18),
            thumbShape: SliderComponentShape.noThumb,
            overlayShape: SliderComponentShape.noOverlay,
          ),
          child: Slider(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            value: value.clamp(0.0, 1.0),
            onChanged: onChanged,
            onChangeStart: onChangeStart,
            onChangeEnd: onChangeEnd,
          ),
        ),
      ),
    );
  }
}

/// Volumen del reproductor Mornye (pista sin perilla, 44 dp de alto).
class MornyeVolumeSlider extends StatelessWidget {
  const MornyeVolumeSlider({
    super.key,
    required this.value,
    required this.onChanged,
  });

  /// Fracción 0..1.
  final double value;

  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: MornyePlayer.volumeHeight,
        child: Row(
          children: <Widget>[
            PocoyiIcon(
              CupertinoIcons.speaker_fill,
              size: 16,
              color: isMaterialExpressive(context)
                  ? Theme.of(context).colorScheme.onSurfaceVariant
                  : Colors.white.withValues(alpha: 0.54),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SliderTheme(
                data: isMaterialExpressive(context)
                    ? SliderTheme.of(context)
                    : SliderTheme.of(context).copyWith(
                        trackHeight: MornyePlayer.volumeTrackHeight,
                        trackShape: const RoundedRectSliderTrackShape(),
                        activeTrackColor: Colors.white.withValues(alpha: 0.70),
                        inactiveTrackColor: Colors.white.withValues(
                          alpha: 0.12,
                        ),
                        thumbShape: SliderComponentShape.noThumb,
                        overlayShape: SliderComponentShape.noOverlay,
                      ),
                child: Slider(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  value: value.clamp(0.0, 1.0),
                  onChanged: onChanged,
                ),
              ),
            ),
            const SizedBox(width: 10),
            PocoyiIcon(
              CupertinoIcons.speaker_3_fill,
              size: 16,
              color: isMaterialExpressive(context)
                  ? Theme.of(context).colorScheme.onSurfaceVariant
                  : Colors.white.withValues(alpha: 0.54),
            ),
          ],
        ),
      ),
    );
  }
}
