import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/features/player/player_screen.dart';
import 'package:pocoyitube_music/widgets/list_filter.dart';

MediaItem song(String title, String channel, {List<ArtistRef>? artists}) =>
    MediaItem(
      id: title,
      title: title,
      channel: channel,
      kind: 'song',
      artists: artists ?? const <ArtistRef>[],
    );

void main() {
  group('1.0.9+105 filtrar en todas las listas', () {
    test('acentos y mayúsculas no importan', () {
      expect(foldFilterText('  Canción Ñandú  '), 'cancion nandu');
      expect(
        mediaMatchesFilter(song('La Canción', 'Alguien'), 'cancion'),
        isTrue,
      );
      expect(
        mediaMatchesFilter(song('Otra cosa', 'Alguien'), 'CANCIÓN'),
        isFalse,
      );
    });

    test('filtra por artistas completos, no solo el canal', () {
      final item = song(
        'Tema',
        'DJ Kuri',
        artists: const <ArtistRef>[
          ArtistRef(name: 'DJ Kuri'),
          ArtistRef(name: 'Dani Flow'),
        ],
      );
      expect(mediaMatchesFilter(item, 'dani'), isTrue);
      expect(mediaMatchesFilter(item, 'kuri'), isTrue);
      expect(mediaMatchesFilter(item, 'natanael'), isFalse);
    });

    test('sin filtro devuelve la misma lista y con filtro conserva orden', () {
      final items = <MediaItem>[
        song('Uno', 'A'),
        song('Dos', 'B'),
        song('Uno más', 'C'),
      ];
      expect(identical(filterMediaItems(items, '  '), items), isTrue);
      expect(filterMediaItems(items, 'uno').map((e) => e.title), <String>[
        'Uno',
        'Uno más',
      ]);
      expect(filterMediaItems(items, 'zzz'), isEmpty);
    });

    test('la lupa vive en álbum/playlist, artista, Ver todo, Biblioteca, '
        'Descargas y mix de Radio', () {
      String read(String path) => File(path).readAsStringSync();
      final album = read('lib/features/album/album_page.dart');
      final artist = read('lib/features/artist/artist_page.dart');
      final library = read('lib/features/library/library_pages.dart');
      final downloads = read('lib/features/downloads/downloads_screen.dart');
      final mix = read('lib/features/radio/radio_mix_page.dart');
      for (final source in <String>[album, artist, mix]) {
        expect(source, contains('ListFilterField'));
      }
      // Biblioteca/Descargas usan el mixin compartido, que monta
      // el mismo campo.
      for (final source in <String>[library, downloads]) {
        expect(source, contains('ListFilterMixin'));
        expect(source, contains('listFilterSliver()'));
      }
      for (final source in <String>[album, artist, library, downloads, mix]) {
        expect(source, contains('ListFilterEmpty'));
      }
      // Álbum/EP/single/playlist y artista: lupa en la pastilla de
      // arriba; Ver todo y Biblioteca/Descargas: en la barra de
      // detalle. La cola al tocar sigue completa.
      expect(album, contains('onFilter: _toggleFilter'));
      expect(album, contains('queue: tracks'));
      expect(artist, contains('onFilter: _toggleFilter'));
      expect(artist, contains('queue: topSongs'));
      expect(library, contains('onFilter: toggleListFilter'));
      expect(downloads, contains('onFilter: toggleListFilter'));
      expect(mix, contains('filterMediaItems(_tracks, _filter)'));
    });
  });

  group('1.0.9+105 letra pegada al tiempo como BitChord', () {
    final player = File('lib/features/player/player_screen.dart')
        .readAsStringSync();

    test('la tira va encima del seek, ya no bajo los artistas', () {
      final stripAt = player.indexOf('_LyricsStrip(');
      final seekAt = player.indexOf('MornyeSeekSlider(');
      expect(stripAt, greaterThan(0));
      expect(stripAt, lessThan(seekAt));
      // Una sola tira: la del cluster junto al tiempo.
      expect('return _LyricsStrip('.allMatches(player).length, 1);
    });

    test('sin seguimiento se desliza completa, sin puntos suspensivos', () {
      expect(player, contains("join('   •   ')"));
      expect(player, contains('_LyricMarquee'));
      final stripStart = player.indexOf('class _LyricsStrip');
      final strip = player.substring(
        stripStart,
        player.indexOf('class _ExplicitBadge', stripStart),
      );
      expect(strip.contains('TextOverflow.ellipsis'), isFalse);
    });

    test('con seguimiento muestra la línea que suena ahí mismo', () {
      expect(player, contains('lines.any((line) => line.startMs > 0)'));
      expect(player, contains('lines[i].startMs <= positionMs'));
    });
  });

  group('1.0.9+105 A continuación sin destello de letra', () {
    test('portada a cola directo: la letra nunca aparece', () {
      for (final p in <double>[0, 0.5, 1, 1.5, 2]) {
        final opacities = playerPanelOpacities(p, transitFrom: 0, transitTo: 2);
        expect(opacities.lyrics, 0, reason: 'p=$p');
      }
      expect(playerPanelOpacities(2, transitFrom: 0, transitTo: 2).queue, 1);
      // La cola entra continuo, sin salto a mitad del viaje.
      final mid = playerPanelOpacities(1, transitFrom: 0, transitTo: 2).queue;
      expect(mid, greaterThan(0));
      expect(mid, lessThan(1));
    });

    test('cola a portada directo: tampoco destella la letra', () {
      for (final p in <double>[2, 1.5, 1, 0.5, 0]) {
        expect(
          playerPanelOpacities(p, transitFrom: 2, transitTo: 0).lyrics,
          0,
          reason: 'p=$p',
        );
      }
      expect(playerPanelOpacities(0, transitFrom: 2, transitTo: 0).queue, 0);
    });

    test('viajes por la letra y arrastre conservan su crossfade', () {
      expect(playerPanelOpacities(1).lyrics, 1);
      expect(playerPanelOpacities(1.5).lyrics, 0.5);
      expect(playerPanelOpacities(1.5).queue, 0.5);
      expect(playerPanelOpacities(1, transitFrom: 0, transitTo: 1).lyrics, 1);
    });

    test('el botón de abajo se activa en el destino desde el toque', () {
      final player = File('lib/features/player/player_screen.dart')
          .readAsStringSync();
      expect(player, contains('int get _activePanel => _transitTo'));
      expect(player, contains('backgroundColor: _activePanel == 2'));
      expect(player, contains('backgroundColor: _activePanel == 1'));
    });
  });

  test('versión +105 y update.json sigue en 1.0.8 oficial', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('version: 1.0.9+109'));
    final update = jsonDecode(
      File('update.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(update['version'], '1.0.8');
    expect(update['versionCode'], 97);
  });
}
