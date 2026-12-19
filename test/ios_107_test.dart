import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/windows/innertube_client.dart';

// 1.0.9+107: iPhone login YouTube/Discord dentro de la app.
// WKWebView nativo + Keychain, sesión en InnerTube (recomendaciones
// y playlists de la cuenta) y sesión muerta que no envenena lo
// anónimo. Nada de "Not available".
void main() {
  InnerTubeClient clientWith(
    Object Function(RequestOptions options) handler, {
    Future<Map<String, String>?> Function()? auth,
    Future<void> Function()? onRejected,
  }) {
    final dio = Dio(BaseOptions(validateStatus: (_) => true));
    dio.httpClientAdapter = _FakeAdapter(handler);
    return InnerTubeClient(
      dio: dio,
      authHeadersProvider: auth,
      onAuthRejected: onRejected,
    );
  }

  Map<String, dynamic> homeRoot() => <String, dynamic>{
    'contents': <String, dynamic>{
      'singleColumnBrowseResultsRenderer': <String, dynamic>{
        'tabs': <dynamic>[
          <String, dynamic>{
            'tabRenderer': <String, dynamic>{
              'content': <String, dynamic>{
                'sectionListRenderer': <String, dynamic>{
                  'contents': <dynamic>[
                    <String, dynamic>{
                      'musicCarouselShelfRenderer': <String, dynamic>{
                        'header': <String, dynamic>{
                          'musicCarouselShelfBasicHeaderRenderer':
                              <String, dynamic>{
                                'title': <String, dynamic>{
                                  'runs': <dynamic>[
                                    <String, dynamic>{'text': 'Para ti'},
                                  ],
                                },
                              },
                        },
                        'contents': <dynamic>[
                          <String, dynamic>{
                            'musicTwoRowItemRenderer': <String, dynamic>{
                              'title': <String, dynamic>{
                                'runs': <dynamic>[
                                  <String, dynamic>{'text': 'Mi mix'},
                                ],
                              },
                              'subtitle': <String, dynamic>{
                                'runs': <dynamic>[
                                  <String, dynamic>{'text': 'Playlist'},
                                ],
                              },
                              'navigationEndpoint': <String, dynamic>{
                                'browseEndpoint': <String, dynamic>{
                                  'browseId': 'VLPL123',
                                  'browseEndpointContextSupportedConfigs':
                                      <String, dynamic>{
                                        'browseEndpointContextMusicConfig':
                                            <String, dynamic>{
                                              'pageType':
                                                  'MUSIC_PAGE_TYPE_PLAYLIST',
                                            },
                                      },
                                },
                              },
                            },
                          },
                        ],
                      },
                    },
                  ],
                },
              },
            },
          },
        ],
      },
    },
  };

  test('con sesión: browse lleva Cookie y SAPISIDHASH', () async {
    var sawAuth = false;
    final client = clientWith(
      (options) {
        if (options.headers['Cookie'] == 'SAPISID=secreto' &&
            (options.headers['Authorization'] as String? ?? '')
                .startsWith('SAPISIDHASH ')) {
          sawAuth = true;
        }
        return homeRoot();
      },
      auth: () async => <String, String>{
        'Cookie': 'SAPISID=secreto',
        'Authorization': 'SAPISIDHASH 1_abc',
      },
    );
    final sections = await client.fetchYtmusicPage('FEmusic_home');
    expect(sawAuth, isTrue);
    expect(sections, isNotEmpty);
  });

  test('sesión rechazada: se borra y reintenta anónimo', () async {
    var calls = 0;
    var rejected = false;
    final client = clientWith(
      (options) {
        calls++;
        if (options.headers.containsKey('Cookie')) {
          return const _RawResponse(403, 'text/html', 'no');
        }
        return homeRoot();
      },
      auth: () async => <String, String>{'Cookie': 'SAPISID=muerta'},
      onRejected: () async => rejected = true,
    );
    final sections = await client.fetchYtmusicPage('FEmusic_home');
    expect(rejected, isTrue);
    expect(calls, 2);
    expect(sections, isNotEmpty);
  });

  test('playlists de la cuenta exigen sesión y parsean', () async {
    final anon = clientWith((_) => homeRoot());
    await expectLater(
      anon.getAccountPlaylists(),
      throwsA(
        isA<InnerTubeException>().having(
          (e) => e.message,
          'message',
          contains('Conecta tu cuenta'),
        ),
      ),
    );
    final client = clientWith(
      (_) => homeRoot(),
      auth: () async => <String, String>{'Cookie': 'SAPISID=x'},
    );
    final playlists = await client.getAccountPlaylists();
    expect(playlists.map((p) => p.browseId), contains('VLPL123'));
  });

  test('crear y agregar playlist de la cuenta con sesión', () async {
    final paths = <String>[];
    final client = clientWith(
      (options) {
        paths.add(options.uri.path);
        if (options.uri.path.contains('playlist/create')) {
          return <String, dynamic>{'playlistId': 'PLnueva'};
        }
        return <String, dynamic>{'status': 'STATUS_SUCCEEDED'};
      },
      auth: () async => <String, String>{'Cookie': 'SAPISID=x'},
    );
    final created = await client.createAccountPlaylist(
      'Favoritas',
      videoIds: const <String>['abc'],
    );
    expect(created.browseId, 'VLPLnueva');
    await client.addToAccountPlaylist('VLPLnueva', const <String>['def']);
    expect(paths.join(' '), contains('playlist/create'));
    expect(paths.join(' '), contains('browse/edit_playlist'));
  });

  test('iOS: WKWebView, Keychain y nada de Not available', () {
    final swift = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(swift, contains('WKWebView'));
    expect(swift, contains('kSecClassGenericPassword'));
    expect(swift, contains('youtube-login'));
    expect(swift, contains('discord-login'));
    expect(swift, contains('UIGlassEffect'));
    final connections = File(
      'lib/features/settings/connections_screen.dart',
    ).readAsStringSync();
    expect(connections, contains('UiKitView'));
    expect(connections, isNot(contains('s.unavailable')));
    final discord = File(
      'lib/core/discord/discord_presence.dart',
    ).readAsStringSync();
    expect(discord, contains("kDiscordApplicationId = '1582563521475121296'"));
  });

  test('versión +107 y update.json sigue oficial 1.0.8', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('1.0.9+107'));
    expect(File('update.json').readAsStringSync(), contains('1.0.8'));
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
