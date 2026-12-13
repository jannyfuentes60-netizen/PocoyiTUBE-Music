import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/features/home/home_screen.dart';

MediaItem _item(int i) =>
    MediaItem(id: 'id$i', title: 'Rola $i', channel: 'Artista $i');

void main() {
  testWidgets('selecciones rápidas 3 en 3 de izquierda a derecha', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final tapped = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: QuickPicksGrid(
              items: [for (var i = 0; i < 9; i++) _item(i)],
              origin: 'test',
              onTap: (item, _, _) => tapped.add(item.id),
              onLongPress: (_, _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Primera columna: 3 filas apiladas (0, 1, 2), misma x.
    final p0 = tester.getTopLeft(find.text('Rola 0'));
    final p1 = tester.getTopLeft(find.text('Rola 1'));
    final p2 = tester.getTopLeft(find.text('Rola 2'));
    expect(p1.dx, p0.dx);
    expect(p2.dx, p0.dx);
    expect(p1.dy, greaterThan(p0.dy));
    expect(p2.dy, greaterThan(p1.dy));

    // La siguiente columna (3, 4, 5) va a la derecha y se llega
    // deslizando en horizontal.
    await tester.drag(find.byType(ListView), const Offset(-340, 0));
    await tester.pumpAndSettle();
    expect(find.text('Rola 3'), findsOneWidget);
    final p3 = tester.getTopLeft(find.text('Rola 3'));
    expect(p3.dy, closeTo(p0.dy, 1));

    await tester.tap(find.text('Rola 3'));
    expect(tapped, ['id3']);
  });
}
