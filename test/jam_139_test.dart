import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/features/jam/jam_screen.dart';
import 'package:pocoyitube_music/widgets/material_refresh.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlayer extends PlayerStateNotifier {
  @override
  PlayerState build() => const PlayerState();
}

class _FakeJam extends JamController {
  _FakeJam(this.initial);
  final JamState initial;
  @override
  JamState build() => initial;
}

Widget _app(JamState jam) => ProviderScope(
  overrides: [
    designStyleProvider.overrideWith(
      () => DesignStyleNotifier(DesignStyle.materialExpressive),
    ),
    playerStateProvider.overrideWith(_FakePlayer.new),
    jamProvider.overrideWith(() => _FakeJam(jam)),
  ],
  child: const MaterialApp(home: JamScreen()),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('+139 Jam: Unirse y Crear separados con segmentado animado', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const JamState()));
    await tester.pump(const Duration(milliseconds: 900));

    // Unirse primero: panel propio, botón dormido hasta el código.
    expect(find.text('Unirse'), findsWidgets);
    expect(find.text('Crear'), findsWidgets);
    expect(find.text('Unirse a una sala'), findsOneWidget);
    expect(find.text('Crear una sala'), findsNothing);
    expect(find.byType(MaterialGlyphSwap), findsWidgets);
    final joinButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Unirse a la sala'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(joinButton.onPressed, isNull);

    await tester.enterText(
      find.widgetWithText(TextField, 'Código de la sala'),
      'ABC234',
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Listo para entrar.'), findsOneWidget);
    final readyButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Unirse a la sala'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(readyButton.onPressed, isNotNull);

    // Crear: el panel se intercambia y Unirse sale de escena.
    await tester.tap(find.text('Crear').first);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Crear una sala'), findsOneWidget);
    expect(find.text('Unirse a una sala'), findsNothing);
    expect(find.text('Crear sala'), findsOneWidget);

    // De vuelta a Unirse, el código escrito sigue ahí.
    await tester.tap(find.text('Unirse').first);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Unirse a una sala'), findsOneWidget);
    expect(find.text('Listo para entrar.'), findsOneWidget);
  });

  testWidgets('+139 Jam: sala en vivo con código, miembros y salida', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        const JamState(
          role: JamRole.host,
          code: 'ABC234',
          connected: true,
          members: <JamMember>[
            JamMember(id: '1', name: 'Ana', isHost: true),
            JamMember(id: '2', name: 'Luis', isHost: false),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));

    expect(find.text('Sala en vivo'), findsOneWidget);
    for (final letter in <String>['A', 'B', 'C', '2', '3', '4']) {
      expect(find.text(letter), findsWidgets);
    }
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('Luis'), findsOneWidget);
    expect(find.text('Anfitrión'), findsOneWidget);
    expect(find.text('Salir de la sala'), findsOneWidget);
    expect(find.byTooltip('Copiar código'), findsOneWidget);
    expect(find.byTooltip('Reproducir'), findsOneWidget);
  });

  test('+139 Jam: vidrio con segmentado de lente y lógica intacta', () {
    final source = File('lib/features/jam/jam_screen.dart').readAsStringSync();
    // Vidrio: segmentado y paneles reales de Mornye, no imitación.
    expect(source, contains('MornyeSegmentedControl'));
    expect(source, contains('MornyeGlassPanel'));
    expect(source, contains('MaterialGroupedBox'));
    expect(source, contains('MaterialGlyphSwap'));
    // Lógica Supabase/salas/presencia/sincronía sin tocar.
    expect(source, contains("'jam:\$code'"));
    expect(source, contains("event: 'sync_request'"));
    expect(source, contains('Timer.periodic(const Duration(seconds: 2)'));
    expect(source, contains('channel.presenceState()'));
    expect(source, contains('jamExpectedPositionMs'));
    expect(source, contains('jamNeedsSeek'));
  });
}
