import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/stats/wrapped_stats.dart';

void main() {
  test('+124 prueba: Wrapped en Biblioteca, no en Ajustes', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('1.0.13+124'));
    final settings = File('lib/features/settings/settings_screen.dart')
        .readAsStringSync();
    expect(settings, isNot(contains('Tu Wrapped')));
    final library = File('lib/features/downloads/downloads_screen.dart')
        .readAsStringSync();
    expect(library, contains('_WrappedLibraryShelf'));
    expect(library, contains('_WrappedHeroCard'));
    expect(library, contains('Axis.horizontal'));
    expect(library, contains('WrappedScreen(initialPeriod: period)'));
    expect(library, isNot(contains('resumen mensual')));
    final screen = File('lib/features/wrapped/wrapped_screen.dart')
        .readAsStringSync();
    expect(screen, contains('WrappedPeriod'));
    expect(screen, contains('Compartir mi Wrapped'));
  });

  test('periodos agregan meses, hábitos, álbumes y descubrimientos', () {
    final entries = [
      WrappedEntry(
        month: '2026-12',
        songId: 'a',
        title: 'Canción A',
        artist: 'Artista Uno',
        album: 'Álbum Uno',
        seconds: 3600,
        plays: 10,
        days: {1, 2},
        hourSeconds: {21: 3000, 9: 600},
        weekdaySeconds: {5: 3600},
      ),
      WrappedEntry(
        month: '2026-11',
        songId: 'a',
        title: 'Canción A',
        artist: 'Artista Uno',
        album: 'Álbum Uno',
        seconds: 1800,
        plays: 5,
        days: {1},
        hourSeconds: {21: 1800},
        weekdaySeconds: {5: 1800},
      ),
      WrappedEntry(
        month: '2026-10',
        songId: 'b',
        title: 'Canción B',
        artist: 'Artista Dos',
        seconds: 600,
        plays: 2,
        days: {3},
      ),
    ];
    final now = DateTime(2026, 12, 21);
    final month = summarizeWrappedPeriod(
      entries,
      WrappedPeriod.month,
      now: now,
    );
    expect(month.totalMinutes, 60);
    expect(month.favoriteHour, 21);
    expect(month.favoriteWeekday, 5);
    final quarter = summarizeWrappedPeriod(
      entries,
      WrappedPeriod.quarter,
      now: now,
    );
    expect(quarter.totalMinutes, 100);
    expect(quarter.totalPlays, 17);
    expect(quarter.activeDays, 4);
    expect(quarter.topSongs.first.plays, 15);
    expect(quarter.topAlbums.first.album, 'Álbum Uno');
    expect(quarter.monthlyMinutes['2026-11'], 30);
    expect(quarter.biggestMonth, '2026-12');
    expect(quarter.topArtistShare, greaterThan(0.8));
    expect(wrappedDiscoveries(entries, WrappedPeriod.month, now: now), 0);
    expect(wrappedDiscoveries(entries, WrappedPeriod.quarter, now: now), 2);
  });
}
