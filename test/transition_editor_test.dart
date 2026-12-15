import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/features/transitions/transition_editor.dart';

void main() {
  test('curvas de transición: extremos y slam', () {
    for (final curve in <String>[
      'smooth',
      'linear',
      'overlap',
      'melt',
      'early',
      'late',
    ]) {
      final start = transitionGains(curve, 0);
      final end = transitionGains(curve, 1);
      expect(start.$1, closeTo(1, 0.001), reason: curve);
      expect(start.$2, closeTo(0, 0.001), reason: curve);
      expect(end.$1, closeTo(0, 0.001), reason: curve);
      expect(end.$2, closeTo(1, 0.001), reason: curve);
    }
    expect(transitionGains('slam', 0.49), (1.0, 0.0));
    expect(transitionGains('slam', 0.5), (0.0, 1.0));
    // Overlap: ambas a pleno en el centro.
    final mid = transitionGains('overlap', 0.5);
    expect(mid.$1, 1.0);
    expect(mid.$2, 1.0);
  });

  test('presets tipo Spotify y loop outro', () {
    const base = CustomTransition(playlistId: 'p', fromId: 'a', toId: 'b');
    expect(base.applyPreset('slam').bars, 2);
    expect(base.applyPreset('rise').bars, 8);
    expect(base.applyPreset('rise').filter, 'rise');
    expect(base.applyPreset('fade').curve, 'smooth');
    final loop = base.applyPreset('loop');
    expect(loop.loopSeconds, greaterThan(0));
    expect(loop.loopCount, greaterThan(0));
    expect(loop.key, 'p|a>b');
    // Alternado manual: mismo segundo instrumental entre frases.
    final alternado = base.applyPreset('alternado');
    expect(alternado.preset, 'alternado');
    expect(alternado.loopSeconds, 1);
    expect(transitionPresets, contains('alternado'));
  });

  test('ida y vuelta JSON', () {
    const original = CustomTransition(
      playlistId: 'PLx',
      fromId: 'a',
      toId: 'b',
      preset: 'wave',
      bars: 8,
      curve: 'overlap',
      bassSwap: 0.8,
      bassPoint: 0.5,
      filter: 'wave',
      tempoPercent: 2,
      loopSeconds: 4,
      loopCount: 2,
    );
    final restored = CustomTransition.fromJson(original.toJson());
    expect(restored.key, original.key);
    expect(restored.preset, 'wave');
    expect(restored.loopCount, 2);
    expect(restored.toJson()['fromId'], 'a');
  });
}
