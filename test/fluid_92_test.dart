import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:pocoyitube_music/core/theme/pocoyi_font.dart';
import 'package:pocoyitube_music/widgets/collapsing_title.dart';
import 'package:pocoyitube_music/widgets/mornye_bottom_bar.dart';

ScrollUpdateNotification _scroll(double delta, {double pixels = 500}) {
  return ScrollUpdateNotification(
    metrics: FixedScrollMetrics(
      minScrollExtent: 0,
      maxScrollExtent: 2000,
      pixels: pixels,
      viewportDimension: 800,
      axisDirection: AxisDirection.down,
      devicePixelRatio: 2,
    ),
    context: _FakeContext(),
    scrollDelta: delta,
    dragDetails: DragUpdateDetails(globalPosition: Offset.zero),
  );
}

class _FakeContext extends Fake implements BuildContext {}

void main() {
  test('1.0.8+92 fuente Inter en todo el tema, claro y oscuro', () {
    expect(PocoyiTheme.dark.textTheme.bodyLarge?.fontFamily, PocoyiFont.family);
    expect(
      PocoyiTheme.light.textTheme.titleLarge?.fontFamily,
      PocoyiFont.family,
    );
    expect(PocoyiTheme.dark.textTheme.headlineLarge?.letterSpacing, -0.6);
  });

  test('MornyeChrome: cooldown anti redisparo de la división', () {
    final flips = <bool>[];
    final chrome = MornyeChrome(flips.add);
    // Colapsa tras 28 dp hacia abajo.
    chrome.handleScroll(_scroll(30));
    expect(flips, <bool>[true]);
    // Volteo inverso inmediato: ignorado por el cooldown de
    // 350 ms (antes redisparaba el morph en cadena).
    chrome.handleScroll(_scroll(-30));
    expect(flips, <bool>[true]);
    // Llegar arriba expande al instante, sin esperar cooldown.
    chrome.handleScroll(_scroll(-5, pixels: 0));
    expect(flips, <bool>[true, false]);
    // Y tampoco recolapsa dentro del cooldown tras llegar arriba.
    chrome.handleScroll(_scroll(30));
    expect(flips, <bool>[true, false]);
    // Expandir a mano también es inmediato.
    chrome.expand();
    expect(flips.last, isFalse);
  });

  testWidgets('título colapsa por transform, texto layouteado una vez', (
    tester,
  ) async {
    for (final (compact, size) in <(double, double)>[
      (0, 34),
      (0.5, 28),
      (1, 22),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: CollapsingLargeTitle(
                title: 'Mis listas',
                compact: compact,
                leftShift: 56,
                topShift: 46,
              ),
            ),
          ),
        ),
      );
      final text = tester.widget<Text>(find.text('Mis listas'));
      expect(text.style?.fontSize, 34);
      final scale = tester
          .widgetList<Transform>(
            find.descendant(
              of: find.byType(CollapsingLargeTitle),
              matching: find.byType(Transform),
            ),
          )
          .map((t) => t.transform.storage[0])
          .reduce((a, b) => a < b ? a : b);
      expect(34 * scale, closeTo(size, 0.01));
    }
  });
}
