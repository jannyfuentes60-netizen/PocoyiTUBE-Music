import '../../core/models/media.dart';

/// Lógica pura de presentación de la letra (fase 3.11): partir
/// paréntesis, lado por artista o por solape, y huecos de música.
/// Sin widgets ni estado: se prueba directo en `test/`.
///
/// Las reglas (el usuario, 2026-12-09 23:09):
/// * dos líneas a la vez no se apuran: se muestran las dos activas
///   con su propio barrido (el host ya respeta el `end` del
///   proveedor aunque se solape; aquí solo se decide el lado);
/// * si son más artistas, las líneas cambian de lado según el
///   artista (el proveedor trae `singer` por línea solo en TTML:
///   `ttm:agent`, p. ej. "v1"/"v2" — un identificador de voz, NO un
///   nombre; LRC/YTM/LRCLIB no traen cantante por línea y ahí el
///   lado solo cambia en líneas simultáneas);
/// * en música sin letra (intro/interludio/outro) van puntitos que
///   cuentan hasta el siguiente verso;
/// * lo entre paréntesis son voces traseras: van justo debajo de su
///   línea, más chiquito y más opaco.
///
/// La letra sigue los tiempos del proveedor al pie de la letra, sin
/// síntesis ni offsets (regla 3.9): aquí no se toca ningún tiempo,
/// solo se parten textos y se asignan lados.

/// Una fila de la lista de letra tal como se muestra: una línea de
/// letra (con su lado y su subrenglón de voces traseras) o un hueco
/// de música (intro/interludio/outro) con su cuenta regresiva de
/// puntitos.
class LyricDisplayLine {
  const LyricDisplayLine.line({
    required this.line,
    required this.sourceIndex,
    required this.side,
  }) : isGap = false,
       gapStartMs = 0,
       nextStartMs = null;

  const LyricDisplayLine.gap({
    required this.gapStartMs,
    required this.nextStartMs,
  }) : isGap = true,
       line = null,
       sourceIndex = -1,
       side = 0;

  /// La línea para mostrar (texto principal sin paréntesis, palabras
  /// sin las del paréntesis, `background` con las voces traseras).
  final LyricLine? line;

  /// Índice en las líneas crudas (-1 en huecos).
  final int sourceIndex;

  /// Lado de la voz: -1 izquierda, 0 centro, 1 derecha.
  final int side;

  final bool isGap;

  /// Inicio del hueco (ms). En huecos, el rango es
  /// [gapStartMs, nextStartMs).
  final int gapStartMs;

  /// Inicio del siguiente verso (null = outro, sin siguiente verso).
  final int? nextStartMs;
}

/// Hueco mínimo sin letra para que salga la fila de música (3 s):
/// un respiro de 1 s entre versos no es música sin letra, es la
/// misma estrofa.
const musicGapThresholdMs = 3000;

