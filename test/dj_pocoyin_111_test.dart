import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/features/dj/dj_ai.dart';

MediaItem song(String id, String title, String artist) => MediaItem(
  id: id,
  title: title,
  channel: artist,
  artists: [ArtistRef(name: artist)],
);

void main() {
  group('DJ Pocoyin IA 1.0.11+111', () {
    test('fila por gustos: historial/favoritos pesan, sin duplicados', () {
      final queue = buildDjQueue([
        DjCandidate(
          song('a1', 'Favorita', 'Artista A'),
          source: 'favoritos',
          weight: 6,
        ),
        DjCandidate(
          song('a1', 'Favorita', 'Artista A'),
          source: 'historial',
          weight: 5,
        ),
        DjCandidate(
          song('b1', 'Del mix', 'Artista B'),
          source: 'mix',
          weight: 3.5,
        ),
        DjCandidate(
          song('c1', 'Descargada', 'Artista C'),
          source: 'descargas',
          weight: 4,
        ),
      ], day: DateTime(2026, 12, 19));
      expect(queue.tracks.map((t) => t.id).toSet().length, 3);
      expect(queue.tracks.first.id, 'a1');
      expect(queue.reasons['a1'], 'favoritos');
      expect(queue.topArtists.first, 'Artista A');
    });

    test('no repite artista seguido si puede y limita 3 por artista', () {
      final candidates = <DjCandidate>[
        for (var i = 0; i < 6; i++)
          DjCandidate(
            song('a$i', 'A $i', 'Artista A'),
            source: 'historial',
            weight: 5,
          ),
        for (var i = 0; i < 6; i++)
          DjCandidate(
            song('b$i', 'B $i', 'Artista B'),
            source: 'mix',
            weight: 3,
          ),
      ];
      final queue = buildDjQueue(candidates, day: DateTime(2026, 12, 19));
      expect(queue.tracks.length, 6);
      for (var i = 1; i < queue.tracks.length; i++) {
        expect(queue.tracks[i].channel, isNot(queue.tracks[i - 1].channel));
      }
    });

    test('guion se presenta como DJ Pocoyin IA, español neutro', () {
      final queue = buildDjQueue([
        DjCandidate(
          song('a1', 'Canción Uno', 'Artista A'),
          source: 'historial',
          weight: 5,
        ),
      ], day: DateTime(2026, 12, 19));
      final intro = djIntroScript(queue);
      expect(intro, contains('DJ Pocoyin IA'));
      expect(intro, contains('Canción Uno'));
      expect(intro.toLowerCase(), isNot(contains('rola')));
    });

    test('entrada visible en Radio y voz TTS nativa conectada', () {
      final radio = File('lib/features/radio/radio_screen.dart')
          .readAsStringSync();
      expect(radio, contains('DjAiEntryCard'));
      final main = File(
        'android/app/src/main/kotlin/djfaraon/pocoyitube/music/MainActivity.kt',
      ).readAsStringSync();
      expect(main, contains('"speakDj"'));
      expect(main, contains('"stopDjVoice"'));
      final voice = File(
        'android/app/src/main/kotlin/djfaraon/pocoyitube/music/host/DjVoice.kt',
      ).readAsStringSync();
      expect(voice, contains('TextToSpeech'));
      expect(voice, contains('Locale("es", "MX")'));
    });

    test('pubspec prueba 1.0.11+111 y update.json intacto oficial', () {
      expect(
        File('pubspec.yaml').readAsStringSync(),
        contains('version: 1.0.11+111'),
      );
      final update = File('update.json').readAsStringSync();
      // La prueba NO se anuncia: update.json sigue en la oficial.
      expect(update, isNot(contains('1.0.11')));
      expect(update, isNot(contains('"versionCode": 111')));
    });
  });
}
