import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/addons/lossless_addon.dart';

/// Cabecera FLAC mínima con STREAMINFO: 44.1 kHz, 16-bit.
List<int> flacHeader({int sampleRate = 44100, int bitDepth = 16}) {
  final bytes = List<int>.filled(64, 0);
  bytes.setAll(0, 'fLaC'.codeUnits);
  bytes[4] = 0x80; // último bloque, tipo STREAMINFO (0)
  bytes[7] = 34; // longitud STREAMINFO
  bytes[18] = (sampleRate >> 12) & 0xFF;
  bytes[19] = (sampleRate >> 4) & 0xFF;
  bytes[20] =
      ((sampleRate & 0xF) << 4) | 0x0A | (((bitDepth - 1) >> 4) & 0x1);
  bytes[21] = ((bitDepth - 1) & 0xF) << 4;
  return bytes;
}

LosslessAddonClient mockClient({bool bitchordAuth = false}) {
  return LosslessAddonClient(
    get: (url, headers) async {
      final path = url.path;
      if (path.endsWith('/manifest.json')) {
        return (
          statusCode: 200,
          bytes: utf8.encode(
            jsonEncode(<String, dynamic>{
              'id': 'dev.example.mock',
              'name': 'Mock Lossless',
              'version': '1.0.0',
              'resources': <String>['search', 'stream'],
              'allowDownloads': 1,
              if (bitchordAuth) 'bitchordAuth': true,
              'settings': <dynamic>[
                <String, dynamic>{
                  'key': 'quality',
                  'type': 'select',
                  'options': <dynamic>[
                    <String, dynamic>{'value': 'max', 'label': 'Max'},
                    <String, dynamic>{'value': 'cd', 'label': 'CD'},
                  ],
                },
              ],
            }),
          ),
        );
      }
      if (path.endsWith('/search')) {
        return (
          statusCode: 200,
          bytes: utf8.encode(
            jsonEncode(<String, dynamic>{
              'tracks': <dynamic>[
                <String, dynamic>{
                  'id': 'otra',
                  'title': 'Otra rola',
                  'artist': 'Alguien',
                  'duration': 200,
                },
                <String, dynamic>{
                  'id': 'rola1',
                  'title': 'La Piñata',
                  'artist': 'Los Tucanes de Tijuana',
                  'duration': 187,
                },
              ],
            }),
          ),
        );
      }
      if (path.contains('/stream/')) {
        if (bitchordAuth) {
          return (statusCode: 401, bytes: utf8.encode('{"error":"auth"}'));
        }
        return (
          statusCode: 200,
          bytes: utf8.encode(
            jsonEncode(<String, dynamic>{
              'url': 'https://audio.example/rola1.flac',
              'codec': 'flac',
              'container': 'flac',
              'manifest': 'none',
              'encrypted': false,
              'sampleRate': 44100,
              'bitDepth': 16,
            }),
          ),
        );
      }
      if (url.host == 'audio.example') {
        return (statusCode: 206, bytes: flacHeader());
      }
      return (statusCode: 404, bytes: <int>[]);
    },
  );
}

void main() {
  test('manifest: normaliza URL, lee calidad y allowDownloads', () async {
    final addon = await mockClient().fetchManifest(
      'addons.example.com/manifest.json',
    );
    expect(addon.baseUrl, 'https://addons.example.com');
    expect(addon.name, 'Mock Lossless');
    expect(addon.allowDownloads, isTrue);
    expect(addon.bitchordAuth, isFalse);
    expect(addon.quality, 'max');
  });

  test('resuelve FLAC verificado de la misma grabación', () async {
    final client = mockClient();
    final addon = await client.fetchManifest('https://addons.example.com');
    final stream = await client.resolveLossless(
      addon,
      title: 'La Piñata (Official Audio)',
      artist: 'Los Tucanes de Tijuana',
      durationSeconds: 186,
    );
    expect(stream, isNotNull);
    expect(stream!.verifiedLossless, isTrue);
    expect(stream.codec, 'flac');
    expect(stream.sampleRateHz, 44100);
    expect(stream.bitDepth, 16);
    expect(stream.badgeLabel, contains('FLAC'));
  });

  test('no empareja otra grabación ni duración lejana', () async {
    final client = mockClient();
    final addon = await client.fetchManifest('https://addons.example.com');
    expect(
      await client.resolveLossless(
        addon,
        title: 'La Piñata',
        artist: 'Otro Artista',
        durationSeconds: 187,
      ),
      isNull,
    );
    expect(
      await client.resolveLossless(
        addon,
        title: 'La Piñata',
        artist: 'Los Tucanes de Tijuana',
        durationSeconds: 300,
      ),
      isNull,
    );
  });

  test('etiqueta lossless sobre bytes falsos no verifica', () {
    expect(
      LosslessAddonClient.verifyLosslessHeader(
        utf8.encode('ID3....esto es mp3 disfrazado de flac........'),
      ),
      isNull,
    );
    final verified = LosslessAddonClient.verifyLosslessHeader(
      flacHeader(sampleRate: 96000, bitDepth: 24),
    );
    expect(verified?.codec, 'flac');
    expect(verified?.sampleRateHz, 96000);
    expect(verified?.bitDepth, 24);
  });

  test('addon bitchordAuth: 401 con motivo real', () async {
    final client = mockClient(bitchordAuth: true);
    final addon = await client.fetchManifest('https://addons.example.com');
    expect(addon.bitchordAuth, isTrue);
    await expectLater(
      client.resolveLossless(
        addon,
        title: 'La Piñata',
        artist: 'Los Tucanes de Tijuana',
        durationSeconds: 187,
      ),
      throwsA(
        isA<AddonException>().having(
          (e) => e.message,
          'message',
          contains('BitChord'),
        ),
      ),
    );
  });

  test('URL http externa se rechaza', () {
    expect(
      () => LosslessAddonClient.normalizeBaseUrl('http://addons.example.com'),
      throwsA(isA<AddonException>()),
    );
    expect(
      LosslessAddonClient.normalizeBaseUrl('http://127.0.0.1:8080/'),
      'http://127.0.0.1:8080',
    );
  });
}
