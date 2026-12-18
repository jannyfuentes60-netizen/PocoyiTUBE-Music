/// Modelos de datos (espejos de los modelos Kotlin de `model/MediaModels.kt`).
///
/// Se serializan a mano a/desde JSON porque es lo que cruza el
/// MethodChannel con el host nativo. Los nombres de campo en JSON son los
/// mismos que en Kotlin para que el host no tenga que traducir nada.
library;

/// Artista estructurado (1.0.9+100): nombre + browseId propio,
/// para mostrar todos los artistas y que cada uno abra su perfil.
class ArtistRef {
  const ArtistRef({required this.name, this.browseId});

  factory ArtistRef.fromJson(Map<String, dynamic> json) => ArtistRef(
    name: json['name'] as String? ?? '',
    browseId: json['browseId'] as String?,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'browseId': browseId,
  };

  final String name;
  final String? browseId;
}

List<ArtistRef> artistsFromJson(dynamic raw) {
  if (raw is! List) return const <ArtistRef>[];
  return raw
      .whereType<Map<dynamic, dynamic>>()
      .map(
        (e) => ArtistRef.fromJson(
          e.map((k, v) => MapEntry(k.toString(), v)),
        ),
      )
      .where((a) => a.name.trim().isNotEmpty)
      .toList();
}

/// Un ítem de contenido: canción, video, lista o artista.
class MediaItem {
  const MediaItem({
    required this.id,
    required this.title,
    required this.channel,
    this.thumbnailUrl,
    this.webpageUrl,
    this.browseId,
    this.browseParams,
    this.durationMs,
    this.isVideo = false,
    this.isLocal = false,
    this.explicit = false,
    this.kind = 'song',
    this.pageType,
    this.artistBrowseId,
    this.albumBrowseId,
    this.albumTitle,
    this.year,
    this.subtitle,
    this.artists = const <ArtistRef>[],
  });

  factory MediaItem.fromJson(Map<String, dynamic> json) => MediaItem(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    channel: json['channel'] as String? ?? '',
    thumbnailUrl: json['thumbnailUrl'] as String?,
    webpageUrl: json['webpageUrl'] as String?,
    browseId: json['browseId'] as String?,
    browseParams: json['browseParams'] as String?,
    durationMs: (json['durationMs'] as num?)?.toInt(),
    isVideo: json['isVideo'] as bool? ?? false,
    isLocal: json['isLocal'] as bool? ?? false,
    explicit: json['explicit'] as bool? ?? false,
    kind:
        json['kind'] as String? ??
        ((json['browseId'] as String?) == null ? 'song' : 'playlist'),
    pageType: json['pageType'] as String?,
    artistBrowseId: json['artistBrowseId'] as String?,
    albumBrowseId: json['albumBrowseId'] as String?,
    albumTitle: json['albumTitle'] as String?,
    year: (json['year'] as num?)?.toInt(),
    subtitle: json['subtitle'] as String?,
    artists: artistsFromJson(json['artists']),
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'channel': channel,
    'thumbnailUrl': thumbnailUrl,
    'webpageUrl': webpageUrl,
    'browseId': browseId,
    'browseParams': browseParams,
    'durationMs': durationMs,
    'isVideo': isVideo,
    'isLocal': isLocal,
    'explicit': explicit,
    'kind': kind,
    'pageType': pageType,
    'artistBrowseId': artistBrowseId,
    'albumBrowseId': albumBrowseId,
    'albumTitle': albumTitle,
    'year': year,
    'subtitle': subtitle,
    'artists': artists.map((a) => a.toJson()).toList(),
  };

  final String id;
  final String title;
  final String channel;
  final String? thumbnailUrl;
  final String? webpageUrl;
  final String? browseId;
  final String? browseParams;
  final int? durationMs;
  final bool isVideo;
  final bool isLocal;

  /// Solo true cuando YouTube Music (o Deezer en su búsqueda) marca
  /// ESTE ítem con su insignia de contenido explícito. Nunca se
  /// deduce del título ni se pone a cualquier canción (5.5).
  final bool explicit;

  /// song, video, album, single, ep, playlist, artist o profile.
  final String kind;
  final String? pageType;
  final String? artistBrowseId;
  final String? albumBrowseId;
  final String? albumTitle;
  final int? year;
  final String? subtitle;
  final List<ArtistRef> artists;

  /// Artistas para mostrar: los estructurados si existen; si no,
  /// el canal partido por comas (descargas/locales), sin inventar.
  List<ArtistRef> get displayArtists {
    if (artists.isNotEmpty) return artists;
    if (channel.trim().isEmpty) return const <ArtistRef>[];
    return channel
        .split(',')
        .map((n) => n.trim())
        .where((n) => n.isNotEmpty)
        .map((n) => ArtistRef(name: n, browseId: artistBrowseId))
        .toList();
  }

