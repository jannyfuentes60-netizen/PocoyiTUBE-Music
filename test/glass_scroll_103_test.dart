import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/widgets/mornye_chrome.dart';
import 'package:pocoyitube_music/widgets/mornye_liquid_backdrop.dart';

/// 1.0.3: al deslizar, el vidrio perdía el borde 3D y al soltar
/// volvía más brilloso. La causa era degradar la lente premium a
/// blur plano mientras había scroll; Mornye no cambia el material
/// con el gesto.
void main() {
  test('ningún código degrada el vidrio mientras se desliza', () {
    for (final path in [
      'lib/widgets/mornye_chrome.dart',
      'lib/app.dart',
      'lib/core/providers/providers.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, isNot(contains('scrollingProvider')), reason: path);
    }
    final chrome = File('lib/widgets/mornye_chrome.dart').readAsStringSync();
    expect(chrome, isNot(contains('!scrolling')));
    expect(chrome, isNot(contains('filterIndex = scrolling')));
  });

  testWidgets('la lente sigue puesta durante el scroll', (tester) async {
    MornyeGlass.debugShaderFilterSupport = true;
    addTearDown(() => MornyeGlass.debugShaderFilterSupport = null);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          glassModeProvider.overrideWith(() => GlassModeNotifier(GlassMode.full)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                ListView.builder(
                  itemCount: 50,
                  itemBuilder: (_, i) => SizedBox(height: 60, child: Text('$i')),
                ),
                const Align(
                  alignment: Alignment.bottomCenter,
                  child: MornyeGlass.navigation(
                    radius: 32,
                    blurEnabled: true,
                    child: SizedBox(width: 300, height: 64),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byType(MornyeLiquidBackdrop), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pump();
    // Deslizando: la misma lente, con su borde 3D.
    expect(find.byType(MornyeLiquidBackdrop), findsOneWidget);
    await tester.pumpAndSettle();
    // En reposo: la misma lente, sin salto de brillo.
    expect(find.byType(MornyeLiquidBackdrop), findsOneWidget);
  });
}

