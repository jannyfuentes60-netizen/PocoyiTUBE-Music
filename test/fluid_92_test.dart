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

  test('MornyeChrome +94: reversa inmediata sin cooldown', () {
    final flips = <bool>[];
    final chrome = MornyeChrome(flips.add);
    // Colapsa tras 28 dp hacia abajo.
    chrome.handleScroll(_scroll(30));
    expect(flips, <bool>[true]);
    // Volteo inverso inmediato: ya no hay cooldown que lo
    // pre-cargue y lo dispare tarde de golpe; 28 dp frescos en
    // dirección contraria expanden al instante.
    chrome.handleScroll(_scroll(-30));
    expect(flips, <bool>[true, false]);
    // Y recolapsa igual de inmediato.
    chrome.handleScroll(_scroll(30));
    expect(flips, <bool>[true, false, true]);
    // Llegar arriba expande al instante.
    chrome.handleScroll(_scroll(-5, pixels: 0));
    expect(flips, <bool>[true, false, true, false]);
    // Expandir a mano y deslizar enseguida colapsa sin espera.
    chrome.handleScroll(_scroll(30));
    chrome.expand();
    expect(flips.last, isFalse);
    chrome.handleScroll(_scroll(30));
    expect(flips.last, isTrue);
  });

  test('integrador de fases +94: reversible sin salto', () {
    final phases = MornyeBarPhaseIntegrator(0);
    var prev = phases.advance(0);
    // Plegar paso a paso hasta 0.68: iconos primero, base después.
    for (var a = 0.02; a <= 0.68; a += 0.02) {
      final next = phases.advance(a);
      expect((next.icon - prev.icon).abs(), lessThan(0.2));
      expect((next.base - prev.base).abs(), lessThan(0.2));
      prev = next;
    }
    prev = phases.advance(0.68);
    expect(prev.icon, 1);
    expect(prev.base, closeTo(0.68, 0.05)); // +130 solape
    // Revertir desde ahí: continuo, sin teletransporte, y los
    // iconos se retiran antes de que la base se abra.
    final atReverse = prev;
    prev = phases.advance(0.66);
    expect((prev.icon - atReverse.icon).abs(), lessThan(0.2));
    expect((prev.base - atReverse.base).abs(), lessThan(0.2));
    for (var a = 0.64; a >= 0; a -= 0.02) {
      final next = phases.advance(a);
      expect((next.icon - prev.icon).abs(), lessThan(0.2));
      expect((next.base - prev.base).abs(), lessThan(0.2));
      prev = next;
    }
    prev = phases.advance(0);
    expect(prev.icon, 0);
    expect(prev.base, closeTo(0, 0.001));
    // Extremos exactos y overshoot acotado.
    expect(phases.advance(1.2).base, 1);
    expect(phases.advance(-0.2).icon, 0);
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
