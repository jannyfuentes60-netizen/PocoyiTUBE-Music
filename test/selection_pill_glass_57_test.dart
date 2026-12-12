import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/widgets/mornye_liquid_backdrop.dart';
import 'package:pocoyitube_music/widgets/mornye_selection_pill.dart';

void main() {
  testWidgets('5.7: reposo sin gradiente pintado y lente Mornye al presionar',
      (tester) async {
    debugSelectionLensSupported = true;
    addTearDown(() => debugSelectionLensSupported = null);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              height: 64,
              child: MornyeSelectionPill(
                labels: const ['Inicio', 'Biblioteca', 'Buscar'],
                selectedIndex: 1,
                onChanged: (_) {},
                liquidInteraction: true,
                restingFill: Colors.black.withValues(alpha: 0.42),
                itemBuilder: (context, index, selected) =>
                    Center(child: Text('tab$index')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Reposo exacto Mornye: relleno plano, ningún gradiente pintado.
    final decorations = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((box) => box.decoration)
        .whereType<BoxDecoration>();
    expect(decorations.any((d) => d.gradient != null), isFalse);
    expect(
      decorations.any(
        (d) => d.color == Colors.black.withValues(alpha: 0.42),
      ),
      isTrue,
    );

    // Al presionar aparece la lente real de Mornye.
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('tab1')),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(MornyeLiquidBackdrop), findsOneWidget);
    final lens = tester.widget<MornyeLiquidBackdrop>(
      find.byType(MornyeLiquidBackdrop),
    );
    expect(lens.interaction, isTrue);
    expect(lens.refractionDepth, 0.34);
    expect(lens.refractiveIndex, 1.24);
    expect(lens.chromaticAberration, 0.25);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
