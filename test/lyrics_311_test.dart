import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/features/player/lyrics_display.dart';

// Fase 3.11: detallazos de letra — la lógica pura de presentación
// (partir paréntesis, lado por artista o por solape, huecos de
// música) contra el código real de `lyrics_display.dart`, no contra
// una copia. Las líneas de ejemplo son inventadas para la prueba;
// los tiempos son del proveedor tal cual, sin síntesis ni offsets.
void main() {
  _bgParenTests();
  LyricLine line(
    String text,
    int startMs,
    int? endMs, {
    List<LyricWord> words = const [],
    String? singer,
    String? background,
  }) {
    return LyricLine(
      text: text,
      startMs: startMs,
      endMs: endMs,
      words: words,
      singer: singer,
      background: background,
    );
  }

  LyricWord word(String text, int startMs, int endMs) =>
      LyricWord(text: text, startMs: startMs, endMs: endMs);

  group('paréntesis = voces traseras', () {
    test('el paréntesis sale de la línea y baja al subrenglón', () {
      final split = splitLyricParens(
        line(
          'Hola mi amor (yeah yeah)',
          1000,
          4000,
          words: [
            word('Hola', 1000, 1500),
            word('mi', 1500, 1800),
            word('amor', 1800, 2800),
            word('(yeah', 2800, 3300),
            word('yeah)', 3300, 3800),
          ],
        ),
      );
      // La línea principal queda sin el paréntesis y con sus
      // palabras (tiempos intactos: el barrido no se rompe).
      expect(split.text, 'Hola mi amor');
      expect(split.words.map((w) => w.text), ['Hola', 'mi', 'amor']);
      expect(split.words[2].startMs, 1800);
      expect(split.words[2].endMs, 2800);
      // Las voces traseras, sin los paréntesis, en el subrenglón.
      expect(split.background, 'yeah yeah');
    });

    test('sin tiempos por palabra el texto se limpia por string', () {
      final split = splitLyricParens(
        line('Canta conmigo (ooh ooh) otra vez', 0, 3000),
      );
      expect(split.text, 'Canta conmigo otra vez');
      expect(split.background, 'ooh ooh');
      expect(split.words, isEmpty);
    });

    test('sin paréntesis la línea no se toca', () {
      final original = line('Nada que partir aquí', 0, 2000);
      final split = splitLyricParens(original);
      expect(split.text, 'Nada que partir aquí');
      expect(split.background, isNull);
    });

    test('el background del proveedor (x-bg) se conserva y se suma', () {
      final split = splitLyricParens(
        line(
          'Voz principal (coro)',
          0,
          2000,
          background: 'armonía del proveedor',
        ),
      );
      expect(split.text, 'Voz principal');
      expect(split.background, 'armonía del proveedor coro');
    });
  });

  group('lado por artista y por solape', () {
    test('con cantante por línea (ttm:agent) cada voz va de un lado', () {
      final built = buildLyricDisplayLines([
        line('Verso de la primera voz', 0, 3000, singer: 'v1'),
        line('Verso de la segunda voz', 3000, 6000, singer: 'v2'),
        line('Otra vez la primera', 6000, 9000, singer: 'v1'),
      ], 9000);
      final rows = built.rows.where((r) => !r.isGap).toList();
      expect(rows.map((r) => r.side), [-1, 1, -1]);
    });

    test('sin cantante, el dueto simultáneo va a lados opuestos', () {
      // La segunda empieza antes de que termine la primera: las
      // dos a la vez, cada una de un lado (la primera pasa del
      // centro a la izquierda).
      final built = buildLyricDisplayLines([
        line('Primera voz que sigue', 0, 5000),
        line('Segunda voz encima', 2000, 6000),
      ], 6000);
      final rows = built.rows.where((r) => !r.isGap).toList();
      expect(rows.map((r) => r.side), [-1, 1]);
    });

    test('sin solape ni cantante, todo queda centrado', () {
      final built = buildLyricDisplayLines([
        line('Un verso', 0, 2000),
        line('Otro verso', 3000, 5000),
      ], 5000);
      final rows = built.rows.where((r) => !r.isGap).toList();
      expect(rows.map((r) => r.side), [0, 0]);
    });
  });

  group('líneas de solo paréntesis', () {
    test('se pliegan como subrenglón de la anterior', () {
      final built = buildLyricDisplayLines([
        line('Línea principal', 0, 3000),
        line('(solo voces traseras)', 3000, 5000),
        line('Siguiente verso', 5000, 8000),
      ], 8000);
      final rows = built.rows.where((r) => !r.isGap).toList();
      expect(rows.length, 2);
      expect(rows[0].line!.text, 'Línea principal');
      expect(rows[0].line!.background, 'solo voces traseras');
      expect(rows[1].line!.text, 'Siguiente verso');
      // La línea plegada apunta a la fila en la que se plegó.
      expect(built.indexOfLine, [0, 0, 1]);
    });

    test('sin anterior, queda como línea atenuada sola', () {
      final built = buildLyricDisplayLines([
        line('(voces solas al inicio)', 0, 2000),
        line('Ya entra la voz', 2000, 4000),
      ], 4000);
      final rows = built.rows.where((r) => !r.isGap).toList();
      expect(rows.length, 2);
      expect(rows[0].line!.text, isEmpty);
      expect(rows[0].line!.background, 'voces solas al inicio');
    });
  });

  group('huecos de música', () {
    test('intro larga trae fila de música con su siguiente verso', () {
      final built = buildLyricDisplayLines([
        line('Primer verso', 12000, 15000),
      ], 15000);
      expect(built.rows.length, 2);
      expect(built.rows[0].isGap, isTrue);
      expect(built.rows[0].gapStartMs, 0);
      expect(built.rows[0].nextStartMs, 12000);
      expect(built.rows[1].line!.text, 'Primer verso');
      expect(built.indexOfLine, [1]);
    });

    test('interludio de 3 s o más trae fila; un respiro no', () {
      final built = buildLyricDisplayLines([
        line('Verso uno', 0, 3000),
        line('Verso dos', 6000, 9000),
        line('Verso tres', 10000, 13000),
      ], 13000);
      final gaps = built.rows.where((r) => r.isGap).toList();
      expect(gaps.length, 1);
      expect(gaps[0].gapStartMs, 3000);
      expect(gaps[0].nextStartMs, 6000);
    });

    test('outro trae fila de música sin siguiente verso', () {
      final built = buildLyricDisplayLines([
        line('Último verso', 0, 3000),
      ], 20000);
      final gaps = built.rows.where((r) => r.isGap).toList();
      expect(gaps.length, 1);
      expect(gaps[0].gapStartMs, 3000);
      expect(gaps[0].nextStartMs, isNull);
    });

    test('sin duración conocida no hay fila de outro', () {
      final built = buildLyricDisplayLines([
        line('Último verso', 0, 3000),
      ], 0);
      expect(built.rows.where((r) => r.isGap), isEmpty);
    });
  });
}

