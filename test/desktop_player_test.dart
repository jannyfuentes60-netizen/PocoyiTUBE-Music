import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:pocoyitube_music/features/player/player_screen.dart';
import 'package:pocoyitube_music/widgets/desktop_platform.dart';
import 'package:pocoyitube_music/widgets/mornye_chrome.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeHost extends HostChannel {
  final StreamController<PlayerState> player =
      StreamController<PlayerState>.broadcast();
  int toggles = 0;
  int nexts = 0;

  @override
  Stream<PlayerState> get playerStateStream => player.stream;

  @override
  Stream<List<DownloadEntity>> get downloadsStream =>
      const Stream<List<DownloadEntity>>.empty();

  @override
  Future<List<DownloadEntity>> getDownloads() async => const <DownloadEntity>[];

  @override
  Future<void> togglePlay() async => toggles++;

  @override
  Future<void> next() async => nexts++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    debugDesktopPlatformOverride = true;
    MornyeGlass.debugShaderFilterSupport = false;
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    MornyeGlass.debugShaderFilterSupport = null;
  });

  Future<FakeHost> pumpPlayer(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final host = FakeHost();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hostChannelProvider.overrideWithValue(host)],
        child: MaterialApp(
          theme: PocoyiTheme.dark,
          locale: const Locale('es'),
          supportedLocales: const <Locale>[Locale('es'), Locale('en')],
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          home: const PlayerScreen(),
        ),
      ),
    );
    await tester.pump();
    host.player.add(
      const PlayerState(
        title: 'Rola de prueba',
        channel: 'Artista',
        videoId: 'abcdefghijk',
        durationMs: 180000,
        positionMs: 30000,
        isPlaying: true,
        currentIndex: 0,
        queue: <PlayerTrack>[
          PlayerTrack(
            title: 'Rola de prueba',
            channel: 'Artista',
            videoId: 'abcdefghijk',
          ),
          PlayerTrack(
            title: 'Siguiente rola',
            channel: 'Artista',
            videoId: 'bcdefghijkl',
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return host;
  }

  testWidgets('PC: reproductor en dos columnas con panel y X', (tester) async {
    await pumpPlayer(tester);
    expect(find.byKey(const ValueKey('player-close-x')), findsOneWidget);
    expect(find.byKey(const ValueKey('desktop-player-panel')), findsOneWidget);
    expect(find.text('Letra'), findsWidgets);
    expect(find.text('A continuación'), findsWidgets);
    expect(find.text('Rola de prueba'), findsWidgets);

    // La portada vive a la izquierda y el panel a la derecha.
    final panelX = tester
        .getTopLeft(find.byKey(const ValueKey('desktop-player-panel')))
        .dx;
    expect(panelX, greaterThan(640));

    // Pestaña de cola con clic.
    await tester.tap(find.text('A continuación').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Siguiente rola'), findsWidgets);
  });

  testWidgets('PC: atajos espacio y flecha en el reproductor', (tester) async {
    final host = await pumpPlayer(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(host.toggles, 1);
    expect(host.nexts, 1);
  });
}
