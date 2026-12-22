import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/windows/windows_host.dart';

// Tests de la capa Windows sin red ni binarios reales: motor,
// InnerTube, HTTP y procesos son fakes inyectados; el estado y las
// descargas van a un temporal.

MediaItem song(String id, {String? title, String channel = 'Artista'}) =>
    MediaItem(
      id: id,
      title: title ?? 'Rola $id',
      channel: channel,
      thumbnailUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
      webpageUrl: 'https://music.youtube.com/watch?v=$id',
      durationMs: 180000,
    );

class FakeEngine implements WindowsPlayerEngine {
  final StreamController<bool> _playing = StreamController<bool>.broadcast();
  final StreamController<bool> _buffering = StreamController<bool>.broadcast();
  final StreamController<bool> _completed = StreamController<bool>.broadcast();
  final StreamController<String> _error = StreamController<String>.broadcast();

  final List<String> opened = <String>[];
  final List<Map<String, String>?> openedHeaders = <Map<String, String>?>[];
  Duration positionValue = Duration.zero;
  Duration durationValue = const Duration(minutes: 3);
  bool playingValue = false;
  double volumeValue = 1;
  double rateValue = 1;

  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<bool> get bufferingStream => _buffering.stream;
  @override
  Stream<bool> get completedStream => _completed.stream;
  @override
  Stream<String> get errorStream => _error.stream;
  @override
  Duration get position => positionValue;
  @override
  Duration get duration => durationValue;
  @override
  bool get playing => playingValue;
  @override
  bool get buffering => false;
  @override
  ({int? sampleRateHz, int? bitDepth, int? bitrateKbps})? get audioInfo =>
      (sampleRateHz: 48000, bitDepth: null, bitrateKbps: 160);

  void complete() => _completed.add(true);

  @override
  Future<void> open(String source, {Map<String, String>? httpHeaders}) async {
    opened.add(source);
    openedHeaders.add(httpHeaders);
    positionValue = Duration.zero;
  }

  @override
  Future<void> play() async {
    playingValue = true;
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    playingValue = false;
    _playing.add(false);
  }

  @override
  Future<void> stop() async {
    playingValue = false;
    _playing.add(false);
  }

  @override
  Future<void> seek(Duration position) async => positionValue = position;

  @override
  Future<void> setVolume(double volume) async => volumeValue = volume;

  @override
  Future<void> setRate(double rate) async => rateValue = rate;

  bool spatialValue = false;

  @override
  Future<void> setSpatialAudio(bool enabled) async => spatialValue = enabled;

  @override
  Future<void> dispose() async {}
}

class FakeInnerTube implements WindowsInnertubeClient {
  List<HomeSection> homeSections = const <HomeSection>[];
  Map<String, List<MediaItem>> autoplay = <String, List<MediaItem>>{};
  int resolveCalls = 0;
  Object? resolveError;
  int resolveFailuresBeforeSuccess = 0;
  bool resolveReturnsNull = false;
  Duration? resolveDelay;
  final List<String> invalidated = <String>[];

  @override
  Future<List<HomeSection>> getHomeSections() async => homeSections;

  @override
  Future<List<RadioMix>> getRadioMixes() async => const <RadioMix>[];

  @override
  Future<List<MediaItem>> getRadioTracks(MediaItem item) async => <MediaItem>[
    song('radiotrack1'),
  ];

  @override
  Future<CategorizedSearchResults> searchCategorized(
    String query, {
    int limit = 40,
  }) async => CategorizedSearchResults(songs: <MediaItem>[song('search00001')]);

  @override
  Future<List<String>> searchSuggestions(String query) async => <String>[
    '$query rodeo',
  ];

  @override
  Future<CollectionPageData?> getCollection(MediaItem item) async =>
      CollectionPageData(item: item, tracks: <MediaItem>[song('collect0001')]);

  @override
  Future<ArtistPageData?> getArtistPage(MediaItem item) async =>
      ArtistPageData(item: item);

  @override
  Future<MediaItem?> resolveArtist(String name) async => null;

  @override
  Future<List<MediaItem>> fetchAutoplay(
    String videoId, {
    int limit = 15,
  }) async => autoplay[videoId] ?? const <MediaItem>[];

  @override
  Future<WindowsResolvedStream?> resolveStreamUrl(
    MediaItem media, {
    bool isVideo = false,
  }) async {
    resolveCalls++;
    if (resolveDelay != null) await Future<void>.delayed(resolveDelay!);
    if (resolveFailuresBeforeSuccess > 0) {
      resolveFailuresBeforeSuccess--;
      throw StateError('red caída');
    }
    if (resolveError != null) throw resolveError!;
    if (resolveReturnsNull) return null;
    return WindowsResolvedStream(
      url: 'https://googlevideo.example/${media.id}',
      httpHeaders: const <String, String>{'User-Agent': 'fake'},
    );
  }

  @override
  void invalidateStreamCache(String videoId, {required bool isVideo}) =>
      invalidated.add(videoId);
}

