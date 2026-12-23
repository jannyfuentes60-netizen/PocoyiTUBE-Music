import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('+132 volumen celular, pausa 0, horizontal BitChord', () {
    final kt = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/player/PlayerManager.kt',
    ).readAsStringSync();
    expect(kt, contains('setStreamVolume(AudioManager.STREAM_MUSIC'));
    expect(kt, contains('registerContentObserver'));
    expect(kt, contains('fraction <= 0f'));
    final dart = File(
      'lib/features/player/player_screen.dart',
    ).readAsStringSync();
    expect(dart, contains('landscape-panel-buttons'));
    expect(dart, contains('hidePanelRow: true'));
    expect(dart, contains('landscapePanelLayer'));
    expect(dart, contains('host.pausePlayback()'));
  });
}
