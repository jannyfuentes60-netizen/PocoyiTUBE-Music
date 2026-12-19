import '../../core/models/media.dart';

/// DJ Pocoyin IA (1.0.11+112, prueba): fila personalizada SIN API pagada
/// ni modelo externo. La "inteligencia" es local y honesta:
/// puntúa canciones por historial reciente, favoritos, descargas,
/// listas propias y los mixes que YouTube Music ya hace según los
/// gustos de la cuenta; después ordena bloques variando artistas.
/// La voz es el TTS del propio teléfono (ver host nativo).
class DjCandidate {
  const DjCandidate(this.item, {required this.source, required this.weight});
  final MediaItem item;

  /// De dónde salió, para que el DJ lo diga sin inventar:
  /// 'historial', 'favoritos', 'descargas', 'listas' o 'mix'.
  final String source;
  final double weight;
}

class DjQueue {
  const DjQueue(this.tracks, this.reasons, this.topArtists);
  final List<MediaItem> tracks;

  /// videoId -> motivo real (fuente de mayor peso).
  final Map<String, String> reasons;
  final List<String> topArtists;
  bool get isEmpty => tracks.isEmpty;
}

/// Nombre de artista usable en pantalla/guion, o '' si el dato es
/// un placeholder. +112 (captura de Linejaque): YouTube a veces
/// manda literalmente unknown entre ángulos y salía en el guion.
String djCleanArtist(String? raw) {
  final name = (raw ?? '').trim();
  final lower = name.toLowerCase();
  if (name.isEmpty ||
      lower == '<unknown>' ||
      lower == 'unknown' ||
      lower == 'desconocido' ||
      lower == 'null' ||
      lower == 'artista desconocido') {
    return '';
  }
  return name;
}

String _artistOf(MediaItem item) {
  for (final artist in item.displayArtists) {
    final clean = djCleanArtist(artist.name);
    if (clean.isNotEmpty) return clean;
  }
  return djCleanArtist(item.channel);
}

/// Clave de canción para no repetir la misma rola con otro id
/// (captura +111: "Mueve La Pompa" y "Metrose..." salían dos
/// veces en Sigue). Solo letras/números, sin emoji ni signos.
String djTitleKey(String title) => title
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9áéíóúñü ]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Siguientes sin duplicados (ni por id ni por título).
List<MediaItem> djUpcoming(DjQueue queue, int currentIndex, {int limit = 5}) {
  final seen = <String>{};
  final result = <MediaItem>[];
  for (final track in queue.tracks.skip(
    currentIndex < 0 ? 1 : currentIndex + 1,
  )) {
    if (!seen.add(djTitleKey(track.title))) continue;
    result.add(track);
    if (result.length >= limit) break;
  }
  return result;
}

