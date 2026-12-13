import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/features/player/animated_artwork.dart';

String _jwt(int exp) {
  String enc(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${enc({'alg': 'ES256'})}.${enc({'exp': exp})}.firma';
}

void main() {
  group('portadas animadas 1.0.4', () {
    test('match exige artista y álbum de verdad', () {
      final results = <dynamic>[
        {'artistName': 'Otro', 'collectionName': 'Chemical', 'collectionId': 1},
        {
          'artistName': 'Post Malone',
          'collectionName': 'AUSTIN (Deluxe)',
          'collectionId': 2,
        },
      ];
      expect(
        AnimatedArtworkService.matchAlbumId(
          results,
          artist: 'Post Malone',
          album: 'Austin',
        ),
        2,
      );
      expect(
        AnimatedArtworkService.matchAlbumId(
          results,
          artist: 'Post Malone',
          album: 'Hollywoods Bleeding',
        ),
        isNull,
      );
    });

    test('editorialVideo tall primero y variante mp4 hasta 1080', () {
      final urls = AnimatedArtworkService.editorialVideoUrls({
        'motionDetailSquare': {'video': 'https://x/square.m3u8'},
        'motionDetailTall': {'video': 'https://x/tall.m3u8'},
      });
      expect(urls.first, 'https://x/tall.m3u8');
      const master = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=486x648
tall_486.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2,RESOLUTION=768x1024
tall_768.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=3,RESOLUTION=2160x2880
tall_2160_-.m3u8
''';
      expect(
        AnimatedArtworkService.pickVariantMp4(
          master,
          Uri.parse('https://cdn.example.com/a/master.m3u8'),
        ),
        'https://cdn.example.com/a/tall_768-.mp4',
      );
    });

    test('servicio completo con fetcher falso y caché', () async {
      var calls = 0;
      final exp =
          DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/
          1000;
      Future<({int status, String body})> fake(
        Uri uri,
        Map<String, String> headers,
      ) async {
        calls++;
        final url = uri.toString();
        if (url.contains('itunes.apple.com/search')) {
          return (
            status: 200,
            body: jsonEncode({
              'results': [
                {
                  'artistName': 'Post Malone',
                  'collectionName': 'AUSTIN',
                  'collectionId': 42,
                },
              ],
            }),
          );
        }
        if (url.endsWith('/us/browse')) {
          return (status: 200, body: '<script src="/assets/index.js">');
        }
        if (url.endsWith('/assets/index.js')) {
          return (status: 200, body: 'token="${_jwt(exp)}"');
        }
        if (url.contains('amp-api.music.apple.com')) {
          expect(headers['Authorization'], startsWith('Bearer eyJ'));
          return (
            status: 200,
            body: jsonEncode({
              'data': [
                {
                  'attributes': {
                    'editorialVideo': {
                      'motionDetailTall': {
                        'video': 'https://cdn.example.com/tall.m3u8',
                      },
                    },
                  },
                },
              ],
            }),
          );
        }
        if (url.endsWith('tall.m3u8')) {
          return (
            status: 200,
            body: '#EXTM3U\n#EXT-X-STREAM-INF:RESOLUTION=768x1024\nv768.m3u8\n',
          );
        }
        return (status: 404, body: '');
      }

      final service = AnimatedArtworkService(fetcher: fake, usePrefs: false);
      final url = await service.animatedArtworkUrl(
        artist: 'Post Malone',
        album: 'Austin',
      );
      expect(url, 'https://cdn.example.com/v768-.mp4');
      final callsAfterFirst = calls;
      expect(
        await service.animatedArtworkUrl(
          artist: 'Post Malone',
          album: 'Austin',
        ),
        url,
      );
      expect(calls, callsAfterFirst, reason: 'segunda vez sale de caché');
    });

    test('sin editorialVideo devuelve null, no inventa', () async {
      Future<({int status, String body})> fake(
        Uri uri,
        Map<String, String> headers,
      ) async => (status: 200, body: '{"results":[]}');
      final service = AnimatedArtworkService(fetcher: fake, usePrefs: false);
      expect(
        await service.animatedArtworkUrl(artist: 'Nadie', album: 'Nada'),
        isNull,
      );
    });

    testWidgets('portada cuadrada arriba fundida al blur, sin cuadrado', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: FullBleedArtworkBackground(
              thumbnailUrl: null,
              videoId: '',
              artist: '',
              album: null,
              title: 'Chemical',
              isPlaying: false,
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('player-fullbleed-artwork')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('player-artwork-blur-continuation')),
        findsOneWidget,
      );
      expect(find.byType(ImageFiltered), findsOneWidget);
      expect(find.byType(ShaderMask), findsOneWidget);
      // Más cuadrada y sin agrandar: alto = ancho, pegada arriba y
      // a todo el ancho (sin márgenes ni borde de tarjeta), y no
      // llega tan abajo como la pantalla completa de antes.
      final sharp = find.byKey(
        const ValueKey('player-artwork-sharp-square'),
      );
      expect(sharp, findsOneWidget);
      expect(tester.getSize(sharp), const Size(400, 400));
      expect(tester.getTopLeft(sharp), Offset.zero);
      expect(find.byType(ClipRRect), findsNothing);
    });
  });
}
