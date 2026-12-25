import '../../core/models/media.dart';

/// +134: convertir la canción que suena a su video oficial (o
/// visualizer oficial) y volver, en el mismo segundo.
///
/// La elección es estricta a propósito (orden de Linejaque): nada
/// de lyrics/letra de otras personas, covers ni remixes. Solo
/// entra un video cuyo canal es el artista (o su VEVO/Topic) y
/// cuyo título es la canción, con duración compatible. Si ninguno
/// cumple, no se inventa: se avisa y la canción sigue sonando.
String _norm(String value) {
  var text = value.toLowerCase();
  const accents = <String, String>{
    'á': 'a',
    'é': 'e',
    'í': 'i',
    'ó': 'o',
    'ú': 'u',
    'ü': 'u',
    'ñ': 'n',
  };
  accents.forEach((from, to) => text = text.replaceAll(from, to));
  text = text.replaceAll(RegExp(r'[^a-z0-9 ]'), ' ');
  return text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

const _rejectWords = <String>[
  'lyric',
  'lyrics',
  'letra',
  'karaoke',
  'cover',
  'reaction',
  'reaccion',
  'tutorial',
  'nightcore',
  'sped up',
  'slowed',
  '8d audio',
  'bass boosted',
  'instrumental',
];

bool _channelIsArtist(String channel, String artist) {
  final c = _norm(channel);
  final a = _norm(artist);
  if (c.isEmpty || a.isEmpty) return false;
  // Canal del artista, su VEVO o su canal Topic de YouTube Music.
  return c == a ||
      c == '$a vevo' ||
      c == '$a topic' ||
      c.startsWith('$a ') ||
      a.split(' ').every((word) => word.length < 3 || c.contains(word));
}

/// Puntaje de un candidato a video oficial; -1 = rechazado.
int officialVideoScore(MediaItem song, MediaItem candidate) {
  if (!candidate.isVideo || candidate.id.isEmpty) return -1;
  if (candidate.id == song.id) return -1;
  final title = _norm(candidate.title);
  final songTitle = _norm(song.title);
  if (songTitle.isEmpty || !title.contains(songTitle)) return -1;
  final songNorm = _norm('${song.title} ${song.channel}');
  for (final word in _rejectWords) {
    if (title.contains(word) && !songNorm.contains(word)) return -1;
  }
  if (title.contains('remix') && !songNorm.contains('remix')) return -1;
  if (!_channelIsArtist(candidate.channel, song.channel)) return -1;
  // Duración compatible: el video oficial dura casi lo mismo que
  // la canción (intro/outro cortos). Sin duración conocida no se
  // castiga, pero tampoco suma.
  var score = 10;
  final songMs = song.durationMs ?? 0;
  final candidateMs = candidate.durationMs ?? 0;
  if (songMs > 0 && candidateMs > 0) {
    final diff = (candidateMs - songMs).abs();
    final tolerance = songMs ~/ 10 > 20000 ? songMs ~/ 10 : 20000;
    if (diff > tolerance) return -1;
    if (diff <= 5000) score += 6;
  }
  if (title.contains('official video') ||
      title.contains('video oficial') ||
      title.contains('official music video')) {
    score += 8;
  } else if (title.contains('visualizer') || title.contains('visualiser')) {
    score += 5;
  }
  if (_norm(candidate.channel).endsWith('vevo')) score += 3;
  return score;
}

/// El mejor video oficial/visualizer oficial para [song] entre los
/// resultados de Videos, o null si ninguno es del artista.
MediaItem? pickOfficialVideo(MediaItem song, List<MediaItem> videos) {
  MediaItem? best;
  var bestScore = -1;
  for (final candidate in videos) {
    final score = officialVideoScore(song, candidate);
    if (score > bestScore) {
      bestScore = score;
      best = candidate;
    }
  }
  return bestScore < 0 ? null : best;
}

/// Posición al cambiar canción↔video: el mismo segundo, acotado
/// a la duración del destino para no caer al final.
int switchPositionMs({required int positionMs, required int targetDurationMs}) {
  if (positionMs <= 0) return 0;
  if (targetDurationMs > 1000 && positionMs >= targetDurationMs) {
    return targetDurationMs - 1000;
  }
  return positionMs;
}