/// Construye las filas para mostrar a partir de las líneas crudas
/// del proveedor: parte los paréntesis, pliega las líneas de solo
/// paréntesis, asigna el lado por cantante o por solape, e inserta
/// las filas de música en los huecos. Devuelve las filas y el mapa
/// línea cruda → fila (-1 si la línea se descartó por vacía; una
/// línea plegada apunta a la fila en la que se plegó).
({List<LyricDisplayLine> rows, List<int> indexOfLine}) buildLyricDisplayLines(
  List<LyricLine> lines,
  int durationMs,
) {
  // Paso 1: partir paréntesis y plegar líneas de solo paréntesis.
  final split = <LyricLine>[];
  final rawIndexOfSplit = <int>[];
  // Índice en `split` de cada línea cruda (o la línea en la que se
  // plegó, si era solo paréntesis; -1 si se descartó por vacía).
  final splitIndexOfRaw = List<int>.filled(lines.length, -1);
  for (var i = 0; i < lines.length; i++) {
    final parts = splitLyricParens(lines[i]);
    final mainText = parts.text.trim();
    final background = parts.background?.trim() ?? '';
    if (mainText.isEmpty) {
      if (background.isEmpty) continue;
      if (split.isNotEmpty) {
        // SOLO paréntesis: subrenglón de la línea anterior.
        final prev = split.last;
        final prevBg = prev.background?.trim() ?? '';
        split[split.length - 1] = withLyricBackground(
          prev,
          [
            prevBg,
            if (background != prevBg) background,
          ].where((s) => s.isNotEmpty).join(' '),
          backgroundWords: <LyricWord>[
            ...prev.backgroundWords,
            if (background != prevBg) ...parts.backgroundWords,
          ],
        );
        splitIndexOfRaw[i] = split.length - 1;
      } else {
        // Sin anterior: línea atenuada por sí misma.
        split.add(parts);
        rawIndexOfSplit.add(i);
        splitIndexOfRaw[i] = split.length - 1;
      }
      continue;
    }
    split.add(parts);
    rawIndexOfSplit.add(i);
    splitIndexOfRaw[i] = split.length - 1;
  }
  // Paso 2: lado por cantante o por solape.
  final sides = List<int>.filled(split.length, 0);
  final singerSide = <String, int>{};
  for (var i = 0; i < split.length; i++) {
    final singer = split[i].singer;
    if (singer != null && singer.isNotEmpty) {
      // Primera voz a la izquierda, segunda a la derecha, y así.
      // El cantante es el `ttm:agent` del TTML (p. ej. "v1"/"v2"):
      // un identificador de voz, NO un nombre — el proveedor no
      // trae el nombre del cantante por línea.
      sides[i] = singerSide.putIfAbsent(
        singer,
        () => singerSide.length.isEven ? -1 : 1,
      );
      continue;
    }
    // Sin cantante: solo cambia de lado si se solapa con otra voz
    // (dueto). La segunda voz va al lado opuesto; si la primera
    // estaba centrada, pasa a la izquierda.
    for (var j = 0; j < i; j++) {
      if (lyricLinesOverlap(split[j], split[i])) {
        if (sides[j] == 0) sides[j] = -1;
        sides[i] = -sides[j];
        break;
      }
    }
  }
  // Paso 3: filas + huecos de música.
  final rows = <LyricDisplayLine>[];
  final displayRowOfSplit = List<int>.filled(split.length, -1);
  if (split.isNotEmpty && split.first.startMs >= musicGapThresholdMs) {
    rows.add(
      LyricDisplayLine.gap(gapStartMs: 0, nextStartMs: split.first.startMs),
    );
  }
  for (var i = 0; i < split.length; i++) {
    displayRowOfSplit[i] = rows.length;
    rows.add(
      LyricDisplayLine.line(
        line: split[i],
        sourceIndex: rawIndexOfSplit[i],
        side: sides[i],
      ),
    );
    if (i + 1 < split.length) {
      final end = split[i].endMs;
      final nextStart = split[i + 1].startMs;
      if (end != null && nextStart - end >= musicGapThresholdMs) {
        rows.add(LyricDisplayLine.gap(gapStartMs: end, nextStartMs: nextStart));
      }
    }
  }
  final lastEnd = split.isNotEmpty ? split.last.endMs : null;
  if (lastEnd != null &&
      durationMs > 0 &&
      durationMs - lastEnd >= musicGapThresholdMs) {
    rows.add(LyricDisplayLine.gap(gapStartMs: lastEnd, nextStartMs: null));
  }
  // Mapa línea cruda → fila.
  final indexOfLine = List<int>.filled(lines.length, -1);
  for (var i = 0; i < lines.length; i++) {
    final splitIndex = splitIndexOfRaw[i];
    if (splitIndex >= 0) indexOfLine[i] = displayRowOfSplit[splitIndex];
  }
  return (rows: rows, indexOfLine: indexOfLine);
}

