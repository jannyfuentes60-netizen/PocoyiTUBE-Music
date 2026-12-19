import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/features/dj/dj_ai.dart';
import 'package:pocoyitube_music/features/dj/dj_voices.dart';
import 'package:pocoyitube_music/app.dart';
import 'package:go_router/go_router.dart';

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

    test('pubspec prueba 1.0.11+113 y update.json intacto oficial', () {
      expect(
        File('pubspec.yaml').readAsStringSync(),
        contains('version: 1.0.11+113'),
      );
      final update = File('update.json').readAsStringSync();
      // La prueba NO se anuncia: update.json sigue en la oficial.
      expect(update, isNot(contains('1.0.11')));
      expect(update, isNot(contains('"versionCode": 111')));
    });
  });

  group('DJ Pocoyin IA +112 voces grabadas', () {
    test('hola solo primera, luego rota 2..10 sin repetir hola', () {
      expect(djVoiceClip(0, 'es').key, 'es_01');
      expect(djVoiceClip(1, 'es').key, 'es_02');
      expect(djVoiceClip(9, 'es').key, 'es_10');
      expect(djVoiceClip(10, 'es').key, 'es_02');
      expect(djVoiceClip(0, 'en').key, 'en_01');
      expect(djVoiceClip(3, 'en').text, contains('history'));
    });

    test('voz cada 3 canciones, sin fin', () {
      expect([1, 2, 3, 4, 5, 6, 7, 10, 100].map(djVoiceDue).toList(), [
        true,
        false,
        false,
        true,
        false,
        false,
        true,
        true,
        true,
      ]);
    });

    test('20 MP3 y envolventes en assets', () {
      for (var i = 1; i <= 10; i++) {
        final n = i.toString().padLeft(2, '0');
        expect(File('assets/dj/es_$n.mp3').lengthSync(), greaterThan(10000));
        expect(File('assets/dj/en_$n.mp3').lengthSync(), greaterThan(10000));
      }
      expect(File('assets/dj/envelopes.json').existsSync(), isTrue);
      expect(File('pubspec.yaml').readAsStringSync(), contains('assets/dj/'));
    });

    test('bola verde por amplitud y sin pastillas en pantalla DJ', () {
      final screen = File('lib/features/dj/dj_ai_screen.dart')
          .readAsStringSync();
      expect(screen, contains('0xFF00E676'));
      expect(screen, contains('amplitudeAt'));
      expect(screen, contains('playDjVoice'));
      expect(screen, isNot(contains('MornyeBottomBar')));
    });

    test('sin unknown ni duplicados en Sigue', () {
      expect(djCleanArtist('<unknown>'), '');
      final queue = buildDjQueue([
        DjCandidate(
          song('a', 'Mueve La Pompa', '<unknown>'),
          source: 'historial',
          weight: 5,
        ),
        DjCandidate(
          song('b', '🍑 Mueve La Pompa (Remix)', 'Dani Flow'),
          source: 'mix',
          weight: 3,
        ),
        DjCandidate(song('c', 'Otra', 'X'), source: 'mix', weight: 2),
      ], day: DateTime(2026, 12, 19));
      final titles = queue.tracks.map((t) => djTitleKey(t.title)).toList();
      expect(titles.toSet().length, titles.length);
    });
  });

  group('DJ Pocoyin IA +113 ruta /dj', () {
    test('router real registra /dj fuera del shell', () {
      final routes = PocoyiTubeApp.router.configuration.routes;
      final paths = routes.whereType<GoRoute>().map((r) => r.path).toList();
      expect(paths, contains('/dj'));
      expect(paths, contains('/player'));
      // Fuera del StatefulShellRoute: ruta raíz, sin pastillas.
      expect(routes.whereType<StatefulShellRoute>().length, 1);
      final match = PocoyiTubeApp.router.configuration.findMatch(
        Uri.parse('/dj'),
      );
      expect(match.isError, isFalse);
      expect((match.matches.last.route as GoRoute).path, '/dj');
    });
  });
}
