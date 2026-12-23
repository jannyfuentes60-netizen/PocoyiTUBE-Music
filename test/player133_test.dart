import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/features/player/lyrics_display.dart';
import 'package:pocoyitube_music/features/player/player_screen.dart';

void main() {
  group('+133 transición botones/panel apaisado', () {
    test('entrar y salir es el mismo recorrido al revés', () {
      // Controles asentados.
      expect(landscapePanelLayer(0, 0).opacity, 1);
      expect(landscapePanelLayer(0, 1).opacity, 0);
      // A mitad de camino a letra: ambas a medias, cruzándose.
      final out = landscapePanelLayer(0.5, 0);
      final into = landscapePanelLayer(0.5, 1);
      expect(out.opacity, 0.5);
      expect(into.opacity, 0.5);
      expect(out.dx, lessThan(0)); // sale a la izquierda
      expect(into.dx, greaterThan(0)); // entra de la derecha
      // Letra asentada y a continuación en camino.
      expect(landscapePanelLayer(1, 1).opacity, 1);
      expect(landscapePanelLayer(1.5, 1).opacity, 0.5);
      expect(landscapePanelLayer(1.5, 2).opacity, 0.5);
      expect(landscapePanelLayer(2, 2).opacity, 1);
      // Salir (progreso bajando) espeja la entrada.
      expect(landscapePanelLayer(0.5, 1).dx, -landscapePanelLayer(0.5, 0).dx);
    });
  });

  group('+133 letra no convulsiona', () {
    test('siguiente línea no necesita confirmación', () {
      expect(lyricScrollNeedsStability(lastRow: 4, targetRow: 5), isFalse);
      expect(lyricScrollNeedsStability(lastRow: 4, targetRow: 7), isFalse);
      expect(lyricScrollNeedsStability(lastRow: -1, targetRow: 9), isFalse);
    });
    test('retroceso o salto lejano sí se confirma', () {
      // Video: de "Además" de vuelta a la cuenta regresiva.
      expect(lyricScrollNeedsStability(lastRow: 5, targetRow: 0), isTrue);
      expect(lyricScrollNeedsStability(lastRow: 0, targetRow: 5), isTrue);
    });
  });
}
