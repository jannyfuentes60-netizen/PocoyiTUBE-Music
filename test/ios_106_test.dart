import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/windows/innertube_client.dart';

// 1.0.9+108: iPhone "resolve sin URL" — motivo real por cliente,
// visitorData en segunda pasada, clientes IOS/ANDROID de respaldo
// y URL que solo falla el probe ya no se tira.
void main() {
  const media = MediaItem(
    id: 'dQw4w9WgXcQ',
    title: 'YA ESTUVO BUENO',
    channel: 'Calle 24',
  );

  InnerTubeClient clientWith(Object Function(RequestOptions options) handler) {
    final dio = Dio(BaseOptions(validateStatus: (_) => true));
    dio.httpClientAdapter = _FakeAdapter(handler);
    return InnerTubeClient(dio: dio);
  }

  Map<String, dynamic> loginRequired() => <String, dynamic>{
    'playabilityStatus': <String, dynamic>{
      'status': 'LOGIN_REQUIRED',
      'reason': 'Sign in to confirm you are not a bot',
    },
  };

  Map<String, dynamic> okWithUrl(String client) => <String, dynamic>{
    'playabilityStatus': <String, dynamic>{'status': 'OK'},
    'streamingData': <String, dynamic>{
      'adaptiveFormats': <dynamic>[
        <String, dynamic>{
          'itag': 140,
          'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
          'bitrate': 128000,
          'url':
              'https://rr.googlevideo.com/videoplayback?c=$client&itag=140&clen=3000000',
        },
      ],
    },
  };

  String clientNameOf(RequestOptions options) {
    final data = options.data as Map<String, dynamic>;
    return ((data['context'] as Map)['client'] as Map)['clientName'] as String;
  }

  test('parse: LOGIN_REQUIRED y cipher traen motivo, no genérico', () {
    final login = InnerTubeParser.parsePlayerResponse(
      loginRequired(),
      isVideo: false,
    );
    expect(login, isA<PlayerNoUrl>());
    expect(
      (login as PlayerNoUrl).detail,
      contains('LOGIN_REQUIRED: Sign in to confirm'),
    );
    final cipher = InnerTubeParser.parsePlayerResponse(<String, dynamic>{
      'playabilityStatus': <String, dynamic>{'status': 'OK'},
      'streamingData': <String, dynamic>{
        'adaptiveFormats': <dynamic>[
          <String, dynamic>{
            'itag': 140,
            'mimeType': 'audio/mp4',
            'signatureCipher': 's=abc&sp=sig&url=https://x',
          },
        ],
      },
    }, isVideo: false);
    expect((cipher as PlayerNoUrl).detail, contains('1 con cipher'));
  });

  test('segunda pasada con visitorData rescata el resolve', () async {
    var sawVisitorData = false;
    final client = clientWith((options) {
      if (options.uri.host == 'www.youtube.com' && options.method == 'GET') {
        return '"visitorData":"VD123"';
      }
      final data = options.data as Map<String, dynamic>;
      final clientMap = (data['context'] as Map)['client'] as Map;
      if (clientMap['visitorData'] == 'VD123') {
        sawVisitorData = true;
        expect(options.headers['X-Goog-Visitor-Id'], 'VD123');
        return okWithUrl(clientNameOf(options));
      }
      return loginRequired();
    });
    final url = await client.resolveStreamUrl(
      media,
      probe: false,
      preferAac: true,
    );
    expect(url, contains('itag=140'));
    expect(sawVisitorData, isTrue);
  });

  test('todo falla: error con motivo por cliente, no "sin URL"', () async {
    final client = clientWith((options) {
      if (options.method == 'GET') return '<html>sin visitor</html>';
      // Búsqueda del plan B también vacía.
      if (options.uri.path.contains('search')) {
        return <String, dynamic>{'contents': <String, dynamic>{}};
      }
      return loginRequired();
    });
    await expectLater(
      client.resolveStreamUrl(media, probe: false),
      throwsA(
        isA<InnerTubeException>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('VISIONOS: LOGIN_REQUIRED'),
            contains('ANDROID_VR: LOGIN_REQUIRED'),
            contains('IOS: LOGIN_REQUIRED'),
            contains('ANDROID: LOGIN_REQUIRED'),
          ),
        ),
      ),
    );
  });

  test('URL que solo falla el probe se entrega igual', () async {
    final client = clientWith((options) {
      if (options.uri.host.contains('googlevideo')) {
        return const _RawResponse(403, 'text/html', 'forbidden');
      }
      return okWithUrl(clientNameOf(options));
    });
    final url = await client.resolveStreamUrl(media, preferAac: true);
    expect(url, contains('googlevideo'));
  });

  test('versión +106 y update.json sigue oficial 1.0.8', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('version: 1.0.9+108'));
    final update = File('update.json').readAsStringSync();
    expect(update, contains('1.0.8'));
  });
}

class _RawResponse {
  const _RawResponse(this.status, this.contentType, this.body);
  final int status;
  final String contentType;
  final String body;
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final Object Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final result = handler(options);
    if (result is _RawResponse) {
      return ResponseBody.fromString(
        result.body,
        result.status,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[result.contentType],
        },
      );
    }
    if (result is String) {
      return ResponseBody.fromString(
        result,
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['text/html'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode(result),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
