import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:pocoyitube_music/core/perf/adaptive_perf.dart';
import 'package:pocoyitube_music/widgets/mornye_liquid_backdrop.dart';

void main() {
  test('+143 nivel inicial por píxeles/segundo, no por chip', () {
    // Meizu Lucky 08: 1.5K a 144 Hz.
    expect(
      PerfGovernor.initialForDisplay(
        refreshRate: 144,
        widthPx: 1220,
        heightPx: 2712,
      ),
      PerfLevel.balanced,
    );
    // Moto G85 5G: 1080p a 120 Hz, Snapdragon 695.
    expect(
      PerfGovernor.initialForDisplay(
        refreshRate: 120,
        widthPx: 1080,
        heightPx: 2400,
      ),
      PerfLevel.balanced,
    );
    // Abuela Moto G 5G 2023: Snapdragon pero 720p a 120 Hz, fluida.
    expect(
      PerfGovernor.initialForDisplay(
        refreshRate: 120,
        widthPx: 720,
        heightPx: 1600,
      ),
      PerfLevel.premium,
    );
    expect(PerfGovernor(refreshRate: 144).budgetMs, closeTo(6.94, 0.01));
  });

  test('+143 frames tardíos bajan el nivel, limpios lo suben lento', () {
    final governor = PerfGovernor(refreshRate: 144);
    for (var i = 0; i < PerfGovernor.windowSize; i++) {
      governor.feed(12);
    }
    expect(governor.level, PerfLevel.balanced);
    for (var i = 0; i < PerfGovernor.windowSize; i++) {
      governor.feed(12);
    }
    expect(governor.level, PerfLevel.saver);
    // Una ventana limpia no basta para subir (histéresis).
    for (var i = 0; i < PerfGovernor.windowSize; i++) {
      governor.feed(3);
    }
    expect(governor.level, PerfLevel.saver);
    for (var w = 0; w < 5; w++) {
      for (var i = 0; i < PerfGovernor.windowSize; i++) {
        governor.feed(3);
      }
    }
    expect(governor.level, PerfLevel.balanced);
    expect(governor.stats.diagnostic, contains('144 Hz'));
  });

  test('+143 calidad de shader por nivel, interacción focal premium', () {
    expect(
      MornyeLiquidBackdrop.qualityFor(PerfLevel.premium, interaction: false),
      GlassQuality.premium,
    );
    expect(
      MornyeLiquidBackdrop.qualityFor(PerfLevel.balanced, interaction: false),
      GlassQuality.standard,
    );
    expect(
      MornyeLiquidBackdrop.qualityFor(PerfLevel.saver, interaction: true),
      GlassQuality.premium,
    );
  });

  test('+143 capas: agrupadas no muestrean y fondo Material chico', () {
    final chrome = File('lib/widgets/mornye_chrome.dart').readAsStringSync();
    expect(chrome, contains('focalSurface'));
    expect(chrome, contains('perfLevel == PerfLevel.premium || focalSurface'));
    final player = File('lib/features/player/player_screen.dart')
        .readAsStringSync();
    expect(player, contains('decodeLogicalSize: 96'));
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('version: 1.0.13+144'));
  });
}