  bool get isArtist => kind == 'artist' || pageType == 'MUSIC_PAGE_TYPE_ARTIST';
  bool get isAlbum => kind == 'album' || kind == 'single' || kind == 'ep';
  bool get isPlaylist => kind == 'playlist';
  bool get isCollection => browseId != null && !isLocal;
  bool get isSong => kind == 'song' || kind == 'video';

  /// Enlace público de YouTube Music para compartir/copiar. Nunca
  /// Tidal ni el enlace de Deezer: si el id es de YouTube, el enlace
  /// se construye de YouTube Music; álbumes y artistas usan su
  /// browseId; playlists VL/PL usan list=.
  String? get youtubeMusicUrl {
    if (looksLikeYoutubeVideoId(id)) {
      return 'https://music.youtube.com/watch?v=$id';
    }
    final browse = browseId;
    if (browse != null && browse.isNotEmpty) {
      if (isPlaylist) {
        final list = browse.startsWith('VL') ? browse.substring(2) : browse;
        return 'https://music.youtube.com/playlist?list=$list';
      }
      return 'https://music.youtube.com/browse/$browse';
    }
    final url = webpageUrl;
    if (url != null && url.contains('music.youtube.com')) return url;
    return null;
  }

  /// La rola se puede descargar cuando es de streaming: no es una
  /// lista/colección (`browseId`) ni un archivo ya local. La descarga
  /// se pide desde el menú de tres puntos (5.5); en el reproductor
  /// se mantiene su botón visible.
  bool get isDownloadable => browseId == null && !isLocal && id.isNotEmpty;

  MediaItem copyWith({
    String? id,
    String? title,
    String? channel,
    String? thumbnailUrl,
    String? webpageUrl,
    String? browseId,
    String? browseParams,
    int? durationMs,
    bool? isVideo,
    bool? isLocal,
    bool? explicit,
    String? kind,
    String? pageType,
    String? artistBrowseId,
    String? albumBrowseId,
    String? albumTitle,
    int? year,
    String? subtitle,
    List<ArtistRef>? artists,
  }) => MediaItem(
    id: id ?? this.id,
    title: title ?? this.title,
    channel: channel ?? this.channel,
    thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
    webpageUrl: webpageUrl ?? this.webpageUrl,
    browseId: browseId ?? this.browseId,
    browseParams: browseParams ?? this.browseParams,
    durationMs: durationMs ?? this.durationMs,
    isVideo: isVideo ?? this.isVideo,
    isLocal: isLocal ?? this.isLocal,
    explicit: explicit ?? this.explicit,
    kind: kind ?? this.kind,
    pageType: pageType ?? this.pageType,
    artistBrowseId: artistBrowseId ?? this.artistBrowseId,
    albumBrowseId: albumBrowseId ?? this.albumBrowseId,
    albumTitle: albumTitle ?? this.albumTitle,
    year: year ?? this.year,
    subtitle: subtitle ?? this.subtitle,
    artists: artists ?? this.artists,
  );
}

/// Mix de Radio (1.0.9+99): tarjeta real de la página
/// FEmusic_mixed_for_you de YouTube Music (o mix recomendado sin
/// sesión) y su título en inglés, que es el que dice qué tipo de
/// mix es en cualquier idioma (mismo mecanismo que BitChord).
class RadioMix {
  const RadioMix({required this.item, required this.englishTitle});
  factory RadioMix.fromJson(Map<String, dynamic> json) => RadioMix(
    item: MediaItem.fromJson(json),
    englishTitle: json['englishTitle'] as String? ?? json['title'] as String? ?? '',
  );
  final MediaItem item;
  final String englishTitle;
}

/// Resultados de Buscar ya separados por tipo (5.5). Los artistas
/// vienen filtrados a páginas de artista registradas en YouTube
/// Music; los perfiles/canales cualquiera no entran aquí.
class CategorizedSearchResults {
  const CategorizedSearchResults({
    this.songs = const <MediaItem>[],
    this.videos = const <MediaItem>[],
    this.albums = const <MediaItem>[],
    this.playlists = const <MediaItem>[],
    this.artists = const <MediaItem>[],
  });