class FakeHttp implements WindowsHttpClient {
  final Map<String, WindowsHttpResponse> routes =
      <String, WindowsHttpResponse>{};
  final List<Uri> requested = <Uri>[];

  void json(String host, String path, Object body) {
    routes['$host$path'] = WindowsHttpResponse(
      statusCode: 200,
      bytes: utf8.encode(jsonEncode(body)),
    );
  }

  void text(String host, String path, String body) {
    routes['$host$path'] = WindowsHttpResponse(
      statusCode: 200,
      bytes: utf8.encode(body),
    );
  }

  void bytes(String host, String path, List<int> body) {
    routes['$host$path'] = WindowsHttpResponse(statusCode: 200, bytes: body);
  }

  @override
  Future<WindowsHttpResponse> get(
    Uri url, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
    void Function(int received, int? total)? onProgress,
  }) async {
    requested.add(url);
    final response = routes['${url.host}${url.path}'];
    if (response == null) {
      return const WindowsHttpResponse(statusCode: 404, bytes: <int>[]);
    }
    onProgress?.call(response.bytes.length, response.bytes.length);
    return response;
  }
}

class FakeProcess implements WindowsRunningProcess {
  FakeProcess(this._onKill);

  final void Function() _onKill;
  final StreamController<String> _lines = StreamController<String>();
  final Completer<int> _exit = Completer<int>();
  bool killed = false;

  void emit(String line) {
    if (!_lines.isClosed) _lines.add(line);
  }

  Future<void> finish(int code) async {
    if (!_lines.isClosed) await _lines.close();
    if (!_exit.isCompleted) _exit.complete(code);
  }

  @override
  Stream<String> get lines => _lines.stream;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  void kill() {
    killed = true;
    _onKill();
    unawaited(finish(-1));
  }
}

/// Procesos falsos: yt-dlp "descarga" creando el archivo de staging,
/// ffmpeg "incrusta" copiando la entrada a la salida y ffprobe
/// responde JSON. Sin binarios reales.
class FakeRunner implements WindowsProcessRunner {
  final List<(String, List<String>)> calls = <(String, List<String>)>[];
  bool hangDownloads = false;
  bool failDownloads = false;
  String videoDetailsJson = '';

  @override
  Future<WindowsRunningProcess> start(
    String executable,
    List<String> arguments,
  ) async {
    calls.add((executable, arguments));
    late final FakeProcess process;
    process = FakeProcess(() {});
    unawaited(() async {
      await Future<void>.delayed(Duration.zero);
      if (executable.contains('ffprobe')) {
        process.emit(
          jsonEncode(<String, dynamic>{
            'streams': <Map<String, dynamic>>[
              <String, dynamic>{
                'codec_name': 'mp3',
                'sample_rate': '44100',
                'bits_per_raw_sample': '0',
                'bit_rate': '320000',
              },
            ],
            'format': <String, dynamic>{
              'duration': '180.5',
              'bit_rate': '320000',
            },
          }),
        );
        await process.finish(0);
        return;
      }
      if (executable.contains('ffmpeg')) {
        final input = arguments[arguments.indexOf('-i') + 1];
        final output = arguments.last;
        await File(input).copy(output);
        await process.finish(0);
        return;
      }
      // yt-dlp
      if (arguments.contains('--dump-single-json')) {
        process.emit(videoDetailsJson);
        await process.finish(videoDetailsJson.isEmpty ? 1 : 0);
        return;
      }
      if (hangDownloads) {
        process.emit('[download]   10.0% of 3.00MiB');
        return; // hasta que lo maten
      }
      if (failDownloads) {
        process.emit('ERROR: Video unavailable');
        await process.finish(1);
        return;
      }
      final template = arguments[arguments.indexOf('-o') + 1];
      final ext = arguments.contains('--merge-output-format')
          ? 'mp4'
          : arguments[arguments.indexOf('--audio-format') + 1];
      process.emit('[download]   42.3% of 3.00MiB at 1.00MiB/s');
      process.emit('[download]  100.0% of 3.00MiB');
      process.emit('[ExtractAudio] Destination: x');
      final file = File(template.replaceAll('%(ext)s', ext));
      await file.parent.create(recursive: true);
      await file.writeAsBytes(List<int>.filled(2048, 7));
      await process.finish(0);
    }());
    return process;
  }
}

