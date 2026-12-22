import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/settings/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('+125 prueba: pubspec y update.json oficial intacto', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('version: 1.0.13+127'),
    );
    expect(File('update.json').readAsStringSync(), isNot(contains('1.0.13')));
  });

  test('selector espacial: apagado por defecto y bypass exacto', () {
    const off = AudioProcessingSettings(
      equalizerEnabled: false,
      enhancementEnabled: false,
    );
    expect(off.spatialMode, SpatialAudioMode.off);
    expect(off.isBypass, isTrue);
    const system = AudioProcessingSettings(
      equalizerEnabled: false,
      enhancementEnabled: false,
      spatialMode: SpatialAudioMode.system,
    );
    // Sistema: sin efecto propio, bytes intactos hacia el Dolby
    // del celular.
    expect(system.isBypass, isTrue);
    const app = AudioProcessingSettings(
      equalizerEnabled: false,
      enhancementEnabled: false,
      spatialMode: SpatialAudioMode.app,
    );
    expect(app.isBypass, isFalse);
    expect(app.toHostMap()['spatialMode'], 'app');
    expect(system.toHostMap()['spatialMode'], 'system');
  });

  test('modo espacial se guarda y se restaura', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'spatial_audio_mode_v1': 'system',
    });
    final prefs = await SharedPreferences.getInstance();
    expect(
      AudioProcessingSettings.fromPrefs(prefs).spatialMode,
      SpatialAudioMode.system,
    );
    SharedPreferences.setMockInitialValues(<String, Object>{
      'spatial_audio_mode_v1': 'samsung',
    });
    final legacy = await SharedPreferences.getInstance();
    expect(
      AudioProcessingSettings.fromPrefs(legacy).spatialMode,
      SpatialAudioMode.system,
    );
  });

  test('detección genérica: cualquier fabricante con Dolby', () {
    for (final maker in <String>['samsung', 'motorola', 'Xiaomi', 'Sony']) {
      final status = DolbyAtmosStatus.fromJson(<String, dynamic>{
        'manufacturer': maker,
        'dolbyDecoder': true,
        'spatializerAvailable': false,
        'systemEnabled': null,
      });
      expect(status.systemAtmos, isTrue, reason: maker);
      expect(status.systemEnabled, isNull);
    }
    const none = DolbyAtmosStatus(manufacturer: 'samsung');
    expect(none.systemAtmos, isFalse);
  });

  test('Android: propio con cross-feed, sistema sin efecto propio', () {
    final processor = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/player/'
      'AudioProcessing.kt',
    ).readAsStringSync();
    expect(processor, contains('spatialMode != "app"'));
    expect(processor, contains('crossfeedDelayL'));
    expect(processor, contains('0.00035'));
    final main = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/'
      'MainActivity.kt',
    ).readAsStringSync();
    expect(main, contains('MediaCodecList'));
    expect(main, contains('audio/eac3-joc'));
    expect(main, contains('spatializer'));
    expect(main, contains('ACTION_SOUND_SETTINGS'));
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(manifest, contains('android.settings.SOUND_SETTINGS'));
  });

  test('iPhone: propio con filtro mpv, AirPods sin filtro propio', () {
    final host = File('lib/core/windows/windows_host.dart').readAsStringSync();
    expect(host, contains('crossfeed=strength=0.18'));
    expect(host, contains('extrastereo=m=2.2'));
    expect(host, contains("settings['spatialMode'] == 'app'"));
    expect(host, contains("settings['spatialMode'] == 'airpods'"));
    expect(host, contains('setAirPodsSpatial'));
    const airpods = AudioProcessingSettings(
      equalizerEnabled: false,
      enhancementEnabled: false,
      spatialMode: SpatialAudioMode.airpods,
    );
    expect(airpods.isBypass, isTrue);
    expect(airpods.toHostMap()['spatialMode'], 'airpods');
    final appDelegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(appDelegate, contains('setSupportsMultichannelContent'));
    expect(appDelegate, contains('isSpatialAudioEnabled'));
    expect(appDelegate, contains('.longFormAudio'));
  });

  test('selector en Ajustes → Ecualizador con tres modos', () {
    final screen = File('lib/features/player/equalizer_screen.dart')
        .readAsStringSync();
    expect(screen, contains('AppStrings.of(context).spatialAudio'));
    expect(screen, contains('SpatialAudioMode.airpods'));
    expect(screen, contains('AppStrings.of(context).spatialAirPods'));
    expect(screen, contains('spatialAudioNoteIos'));
    expect(screen, contains('spatialAirPodsMissing'));
    expect(screen, contains('getDolbyAtmosStatus'));
    expect(screen, contains('openSoundSettings'));
  });
}
