import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/theme/material_expressive_theme.dart';
import 'package:pocoyitube_music/widgets/material_refresh.dart';

Widget _app(Widget child, {bool material = true, bool reduced = false}) {
  final scheme = ColorScheme.fromSeed(seedColor: Colors.teal);
  return MaterialApp(
    theme: material
        ? MaterialExpressiveTheme.build(scheme)
        : ThemeData(colorScheme: scheme),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  testWidgets('+136 caja agrupada radio 28 y vista previa', (tester) async {
    await tester.pumpWidget(
      _app(const MaterialDesignPreview()),
    );
    expect(find.byType(MaterialGroupedBox), findsOneWidget);
    expect(find.byIcon(Icons.home), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsNWidgets(2));
  });

  testWidgets('+136 entrada escalonada solo en Material', (tester) async {
    await tester.pumpWidget(
      _app(const MaterialEntrance(index: 1, id: 't136', child: Text('Hola'))),
    );
    expect(find.byType(FadeTransition), findsWidgets);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Hola'), findsOneWidget);
  });

  testWidgets('+136 en vidrio la entrada no anima', (tester) async {
    await tester.pumpWidget(
      _app(
        const MaterialEntrance(index: 0, id: 't136g', child: Text('Vidrio')),
        material: false,
      ),
    );
    expect(find.descendant(of: find.byType(MaterialEntrance), matching: find.byType(SlideTransition)), findsNothing);
    expect(find.text('Vidrio'), findsOneWidget);
  });

  testWidgets('+136 movimiento reducido sin animación', (tester) async {
    await tester.pumpWidget(
      _app(
        const MaterialEntrance(index: 0, id: 't136r', child: Text('Quieto')),
        reduced: true,
      ),
    );
    expect(find.descendant(of: find.byType(MaterialEntrance), matching: find.byType(SlideTransition)), findsNothing);
  });

  testWidgets('+136 glyph swap intercambia icono', (tester) async {
    Widget glyph(IconData icon) => _app(
      MaterialGlyphSwap(child: Icon(icon, key: ValueKey(icon))),
    );
    await tester.pumpWidget(glyph(Icons.home_outlined));
    await tester.pumpWidget(glyph(Icons.home));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byIcon(Icons.home), findsOneWidget);
  });

  test('+136 tema: barra 64, tarjetas 28, hojas 32', () {
    final theme = MaterialExpressiveTheme.build(
      ColorScheme.fromSeed(seedColor: Colors.teal),
    );
    expect(theme.navigationBarTheme.height, 64);
    final card = theme.cardTheme.shape! as RoundedRectangleBorder;
    expect(card.borderRadius, BorderRadius.circular(28));
    final sheet = theme.bottomSheetTheme.shape! as RoundedRectangleBorder;
    expect(
      sheet.borderRadius,
      const BorderRadius.vertical(top: Radius.circular(32)),
    );
  });
}