int _hash(String value) {
  var hash = 0;
  for (final unit in value.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return hash;
}

/// Arma la fila del DJ: suma pesos por canción (si sale en
/// historial Y en un mix, vale más), premia artistas que el
/// usuario escucha seguido, quita duplicados, limita 3 por
/// artista y evita dos seguidas del mismo artista cuando puede.
/// El orden cambia por día (semilla = fecha) para no sonar igual
/// siempre, pero es determinista dentro del día.
DjQueue buildDjQueue(
  List<DjCandidate> candidates, {
  int limit = 36,
  DateTime? day,
}) {
  final now = day ?? DateTime.now();
  final seed = now.year * 10000 + now.month * 100 + now.day;
  final scores = <String, double>{};
  final items = <String, MediaItem>{};
  final reasons = <String, String>{};
  final reasonWeight = <String, double>{};
  final artistPlays = <String, double>{};

  for (final candidate in candidates) {
    final item = candidate.item;
    if (!item.isSong || item.id.isEmpty || item.title.trim().isEmpty) {
      continue;
    }
    items[item.id] = item;
    scores[item.id] = (scores[item.id] ?? 0) + candidate.weight;
    if (candidate.weight > (reasonWeight[item.id] ?? -1)) {
      reasonWeight[item.id] = candidate.weight;
      reasons[item.id] = candidate.source;
    }
    final artist = _artistOf(item).toLowerCase();
    if (artist.isNotEmpty) {
      artistPlays[artist] = (artistPlays[artist] ?? 0) + candidate.weight;
    }
  }
  if (items.isEmpty) return const DjQueue([], {}, []);

  final ranked = items.values.toList()
    ..sort((a, b) {
      double score(MediaItem item) {
        final artistBonus =
            (artistPlays[_artistOf(item).toLowerCase()] ?? 0) * 0.15;
        // Variación diaria pequeña: no pisa el gusto, solo rota.
        final jitter = (_hash('${item.id}|$seed') % 100) / 100 * 1.5;
        return (scores[item.id] ?? 0) + artistBonus + jitter;
      }

      return score(b).compareTo(score(a));
    });

  final queue = <MediaItem>[];
  final queuedTitles = <String>{};
  final perArtist = <String, int>{};
  final pool = List<MediaItem>.of(ranked);
  while (queue.length < limit && pool.isNotEmpty) {
    final lastArtist = queue.isEmpty ? '' : _artistOf(queue.last).toLowerCase();
    bool usable(MediaItem item) =>
        !queuedTitles.contains(djTitleKey(item.title)) &&
        (perArtist[_artistOf(item).toLowerCase()] ?? 0) < 3;
    var index = pool.indexWhere(
      (item) => usable(item) && _artistOf(item).toLowerCase() != lastArtist,
    );
    if (index < 0) index = pool.indexWhere(usable);
    if (index < 0) break;
    final next = pool.removeAt(index);
    queue.add(next);
    queuedTitles.add(djTitleKey(next.title));
    final artist = _artistOf(next).toLowerCase();
    perArtist[artist] = (perArtist[artist] ?? 0) + 1;
  }

  final topArtists = artistPlays.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final displayNames = <String, String>{};
  for (final item in ranked) {
    displayNames[_artistOf(item).toLowerCase()] = _artistOf(item);
  }
  return DjQueue(
    queue,
    reasons,
    topArtists
        .take(3)
        .map((e) => displayNames[e.key] ?? e.key)
        .where((name) => name.isNotEmpty)
        .toList(),
  );
}

String _artistsText(MediaItem item) {
  final seen = <String>{};
  final names = <String>[
    for (final a in item.displayArtists)
      if (djCleanArtist(a.name).isNotEmpty &&
          seen.add(djCleanArtist(a.name).toLowerCase()))
        djCleanArtist(a.name),
  ];
  if (names.isEmpty) {
    final channel = djCleanArtist(item.channel);
    return channel;
  }
  if (names.length == 1) return names.first;
  return '${names.sublist(0, names.length - 1).join(', ')} y ${names.last}';
}

String _reasonText(String? reason) => switch (reason) {
  'historial' => 'porque la has estado escuchando',
  'favoritos' => 'de tus favoritos',
  'descargas' => 'de tu biblioteca descargada',
  'listas' => 'de tus listas',
  'mix' => 'de tus mixes de YouTube Music',
  _ => 'pensada para ti',
};

/// Presentación inicial del DJ (español neutro, sin coloquialismos).
String djIntroScript(DjQueue queue) {
  if (queue.isEmpty) return '';
  final first = queue.tracks.first;
  final tastes = queue.topArtists.isEmpty
      ? ''
      : ' Hoy suena mucho de ${queue.topArtists.join(', ')}.';
  final artist = _artistsText(first);
  return 'Hola, soy DJ Pocoyin IA, tu DJ de PocoyiTUBE Music. '
      'Armé esta sesión con tu historial y tus gustos.$tastes '
      'Empezamos con ${first.title}'
      '${artist.isEmpty ? '' : ', de $artist'}, '
      '${_reasonText(queue.reasons[first.id])}.';
}

/// Presentación de cada bloque (cada 4 canciones).
String djBlockScript(DjQueue queue, int index) {
  if (index < 0 || index >= queue.tracks.length) return '';
  final item = queue.tracks[index];
  final openers = <String>[
    'Seguimos con',
    'Ahora va',
    'Continúa la sesión con',
    'Siguiente bloque, entra',
  ];
  final opener = openers[(index ~/ 4) % openers.length];
  final artist = _artistsText(item);
  return '$opener ${item.title}'
      '${artist.isEmpty ? '' : ', de $artist'}, '
      '${_reasonText(queue.reasons[item.id])}.';
}
