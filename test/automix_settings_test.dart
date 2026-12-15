import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/settings/app_settings.dart';

void main() {
  test('AutoMix desactivado por defecto, como BitChord', () {
    const settings = AutoMixSettings();
    expect(settings.enabled, isFalse);
    expect(settings.harmonic, isTrue);
  });

  test('fundido manual guarda los segundos del usuario', () {
    const settings = AutoMixSettings(enabled: false, seconds: 12);
    expect(settings.enabled, isFalse);
    expect(settings.seconds, 12);
    expect(settings.copyWith(seconds: 0).seconds, 0);
  });

  test('avance de mezcla y portada entrante llegan del host', () {
    final state = PlayerState.fromJson(<String, dynamic>{
      'isMixing': true,
      'mixingNextTitle': 'Siguiente',
      'mixingNextThumbnailUrl': 'https://example.com/next.jpg',
      'mixingNextVideoId': 'abc',
      'mixProgress': 0.5,
    });
    expect(state.isMixing, isTrue);
    expect(state.mixingNextThumbnailUrl, 'https://example.com/next.jpg');
    expect(state.mixProgress, 0.5);
  });
}
