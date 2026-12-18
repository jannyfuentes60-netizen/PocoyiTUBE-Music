import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/features/radio/radio_mix_page.dart';
import 'package:pocoyitube_music/widgets/song_row.dart';

void main() {
  group('1.0.9+102 página del mix como BitChord', () {
    test('meta con conteo/duración reales del encabezado', () {
      expect(
        formatMixMeta(
          playlistLabel: 'Lista de reproducción',
          metaText: '500 canciones • 26 horas, 9 minutos',
          trackCount: 100,
          totalDurationMs: 0,
          tracksLabel: (count) => '$count pistas',
        ),
        'Lista de reproducción · 500 canciones · 26 horas, 9 minutos',
      );
    });

    test('meta sin encabezado se calcula de lo cargado', () {
      expect(
        formatMixMeta(
          playlistLabel: 'Playlist',
          metaText: null,
          trackCount: 49,
          totalDurationMs: (26 * 60 + 9) * 60000,
          tracksLabel: (count) => '$count pistas',
        ),
        'Playlist · 49 pistas · 26h 9min',
      );
      expect(formatMixDuration(48 * 60000), '48min');
      expect(formatTrackDuration(127000), '2:07');
    });

    test('tocar un mix abre su página, no reproduce a ciegas', () {
      final radio = File(
        'lib/features/radio/radio_screen.dart',
      ).readAsStringSync();
      expect(radio, contains('openRadioMix(context, item)'));
      expect(radio, isNot(contains('startRadio(context, ref, item)')));
      final page = File(
        'lib/features/radio/radio_mix_page.dart',
      ).readAsStringSync();
      expect(page, contains('getRadioMixPage'));
      expect(page, contains('radio: true'));
      expect(page, contains('showDuration: true'));
    });

    test('arranque fuera del camino crítico', () {
      final app = File(
        'android/app/src/main/kotlin/djfaraon/pocoyitube/music/'
        'LiquidDropApp.kt',
      ).readAsStringSync();
      expect(app, contains('val container: AppContainer by lazy'));
      expect(app, isNot(contains('container = AppContainer(this)')));
      final main = File('lib/main.dart').readAsStringSync();
      expect(main, contains('Duration(milliseconds: 700)'));
    });

    test('versión 1.0.9+102 y update.json sigue oficial 1.0.8', () {
      expect(
        File('pubspec.yaml').readAsStringSync(),
        contains('version: 1.0.9+102'),
      );
      final update = File('update.json').readAsStringSync();
      expect(update, contains('"versionCode": 97'));
      expect(update, contains('"version": "1.0.8"'));
    });
  });
}