List<int> buildZip(Map<String, List<int>> entries, {bool deflate = false}) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  void u16(BytesBuilder b, int v) => b.add(<int>[v & 0xFF, (v >> 8) & 0xFF]);
  void u32(BytesBuilder b, int v) => b.add(<int>[
    v & 0xFF,
    (v >> 8) & 0xFF,
    (v >> 16) & 0xFF,
    (v >> 24) & 0xFF,
  ]);
  for (final entry in entries.entries) {
    final name = utf8.encode(entry.key);
    final data = deflate
        ? ZLibEncoder(raw: true).convert(entry.value)
        : entry.value;
    final offset = out.length;
    u32(out, 0x04034b50);
    u16(out, 20);
    u16(out, 0);
    u16(out, deflate ? 8 : 0);
    u16(out, 0);
    u16(out, 0);
    u32(out, 0);
    u32(out, data.length);
    u32(out, entry.value.length);
    u16(out, name.length);
    u16(out, 0);
    out.add(name);
    out.add(data);

    u32(central, 0x02014b50);
    u16(central, 20);
    u16(central, 20);
    u16(central, 0);
    u16(central, deflate ? 8 : 0);
    u16(central, 0);
    u16(central, 0);
    u32(central, 0);
    u32(central, data.length);
    u32(central, entry.value.length);
    u16(central, name.length);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u32(central, 0);
    u32(central, offset);
    central.add(name);
  }
  final centralOffset = out.length;
  out.add(central.toBytes());
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, entries.length);
  u16(out, entries.length);
  u32(out, central.length);
  u32(out, centralOffset);
  u16(out, 0);
  return out.toBytes();
}

