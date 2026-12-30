import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/theme/material_expressive_theme.dart';
import 'package:pocoyitube_music/widgets/material_refresh.dart';
import 'package:pocoyitube_music/widgets/material_shapes.dart';

void main() {
  testWidgets('+137 barra flotante pastilla con etiqueta, resto iconos',
      (tester) async {
    var selected = 0;
    await tester.pumpWidget(MaterialApp(
      theme: MaterialExpressiveTheme.build(
          ColorScheme.fromSeed(seedColor: Colors.teal)),
      home: Scaffold(
        body: Center(child: SizedBox(width: 380, child: StatefulBuilder(
          builder: (context, setState) => MaterialFloatingNavBar(
            selectedIndex: selected,
            onSelected: (i) => setState(() => selected = i),
            destinations: const [
              (icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'Inicio'),
              (icon: Icons.radio_outlined, selectedIcon: Icons.radio, label: 'Radio'),
              (icon: Icons.library_music_outlined, selectedIcon: Icons.library_music, label: 'Biblioteca'),
              (icon: Icons.search, selectedIcon: Icons.search, label: 'Buscar'),
            ],
          ),
        ))),
      ),
    ));
    expect(find.text('Inicio'), findsOneWidget);
    expect(find.text('Radio'), findsNothing);
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    expect(selected, 3);
    expect(find.text('Buscar'), findsOneWidget);
    expect(find.text('Inicio'), findsNothing);
  });

  testWidgets('+137 formas y progreso ondulado del setup', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          MaterialShape(kind: MaterialShapeKind.scallop, color: Colors.teal),
          MaterialShape(kind: MaterialShapeKind.heart, color: Colors.pink),
          MaterialWavyProgress(value: 0.5, color: Colors.teal, trackColor: Colors.grey),
        ]),
      ),
    ));
    expect(find.byType(MaterialShape), findsNWidgets(2));
    expect(find.byType(MaterialWavyProgress), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  test('+137 tema con transiciones de página Material', () {
    final theme = MaterialExpressiveTheme.build(
        ColorScheme.fromSeed(seedColor: Colors.teal));
    expect(theme.pageTransitionsTheme.builders, isNotEmpty);
  });
}
