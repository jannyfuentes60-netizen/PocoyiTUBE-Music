import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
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

  @override
  Stream<PlayerState> get playerStateStream => player.stream;

  @override
  Stream<List<DownloadEntity>> get downloadsStream =>
      const Stream<List<DownloadEntity>>.empty();

  @override
  Future<List<DownloadEntity>> getDownloads() async => const <DownloadEntity>[];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    debugDesktopPlatformOverride = false;
    MornyeGlass.debugShaderFilterSupport = false;
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    MornyeGlass.debugShaderFilterSupport = null;
  });

  testWidgets('apaisado: portada a un lado y controles en su columna', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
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
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull);
    final artwork = find.byKey(const ValueKey('landscape-player-artwork'));
    final controls = find.byKey(const ValueKey('landscape-player-controls'));
    expect(artwork, findsOneWidget);
    expect(controls, findsOneWidget);
    expect(find.text('Rola de prueba'), findsWidgets);

    // Portada cuadrada en la columna izquierda, sin tarjeta chica
    // flotante arriba. Desde +132 comparte columna con los
    // botones salida/letra/a continuación bajo ella.
    final artworkSize = tester.getSize(artwork);
    expect(artworkSize.width, artworkSize.height);
    expect(artworkSize.height, greaterThan(200));
    final panelButtons = find.byKey(const ValueKey('landscape-panel-buttons'));
    expect(panelButtons, findsOneWidget);
    expect(
      tester.getTopLeft(panelButtons).dy,
      greaterThanOrEqualTo(tester.getRect(artwork).bottom),
    );
    expect(tester.getTopLeft(artwork).dx, lessThan(100));

    // Controles en la columna derecha, no a todo el ancho sobre la
    // portada: empiezan después de la portada y no cruzan la pantalla.
    final controlsRect = tester.getRect(controls);
    expect(controlsRect.left, greaterThan(tester.getRect(artwork).right - 60));
    expect(controlsRect.width, lessThan(520));
    expect(controlsRect.bottom, lessThanOrEqualTo(360));

    // La capa nítida de fondo va apagada en apaisado (solo blur):
    // su Opacity es 0, nada agrandado detrás de los controles.
    final sharp = find.byKey(const ValueKey('player-artwork-sharp-square'));
    expect(sharp, findsOneWidget);
    final opacity = tester.widget<Opacity>(
      find.descendant(of: sharp, matching: find.byType(Opacity)).first,
    );
    expect(opacity.opacity, 0);

    // El panel tiene alto real en 360 dp: sin esto letra/cola
    // abrían en una franja invisible y parecía que no entraba.
    final panel = find.byKey(const ValueKey('landscape-player-panel'));
    expect(tester.getSize(panel).height, greaterThan(70));

    // Letra y A continuación abren su panel en la columna derecha
    // y se puede volver a la portada con el mismo botón.
    await tester.tap(find.byTooltip('Letra'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byTooltip('Volver al reproductor'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('A continuación'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byTooltip('Letra'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('A continuación'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byTooltip('Letra'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
