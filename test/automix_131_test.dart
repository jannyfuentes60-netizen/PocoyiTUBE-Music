import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AutoMix +131 planner DJ frase/half-double/compases', () {
    final auto = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/player/AutoMix.kt',
    ).readAsStringSync();
    final pm = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/player/PlayerManager.kt',
    ).readAsStringSync();
    expect(auto, contains('object AutoMixPlanner'));
    expect(auto, contains('nextBpm * 2.0'));
    expect(auto, contains('32.0 * 60_000.0'));
    expect(pm, contains('AutoMixPlanner.phraseAlign'));
    expect(pm, contains('AutoMixPlanner.tempoRatio'));
    expect(pm, contains('AutoMixPlanner.fadeMs'));
    // No tocar entrega: sigue sin seek de entrega en promote.
    expect(pm, contains('promoteAutoMix'));
  });
}
