import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:pocoyitube_music/features/player/lyrics_display.dart';
import 'package:pocoyitube_music/features/player/synced_lyrics_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<LyricLine> makeLines(
  String prefix, {
  int firstStartMs = 0,
  int count = 60,
}) {
  return List<LyricLine>.generate(
    count,
    (i) => LyricLine(
      text: '$prefix línea $i',
      startMs: firstStartMs + i * 3000,
      endMs: firstStartMs + i * 3000 + 2500,
    ),
  );
}

class FakeHost extends HostChannel {
  final StreamController<PlayerState> player =
      StreamController<PlayerState>.broadcast();
  final Map<String, List<LyricLine>> lyricsByVideo =
      <String, List<LyricLine>>{};
  final List<int> seeks = <int>[];

  @override
  Stream<PlayerState> get playerStateStream => player.stream;

  @override
  Future<LyricsResult?> fetchLyrics(
    String videoId,
    String title,
    String artist,
    int durationMs,
  ) async {
    final lines = lyricsByVideo[videoId];
    if (lines == null) return null;
    return LyricsResult(lines: lines, source: 'test');
  }

  @override
  Future<void> seekTo(int ms) async => seeks.add(ms);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('lyricScrollTargetRow (1.0.8+84)', () {
    final lines = makeLines('X', firstStartMs: 12000, count: 10);
    final display = buildLyricDisplayLines(lines, 60000);

    int target(int positionMs, int focus) => lyricScrollTargetRow(
      rows: display.rows,
      indexOfLine: display.indexOfLine,
      lines: lines,
      focusIndex: focus,
      positionMs: positionMs,
    );

    test('intro con hueco: destino es la cuenta regresiva (fila 0)', () {
      expect(display.rows.first.isGap, isTrue);
      expect(target(0, -1), 0);
      expect(target(6000, -1), 0);
    });

    test('antelación 400 ms: apunta al verso que entra', () {
      expect(target(11700, -1), display.indexOfLine[0]);
    });

    test('línea activa: su fila', () {
      expect(target(13000, 0), display.indexOfLine[0]);
      expect(target(22000, 3), display.indexOfLine[3]);
    });

    test('outro: fila de hueco final', () {
      expect(display.rows.last.isGap, isTrue);
      expect(target(55000, 9), display.rows.length - 1);
    });

    test('intro corta sin hueco: primera fila', () {
      final short = makeLines('Y', firstStartMs: 1500, count: 5);
      final d = buildLyricDisplayLines(short, 30000);
      expect(
        lyricScrollTargetRow(
          rows: d.rows,
          indexOfLine: d.indexOfLine,
          lines: short,
          focusIndex: -1,
          positionMs: 0,
        ),
        0,
      );
    });
  });

  group('SyncedLyricsView siempre en pantalla (1.0.8+84)', () {
    Future<FakeHost> pumpLyrics(
      WidgetTester tester, {
      required String videoId,
      bool visible = true,
    }) async {
      tester.view.physicalSize = const Size(400, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final host = FakeHost()
        ..lyricsByVideo['aaaaaaaaaaa'] = makeLines('A')
        ..lyricsByVideo['bbbbbbbbbbb'] = makeLines('B', firstStartMs: 12000);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [hostChannelProvider.overrideWithValue(host)],
          child: MaterialApp(
            theme: PocoyiTheme.dark,
            home: Scaffold(
              body: SyncedLyricsView(
                videoId: videoId,
                title: 'Rola',
                artist: 'Artista',
                durationMs: 200000,
                visible: visible,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      return host;
    }

    Future<void> rebuild(
      WidgetTester tester,
      FakeHost host, {
      required String videoId,
      bool visible = true,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [hostChannelProvider.overrideWithValue(host)],
          child: MaterialApp(
            theme: PocoyiTheme.dark,
            home: Scaffold(
              body: SyncedLyricsView(
                videoId: videoId,
                title: 'Rola',
                artist: 'Artista',
                durationMs: 200000,
                visible: visible,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    void emit(
      FakeHost host, {
      required String videoId,
      required int positionMs,
      bool isPlaying = true,
    }) {
      host.player.add(
        PlayerState(
          title: 'Rola',
          channel: 'Artista',
          videoId: videoId,
          durationMs: 200000,
          positionMs: positionMs,
          isPlaying: isPlaying,
        ),
      );
    }

    bool textVisible(WidgetTester tester, String text) {
      final finder = find.text(text);
      if (finder.evaluate().isEmpty) return false;
      final listRect = tester.getRect(find.byType(ListView));
      final textRect = tester.getRect(finder.first);
      return textRect.top >= listRect.top - 1 &&
          textRect.bottom <= listRect.bottom + 1;
    }

    Future<void> settleFrames(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets(
      'AutoMix/Next: letra anterior hasta abajo, la nueva entra arriba',
      (tester) async {
        final host = await pumpLyrics(tester, videoId: 'aaaaaaaaaaa');
        emit(host, videoId: 'aaaaaaaaaaa', positionMs: 3000);
        await settleFrames(tester);
        // Scroll manual hasta el fondo de la rola A.
        await tester.fling(find.byType(ListView), const Offset(0, -3000), 4000);
        await settleFrames(tester);
        expect(textVisible(tester, 'A línea 1'), isFalse);
        // Entra la rola B en su intro (12 s sin verso).
        await rebuild(tester, host, videoId: 'bbbbbbbbbbb');
        emit(host, videoId: 'bbbbbbbbbbb', positionMs: 0);
        await settleFrames(tester);
        // La primera línea de B (o su cuenta regresiva) está arriba,
        // no quedó el scroll de abajo de la anterior.
        final firstVisible = textVisible(tester, 'B línea 0');
        final countdownVisible =
            find.byType(ListView).evaluate().isNotEmpty &&
            tester.widget<ListView>(find.byType(ListView)).controller!.offset <
                200;
        expect(firstVisible || countdownVisible, isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('seek en pausa centra la línea destino', (tester) async {
      final host = await pumpLyrics(tester, videoId: 'aaaaaaaaaaa');
      emit(host, videoId: 'aaaaaaaaaaa', positionMs: 3000, isPlaying: false);
      await settleFrames(tester);
      emit(
        host,
        videoId: 'aaaaaaaaaaa',
        positionMs: 40 * 3000 + 500,
        isPlaying: false,
      );
      await settleFrames(tester);
      expect(textVisible(tester, 'A línea 40'), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('gesto manual: al soltar vuelve a la activa', (tester) async {
      final host = await pumpLyrics(tester, videoId: 'aaaaaaaaaaa');
      emit(
        host,
        videoId: 'aaaaaaaaaaa',
        positionMs: 10 * 3000 + 500,
        isPlaying: false,
      );
      await settleFrames(tester);
      expect(textVisible(tester, 'A línea 10'), isTrue);
      await tester.fling(find.byType(ListView), const Offset(0, -2500), 4000);
      await settleFrames(tester);
      expect(textVisible(tester, 'A línea 10'), isFalse);
      // 1.5 s tras soltar: de vuelta a la activa vigente.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await settleFrames(tester);
      expect(textVisible(tester, 'A línea 10'), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('reabrir la letra centra la activa', (tester) async {
      final host = await pumpLyrics(
        tester,
        videoId: 'aaaaaaaaaaa',
        visible: false,
      );
      emit(host, videoId: 'aaaaaaaaaaa', positionMs: 30 * 3000 + 500);
      await settleFrames(tester);
      await rebuild(tester, host, videoId: 'aaaaaaaaaaa', visible: true);
      await settleFrames(tester);
      expect(textVisible(tester, 'A línea 30'), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
