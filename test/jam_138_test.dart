import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/features/jam/jam_screen.dart';

void main() {
  test('código de sala: 6 caracteres sin ambiguos', () {
    for (var i = 0; i < 200; i++) {
      final code = jamNewCode(Random(i));
      expect(code.length, 6);
      expect(code.contains(RegExp(r'[O0I1]')), isFalse);
    }
  });

  test('normaliza el código que escribe el invitado', () {
    expect(jamNormalizeCode(' ab-cd 23 '), 'ABCD23');
  });

  test('posición esperada suma el viaje del mensaje si suena', () {
    expect(
      jamExpectedPositionMs(
        positionMs: 60000,
        isPlaying: true,
        sentAtEpochMs: 100000,
        nowEpochMs: 101500,
      ),
      61500,
    );
    expect(
      jamExpectedPositionMs(
        positionMs: 60000,
        isPlaying: false,
        sentAtEpochMs: 100000,
        nowEpochMs: 101500,
      ),
      60000,
    );
  });

  test('solo corrige deriva que se nota', () {
    expect(jamNeedsSeek(localMs: 60000, expectedMs: 61500), isFalse);
    expect(jamNeedsSeek(localMs: 60000, expectedMs: 64000), isTrue);
  });

  test('configuración del proyecto Jam presente', () {
    expect(JamConfig.url, contains('.supabase.co'));
    expect(JamConfig.publishableKey, startsWith('sb_publishable_'));
  });
}
