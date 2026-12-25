import '../../core/models/media.dart';

/// +134/+135: convertir la canción que suena a su video oficial (o
/// visualizer oficial) y volver, en el mismo segundo.
///
/// Nada de lyrics/letra de otras personas, covers ni remixes
/// (orden de Linejaque). +135 relaja lo demás porque videos
/// reales salían «no encontrado»: en colaboraciones basta que el
/// canal sea UNO de los artistas (Miami: Michael G, Dani Flow;
/// el canal del video es uno solo), un canal de disquera entra
/// si el título dice video/visualizer oficial y nombra a un
/// artista, y la duración tolera intro/outro largos. Si ninguno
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
  'traduccion',
  'sub espanol',
  'official audio',
  'audio oficial',
];

/// Artistas de la canción: los refs si vienen; si no, el canal
/// partido por coma / & / x / feat. («Michael G, Dani Flow»).
List<String> _artistNames(MediaItem song) {
  final names = <String>[for (final artist in song.artists) _norm(artist.name)]
      .where((name) => name.isNotEmpty)
      .toList();
  if (names.isNotEmpty) return names;
  return song.channel
      .split(RegExp(r'[,/&]'))
      .expand((part) => part.split(RegExp(r'\s+(?:x|feat\.?|ft\.?)\s+')))
      .map(_norm)
      .where((name) => name.isNotEmpty)
      .toList();
}

bool _channelMatchesArtist(String channel, String artist) {
  final c = _norm(channel);
  if (c.isEmpty || artist.isEmpty) return false;
  // Canal del artista, su VEVO o su canal Topic de YouTube Music.
  return c == artist ||
      c == '$artist vevo' ||
      c == '$artist topic' ||
      c.startsWith('$artist ') ||
      c.contains(artist) ||
      artist
          .split(' ')
          .where((word) => word.length >= 3)
          .every((word) => c.contains(word));
}

/// Basta UNO de los artistas: el canal del video oficial de una
/// colaboración es de un solo artista, no de todos a la vez.
bool _channelIsArtist(MediaItem song, String channel) =>
    _artistNames(song).any((artist) => _channelMatchesArtist(channel, artist));

/// Puntaje de un candidato a video oficial; -1 = rechazado.
int officialVideoScore(MediaItem song, MediaItem candidate) {
  if ((!candidate.isVideo && candidate.kind != 'video') ||
      candidate.id.isEmpty) {
    return -1;
  }
  if (candidate.id == song.id) return -1;
  final title = _norm(candidate.title);
  final songTitle = _norm(song.title);
  final titleHasSong =
      songTitle.isNotEmpty &&
      (title.contains(songTitle) ||
          songTitle
              .split(' ')
              .where((word) => word.length >= 3)
              .every((word) => title.contains(word)));
  if (!titleHasSong) return -1;
  final songNorm = _norm('${song.title} ${song.channel}');
  final claimsVideo =
      title.contains('official video') ||
      title.contains('video oficial') ||
      title.contains('official music video') ||
      title.contains('visualizer') ||
      title.contains('visualiser');
  for (final word in _rejectWords) {
    if ((word == 'official audio' || word == 'audio oficial') && claimsVideo) {
      continue;
    }
    if (title.contains(word) && !songNorm.contains(word)) return -1;
  }
  if (title.contains('remix') && !songNorm.contains('remix')) return -1;
  final channelIsArtist = _channelIsArtist(song, candidate.channel);
  final titleNamesArtist = _artistNames(song)
      .any((artist) => artist.isNotEmpty && title.contains(artist));
  // Canal de disquera/tercero solo si el título reclama video o
  // visualizer oficial y nombra a un artista; un reupload de
  // lyrics ya cayó arriba por las palabras rechazadas.
  if (!channelIsArtist && !(claimsVideo && titleNamesArtist)) return -1;
  // Duración compatible: el video oficial dura casi lo mismo que
  // la canción (intro/outro cortos). Sin duración conocida no se
  // castiga, pero tampoco suma.
  var score = channelIsArtist ? 10 : 4;
  final songMs = song.durationMs ?? 0;
  final candidateMs = candidate.durationMs ?? 0;
  if (songMs > 0 && candidateMs > 0) {
    final diff = (candidateMs - songMs).abs();
    final tolerance = songMs ~/ 4 > 45000 ? songMs ~/ 4 : 45000;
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
  if (titleNamesArtist) score += 2;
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
