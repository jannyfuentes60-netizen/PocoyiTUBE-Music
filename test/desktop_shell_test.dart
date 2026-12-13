import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:pocoyitube_music/features/desktop/desktop_shell.dart';
import 'package:pocoyitube_music/widgets/desktop_platform.dart';
import 'package:pocoyitube_music/widgets/mornye_chrome.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeHost extends HostChannel {
  final StreamController<PlayerState> player =
      StreamController<PlayerState>.broadcast();
  int toggles = 0;
  int nexts = 0;
  double? volume;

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

  @override
  Future<void> setVolume(double value) async => volume = value;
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

  Future<FakeHost> pumpDesktop(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final host = FakeHost();
    final router = GoRouter(
      initialLocation: '/home',
      routes: <RouteBase>[
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) =>
              DesktopShell(navigationShell: shell),
          branches: <StatefulShellBranch>[
            StatefulShellBranch(
              routes: <RouteBase>[
                GoRoute(
                  path: '/home',
                  builder: (_, _) => const Center(child: Text('HOME')),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: <RouteBase>[
                GoRoute(
                  path: '/library',
                  builder: (_, _) => const Center(child: Text('LIBRARY')),
                ),
                GoRoute(
                  path: '/downloads',
                  builder: (_, _) => const Center(child: Text('DOWNLOADS')),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: <RouteBase>[
                GoRoute(
                  path: '/search',
                  builder: (_, _) => const Center(child: Text('SEARCH')),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hostChannelProvider.overrideWithValue(host)],
        child: MaterialApp.router(
          theme: PocoyiTheme.dark,
          locale: const Locale('es'),
          supportedLocales: const <Locale>[Locale('es'), Locale('en')],
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          routerConfig: router,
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

  testWidgets('PC: barra lateral, reproductor inferior y cola', (tester) async {
    await pumpDesktop(tester);
    expect(find.text('PocoyiTUBE'), findsOneWidget);
    expect(find.text('Inicio'), findsOneWidget);
    expect(find.text('Buscar'), findsWidgets);
    expect(find.text('Biblioteca'), findsOneWidget);
    expect(find.text('Descargas'), findsOneWidget);
    expect(find.text('Ajustes'), findsOneWidget);
    expect(find.text('HOME'), findsOneWidget);
    expect(find.text('Rola de prueba'), findsOneWidget);
    expect(find.byKey(const ValueKey('desktop-play-pause')), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(2)); // progreso + volumen

    await tester.tap(find.byKey(const ValueKey('desktop-queue-toggle')));
    await tester.pump();
    expect(find.text('A continuación'), findsOneWidget);
    expect(find.text('Siguiente rola'), findsOneWidget);
  });

  testWidgets('PC: atajos espacio, flecha y Ctrl+K', (tester) async {
    final host = await pumpDesktop(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(host.toggles, 1);
    expect(host.nexts, 1);
    expect(host.volume, closeTo(1, 0.001));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(find.text('SEARCH'), findsOneWidget);
  });

  testWidgets('PC: Descargas y Ajustes son destinos de la lateral', (
    tester,
  ) async {
    await pumpDesktop(tester);
    await tester.tap(find.text('Descargas'));
    await tester.pump();
    expect(find.text('DOWNLOADS'), findsOneWidget);

    await tester.tap(find.text('Ajustes'));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('desktop-settings-close')),
      findsOneWidget,
    );
  });
}
