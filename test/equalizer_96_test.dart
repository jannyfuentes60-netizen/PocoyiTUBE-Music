import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/core/settings/app_settings.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:pocoyitube_music/features/player/equalizer_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeHost extends HostChannel {
  @override
  Future<void> setAudioProcessing(Map<String, dynamic> settings) async {}
}

Future<ProviderContainer> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(720, 1100);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 48);
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      hostChannelProvider.overrideWithValue(_FakeHost()),
      appLanguageProvider.overrideWith(
        () => AppLanguageNotifier(AppLanguage.spanish),
      ),
      glassModeProvider.overrideWith(() => GlassModeNotifier(GlassMode.off)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: PocoyiTheme.dark,
        locale: const Locale('es'),
        supportedLocales: const <Locale>[Locale('es'), Locale('en')],
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: const EqualizerScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return container;
}

double _pixels(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).first)
    .position
    .pixels;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('+96 encabezado con safe area (regresar no sobre la hora)', (
    tester,
  ) async {
    await _pump(tester);
    final back = find.byTooltip('Volver');
    expect(back, findsOneWidget);
    // Inset superior simulado 48 + aire 4 del botón.
    expect(tester.getTopLeft(back).dy, greaterThanOrEqualTo(48));
    expect(find.text('Ecualizador'), findsWidgets);
  });

  testWidgets('+96 arrastrar el punto no desliza la página; fuera sí', (
    tester,
  ) async {
    final container = await _pump(tester);
    final pad = find.byKey(const ValueKey<String>('eq-tone-pad'));
    expect(pad, findsOneWidget);
    final before = container.read(audioProcessingProvider);
    final pixelsBefore = _pixels(tester);

    final gesture = await tester.startGesture(tester.getCenter(pad));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -60));
    await tester.pump();
    await gesture.moveBy(const Offset(0, -160));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    final after = container.read(audioProcessingProvider);
    expect(after.toneY, greaterThan(before.toneY));
    expect(_pixels(tester), pixelsBefore);

    // Fuera del control la página vuelve a scrollear normal.
    await tester.drag(
      find.textContaining('Moldea el sonido'),
      const Offset(0, -260),
    );
    await tester.pumpAndSettle();
    expect(_pixels(tester), greaterThan(pixelsBefore));
  });

  testWidgets('+96 arrastrar una banda manual no desliza la página', (
    tester,
  ) async {
    final container = await _pump(tester);
    await tester.tap(find.text('Manual'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final band = find.byKey(const ValueKey<String>('eq-band-0'));
    await tester.scrollUntilVisible(band, 120);
    await tester.pumpAndSettle();
    final pixelsBefore = _pixels(tester);
    final bandBefore = container.read(audioProcessingProvider).bandsDb.first;

    await tester.drag(band, const Offset(0, -160));
    await tester.pumpAndSettle();

    expect(
      container.read(audioProcessingProvider).bandsDb.first,
      greaterThan(bandBefore),
    );
    expect(_pixels(tester), pixelsBefore);
  });

  testWidgets('+96 barra inferior no cuenta el teclado dos veces', (
    tester,
  ) async {
    // El Scaffold encoge el body con viewInsets: el overlay solo
    // suma viewPadding y queda pegado sobre el teclado, no arriba.
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            viewInsets: const EdgeInsets.only(bottom: 400),
            viewPadding: const EdgeInsets.only(bottom: 24),
          ),
          child: child!,
        ),
        home: Scaffold(
          extendBody: true,
          body: Stack(
            children: <Widget>[
              Positioned(
                left: 20,
                right: 20,
                bottom: 24,
                child: Container(
                  key: const ValueKey<String>('shell-bar'),
                  height: 100,
                  color: Colors.red,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final bar = find.byKey(const ValueKey<String>('shell-bar'));
    // Fondo de la barra = borde superior del teclado (1280-400),
    // menos el inset del sistema ya incluido en ese borde.
    expect(tester.getBottomLeft(bar).dy, 1280 - 400 - 24);

    final app = File('lib/app.dart').readAsStringSync();
    expect(
      app.contains('bottom: MediaQuery.viewPaddingOf(context).bottom'),
      isTrue,
    );
    expect(app.contains('MediaQuery.viewInsetsOf(context).bottom +'), isFalse);
  });
}
