import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/windows/innertube_client.dart';
import 'package:pocoyitube_music/features/player/video_mode.dart';

MediaItem item({
  required String id,
  required String title,
  required String channel,
  bool isVideo = false,
  int durationMs = 200000,
}) => MediaItem(
  id: id,
  title: title,
  channel: channel,
  thumbnailUrl: '',
  isVideo: isVideo,
  kind: isVideo ? 'video' : 'song',
  durationMs: durationMs,
);

void main() {
  final song = item(
    id: 'songid00001',
    title: 'Payaso de Rodeo',
    channel: 'Caballo Dorado',
  );

  group('+134 video oficial', () {
    test('elige el video oficial del artista, no lyrics de otro', () {
      final picked = pickOfficialVideo(song, [
        item(
          id: 'lyrics00001',
          title: 'Payaso de Rodeo (Lyrics)',
          channel: 'Letras MX',
          isVideo: true,
        ),
        item(
          id: 'official001',
          title: 'Caballo Dorado - Payaso de Rodeo (Official Video)',
          channel: 'Caballo Dorado',
          isVideo: true,
        ),
        item(
          id: 'cover000001',
          title: 'Payaso de Rodeo cover',
          channel: 'Caballo Dorado',
          isVideo: true,
        ),
      ]);
      expect(picked?.id, 'official001');
    });

    test('visualizer oficial del canal del artista entra', () {
      final picked = pickOfficialVideo(song, [
        item(
          id: 'visual00001',
          title: 'Payaso de Rodeo (Official Visualizer)',
          channel: 'Caballo Dorado VEVO',
          isVideo: true,
        ),
      ]);
      expect(picked?.id, 'visual00001');
    });

    test('sin video del artista no inventa uno', () {
      final picked = pickOfficialVideo(song, [
        item(
          id: 'other000001',
          title: 'Payaso de Rodeo (Official Video)',
          channel: 'Otro Canal',
          isVideo: true,
        ),
        item(
          id: 'remix000001',
          title: 'Payaso de Rodeo Remix',
          channel: 'Caballo Dorado',
          isVideo: true,
        ),
      ]);
      expect(picked, isNull);
    });

    test('duración muy distinta se rechaza', () {
      final picked = pickOfficialVideo(song, [
        item(
          id: 'long0000001',
          title: 'Payaso de Rodeo (Official Video)',
          channel: 'Caballo Dorado',
          isVideo: true,
          durationMs: 600000,
        ),
      ]);
      expect(picked, isNull);
    });

    test('mismo segundo al convertir, acotado al destino', () {
      expect(
        switchPositionMs(positionMs: 83000, targetDurationMs: 205000),
        83000,
      );
      expect(
        switchPositionMs(positionMs: 300000, targetDurationMs: 205000),
        204000,
      );
      expect(switchPositionMs(positionMs: 0, targetDurationMs: 205000), 0);
    });
  });

  group('+134 resolve de video con audio', () {
    Map<String, dynamic> response(List<Map<String, dynamic>> formats) => {
      'playabilityStatus': {'status': 'OK'},
      'streamingData': {'formats': formats, 'adaptiveFormats': <dynamic>[]},
    };

    test('720p progresivo (1280x720) con mp4a gana, no el manifiesto', () {
      final outcome = InnerTubeParser.parsePlayerResponse({
        'playabilityStatus': {'status': 'OK'},
        'streamingData': {
          'dashManifestUrl': 'https://example.com/manifest.mpd',
          'formats': [
            {
              'itag': 22,
              'mimeType': 'video/mp4; codecs="avc1.64001F, mp4a.40.2"',
              'width': 1280,
              'height': 720,
              'url': 'https://example.com/720.mp4',
            },
            {
              'itag': 18,
              'mimeType': 'video/mp4; codecs="avc1.42001E, mp4a.40.2"',
              'width': 640,
              'height': 360,
              'url': 'https://example.com/360.mp4',
            },
          ],
        },
      }, isVideo: true);
      expect(outcome, isA<PlayerUrl>());
      expect((outcome as PlayerUrl).url, 'https://example.com/720.mp4');
    });

    test('sin progresivo ni manifiesto cae a audio, nunca mudo', () {
      final outcome = InnerTubeParser.parsePlayerResponse(
        response([
          {
            'itag': 137,
            'mimeType': 'video/mp4; codecs="avc1.640028"',
            'width': 1920,
            'height': 1080,
            'url': 'https://example.com/video-only.mp4',
          },
          {
            'itag': 140,
            'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
            'bitrate': 128000,
            'url': 'https://example.com/audio.m4a',
          },
        ]),
        isVideo: true,
      );
      expect(outcome, isA<PlayerUrl>());
      expect((outcome as PlayerUrl).url, 'https://example.com/audio.m4a');
    });
  });
}
