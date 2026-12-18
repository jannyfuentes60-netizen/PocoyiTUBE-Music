import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/l10n/app_strings.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/features/update/whats_new.dart';
import 'package:pocoyitube_music/widgets/song_actions.dart';

void main() {
  const strings = AppStrings('es');

  test('etiqueta Ir al single/EP/álbum según tipo real', () {
    MediaItem item(String kind) => MediaItem(
      id: 'x',
      title: 'Canción',
      channel: 'Artista',
      kind: kind,
      browseId: 'MPRE123',
    );
    expect(goToAlbumLabel(strings, item('single')), 'Ir al single');
    expect(goToAlbumLabel(strings, item('ep')), 'Ir al EP');
    expect(goToAlbumLabel(strings, item('album')), 'Ir al álbum');
    // Canción sin tipo confirmado: no se inventa single.
    expect(
      goToAlbumLabel(
        strings,
        const MediaItem(id: 'abc12345678', title: 'X', channel: 'Y'),
      ),
      'Ir al álbum',
    );
  });

  test('artistas completos estructurados y displayArtists', () {
    const item = MediaItem(
      id: 'abc12345678',
      title: 'Mueve la Pompa (Remix)',
      channel: 'DJ Kuri, Dani Flow',
      artists: <ArtistRef>[
        ArtistRef(name: 'DJ Kuri', browseId: 'UCkuri'),
        ArtistRef(name: 'Dani Flow', browseId: 'UCdani'),
      ],
    );
    expect(item.displayArtists.map((a) => a.name), <String>[
      'DJ Kuri',
      'Dani Flow',
    ]);
    expect(item.displayArtists.last.browseId, 'UCdani');
    // Sin estructurados: canal partido, sin inventar IDs.
    const local = MediaItem(
      id: 'local:1',
      title: 'X',
      channel: 'DJ Kuri, Dani Flow',
    );
    expect(local.displayArtists.length, 2);
    expect(local.displayArtists.first.browseId, isNull);
  });

  test('español neutro en textos visibles', () {
    expect(strings.addonOk, 'Funcionando');
    expect(strings.radioLoadingMore, 'Cargando más canciones…');
    final source = File('lib/core/l10n/app_strings.dart').readAsStringSync();
    expect(source.contains('rola'), isFalse);
    expect(source.contains('Jalando'), isFalse);
  });

  test('versión +100, novedades y update.json oficial intacto', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec.contains('version: 1.0.9+100'), isTrue);
    expect(whatsNewNotes(100, 'es'), contains('Letra estable'));
    final update =
        jsonDecode(File('update.json').readAsStringSync())
            as Map<String, dynamic>;
    expect(update['versionName'], '1.0.8');
    expect(update['versionCode'], 97);
  });
}
