import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/windows/innertube_client.dart';
import 'package:pocoyitube_music/core/windows/windows_host.dart';

void main() {
  test('proxy: mpv pide abierto, googlevideo solo cerrado de 1 MB', () async {
    final data = Uint8List.fromList(
      List<int>.generate(2500000, (i) => i % 251),
    );
    final upstreamRanges = <String>[];
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstream.listen((request) async {
      final range = request.headers.value(HttpHeaders.rangeHeader);
      upstreamRanges.add(range ?? 'sin-range');
      final match = range == null
          ? null
          : RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range);
      if (match == null) {
        // Como googlevideo: abierto o sin Range = 403.
        request.response.statusCode = HttpStatus.forbidden;
        await request.response.close();
        return;
      }
      final start = int.parse(match.group(1)!);
      final end = int.parse(match.group(2)!);
      if (end - start + 1 > 1024 * 1024) {
        request.response.statusCode = HttpStatus.forbidden;
        await request.response.close();
        return;
      }
      request.response.statusCode = HttpStatus.partialContent;
      request.response.headers.contentLength = end - start + 1;
      request.response.add(data.sublist(start, end + 1));
      await request.response.close();
    });

    final proxy = StreamRangeProxy();
    final local = await proxy.register(
      'http://127.0.0.1:${upstream.port}/videoplayback'
      '?clen=${data.length}&mime=audio%2Fmp4&itag=140',
      const <String, String>{'User-Agent': 'prueba'},
    );
    expect(local, isNotNull);

    Future<List<int>> fetch(String? range) async {
      final client = HttpClient();
      final request = await client.getUrl(Uri.parse(local!));
      if (range != null) request.headers.set('Range', range);
      final response = await request.close();
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
      }
      client.close(force: true);
      expect(response.statusCode, range == null ? 200 : 206);
      return builder.takeBytes();
    }

    // Lo que pide libmpv al abrir: rango abierto.
    expect(await fetch('bytes=0-'), data);
    // Seek a mitad.
    expect(
      await fetch('bytes=2000000-'),
      data.sublist(2000000),
    );
    // Sufijo y completo sin Range.
    expect(await fetch('bytes=-100'), data.sublist(data.length - 100));
    expect(await fetch(null), data);
    // Hacia arriba TODO cerrado y de máximo 1 MB.
    expect(upstreamRanges, isNotEmpty);
    for (final range in upstreamRanges) {
      final match = RegExp(r'^bytes=(\d+)-(\d+)$').firstMatch(range);
      expect(match, isNotNull, reason: range);
      expect(
        int.parse(match!.group(2)!) - int.parse(match.group(1)!) + 1,
        lessThanOrEqualTo(1024 * 1024),
      );
    }
    await proxy.close();
    await upstream.close(force: true);
  });

  test('iPhone: AAC 140 primero, Android/Windows opus 251', () {
    Map<String, dynamic> root() => <String, dynamic>{
      'playabilityStatus': <String, dynamic>{'status': 'OK'},
      'streamingData': <String, dynamic>{
        'adaptiveFormats': <Map<String, dynamic>>[
          <String, dynamic>{
            'itag': 251,
            'mimeType': 'audio/webm; codecs="opus"',
            'url': 'https://googlevideo/opus',
            'bitrate': 160000,
          },
          <String, dynamic>{
            'itag': 140,
            'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
            'url': 'https://googlevideo/aac',
            'bitrate': 128000,
          },
        ],
      },
    };
    final ios = InnerTubeParser.parsePlayerResponse(
      root(),
      isVideo: false,
      preferAac: true,
    );
    expect((ios as PlayerUrl).url, 'https://googlevideo/aac');
    final other = InnerTubeParser.parsePlayerResponse(root(), isVideo: false);
    expect((other as PlayerUrl).url, 'https://googlevideo/opus');
  });

  test('versión +105, proxy y error visible; update.json oficial 1.0.8', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('version: 1.0.9+107'));
    final host = File('lib/core/windows/windows_host.dart').readAsStringSync();
    expect(host, contains('class StreamRangeProxy'));
    expect(host, contains('preferAac: Platform.isIOS'));
    expect(host, contains('No se pudo reproducir'));
    final update = File('update.json').readAsStringSync();
    expect(update, contains('1.0.8'));
  });
}
