import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/session/session_restore.dart';

void main() {
  test('la foto de sesión recorta colas enormes a una ventana', () {
    final queue = List<MediaItem>.generate(
      500,
      (i) => MediaItem(id: 'song$i', title: 'Canción $i', channel: 'X'),
    );
    final snapshot = SessionSnapshot(queue: queue, currentIndex: 300);
    final json = snapshot.toJson();
    expect((json['queue'] as List<dynamic>).length, 100);
    expect(json['currentIndex'], 20);
    final restored = SessionSnapshot.fromJson(json)!;
    expect(restored.queue.length, 100);
    expect(restored.queue[restored.currentIndex].id, 'song300');
    // Foto vieja sin recortar también se acota al leer.
    final legacy = SessionSnapshot.fromJson(<String, dynamic>{
      'queue': queue.map((e) => e.toJson()).toList(),
      'currentIndex': 499,
    })!;
    expect(legacy.queue.length, 100);
    expect(legacy.queue[legacy.currentIndex].id, 'song499');
  });

  test('un mix se abre en una página, no con la colección completa', () {
    final actions = File('lib/widgets/song_actions.dart').readAsStringSync();
    expect(actions, contains('getRadioTracks'));
    expect(actions, isNot(contains('host.getCollection(item)')));
    final repo = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/data/ytdlp/'
      'YoutubeDlRepository.kt',
    ).readAsStringSync();
    expect(repo, contains('fetchRadioMixTracks'));
    expect(repo, contains('tracks.take(50)'));
    expect(repo, contains('withTimeout(18_000L)'));
  });

  test('versión 1.0.9+105 y update.json sigue oficial 1.0.8', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('version: 1.0.9+109'),
    );
    final update = File('update.json').readAsStringSync();
    expect(update, contains('1.0.8'));
    expect(update, isNot(contains('1.0.9')));
  });
}
