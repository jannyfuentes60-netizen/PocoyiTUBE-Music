import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/settings/app_settings.dart';

void main() {
  test('AutoMix encendido por defecto con duración inteligente', () {
    const settings = AutoMixSettings();
    expect(settings.enabled, isTrue);
    expect(settings.harmonic, isTrue);
  });

  test('fundido manual guarda los segundos del usuario', () {
    const settings = AutoMixSettings(enabled: false, seconds: 12);
    expect(settings.enabled, isFalse);
    expect(settings.seconds, 12);
    expect(settings.copyWith(seconds: 0).seconds, 0);
  });
}
