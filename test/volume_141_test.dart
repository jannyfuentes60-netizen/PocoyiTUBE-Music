import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('+141 volumen 0 pausa y subir reanuda solo si fue por volumen', () {
    final kt = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/player/PlayerManager.kt',
    ).readAsStringSync();
    expect(kt, contains('pausedByZeroVolume = true'));
    expect(kt, contains('else if (pausedByZeroVolume)'));
    expect(kt, contains('onVolumeChanged(systemVolumeFraction())'));
    // Pausas manuales limpian la marca (toggle/pausePlayback/externa).
    expect('pausedByZeroVolume = false'.allMatches(kt).length,
        greaterThanOrEqualTo(4));
    final dart =
        File('lib/core/windows/windows_host.dart').readAsStringSync();
    expect(dart, contains('_pausedByZeroVolume = true'));
    expect(dart, contains('else if (_pausedByZeroVolume)'));
    final screen =
        File('lib/features/player/player_screen.dart').readAsStringSync();
    expect(screen, isNot(contains('value <= 0 && player.isPlaying')));
    expect(File('pubspec.yaml').readAsStringSync(),
        contains('version: 1.0.13+144'));
  });
}