  factory CategorizedSearchResults.fromJson(Map<String, dynamic> json) {
    List<MediaItem> items(String key) =>
        (json[key] as List<dynamic>? ?? <dynamic>[])
            .map((e) => MediaItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
    return CategorizedSearchResults(
      songs: items('songs'),
      videos: items('videos'),
      albums: items('albums'),
      playlists: items('playlists'),
      artists: items('artists')
          .where((item) => item.isArtist)
          .toList(growable: false),
    );
  }

  final List<MediaItem> songs;
  final List<MediaItem> videos;
  final List<MediaItem> albums;
  final List<MediaItem> playlists;
  final List<MediaItem> artists;

  bool get isEmpty =>
      songs.isEmpty &&
      videos.isEmpty &&
      albums.isEmpty &&
      playlists.isEmpty &&
      artists.isEmpty;
}

/// Álbum o playlist de YouTube Music ya abierto (encabezado + pistas).
class CollectionPageData {
  const CollectionPageData({
    required this.item,
    this.tracks = const <MediaItem>[],
    this.description,
    this.metaText,
  });

  factory CollectionPageData.fromJson(Map<String, dynamic> json) {
    final rawItem = json['item'] as Map? ?? <String, dynamic>{};
    final rawTracks = json['tracks'] as List<dynamic>? ?? <dynamic>[];
    return CollectionPageData(
      item: MediaItem.fromJson(Map<String, dynamic>.from(rawItem)),
      tracks: rawTracks
          .map((e) => MediaItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      description: json['description'] as String?,
      metaText: json['metaText'] as String?,
    );
  }

  final MediaItem item;
  final List<MediaItem> tracks;
  final String? description;

  /// 1.0.9+102: conteo/duración reales del encabezado del mix
  /// («500 canciones • 26 horas, 9 minutos»), tal como los manda
  /// YouTube Music. Null si el encabezado no los trae: la página
  /// calcula desde las canciones cargadas, sin inventar.
  final String? metaText;
}

/// Perfil de artista de YouTube Music (browse real del artista).
class ArtistPageData {
  const ArtistPageData({
    required this.item,
    this.monthlyListeners = '',
    this.description = '',
    this.topSongs = const <MediaItem>[],
    this.sections = const <HomeSection>[],
    this.latestRelease,
  });

