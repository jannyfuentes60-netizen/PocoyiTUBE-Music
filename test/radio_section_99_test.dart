import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/session/session_restore.dart';
import 'package:pocoyitube_music/features/radio/radio_screen.dart';

RadioMix mix(String title, String english) => RadioMix(
  item: MediaItem(
    id: 'VL$title',
    title: title,
    channel: 'YouTube Music',
    browseId: 'VL$title',
    kind: 'playlist',
  ),
  englishTitle: english,
);

void main() {
  test('agrupa mixes como BitChord por título en inglés', () {
    final sections = groupRadioMixes(<RadioMix>[
      mix('Mi supermix', 'My Supermix'),
      mix('Mix descubrimiento', 'Discover Mix'),
      mix('Relax Mix 2', 'Chill Mix 2'),
      mix('Relax Supermix', 'Chill Supermix'),
      mix('Relax Mix 1', 'Chill Mix 1'),
      mix('Corridos tumbados', 'Modern Corridos'),
      mix('Mi Mix 1', 'My Mix 1'),
    ]);
    expect(sections.stations.map((e) => e.title), <String>[
      'Mi supermix',
      'Mix descubrimiento',
    ]);
    expect(sections.yours.map((e) => e.title), <String>[
      'Corridos tumbados',
      'Mi Mix 1',
    ]);
    expect(sections.moods.single.items.map((e) => e.title), <String>[
      'Relax Supermix',
      'Relax Mix 1',
      'Relax Mix 2',
    ]);
  });

  test('foto de sesión ida y vuelta con cola y radio', () {
    const snapshot = SessionSnapshot(
      tabIndex: 3,
      searchQuery: 'payaso de rodeo',
      queue: <MediaItem>[
        MediaItem(
          id: 'abc12345678',
          title: 'Payaso de Rodeo',
          channel: 'Caballo Dorado',
        ),
      ],
      currentIndex: 0,
      positionMs: 42000,
      durationMs: 180000,
      radioActive: true,
      radioTitle: 'Mi supermix',
    );
    final restored = SessionSnapshot.fromJson(snapshot.toJson())!;
    expect(restored.tabIndex, 3);
    expect(restored.searchQuery, 'payaso de rodeo');
    expect(restored.queue.single.title, 'Payaso de Rodeo');
    expect(restored.positionMs, 42000);
    expect(restored.radioActive, isTrue);
    expect(restored.radioTitle, 'Mi supermix');
  });

  test('versión 1.0.9+103 y update.json sigue oficial 1.0.8', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('version: 1.0.9+103'),
    );
    final update = File('update.json').readAsStringSync();
    expect(update, contains('1.0.8'));
    expect(update, isNot(contains('1.0.9')));
  });
}
