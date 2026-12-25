import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/features/player/video_mode.dart';

MediaItem item({
  required String id,
  required String title,
  required String channel,
  bool isVideo = false,
  String? kind,
  int durationMs = 168000,
  List<ArtistRef> artists = const <ArtistRef>[],
}) => MediaItem(
  id: id,
  title: title,
  channel: channel,
  thumbnailUrl: '',
  isVideo: isVideo,
  kind: kind ?? (isVideo ? 'video' : 'song'),
  durationMs: durationMs,
  artists: artists,
);

void main() {
  group('+135 video oficial relajado', () {
    final miami = item(
      id: 'songmiami01',
      title: 'Miami',
      channel: 'Michael G, Dani Flow',
    );

    test('Miami: canal de UNO de los artistas entra', () {
      final picked = pickOfficialVideo(miami, [
        item(
          id: 'lyricsmiami',
          title: 'Michael G x Dani Flow - Miami (Letra)',
          channel: 'Letras MX',
          isVideo: true,
        ),
        item(
          id: 'videomiami1',
          title: 'MICHAEL G x DANI FLOW - MIAMI (Video Oficial)',
          channel: 'Michael G',
          isVideo: true,
          durationMs: 195000,
        ),
      ]);
      expect(picked?.id, 'videomiami1');
    });

    test('canal de disquera con video oficial y artista entra', () {
      final picked = pickOfficialVideo(miami, [
        item(
          id: 'labelmiami1',
          title: 'Dani Flow, Michael G - Miami (Official Video)',
          channel: 'Sony Music Mexico',
          isVideo: true,
        ),
      ]);
      expect(picked?.id, 'labelmiami1');
    });

    test('lyrics de otros sigue rechazado aunque diga oficial', () {
      final picked = pickOfficialVideo(miami, [
        item(
          id: 'lyricfake01',
          title: 'Michael G - Miami (Official Video) Lyrics',
          channel: 'Letras MX',
          isVideo: true,
        ),
        item(
          id: 'audiooficia',
          title: 'Michael G, Dani Flow - Miami (Audio Oficial)',
          channel: 'Michael G',
          isVideo: true,
        ),
      ]);
      expect(picked, isNull);
    });

    test('kind video sin isVideo también cuenta (video real)', () {
      final picked = pickOfficialVideo(miami, [
        item(
          id: 'kindvideo01',
          title: 'Miami (Visualizer Oficial)',
          channel: 'Dani Flow',
          kind: 'video',
        ),
      ]);
      expect(picked?.id, 'kindvideo01');
    });

    test('artists refs mandan sobre el canal junto', () {
      final song = item(
        id: 'songmiami02',
        title: 'Miami',
        channel: 'Michael G, Dani Flow',
        artists: const [
          ArtistRef(name: 'Michael G'),
          ArtistRef(name: 'Dani Flow'),
        ],
      );
      final picked = pickOfficialVideo(song, [
        item(
          id: 'danivideo01',
          title: 'Miami (Video Oficial)',
          channel: 'Dani Flow VEVO',
          isVideo: true,
        ),
      ]);
      expect(picked?.id, 'danivideo01');
    });
  });

  group('+135 botón en menú y fondo en video', () {
    final dart = File('lib/features/player/player_screen.dart')
        .readAsStringSync();

    test('convertir solo en el menú de tres puntos', () {
      expect('CupertinoIcons.play_rectangle'.allMatches(dart).length, 1);
      expect(dart, contains('convertir va en el menú'));
      expect(dart, contains('label: _videoMode ? context.s.backToSong'));
    });

    test('en video fondo desenfocado sin portada atrás', () {
      expect(dart, contains('(_videoMode && player.isVideo)'));
      expect(dart, contains('fondo desenfocado sin'));
    });
  });
}