  factory ArtistPageData.fromJson(Map<String, dynamic> json) {
    final rawItem = json['item'] as Map? ?? <String, dynamic>{};
    final rawTop = json['topSongs'] as List<dynamic>? ?? <dynamic>[];
    final rawSections = json['sections'] as List<dynamic>? ?? <dynamic>[];
    final rawLatest = json['latestRelease'] as Map?;
    return ArtistPageData(
      item: MediaItem.fromJson(Map<String, dynamic>.from(rawItem)),
      monthlyListeners: json['monthlyListeners'] as String? ?? '',
      description: json['description'] as String? ?? '',
      topSongs: rawTop
          .map((e) => MediaItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      sections: rawSections
          .map((e) => HomeSection.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      latestRelease: rawLatest == null
          ? null
          : MediaItem.fromJson(Map<String, dynamic>.from(rawLatest)),
    );
  }

  final MediaItem item;
  final String monthlyListeners;
  final String description;
  final List<MediaItem> topSongs;
  final List<HomeSection> sections;
  final MediaItem? latestRelease;
}

/// Un id de video de YouTube (11 caracteres, letras/dígitos/`-`/`_`).
/// Sirve para saber si una rola que suena es de streaming (descargable)
/// o un archivo local (cuyo videoId no es un id de YouTube), y para el
/// fallback de portada de `CoverImage`.
bool looksLikeYoutubeVideoId(String id) => _youtubeVideoIdPattern.hasMatch(id);

final _youtubeVideoIdPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');

/// Una sección del inicio (fila de YT Music: FEmusic_home / FEmusic_charts).
class HomeSection {
  const HomeSection({
    required this.title,
    required this.items,
    required this.source,
    this.isList = false,
    this.kind = 'ytmShelf',
  });

  factory HomeSection.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? <dynamic>[];
    return HomeSection(
      title: json['title'] as String? ?? '',
      items: rawItems
          // OJO: los mapas anidados cruzan el MethodChannel como
          // `Map<Object?, Object?>`; el cast directo `as Map<String,
          // dynamic>` truena y eso vaciaba el inicio. `.from` sí los
          // convierte.
          .map((e) => MediaItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      source: json['source'] as String? ?? '',
      isList: json['isList'] as bool? ?? false,
      kind: json['kind'] as String? ?? 'ytmShelf',
    );
  }

  final String title;
  final List<MediaItem> items;
  final String source;
  final bool isList;

  /// Tipo de render: 'topPicks', 'recentlyPlayed', 'quickPlay',
  /// 'recentlyAdded', 'recommended', 'ytmShelf' o 'ytmList'.
  final String kind;

  static final Expando<List<MediaItem>> _songQueues = Expando<List<MediaItem>>(
    'songQueue',
  );

  /// Cola de canciones de la sección, calculada una sola vez por
  /// instancia (1.0.8+92 fluidez): las filas la pedían con
  /// `where+toList` dentro de cada itemBuilder al deslizar.
  List<MediaItem> get songQueue =>
      _songQueues[this] ??= items.where((e) => e.browseId == null).toList();
}

/// Estado del motor yt-dlp (espejo de `EngineInitState` en Kotlin).
enum EngineState { idle, initializing, updating, ready, error }

/// Una rola en la cola del reproductor (espejo de `PlayerTrack` en Kotlin).
class PlayerTrack {
  const PlayerTrack({
    required this.title,
    required this.channel,
    this.thumbnailUrl,
    this.videoId = '',
    this.isVideo = false,
    this.explicit = false,
    this.artistBrowseId,
    this.albumBrowseId,
    this.albumTitle,
    this.artists = const <ArtistRef>[],
  });

  factory PlayerTrack.fromJson(Map<String, dynamic> json) => PlayerTrack(
    title: json['title'] as String? ?? '',
    channel: json['channel'] as String? ?? '',
    thumbnailUrl: json['thumbnailUrl'] as String?,
    videoId: json['videoId'] as String? ?? '',
    isVideo: json['isVideo'] as bool? ?? false,
    explicit: json['explicit'] as bool? ?? false,
    artistBrowseId: json['artistBrowseId'] as String?,
    albumBrowseId: json['albumBrowseId'] as String?,
    albumTitle: json['albumTitle'] as String?,
    artists: artistsFromJson(json['artists']),
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title,
    'channel': channel,
    'thumbnailUrl': thumbnailUrl,
    'videoId': videoId,
    'isVideo': isVideo,
    'explicit': explicit,
    'artistBrowseId': artistBrowseId,
    'albumBrowseId': albumBrowseId,
    'albumTitle': albumTitle,
    'artists': artists.map((a) => a.toJson()).toList(),
  };

  final String title;
  final String channel;
  final String? thumbnailUrl;
  final String videoId;
  final bool isVideo;
  final bool explicit;
  final String? artistBrowseId;
  final String? albumBrowseId;
  final String? albumTitle;
  final List<ArtistRef> artists;

  MediaItem toMediaItem() => MediaItem(
    id: videoId,
    title: title,
    channel: channel,
    thumbnailUrl: thumbnailUrl,
    webpageUrl: looksLikeYoutubeVideoId(videoId)
        ? 'https://music.youtube.com/watch?v=$videoId'
        : null,
    isVideo: isVideo,
    explicit: explicit,
    kind: isVideo ? 'video' : 'song',
    artistBrowseId: artistBrowseId,
    albumBrowseId: albumBrowseId,
    albumTitle: albumTitle,
    artists: artists,
  );
}

/// Metadata de formato de un archivo (para la pastilla de formato).
///
/// El texto sale de `qualityLabel`, la fórmula de Mornye
/// (`player_metadata_controller.dart:703`): FORMATO en mayúsculas +
/// `"N-bit"` si bitDepth > 0 + `"44.1 kHz"` (sampleRate/1000, 0 o 1
/// decimal) + `"160 kbps"` SOLO si bitDepth == 0 y bitrate > 0, unidos
/// con `"  ·  "`. En streams no hay metadata de formato (el resolve
/// solo devuelve la URL): `formatInfo` es null y la pastilla se oculta,
/// igual que en Mornye cuando el texto es null o vacío.
class AudioFormatInfo {
  const AudioFormatInfo({
    this.format,
    this.sampleRateHz,
    this.bitDepth,
    this.bitrateKbps,
  });

  factory AudioFormatInfo.fromJson(Map<String, dynamic> json) =>
      AudioFormatInfo(
        format: json['format'] as String?,
        sampleRateHz: (json['sampleRateHz'] as num?)?.toInt(),
        bitDepth: (json['bitDepth'] as num?)?.toInt(),
        bitrateKbps: (json['bitrateKbps'] as num?)?.toInt(),
      );

  /// ¿Sin pérdida de verdad? Solo FLAC/WAV/ALAC (y AIFF/APE/WV/PCM)
  /// verificados por formato o códec. OPUS/MP3/M4A/AAC/OGG y demás
  /// con pérdida NUNCA son sin pérdida, aunque el reproductor
  /// reporte bitDepth (ExoPlayer lo da también en OPUS: por eso
  /// salía "OPUS · Sin pérdida", 2026-12-15). El contenedor M4A
  /// solo es sin pérdida si el códec es ALAC; sin códec conocido,
  /// el bitDepth distingue ALAC de AAC.
  static bool isLosslessFormat(String? format, String? codec, int? bitDepth) {
    String norm(String? value) =>
        (value ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    const lossless = {
      'flac',
      'alac',
      'wav',
      'wave',
      'aiff',
      'ape',
      'wv',
      'pcm',
    };
    const lossy = {
      'opus',
      'mp3',
      'aac',
      'ogg',
      'oga',
      'vorbis',
      'wma',
      'webm',
      'm4a',
      'mp4',
      'amr',
      'ac3',
      'eac3',
      'dts',
    };
    final f = norm(format);
    final c = norm(codec);
    if (lossless.contains(c)) return true;
    if (lossy.contains(c)) return false;
    if (lossless.contains(f)) return true;
    // M4A/MP4 sin códec: ALAC trae bitDepth, AAC no.
    if (f == 'm4a' || f == 'mp4') return (bitDepth ?? 0) > 0;
    if (lossy.contains(f)) return false;
    return false;
  }

  bool get lossless => isLosslessFormat(format, null, bitDepth);

  String get qualityLabel {
    final parts = <String>[];
    if (format != null && format!.isNotEmpty) {
      parts.add(format!.toUpperCase());
    }
    // Bits solo en sin pérdida; en con pérdida van los kbps.
    if (lossless && (bitDepth ?? 0) > 0) parts.add('$bitDepth-bit');
    if ((sampleRateHz ?? 0) > 0) parts.add(_khz(sampleRateHz!));
    if (!lossless && (bitrateKbps ?? 0) > 0) {
      parts.add('$bitrateKbps kbps');
    }
    return parts.join('  ·  ');
  }

  // kHz con 0 decimales si es entero (48 kHz), 1 si no (44.1 kHz).
  static String _khz(int hz) {
    final value = hz / 1000;
    return value == value.truncateToDouble()
        ? '${value.toInt()} kHz'
        : '${value.toStringAsFixed(1)} kHz';
  }

  final String? format;
  final int? sampleRateHz;
  final int? bitDepth;
  final int? bitrateKbps;
}

/// Estado del reproductor (espejo de `PlayerState` en Kotlin).
class PlayerState {
  const PlayerState({
    this.title,
    this.channel,
    this.thumbnailUrl,
    this.videoId = '',
    this.isVideo = false,
    this.explicit = false,
    this.artistBrowseId,
    this.albumBrowseId,
    this.albumTitle,
    this.durationMs = 0,
    this.positionMs = 0,
    this.isPlaying = false,
    this.isBuffering = false,
    this.isLoadingStream = false,
    this.isMixing = false,
    this.mixingNextTitle,
    this.mixingNextThumbnailUrl,
    this.mixingNextVideoId,
    this.mixProgress = 0,
    this.isSeeking = false,
    this.repeatMode = 0,
    this.shuffle = false,
    this.playbackSpeed = 1.0,
    this.volume = 1.0,
    this.isLiked = false,
    this.currentIndex = -1,
    this.queue = const <PlayerTrack>[],
    this.formatInfo,
    this.errorMessage,
    this.radioActive = false,
    this.radioTitle,
    this.radioLoading = false,
    this.radioError,
    this.artists = const <ArtistRef>[],
  });

  factory PlayerState.fromJson(Map<String, dynamic> json) {
    final rawQueue = json['queue'] as List<dynamic>? ?? <dynamic>[];
    final rawFormat = json['formatInfo'] as Map<String, dynamic>?;
    return PlayerState(
      title: json['title'] as String?,
      channel: json['channel'] as String?,
      thumbnailUrl: json['thumbnailUrl'] as String?,
      videoId: json['videoId'] as String? ?? '',
      isVideo: json['isVideo'] as bool? ?? false,
      explicit: json['explicit'] as bool? ?? false,
      artistBrowseId: json['artistBrowseId'] as String?,
      albumBrowseId: json['albumBrowseId'] as String?,
      albumTitle: json['albumTitle'] as String?,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      isPlaying: json['isPlaying'] as bool? ?? false,
      isBuffering: json['isBuffering'] as bool? ?? false,
      isLoadingStream: json['isLoadingStream'] as bool? ?? false,
      isMixing: json['isMixing'] as bool? ?? false,
      mixingNextTitle: json['mixingNextTitle'] as String?,
      mixingNextThumbnailUrl: json['mixingNextThumbnailUrl'] as String?,
      mixingNextVideoId: json['mixingNextVideoId'] as String?,
      mixProgress: (json['mixProgress'] as num?)?.toDouble() ?? 0,
      isSeeking: json['isSeeking'] as bool? ?? false,
      repeatMode: (json['repeatMode'] as num?)?.toInt() ?? 0,
      shuffle: json['shuffle'] as bool? ?? false,
      playbackSpeed: (json['playbackSpeed'] as num?)?.toDouble() ?? 1.0,
      volume: (json['volume'] as num?)?.toDouble() ?? 1.0,
      isLiked: json['isLiked'] as bool? ?? false,
      currentIndex: (json['currentIndex'] as num?)?.toInt() ?? -1,
      queue: rawQueue
          .map((e) => PlayerTrack.fromJson(e as Map<String, dynamic>))
          .toList(),
      formatInfo: rawFormat != null
          ? AudioFormatInfo.fromJson(rawFormat)
          : null,
      errorMessage: json['errorMessage'] as String?,
      radioActive: json['radioActive'] as bool? ?? false,
      radioTitle: json['radioTitle'] as String?,
      radioLoading: json['radioLoading'] as bool? ?? false,
      radioError: json['radioError'] as String?,
      artists: artistsFromJson(json['artists']),
    );
  }

  PlayerState copyWith({
    String? title,
    String? channel,
    String? thumbnailUrl,
    String? videoId,
    bool? isVideo,
    bool? explicit,
    String? artistBrowseId,
    String? albumBrowseId,
    String? albumTitle,
    int? durationMs,
    int? positionMs,
    bool? isPlaying,
    bool? isBuffering,
    bool? isLoadingStream,
    bool? isMixing,
    String? mixingNextTitle,
    String? mixingNextThumbnailUrl,
    String? mixingNextVideoId,
    double? mixProgress,
    bool? isSeeking,
    int? repeatMode,
    bool? shuffle,
    double? playbackSpeed,
    double? volume,
    bool? isLiked,
    int? currentIndex,
    List<PlayerTrack>? queue,
    AudioFormatInfo? formatInfo,
    String? errorMessage,
    bool? radioActive,
    String? radioTitle,
    bool? radioLoading,
    String? radioError,
    List<ArtistRef>? artists,
  }) => PlayerState(
    title: title ?? this.title,
    channel: channel ?? this.channel,
    thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
    videoId: videoId ?? this.videoId,
    isVideo: isVideo ?? this.isVideo,
    explicit: explicit ?? this.explicit,
    artistBrowseId: artistBrowseId ?? this.artistBrowseId,
    albumBrowseId: albumBrowseId ?? this.albumBrowseId,
    albumTitle: albumTitle ?? this.albumTitle,
    durationMs: durationMs ?? this.durationMs,
    positionMs: positionMs ?? this.positionMs,
    isPlaying: isPlaying ?? this.isPlaying,
    isBuffering: isBuffering ?? this.isBuffering,
    isLoadingStream: isLoadingStream ?? this.isLoadingStream,
    isMixing: isMixing ?? this.isMixing,
    mixingNextTitle: mixingNextTitle ?? this.mixingNextTitle,
    mixingNextThumbnailUrl:
        mixingNextThumbnailUrl ?? this.mixingNextThumbnailUrl,
    mixingNextVideoId: mixingNextVideoId ?? this.mixingNextVideoId,
    mixProgress: mixProgress ?? this.mixProgress,
    isSeeking: isSeeking ?? this.isSeeking,
    repeatMode: repeatMode ?? this.repeatMode,
    shuffle: shuffle ?? this.shuffle,
    playbackSpeed: playbackSpeed ?? this.playbackSpeed,
    volume: volume ?? this.volume,
    isLiked: isLiked ?? this.isLiked,
    currentIndex: currentIndex ?? this.currentIndex,
    queue: queue ?? this.queue,
    formatInfo: formatInfo ?? this.formatInfo,
    errorMessage: errorMessage ?? this.errorMessage,
    radioActive: radioActive ?? this.radioActive,
    radioTitle: radioTitle ?? this.radioTitle,
    radioLoading: radioLoading ?? this.radioLoading,
    radioError: radioError ?? this.radioError,
    artists: artists ?? this.artists,
  );

  /// No hay pista cargada: la pastilla no se muestra.
  bool get hasTrack => title != null && title!.isNotEmpty;

  /// Rola actual de la cola (la que suena o sonará).
  PlayerTrack? get currentTrack =>
      currentIndex >= 0 && currentIndex < queue.length
      ? queue[currentIndex]
      : null;

  final String? title;
  final String? channel;
  final String? thumbnailUrl;
  final String videoId;
  final bool isVideo;
  final bool explicit;
  final String? artistBrowseId;
  final String? albumBrowseId;
  final String? albumTitle;
  final List<ArtistRef> artists;
  final int durationMs;
  final int positionMs;
  final bool isPlaying;
  final bool isBuffering;
  final bool isLoadingStream;
  final bool isMixing;
  final String? mixingNextTitle;

  /// Portada de la rola entrante y avance 0..1 del fundido de
  /// audio: la UI desvanece la portada anterior y aparece la
  /// siguiente justo durante la transición AutoMix.
  final String? mixingNextThumbnailUrl;
  final String? mixingNextVideoId;
  final double mixProgress;
  final bool isSeeking;
  final int repeatMode;
  final bool shuffle;
  final double playbackSpeed;
  final double volume;
  final bool isLiked;
  final int currentIndex;
  final List<PlayerTrack> queue;
  final AudioFormatInfo? formatInfo;

  /// Motivo real del último fallo de reproducción, si lo hubo. La UI
  /// lo muestra: un fallo nunca se traga en silencio. Android lo
  /// puede mandar por el canal; Windows lo pone al fallar la carga.
  final String? errorMessage;

  /// 1.0.9+98 radio infinita: activa, semilla visible, cargando
  /// más rolas y error real de la fuente (con reintento en la UI).
  final bool radioActive;
  final String? radioTitle;
  final bool radioLoading;
  final String? radioError;
}

/// Una palabra de la letra con sus tiempos (espejo de `LyricWord`).
class LyricWord {
  const LyricWord({
    required this.text,
    required this.startMs,
    required this.endMs,
    this.syllables = const <LyricWord>[],
  });

  factory LyricWord.fromJson(Map<String, dynamic> json) {
    final rawSyllables = json['syllables'] as List<dynamic>? ?? <dynamic>[];
    return LyricWord(
      text: json['text'] as String? ?? '',
      startMs: (json['startMs'] as num?)?.toInt() ?? 0,
      endMs: (json['endMs'] as num?)?.toInt() ?? 0,
      syllables: rawSyllables
          .map((e) => LyricWord.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  final String text;
  final int startMs;
  final int endMs;

  /// Sílabas con SU timing del proveedor (TTML de Apple). Vacío = el
  /// proveedor no da timing por sílaba: el barrido es por palabra.
  final List<LyricWord> syllables;
}

/// Una línea de la letra con sus tiempos y palabras (espejo de `LyricLine`).
class LyricLine {
  const LyricLine({
    required this.text,
    required this.startMs,
    this.endMs,
    this.words = const <LyricWord>[],
    // Fase 3.11: cantante por línea (TTML `ttm:agent`, p. ej.
    // "v1"/"v2" — un identificador, NO un nombre: el proveedor no
    // trae el nombre del cantante) y voces traseras (`ttm:role="x-bg"`
    // del TTML o el texto entre paréntesis de la línea). Null en
    // LRC/YTM, que no traen cantante por línea: ahí el lado se
    // decide por el solape (segunda voz simultánea al lado opuesto).
    this.singer,
    this.background,
    this.backgroundWords = const <LyricWord>[],
  });

  factory LyricLine.fromJson(Map<String, dynamic> json) {
    final rawWords = json['words'] as List<dynamic>? ?? <dynamic>[];
    final singer = (json['singer'] as String?)?.trim();
    final background = (json['background'] as String?)?.trim();
    final rawBgWords = json['backgroundWords'] as List<dynamic>? ?? <dynamic>[];
    return LyricLine(
      text: json['text'] as String? ?? '',
      startMs: (json['startMs'] as num?)?.toInt() ?? 0,
      endMs: (json['endMs'] as num?)?.toInt(),
      words: rawWords
          .map((e) => LyricWord.fromJson(e as Map<String, dynamic>))
          .toList(),
      singer: singer != null && singer.isEmpty ? null : singer,
      background: background != null && background.isEmpty ? null : background,
      backgroundWords: rawBgWords
          .map((e) => LyricWord.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  final String text;
  final int startMs;
  final int? endMs;
  final List<LyricWord> words;
  final String? singer;
  final String? background;

  /// Tiempos de las voces traseras: solo salen cuando el
  /// proveedor indica esa parte, con su propio barrido.
  final List<LyricWord> backgroundWords;
}

/// Resultado del fetch de letra (espejo de `LyricsResult`).
class LyricsResult {
  const LyricsResult({required this.lines, required this.source});

  factory LyricsResult.fromJson(Map<String, dynamic> json) {
    final rawLines = json['lines'] as List<dynamic>? ?? <dynamic>[];
    return LyricsResult(
      lines: rawLines
          .map((e) => LyricLine.fromJson(e as Map<String, dynamic>))
          .toList(),
      source: json['source'] as String? ?? '',
    );
  }

  final List<LyricLine> lines;
  final String source;
}

/// Una descarga (espejo de `DownloadEntity` de Room en Kotlin).
class DownloadEntity {
  const DownloadEntity({
    required this.id,
    required this.title,
    required this.channel,
    this.thumbnailUrl,
    required this.status,
    this.progress = 0,
    this.fileUri,
    this.filePath,
    this.errorMessage,
    this.videoId = '',
    this.explicit = false,
    this.artistBrowseId,
    this.albumBrowseId,
    this.albumTitle,
    this.durationMs,
    this.format,
    this.bitrateKbps,
    this.createdAtMs,
  });

  factory DownloadEntity.fromJson(Map<String, dynamic> json) => DownloadEntity(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    channel: json['channel'] as String? ?? '',
    thumbnailUrl: json['thumbnailUrl'] as String?,
    status: json['status'] as String? ?? 'QUEUED',
    progress: (json['progress'] as num?)?.toInt() ?? 0,
    fileUri: json['fileUri'] as String?,
    filePath: json['filePath'] as String?,
    errorMessage: json['errorMessage'] as String?,
    videoId: json['videoId'] as String? ?? '',
    explicit: json['explicit'] as bool? ?? false,
    artistBrowseId: json['artistBrowseId'] as String?,
    albumBrowseId: json['albumBrowseId'] as String?,
    albumTitle: json['albumTitle'] as String?,
    durationMs: (json['durationMs'] as num?)?.toInt(),
    format: json['format'] as String?,
    bitrateKbps: (json['bitrateKbps'] as num?)?.toInt(),
    createdAtMs:
        (json['createdAtMs'] as num?)?.toInt() ??
        (json['downloadedAtMs'] as num?)?.toInt() ??
        (json['dateAddedMs'] as num?)?.toInt(),
  );

  final String id;
  final String title;
  final String channel;
  final String? thumbnailUrl;
  final String status;
  final int progress;

  /// Content URI del archivo (la vía fiable para abrirlo; el
  /// reproductor la prefiere a la ruta).
  final String? fileUri;
  final String? filePath;
  final String? errorMessage;
  final String videoId;
  final bool explicit;
  final String? artistBrowseId;
  final String? albumBrowseId;
  final String? albumTitle;

  /// Datos reales del archivo SOLO si el host los manda; hoy no los
  /// mapea, así que vienen null y el detalle de Biblioteca los pide
  /// a `getLocalAudioInfo` o los omite. Nunca se inventan.
  final int? durationMs;
  final String? format;
  final int? bitrateKbps;
  final int? createdAtMs;

  /// La misma rola como MediaItem para el menú de tres puntos: si se
  /// conoce su id de YouTube, compartir/copiar/ir al álbum o artista
  /// funcionan igual que en una rola de streaming.
  MediaItem toMediaItem() => MediaItem(
    id: videoId.isNotEmpty ? videoId : 'local:$id',
    title: title,
    channel: channel,
    thumbnailUrl: thumbnailUrl,
    webpageUrl: videoId.isNotEmpty
        ? 'https://music.youtube.com/watch?v=$videoId'
        : (fileUri ?? filePath),
    explicit: explicit,
    kind: 'song',
    artistBrowseId: artistBrowseId,
    albumBrowseId: albumBrowseId,
    albumTitle: albumTitle,
    isLocal: true,
  );
}

/// Una ruta de salida de audio (MediaRouter real: teléfono,
/// Bluetooth, Cast). El nombre es el del sistema: nunca se inventa.
/// (Espejo de `AudioRoute` de Kotlin.)
class AudioRoute {
  const AudioRoute({
    required this.id,
    required this.name,
    required this.kind,
    this.isSelected = false,
    this.isCast = false,
  });

  factory AudioRoute.fromJson(Map<String, dynamic> json) => AudioRoute(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    kind: json['kind'] as String? ?? 'PHONE',
    isSelected: json['isSelected'] as bool? ?? false,
    isCast: json['isCast'] as bool? ?? false,
  );

  final String id;
  final String name;
  final String kind;
  final bool isSelected;
  final bool isCast;

  bool get isPhone => kind == 'PHONE';
  bool get isBluetooth => kind == 'BLUETOOTH';
}

/// Rutas de salida + la actual (espejo de `audioRoutesMap` en Kotlin).
class AudioRoutes {
  const AudioRoutes({required this.current, required this.routes});

  factory AudioRoutes.fromJson(Map<String, dynamic> json) {
    final rawRoutes = json['routes'] as List<dynamic>? ?? <dynamic>[];
    return AudioRoutes(
      current: AudioRoute.fromJson(
        (json['current'] as Map<String, dynamic>?) ?? <String, dynamic>{},
      ),
      routes: rawRoutes
          .map((e) => AudioRoute.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  final AudioRoute current;
  final List<AudioRoute> routes;

  List<AudioRoute> get deviceRoutes => routes.where((r) => !r.isCast).toList();
  List<AudioRoute> get castRoutes => routes.where((r) => r.isCast).toList();
}