Future<void> waitFor(
  FutureOr<bool> Function() condition, {
  String reason = '',
}) async {
  for (var i = 0; i < 200; i++) {
    if (await condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('waitFor agotado: $reason');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late FakeEngine engine;
  late FakeInnerTube innertube;
  late FakeHttp http;
  late FakeRunner runner;
  late WindowsHost host;
  var idCounter = 0;

  WindowsPaths paths() => WindowsPaths(
    appDataDir: '${temp.path}/appdata',
    musicDir: '${temp.path}/Music',
    videosDir: '${temp.path}/Videos',
    cacheDir: '${temp.path}/cache',
  );

  WindowsHost makeHost({List<String> launchArgs = const <String>[]}) {
    final created = WindowsHost(
      innertube: innertube,
      playerEngine: engine,
      processRunner: runner,
      httpClient: http,
      paths: paths(),
      folderPicker: () async => '${temp.path}/Elegida',
      clipboardWriter: (text) async {},
      launchArgs: launchArgs,
      idGenerator: () => 'dl_test${++idCounter}',
    );
    addTearDown(created.dispose);
    return created;
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('windows_host_test_');
    // Primero el borrado: los tearDown corren en LIFO y el dispose
    // del host (registrado después) tiene que ir antes.
    addTearDown(() => temp.delete(recursive: true));
    engine = FakeEngine();
    innertube = FakeInnerTube();
    http = FakeHttp();
    runner = FakeRunner();
    idCounter = 0;
    host = makeHost();
  });

  group('ayudas puras', () {
    test('cola: búsqueda solo la rola; colección en orden sin tope', () {
      final tracks = <MediaItem>[
        for (var i = 0; i < 15; i++)
          song('track${i.toString().padLeft(6, '0')}'),
      ];
      expect(
        windowsQueueItems(
          tracks[2],
          tracks,
          fromSearch: true,
          orderedCollection: false,
        ).map((e) => e.id),
        <String>[tracks[2].id],
      );
      expect(
        windowsQueueItems(
          tracks[2],
          tracks,
          fromSearch: false,
          orderedCollection: true,
        ).length,
        13,
      );
      expect(
        windowsQueueItems(
          tracks[2],
          tracks,
          fromSearch: false,
          orderedCollection: false,
        ).length,
        11, // la rola + 10 de respaldo
      );
    });

    test('layout: ocultos, desconocidos y faltantes', () {
      final layout = parseWindowsHomeLayout(<String>[
        '-quickPlay',
        'recommended',
        'inventada',
      ]);
      expect(layout.map((e) => e.id), <String>[
        'quickPlay',
        'recommended',
        'topPicks',
        'recentlyPlayed',
        'recentlyAdded',
      ]);
      expect(layout.first.visible, isFalse);
    });

    test('nombre de archivo seguro para Windows', () {
      expect(sanitizeWindowsFileBaseName('a/b:c*d?e'), 'a b c d e');
      expect(sanitizeWindowsFileBaseName('CON'), 'CON (canción)');
      expect(sanitizeWindowsFileBaseName('  ...  '), isNull);
      expect(sanitizeWindowsFileBaseName('x' * 100)!.length, 80);
    });

    test('args yt-dlp por formato y calidad', () {
      List<String> args(
        String format, {
        String bitrate = '320',
        int depth = 16,
      }) => buildWindowsYtDlpArgs(
        url: 'https://music.youtube.com/watch?v=x',
        outputTemplate: 'out.%(ext)s',
        ffmpegDir: 'tools',
        isVideo: false,
        audioFormat: format,
        audioBitrate: bitrate,
        videoHeight: null,
        flacBitDepth: depth,
      );
      expect(
        args('MP3'),
        containsAllInOrder(<String>[
          '--audio-format',
          'mp3',
          '--audio-quality',
          '0',
        ]),
      );
      expect(args('MP3', bitrate: '128'), contains('--audio-quality'));
      expect(
        args('FLAC', depth: 24).join(' '),
        contains('-bits_per_raw_sample 24'),
      );
      expect(args('WAV').join(' '), contains('--audio-format wav'));
      expect(args('WAV'), isNot(contains('--audio-quality')));
      final video = buildWindowsYtDlpArgs(
        url: 'u',
        outputTemplate: 'o',
        ffmpegDir: 't',
        isVideo: true,
        audioFormat: 'MP3',
        audioBitrate: '320',
        videoHeight: 720,
        flacBitDepth: 16,
      );
      expect(video.join(' '), contains('bestvideo[height<=720]'));
      expect(video.join(' '), contains('--merge-output-format mp4'));
    });

    test('progreso yt-dlp parseado con techo 99', () {
      expect(parseWindowsYtDlpProgress('[download]  42.3% of 3MiB'), 42);
      expect(parseWindowsYtDlpProgress('[download] 100.0% of 3MiB'), 99);
      expect(parseWindowsYtDlpProgress('[ExtractAudio] Destination'), 99);
      expect(parseWindowsYtDlpProgress('[youtube] abc: Downloading'), isNull);
    });

    test('zip: stored y deflate, solo la entrada pedida', () {
      final stored = buildZip(<String, List<int>>{
        'ffmpeg-9.1/bin/ffmpeg.exe': <int>[1, 2, 3],
        'ffmpeg-9.1/bin/ffprobe.exe': <int>[4, 5],
      });
      expect(extractWindowsZipEntry(stored, '/bin/ffmpeg.exe'), <int>[1, 2, 3]);
      final deflated = buildZip(<String, List<int>>{
        'ffmpeg-9.1/bin/ffmpeg.exe': List<int>.filled(500, 9),
      }, deflate: true);
      expect(
        extractWindowsZipEntry(deflated, '/bin/ffmpeg.exe'),
        List<int>.filled(500, 9),
      );
      expect(extractWindowsZipEntry(stored, '/bin/nope.exe'), isNull);
    });

    test('LRC con palabras y TTML con sílabas/agente/fondo', () {
      final lrc = parseWindowsLrc(
        '[00:01.00]<00:01.00>Hola <00:01.50>mundo\n[00:03.00]Otra línea',
      );
      expect(lrc.length, 2);
      expect(lrc.first.words.map((w) => w.text), <String>['Hola', 'mundo']);
      expect(lrc.first.words.first.endMs, 1500);
      expect(lrc.last.words, isEmpty);

      final ttml = parseWindowsTtml(
        '<tt><body><div>'
        '<p begin="1.000" end="3.000" ttm:agent="v1">'
        '<span begin="1.000" end="1.500">Ho</span>'
        '<span begin="1.500" end="2.000">la</span> '
        '<span begin="2.000" end="3.000">mundo</span>'
        '<span ttm:role="x-bg">(eco)</span>'
        '</p></div></body></tt>',
      );
      expect(ttml.single.singer, 'v1');
      expect(ttml.single.background, '(eco)');
      expect(ttml.single.words.first.text, 'Hola');
      expect(ttml.single.words.first.syllables.length, 2);
      expect(ttml.single.text, 'Hola mundo');
    });

    test('misma grabación y formato de letra para incrustar', () {
      expect(
        windowsSameRecording('Rola (Remix)', 'Rola', 'Artista', 'Artista'),
        isFalse,
      );
      expect(
        windowsSameRecording(
          'Rola',
          'Rola (Official Video)',
          'Artista feat. X',
          'Artista',
        ),
        isTrue,
      );
      final formatted = formatWindowsLyricsForEmbed(<LyricLine>[
        const LyricLine(text: 'Hola', startMs: 1000, background: 'eco'),
      ]);
      expect(formatted!.kind, 'sincronizada por línea');
      expect(formatted.text, '[00:01.000]Hola (eco)');
    });

    test('inicio compuesto: orden del layout, ocultos fuera', () {
      final sections = composeWindowsHomeSections(
        ytmSections: <HomeSection>[
          HomeSection(
            title: 'Mixes para ti',
            items: <MediaItem>[song('mix00000001'), song('mix00000002')],
            source: 'FEmusic_home',
            kind: 'ytmShelf',
          ),
          HomeSection(
            title: 'Estantería',
            items: <MediaItem>[song('shelf000001')],
            source: 'FEmusic_home',
            kind: 'ytmShelf',
          ),
        ],
        history: <MediaItem>[song('hist0000001')],
        downloads: const <DownloadEntity>[],
        layout: parseWindowsHomeLayout(<String>['-quickPlay']),
        nowMs: 0,
      );
      expect(sections.map((s) => s.kind), <String>[
        'topPicks',
        'recentlyPlayed',
        'recommended',
        'ytmShelf',
      ]);
      expect(sections.last.title, 'Estantería');
    });
  });

  group('reproductor', () {
    test('colección en orden y similar solo al final', () async {
      final tracks = <MediaItem>[song('aaaaaaaaaaa'), song('bbbbbbbbbbb')];
      innertube.autoplay['bbbbbbbbbbb'] = <MediaItem>[song('ccccccccccc')];
      await host.playStream(
        tracks.first,
        queue: tracks,
        orderedCollection: true,
      );
      var state = await host.playerStateStream.first;
      expect(state.queue.map((t) => t.videoId), <String>[
        'aaaaaaaaaaa',
        'bbbbbbbbbbb',
      ]);
      expect(state.isPlaying, isTrue);
      expect(engine.openedHeaders.first?['User-Agent'], 'fake');

      engine.complete();
      await waitFor(() async {
        state = await host.playerStateStream.first;
        return state.currentIndex == 1;
      }, reason: 'segunda de la colección');
      // Al sonar la última, el refill mete lo similar DETRÁS.
      await waitFor(() async {
        state = await host.playerStateStream.first;
        return state.queue.length == 3;
      }, reason: 'similar tras la colección');
      expect(state.queue.last.videoId, 'ccccccccccc');

      engine.complete();
      await waitFor(() async {
        state = await host.playerStateStream.first;
        return state.currentIndex == 2;
      }, reason: 'suena la similar');
    });

    test('sin orden: autoplay detrás de la siguiente conocida', () async {
      final context = <MediaItem>[
        song('aaaaaaaaaaa'),
        song('bbbbbbbbbbb'),
        song('ddddddddddd'),
      ];
      innertube.autoplay['aaaaaaaaaaa'] = <MediaItem>[song('ccccccccccc')];
      await host.playStream(context.first, queue: context);
      await waitFor(() async {
        final state = await host.playerStateStream.first;
        return state.queue.length == 3;
      }, reason: 'tail de autoplay');
      final state = await host.playerStateStream.first;
      expect(state.queue.map((t) => t.videoId), <String>[
        'aaaaaaaaaaa',
        'bbbbbbbbbbb',
        'ccccccccccc',
      ]);
    });

    test('transporte: pausa, seek, next/prev, repeat, shuffle, like', () async {
      final tracks = <MediaItem>[
        song('aaaaaaaaaaa'),
        song('bbbbbbbbbbb'),
        song('ccccccccccc'),
      ];
      await host.playStream(
        tracks.first,
        queue: tracks,
        orderedCollection: true,
      );
      await host.togglePlay();
      expect((await host.playerStateStream.first).isPlaying, isFalse);
      await host.togglePlay();
      await host.seekTo(60000);
      expect(engine.position, const Duration(seconds: 60));
      // Anterior con >3 s reinicia; con poco, salta atrás.
      await host.next();
      expect((await host.playerStateStream.first).currentIndex, 1);
      engine.positionValue = const Duration(seconds: 30);
      await host.previous();
      expect((await host.playerStateStream.first).currentIndex, 1);
      expect(engine.position, Duration.zero);
      await host.previous();
      expect((await host.playerStateStream.first).currentIndex, 0);

      await host.cycleRepeatMode();
      expect((await host.playerStateStream.first).repeatMode, 1);
      await host.cycleRepeatMode();
      expect((await host.playerStateStream.first).repeatMode, 2);
      engine.complete(); // repeat one: reinicia la misma
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect((await host.playerStateStream.first).currentIndex, 0);
      expect(engine.playing, isTrue);
      await host.cycleRepeatMode();
      expect((await host.playerStateStream.first).repeatMode, 0);

      await host.toggleShuffle();
      var state = await host.playerStateStream.first;
      expect(state.shuffle, isTrue);
      expect(state.currentIndex, 0);
      expect(state.queue.first.videoId, 'aaaaaaaaaaa');
      await host.toggleShuffle();
      state = await host.playerStateStream.first;
      expect(state.shuffle, isFalse);
      expect(state.queue.map((t) => t.videoId), <String>[
        'aaaaaaaaaaa',
        'bbbbbbbbbbb',
        'ccccccccccc',
      ]);

      await host.setPlaybackSpeed(1.5);
      await host.setVolume(0.4);
      expect(engine.rateValue, 1.5);
      expect(engine.volumeValue, 0.4);
      await host.playAt(2);
      expect((await host.playerStateStream.first).currentIndex, 2);
      await host.toggleLike();
      expect((await host.playerStateStream.first).isLiked, isTrue);
      await host.setLiked(
        title: tracks[2].title,
        channel: tracks[2].channel,
        liked: false,
      );
      expect((await host.playerStateStream.first).isLiked, isFalse);
      await host.stopPlayback();
      expect((await host.playerStateStream.first).hasTrack, isFalse);
    });

    test('resolve transitorio reintenta; permanente no', () async {
      innertube.resolveFailuresBeforeSuccess = 1;
      await host.playStream(song('aaaaaaaaaaa'));
      expect((await host.playerStateStream.first).isPlaying, isTrue);
      expect(innertube.resolveCalls, greaterThanOrEqualTo(2));

      final callsBefore = innertube.resolveCalls;
      innertube.resolveError = StateError('No reproducible: age gate');
      await host.playStream(song('bbbbbbbbbbb'));
      expect((await host.playerStateStream.first).hasTrack, isFalse);
      expect(innertube.resolveCalls, callsBefore + 1);
    });

    test('args y parseo del respaldo yt-dlp de reproducción', () {
      final args = buildWindowsYtDlpResolveArgs(
        url: 'https://music.youtube.com/watch?v=aaaaaaaaaaa',
        isVideo: false,
      );
      expect(args, contains('--dump-single-json'));
      expect(args, contains('--socket-timeout'));
      expect(args, contains('--retries'));
      expect(args, contains('bestaudio/best'));
      final parsed = parseWindowsYtDlpResolveJson(
        jsonEncode(<String, dynamic>{
          'url': 'https://googlevideo.example/rola',
          'http_headers': <String, String>{'User-Agent': 'yt-dlp'},
        }),
      );
      expect(parsed?.url, 'https://googlevideo.example/rola');
      expect(parsed?.httpHeaders?['User-Agent'], 'yt-dlp');
      expect(parseWindowsYtDlpResolveJson('no json'), isNull);
      expect(parseWindowsYtDlpResolveJson('{"url": null}'), isNull);
    });

    test('InnerTube sin URL suena por respaldo yt-dlp', () async {
      innertube.resolveReturnsNull = true;
      runner.videoDetailsJson = jsonEncode(<String, dynamic>{
        'url': 'https://googlevideo.example/respaldo',
        'http_headers': <String, String>{'User-Agent': 'yt-dlp'},
      });
      final tools = Directory('${temp.path}/appdata/tools');
      await tools.create(recursive: true);
      await File('${tools.path}/yt-dlp.exe').writeAsBytes(<int>[77, 90]);
      await host.playStream(song('aaaaaaaaaaa'));
      final state = await host.playerStateStream.first;
      expect(state.isPlaying, isTrue);
      expect(engine.opened.last, 'https://googlevideo.example/respaldo');
      expect(engine.openedHeaders.last?['User-Agent'], 'yt-dlp');
      expect(
        runner.calls.any((call) => call.$2.contains('--dump-single-json')),
        isTrue,
      );
    });

    test('si ni yt-dlp puede, el error real se ve en el estado', () async {
      innertube.resolveReturnsNull = true;
      runner.videoDetailsJson = '';
      final tools = Directory('${temp.path}/appdata/tools');
      await tools.create(recursive: true);
      await File('${tools.path}/yt-dlp.exe').writeAsBytes(<int>[77, 90]);
      await host.playStream(song('aaaaaaaaaaa'));
      final state = await host.playerStateStream.first;
      expect(state.hasTrack, isFalse);
      expect(state.errorMessage, contains('yt-dlp'));
    });

    test('escritorio: X para cerrar en vez de barra de deslizar', () {
      final source = File('lib/features/player/player_screen.dart')
          .readAsStringSync();
      expect(source, contains('isDesktopPlatform'));
      expect(source, contains("ValueKey('player-close-x')"));
      expect(source, contains('Icons.close'));
    });

    test('InnerTube sin URL: la siguiente rola va directo a yt-dlp', () async {
      innertube.resolveReturnsNull = true;
      runner.videoDetailsJson = jsonEncode(<String, dynamic>{
        'url': 'https://googlevideo.example/respaldo',
        'http_headers': <String, String>{'User-Agent': 'yt-dlp'},
      });
      final tools = Directory('${temp.path}/appdata/tools');
      await tools.create(recursive: true);
      await File('${tools.path}/yt-dlp.exe').writeAsBytes(<int>[77, 90]);
      await host.playStream(song('aaaaaaaaaaa'));
      expect((await host.playerStateStream.first).isPlaying, isTrue);
      final callsAfterFirst = innertube.resolveCalls;
      // Segunda rola: sin pagar otra vez la espera de InnerTube.
      await host.playStream(song('bbbbbbbbbbb'));
      expect((await host.playerStateStream.first).isPlaying, isTrue);
      expect(innertube.resolveCalls, callsAfterFirst);
    });

    test('InnerTube colgado: yt-dlp entra en paralelo y gana', () async {
      innertube.resolveDelay = const Duration(seconds: 30);
      runner.videoDetailsJson = jsonEncode(<String, dynamic>{
        'url': 'https://googlevideo.example/respaldo',
        'http_headers': <String, String>{'User-Agent': 'yt-dlp'},
      });
      final tools = Directory('${temp.path}/appdata/tools');
      await tools.create(recursive: true);
      await File('${tools.path}/yt-dlp.exe').writeAsBytes(<int>[77, 90]);
      final stopwatch = Stopwatch()..start();
      await host.playStream(song('aaaaaaaaaaa'));
      expect((await host.playerStateStream.first).isPlaying, isTrue);
      expect(engine.opened.last, 'https://googlevideo.example/respaldo');
      // Hedge de 900 ms + yt-dlp falso: muy por debajo de los 30 s.
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('archivo local suena sin resolve', () async {
      final file = File('${temp.path}/rola.mp3');
      await file.writeAsBytes(<int>[1, 2, 3]);
      await host.playStream(
        MediaItem(
          id: 'local:dl_x',
          title: 'Local',
          channel: 'Artista',
          webpageUrl: file.path,
          isLocal: true,
        ),
      );
      final state = await host.playerStateStream.first;
      expect(state.isPlaying, isTrue);
      expect(state.videoId, '');
      expect(engine.opened.last, contains('rola.mp3'));
      final info = await host.getAudioInfo();
      expect(info?['source'], 'local');
      expect(info?['format'], 'MP3');
    });
  });

  group('descargas y herramientas', () {
    void seedTools() {
      http.bytes(
        'github.com',
        '/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe',
        <int>[77, 90],
      );
      http.bytes(
        'www.gyan.dev',
        '/ffmpeg/builds/ffmpeg-release-essentials.zip',
        buildZip(<String, List<int>>{
          'ffmpeg-9.1-essentials_build/bin/ffmpeg.exe': <int>[1],
          'ffmpeg-9.1-essentials_build/bin/ffprobe.exe': <int>[2],
        }),
      );
    }

    test('primer uso descarga yt-dlp y ffmpeg oficiales a AppData', () async {
      seedTools();
      expect(await host.ensureEngineReady(), EngineState.ready);
      expect(
        await File('${temp.path}/appdata/tools/yt-dlp.exe').exists(),
        isTrue,
      );
      expect(
        await File('${temp.path}/appdata/tools/ffmpeg.exe').exists(),
        isTrue,
      );
      expect(
        await File('${temp.path}/appdata/tools/ffprobe.exe').exists(),
        isTrue,
      );
    });

    test('descarga MP3 completa con letra y portada incrustadas', () async {
      seedTools();
      http.json('lrclib.net', '/api/get', <String, dynamic>{
        'syncedLyrics': '[00:01.00]Hola mundo',
        'duration': 180,
      });
      http.bytes(
        'i.ytimg.com',
        '/vi/aaaaaaaaaaa/maxresdefault.jpg',
        List<int>.filled(4096, 3),
      );
      final id = await host.startDownload(song('aaaaaaaaaaa'));
      expect(id, isNotNull);
      await waitFor(() async {
        final downloads = await host.getDownloads();
        return downloads.single.status == 'COMPLETED';
      }, reason: 'descarga completada');
      final entity = (await host.getDownloads()).single;
      expect(entity.progress, 100);
      expect(entity.filePath, contains('PocoyiTUBE Music'));
      expect(await File(entity.filePath!).exists(), isTrue);
      // ffmpeg de incrustación recibió la letra y la portada.
      final embedCall = runner.calls
          .where((call) => call.$1.contains('ffmpeg'))
          .single;
      expect(embedCall.$2.join(' '), contains('lyrics=[00:01.000]Hola mundo'));
      expect(embedCall.$2, contains('attached_pic'));
      // Y el stream emitió el estado final.
      final streamed = await host.downloadsStream.first;
      expect(streamed.single.status, 'COMPLETED');
    });

    test('cancelar, reintentar y borrar', () async {
      seedTools();
      runner.hangDownloads = true;
      final id = await host.startDownload(song('aaaaaaaaaaa'));
      await waitFor(() async {
        final downloads = await host.getDownloads();
        return downloads.single.status == 'DOWNLOADING';
      }, reason: 'descargando');
      await host.cancelDownload(id!);
      await waitFor(() async {
        final downloads = await host.getDownloads();
        return downloads.single.status == 'CANCELLED';
      }, reason: 'cancelada');

      runner.hangDownloads = false;
      final retryId = await host.retryDownload(id);
      expect(retryId, isNotNull);
      expect(retryId, isNot(id));
      await waitFor(() async {
        final downloads = await host.getDownloads();
        return downloads.any((d) => d.id == retryId && d.status == 'COMPLETED');
      }, reason: 'reintento completado');
      final completed = (await host.getDownloads()).firstWhere(
        (d) => d.id == retryId,
      );
      final path = completed.filePath!;
      await host.deleteDownload(retryId!);
      expect(await File(path).exists(), isFalse);
      expect((await host.getDownloads()).any((d) => d.id == retryId), isFalse);
    });

    test('carpeta elegida manda; volver a la predeterminada', () async {
      seedTools();
      await Directory('${temp.path}/Elegida').create(recursive: true);
      final chosen = await host.chooseDownloadFolder();
      expect(chosen?.isCustom, isTrue);
      expect(chosen?.available, isTrue);
      final id = await host.startDownload(song('aaaaaaaaaaa'));
      await waitFor(() async {
        final downloads = await host.getDownloads();
        return downloads.single.status == 'COMPLETED';
      }, reason: 'descarga en carpeta elegida');
      expect(
        (await host.getDownloads()).single.filePath,
        startsWith('${temp.path}/Elegida'),
      );
      expect(id, isNotNull);
      final cleared = await host.clearDownloadFolder();
      expect(cleared.isCustom, isFalse);
    });

    test('fetchVideoDetails con yt-dlp --dump-single-json', () async {
      seedTools();
      runner.videoDetailsJson = jsonEncode(<String, dynamic>{
        'id': 'aaaaaaaaaaa',
        'title': 'Video',
        'channel': 'Canal',
        'duration': 200,
        'webpage_url': 'https://www.youtube.com/watch?v=aaaaaaaaaaa',
        'thumbnails': <Map<String, dynamic>>[
          <String, dynamic>{'url': 'https://i.ytimg.com/x.jpg', 'width': 1280},
        ],
      });
      final details = await host.fetchVideoDetails(
        'https://youtu.be/aaaaaaaaaaa',
      );
      expect(details?.title, 'Video');
      expect(details?.durationMs, 200000);
    });
  });

  group('biblioteca, letras y honestidad Windows', () {
    test('biblioteca/layout/likes persisten entre instancias', () async {
      await host.saveUserLibraryJson('{"version":1,"favorites":[]}');
      await host.setHomeLayout(<String>['-quickPlay', 'topPicks']);
      await host.setLiked(title: 'Rola', channel: 'Artista', liked: true);
      // Dar tiempo a la escritura serializada.
      await waitFor(() async {
        final file = File('${temp.path}/appdata/windows_host_state.json');
        return await file.exists() &&
            (await file.readAsString()).contains('favorites');
      }, reason: 'estado guardado');

      final other = makeHost();
      expect(await other.getUserLibraryJson(), contains('favorites'));
      final layout = await other.getHomeLayout();
      expect(layout.first.id, 'quickPlay');
      expect(layout.first.visible, isFalse);
    });

    test('letras: gana barrido y se antepone el prefijo', () async {
      http.json('lrc.red', '/search.json', <String, dynamic>{
        'hits': <Map<String, dynamic>>[
          <String, dynamic>{
            'isrc': 'USRC12345678',
            'title': 'Rola',
            'artist': 'Artista',
            'duration': 180,
          },
        ],
      });
      http.text(
        'lrc.red',
        '/s/USRC12345678.ttml',
        '<tt><body><div>'
            '<p begin="10.000" end="12.000">'
            '<span begin="10.000" end="11.000">Tarde</span> '
            '<span begin="11.000" end="12.000">llega</span>'
            '</p></div></body></tt>',
      );
      http.json('lrclib.net', '/api/get', <String, dynamic>{
        'syncedLyrics': '[00:01.00]Primera línea\n[00:10.00]Tarde llega',
        'duration': 180,
      });
      final lyrics = await host.fetchLyrics('x', 'Rola', 'Artista', 180000);
      expect(lyrics?.source, 'lrc.red');
      expect(lyrics!.lines.first.text, 'Primera línea');
      expect(lyrics.lines.last.words, isNotEmpty);
    });

    test('permisos concedidos, sin Cast, update honesto, share', () async {
      final permissions = await host.getInitialPermissions();
      expect(permissions.mediaGranted, isTrue);
      expect(permissions.mediaRequired, isFalse);
      final routes = await host.getAudioRoutes();
      expect(routes!.routes.single.name, 'Este equipo');
      expect(routes.castRoutes, isEmpty);
      expect(await host.selectAudioRoute('cast-inventado'), isFalse);
      expect(await host.showSystemOutputSwitcher(), isFalse);
      final install = await host.installApk('x.apk');
      expect(install.ok, isFalse);
      expect(install.error, contains('Windows'));
      expect(await host.deviceAbis(), <String>['x86_64']);
      expect(await host.canInstallPackages(), isFalse);
      expect(
        await host.shareText('https://music.youtube.com/watch?v=x'),
        isTrue,
      );
      expect(await host.importKotlinDownloads(), 0);
    });

    test('enlace de arranque y registro a archivo', () async {
      final withArg = makeHost(
        launchArgs: const <String>['https://youtu.be/aaaaaaaaaaa'],
      );
      expect(
        await withArg.consumePendingShareUrl(),
        'https://youtu.be/aaaaaaaaaaa',
      );
      expect(await withArg.consumePendingShareUrl(), isNull);
      await host.logLine('línea de prueba');
      expect(await host.getLogText(), contains('línea de prueba'));
    });

    test('inicio: browse caído no tira lo local', () async {
      await host.playStream(song('aaaaaaaaaaa'));
      await host.stopPlayback();
      innertube.homeSections = const <HomeSection>[];
      final sections = await host.getHomeSections();
      expect(
        sections.any((section) => section.kind == 'recentlyPlayed'),
        isTrue,
      );
    });
  });
}