void _bgParenTests() {
  test('paréntesis sin marcas y con su tiempo para el barrido', () {
    const line = LyricLine(
      text: 'Que lo voy (Tra, tra)',
      startMs: 0,
      endMs: 2000,
      words: <LyricWord>[
        LyricWord(text: 'Que', startMs: 0, endMs: 300),
        LyricWord(text: 'lo', startMs: 300, endMs: 600),
        LyricWord(text: 'voy', startMs: 600, endMs: 1000),
        LyricWord(text: '(Tra,', startMs: 1000, endMs: 1400),
        LyricWord(text: 'tra)', startMs: 1400, endMs: 1800),
      ],
    );
    final split = splitLyricParens(line);
    expect(split.text, 'Que lo voy');
    expect(split.background, 'Tra, tra');
    expect(split.backgroundWords.map((w) => w.text), <String>['Tra,', 'tra']);
    expect(split.backgroundWords.first.startMs, 1000);
    expect(stripParenMarks('(Tra, tra)'), 'Tra, tra');
  });

  test('Azótame: x-bg del proveedor sin paréntesis y una sola vez', () {
    // Tal cual lo da lrc.red (TTML de Apple): la línea principal
    // sin paréntesis y las voces traseras en x-bg CON paréntesis.
    const line = LyricLine(
      text: 'Que lo voy a trabajar',
      startMs: 11576,
      endMs: 14152,
      singer: 'v1',
      background: '(Tra, tra)',
      backgroundWords: <LyricWord>[
        LyricWord(text: '(Tra,', startMs: 13221, endMs: 13536),
        LyricWord(text: 'tra)', startMs: 13760, endMs: 14152),
      ],
      words: <LyricWord>[
        LyricWord(text: 'Que', startMs: 11576, endMs: 11832),
        LyricWord(text: 'lo', startMs: 11832, endMs: 11968),
        LyricWord(text: 'voy', startMs: 11968, endMs: 12139),
        LyricWord(text: 'a', startMs: 12139, endMs: 12267),
        LyricWord(text: 'trabajar', startMs: 12267, endMs: 13293),
      ],
    );
    final split = splitLyricParens(line);
    expect(split.text, 'Que lo voy a trabajar');
    expect(split.background, 'Tra, tra');
    expect(split.backgroundWords.map((w) => w.text), <String>['Tra,', 'tra']);
    expect(split.backgroundWords.first.startMs, 13221);
  });

  test('la misma voz en x-bg y entre paréntesis no se duplica', () {
    const line = LyricLine(
      text: 'Que lo voy a trabajar (Tra, tra)',
      startMs: 11576,
      endMs: 14152,
      background: '(Tra, tra)',
      backgroundWords: <LyricWord>[
        LyricWord(text: '(Tra,', startMs: 13221, endMs: 13536),
        LyricWord(text: 'tra)', startMs: 13760, endMs: 14152),
      ],
      words: <LyricWord>[
        LyricWord(text: 'Que', startMs: 11576, endMs: 11832),
        LyricWord(text: 'lo', startMs: 11832, endMs: 11968),
        LyricWord(text: 'voy', startMs: 11968, endMs: 12139),
        LyricWord(text: 'a', startMs: 12139, endMs: 12267),
        LyricWord(text: 'trabajar', startMs: 12267, endMs: 13293),
        LyricWord(text: '(Tra,', startMs: 13221, endMs: 13536),
        LyricWord(text: 'tra)', startMs: 13760, endMs: 14152),
      ],
    );
    final split = splitLyricParens(line);
    expect(split.text, 'Que lo voy a trabajar');
    expect(split.background, 'Tra, tra');
    expect(split.backgroundWords.map((w) => w.text), <String>['Tra,', 'tra']);
  });
}
