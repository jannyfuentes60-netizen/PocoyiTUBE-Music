import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/widgets/mornye_menu.dart';

void main() {
  group('vertido del menú de 3 puntos (1.0.6+58)', () {
    test('arranca en gota y termina en el menú completo', () {
      final start = mornyeMenuPour(0, closing: false);
      expect(start.width, 0);
      expect(start.height, 0);
      final end = mornyeMenuPour(1, closing: false);
      expect(end.width, closeTo(1, 0.01));
      expect(end.height, closeTo(1, 0.01));
    });

    test('el alto sale primero y el ancho lo sigue (trapo)', () {
      for (final p in <double>[0.1, 0.25, 0.4]) {
        final pour = mornyeMenuPour(p, closing: false);
        expect(pour.height, greaterThan(pour.width), reason: 'p=$p');
      }
    });

    test('al cerrar el ancho se recoge primero, de vuelta al botón', () {
      // A mitad del cierre (progress 0.5 bajando) el ancho ya va
      // más recogido que el alto.
      final pour = mornyeMenuPour(0.5, closing: true);
      expect(pour.width, lessThan(pour.height));
      final closed = mornyeMenuPour(0, closing: true);
      expect(closed.width, closeTo(0, 0.01));
      expect(closed.height, closeTo(0, 0.01));
    });
  });

  testWidgets('el menú sale del botón y la acción responde', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: IconButton(
                  icon: const Icon(Icons.more_horiz),
                  onPressed: () => showMornyeContextMenu<void>(
                    context,
                    anchor: const Offset(400, 300),
                    groups: <List<MornyeMenuAction>>[
                      <MornyeMenuAction>[
                        MornyeMenuAction(
                          icon: Icons.star,
                          label: 'Favorito',
                          onPressed: () => tapped = true,
                        ),
                        MornyeMenuAction(
                          icon: Icons.share,
                          label: 'Compartir',
                          onPressed: () {},
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    // A mitad del vertido el menú ya existe pero aún crece.
    expect(find.text('Favorito'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Favorito'));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
    expect(find.text('Favorito'), findsNothing);
  });
}
