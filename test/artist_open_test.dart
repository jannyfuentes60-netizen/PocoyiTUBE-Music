import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/widgets/song_actions.dart';

void main() {
  test('variantes: Topic, VEVO y colaboradores', () {
    expect(artistNameVariants('El Malilla - Topic'), ['El Malilla']);
    expect(artistNameVariants('Dani Flow VEVO'), ['Dani Flow']);
    expect(
      artistNameVariants('El Malilla, Gitana'),
      containsAll(<String>['El Malilla, Gitana', 'El Malilla', 'Gitana']),
    );
    expect(
      artistNameVariants('Natanael Cano & Tito Double P'),
      contains('Natanael Cano'),
    );
  });

  test('match normalizado sin acentos ni puntuación', () {
    const candidate = MediaItem(
      id: 'UC123',
      title: 'El Malilla',
      channel: 'Artista',
      browseId: 'UC123',
      kind: 'artist',
      pageType: 'MUSIC_PAGE_TYPE_ARTIST',
    );
    expect(pickArtistCandidate([candidate], 'el malilla'), candidate);
    expect(pickArtistCandidate([candidate], 'Otro Artista'), isNull);
    const noId = MediaItem(
      id: 'x',
      title: 'El Malilla',
      channel: 'Artista',
      kind: 'artist',
      pageType: 'MUSIC_PAGE_TYPE_ARTIST',
    );
    expect(pickArtistCandidate([noId], 'El Malilla'), isNull);
  });
}