/// Fila destino del auto-scroll (1.0.8+84): la fila que debe estar
/// en pantalla para [positionMs], sea línea activa, hueco de música
/// con cuenta regresiva o la primera fila en la intro. Función pura
/// para probarla sin widgets. No inventa tiempos: usa los del
/// proveedor y la antelación de 400 ms que ya tenía la vista.
int lyricScrollTargetRow({
  required List<LyricDisplayLine> rows,
  required List<int> indexOfLine,
  required List<LyricLine> lines,
  required int focusIndex,
  required int positionMs,
}) {
  if (rows.isEmpty) return -1;
  int rowForLine(int lineIndex) {
    if (lineIndex < 0 || lineIndex >= indexOfLine.length) return -1;
    final row = indexOfLine[lineIndex];
    if (row >= 0 && row < rows.length) return row;
    // Línea descartada por vacía (-1): la fila válida más cercana.
    for (var i = lineIndex + 1; i < indexOfLine.length; i++) {
      final next = indexOfLine[i];
      if (next >= 0 && next < rows.length) return next;
    }
    for (var i = lineIndex - 1; i >= 0; i--) {
      final prev = indexOfLine[i];
      if (prev >= 0 && prev < rows.length) return prev;
    }
    return 0;
  }

  // Antelación: si el siguiente verso entra en ≤400 ms, el scroll
  // ya apunta a él (también saliendo de un hueco).
  for (var i = 0; i < lines.length; i++) {
    final untilStart = lines[i].startMs - positionMs;
    if (untilStart > 0 && untilStart <= 400) return rowForLine(i);
    if (untilStart > 400) break;
  }
  // Hueco de música (intro/interludio/outro): la cuenta regresiva
  // es el destino, no la línea anterior.
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    if (!row.isGap) continue;
    final next = row.nextStartMs;
    if (positionMs >= row.gapStartMs && (next == null || positionMs < next)) {
      return i;
    }
  }
  if (focusIndex >= 0) return rowForLine(focusIndex);
  // Antes de la primera línea (intro corta sin fila de hueco) o
  // después de la última sin outro: extremos de la lista.
  if (lines.isEmpty || positionMs < lines.first.startMs) return 0;
  return rows.length - 1;
}

/// ¿Dos líneas suenan a la vez? (sus [start, end) se cruzan). Sin
/// fin conocido se trata como un punto: no se solapa.
bool lyricLinesOverlap(LyricLine a, LyricLine b) {
  final aEnd = a.endMs;
  final bEnd = b.endMs;
  if (aEnd == null || bEnd == null) return false;
  return a.startMs < bEnd && b.startMs < aEnd;
}

/// Voces traseras sin paréntesis y sin duplicados: el proveedor
/// (TTML `x-bg`) trae las palabras CON paréntesis ("(Tra,", "tra)")
/// y a veces la misma voz viene también entre paréntesis en el
/// texto principal; sin limpiar, el subrenglón salía doble y con
/// paréntesis (Azótame, 2026-12-15). Se quitan las marcas palabra
/// por palabra (conservando tiempos y sílabas) y se tira la
/// palabra repetida exacta (mismo texto y mismo tiempo).
List<LyricWord> cleanBackgroundWords(List<LyricWord> words) {
  final cleaned = <LyricWord>[];
  final seen = <String>{};
  for (final word in words) {
    final text = stripParenMarks(word.text);
    if (text.isEmpty) continue;
    final key = '$text|${word.startMs}|${word.endMs}';
    if (!seen.add(key)) continue;
    cleaned.add(
      LyricWord(
        text: text,
        startMs: word.startMs,
        endMs: word.endMs,
        syllables: word.syllables
            .map(
              (s) => LyricWord(
                text: stripParenMarks(s.text),
                startMs: s.startMs,
                endMs: s.endMs,
              ),
            )
            .where((s) => s.text.isNotEmpty)
            .toList(),
      ),
    );
  }
  return cleaned;
}

LyricLine withLyricBackground(
  LyricLine line,
  String? background, {
  List<LyricWord>? backgroundWords,
}) {
  final trimmed = stripParenMarks(background?.trim() ?? '');
  return LyricLine(
    text: line.text,
    startMs: line.startMs,
    endMs: line.endMs,
    words: line.words,
    singer: line.singer,
    background: trimmed.isEmpty ? null : trimmed,
    backgroundWords: cleanBackgroundWords(
      backgroundWords ?? line.backgroundWords,
    ),
  );
}

