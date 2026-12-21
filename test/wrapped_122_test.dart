import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/stats/wrapped_stats.dart';

void main() {
  test('+122 prueba y ruta Wrapped registrada', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('1.0.13+122'));
    expect(File('lib/app.dart').readAsStringSync(), contains("'/wrapped'"));
    expect(
      File('lib/features/downloads/downloads_screen.dart')
          .readAsStringSync(),
      contains('Tu resumen mensual'),
    );
  });

  test('resumen mensual agrega canciones, artistas, minutos y días', () {
    final entries = [
      WrappedEntry(
        month: '2026-12',
        songId: 'a',
        title: 'Canción A',
        artist: 'Artista Uno, Artista Dos',
        seconds: 3600,
        plays: 10,
        days: {1, 2, 3},
      ),
      WrappedEntry(
        month: '2026-12',
        songId: 'b',
        title: 'Canción B',
        artist: 'Artista Uno',
        seconds: 1800,
        plays: 4,
        days: {3, 4},
      ),
      WrappedEntry(
        month: '2026-11',
        songId: 'c',
        title: 'Otra',
        artist: 'Artista Tres',
        seconds: 9999,
        plays: 99,
        days: {1},
      ),
    ];
    final summary = summarizeWrapped(entries, '2026-12');
    expect(summary.totalMinutes, 90);
    expect(summary.totalPlays, 14);
    expect(summary.activeDays, 4);
    expect(summary.topSongs.first.title, 'Canción A');
    expect(summary.topArtists.first.artist, 'Artista Uno');
    expect(summary.topArtists.first.plays, 14);
    expect(summary.shareText, contains('90 minutos'));
    expect(summary.shareText, contains('Canción A'));
  });
}
