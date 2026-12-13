import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/widgets/mornye_menu.dart';

/// 1.0.3: en el menú de 3 puntos, al deslizar se arrastraba el
/// vidrio completo con sus opciones. Las opciones grandes de arriba
/// quedan fijas y solo se desliza la lista de opciones en fila.
void main() {
  testWidgets('solo se desliza la lista, el vidrio y los atajos no', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: MornyeContextMenu(
                    quickActions: [
                      MornyeMenuAction(
                        icon: Icons.download,
                        label: 'Descargar',
                        onPressed: () {},
                      ),
                      MornyeMenuAction(
                        icon: Icons.star,
                        label: 'Favorito',
                        onPressed: () {},
                      ),
                      MornyeMenuAction(
                        icon: Icons.share,
                        label: 'Compartir',
                        onPressed: () {},
                      ),
                    ],
                    groups: [
                      [
                        for (var i = 0; i < 12; i++)
                          MornyeMenuAction(
                            icon: Icons.music_note,
                            label: 'Opción $i',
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
    await tester.pumpAndSettle();

    final quickBefore = tester.getTopLeft(find.text('Descargar'));
    final rowBefore = tester.getTopLeft(find.text('Opción 0'));
    final panelBefore = tester.getTopLeft(find.byType(MornyeContextMenu));

    // Deslizar sobre la lista de opciones en fila.
    await tester.drag(find.text('Opción 2'), const Offset(0, -220));
    await tester.pumpAndSettle();

    // El vidrio y las opciones grandes no se movieron.
    expect(tester.getTopLeft(find.byType(MornyeContextMenu)), panelBefore);
    expect(tester.getTopLeft(find.text('Descargar')), quickBefore);
    // La lista sí se deslizó: la primera opción ya no está donde
    // estaba (salió de la vista o subió).
    final firstRow = find.text('Opción 0');
    if (firstRow.evaluate().isNotEmpty) {
      expect(tester.getTopLeft(firstRow).dy, lessThan(rowBefore.dy));
    }
    expect(find.text('Opción 8'), findsOneWidget);
  });
}