/// Quita SOLO los paréntesis de un texto de voces traseras:
/// "(Tra, tra)" se lee "Tra, tra".
String stripParenMarks(String text) => text
    .replaceAll('(', '')
    .replaceAll(')', '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Quita los segmentos entre paréntesis de un texto y colapsa los
/// espacios que quedan.
String stripLyricParens(String text) {
  return text
      .replaceAll(RegExp(r'\([^()]*\)'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Parte una línea en su texto principal y sus voces traseras: el
/// texto entre paréntesis sale de la línea principal y va a
/// `background` (junto al del proveedor, si lo trae: TTML `x-bg`).
/// La línea devuelta trae el texto principal SIN los paréntesis y
/// las palabras SIN las que caen dentro de un paréntesis, con los
/// mismos tiempos: el barrido por palabra no se rompe (los offsets
/// se recalculan sobre el texto nuevo). Una palabra que apenas roza
/// un paréntesis (lo abarca en parte) se queda entera: nunca se
/// corta una palabra por la mitad.
LyricLine splitLyricParens(LyricLine line) {
  final text = line.text;
  final parenRanges = <({int start, int end})>[];
  final parenParts = <String>[];
  for (final match in RegExp(r'\(([^()]*)\)').allMatches(text)) {
    parenRanges.add((start: match.start, end: match.end));
    final inner = (match.group(1) ?? '').trim();
    if (inner.isNotEmpty) parenParts.add(inner);
  }
  final providerBg = stripParenMarks(line.background?.trim() ?? '');
  // La misma voz trasera puede venir dos veces: como `x-bg` del
  // proveedor Y entre paréntesis en el texto. Si el paréntesis ya
  // es el x-bg, no se suma otra vez (salía doble).
  final extraParen = parenParts
      .where((p) => stripParenMarks(p) != providerBg)
      .toList();
  final background = [
    if (providerBg.isNotEmpty) providerBg,
    ...extraParen,
  ].join(' ');
  final backgroundValue = background.isEmpty ? null : background;
  if (parenRanges.isEmpty) {
    return backgroundValue == null
        ? line
        : withLyricBackground(line, backgroundValue);
  }
  final joined = line.words.map((w) => w.text).join(' ');
  if (line.words.isNotEmpty && joined == text) {
    // Offsets exactos por join: se tiran las palabras que caen
    // dentro de un paréntesis y el texto es el join de las que
    // quedan (el barrido sigue exacto, sin rebuscar).
    var offset = 0;
    final keptWords = <LyricWord>[];
    final keptTexts = <String>[];
    final parenWords = <LyricWord>[];
    for (final word in line.words) {
      final start = offset;
      final end = offset + word.text.length;
      offset = end + 1;
      final inside = parenRanges.any((r) => start >= r.start && end <= r.end);
      if (!inside) {
        keptWords.add(word);
        keptTexts.add(word.text);
      } else {
        // La palabra del paréntesis conserva SU tiempo del
        // proveedor: el subrenglón sale solo en esa parte y
        // lleva su propio barrido, sin paréntesis.
        final clean = stripParenMarks(word.text);
        if (clean.isNotEmpty) {
          parenWords.add(
            LyricWord(
              text: clean,
              startMs: word.startMs,
              endMs: word.endMs,
              syllables: word.syllables,
            ),
          );
        }
      }
    }
    return LyricLine(
      text: keptTexts.join(' '),
      startMs: line.startMs,
      endMs: line.endMs,
      words: keptWords,
      singer: line.singer,
      background: backgroundValue,
      backgroundWords: cleanBackgroundWords(<LyricWord>[
        ...line.backgroundWords,
        // Si el paréntesis ya era el x-bg, sus palabras ya están.
        if (extraParen.isNotEmpty) ...parenWords,
      ]),
    );
  }
  // Sin join exacto (otra fuente): el texto se limpia por string y
  // las palabras se quedan como están; el pintor del barrido las
  // busca por indexOf y las del paréntesis quedan sin rango (no se
  // barren). Nunca se inventa un tiempo.
  return LyricLine(
    text: stripLyricParens(text),
    startMs: line.startMs,
    endMs: line.endMs,
    words: line.words,
    singer: line.singer,
    background: backgroundValue,
    backgroundWords: cleanBackgroundWords(line.backgroundWords),
  );
}

/// ¿El destino del auto-scroll necesita confirmarse antes de
/// saltar? (+133, video en horizontal: la letra convulsionaba
/// entre la cuenta regresiva y unas líneas más abajo). Sonando,
/// la posición solo avanza: un destino que RETROCEDE o que salta
/// más de 3 filas de golpe no es la siguiente línea, es un
/// reporte oscilante del host (buffering/deck al arrancar) o un
/// seek. El seek entra por force/immediate y no pasa por aquí;
/// el resto se confirma si el mismo destino sigue vigente un
/// momento después, y si oscila de vuelta nunca se ejecuta.
bool lyricScrollNeedsStability({required int lastRow, required int targetRow}) {
  if (lastRow < 0 || targetRow < 0) return false;
  return targetRow < lastRow || targetRow - lastRow > 3;
}
