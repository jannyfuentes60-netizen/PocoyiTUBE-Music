/// Cliente InnerTube (youtubei) en Dart puro para PocoyiTUBE Music
/// Windows: el mismo trabajo que en Android hace el host Kotlin
/// (`data/ytdlp/YoutubeDlRepository.kt` + `MainActivity.getHomeSections`),
/// sin MethodChannel, sin Python y sin yt-dlp.
///
/// Alcance (espejo 1:1 de los métodos de `HostChannel` que tocan
/// youtubei): [InnerTubeClient.getHomeSections],
/// [InnerTubeClient.searchYtmusicCategorized],
/// [InnerTubeClient.getCollection], [InnerTubeClient.getArtistPage],
/// [InnerTubeClient.resolveArtist], [InnerTubeClient.fetchAutoplay] y
/// [InnerTubeClient.resolveStreamUrl]. Los valores (clientes, params
/// de búsqueda por categoría, browseIds, headers, escalera de itags)
/// son los EXACTOS del Kotlin, verificados ahí contra el servidor
/// real; no se inventa ninguno nuevo.
///
/// Lo que NO trae (queda fuera a propósito, ver el reporte):
/// - InnerTubeX (el peldaño 1 del resolve en Android: descifra el
///   player y saca PO tokens). Aquí el resolve es VISIONOS ∥
///   ANDROID_VR, los dos clientes HTTP planos que devuelven URL
///   directa sin cipher. Si ambos fallan no hay plan B yt-dlp.
/// - La composición del inicio de `host/HomeComposer.kt` (Top Picks,
///   Recently Played, Quick play…): necesita historial, descargas y
///   layout locales. [InnerTubeClient.getHomeSections] devuelve las
///   secciones crudas de FEmusic_home + FEmusic_charts, como el
///   fallback crudo del host cuando la composición falla.
/// - Letras, descargas, reproductor y biblioteca: otros frentes.
///
/// El parseo vive en [InnerTubeParser] como funciones puras sobre el
/// JSON ya decodificado, para poder probarlo con fixtures sin red.
/// Todo el parseo es defensivo: un renderer desconocido o un campo
/// con otro tipo se salta, nunca truena la página entera.
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/media.dart';

/// Fallo del cliente InnerTube con motivo real (HTTP, sin browseId,
/// rola no reproducible…). El host Android lo convertía en
/// `result.error` / lista vacía según el método; aquí se lanza para
/// que la UI de Windows no convierta un fallo en "sin resultados" en
/// silencio (la lección de la 5.3 en Inicio).
class InnerTubeException implements Exception {
  const InnerTubeException(this.message);

  final String message;

  @override
  String toString() => 'InnerTubeException: $message';
}

/// JSON de youtubei ya decodificado.
typedef JsonMap = Map<String, dynamic>;

// ---------------------------------------------------------------------------
// Constantes exactas del Kotlin (YoutubeDlRepository.kt)
// ---------------------------------------------------------------------------

/// La key pública del cliente web de YouTube / YouTube Music. Es la
/// misma en browse, search, next y player en el Kotlin.
const String _youtubeiKey = 'AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8';

/// Cliente WEB_REMIX: home, búsqueda, colección, artista y autoplay.
const String _webRemixClientName = 'WEB_REMIX';
const String _webRemixClientVersion = '1.20240122.01.00';
const String _webRemixUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0 Safari/537.36';

/// Filtros de búsqueda por categoría de YouTube Music (verificados en
/// vivo el 2026-12-11 en el Kotlin; el anterior "de artistas" era en
/// realidad el de canciones).
const String ytmusicSongsSearchParams = 'EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D';
const String ytmusicVideosSearchParams = 'EgWKAQIQAWoKEAkQChAFEAMQBA%3D%3D';
const String ytmusicAlbumsSearchParams = 'EgWKAQIYAWoKEAkQChAFEAMQBA%3D%3D';
const String ytmusicPlaylistsSearchParams = 'EgWKAQIoAWoKEAkQChAFEAMQBA%3D%3D';
const String ytmusicArtistSearchParams = 'EgWKAQIgAWoKEAkQChAFEAMQBA%3D%3D';

/// Headers del cliente VISIONOS (el que crea las URLs de stream):
/// googlevideo mete el cliente en la URL y compara los headers de
/// quien descarga con los de quien creó la URL; si no coinciden,
/// estrangula la descarga o la rechaza con 403.
const String visionOsUserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
    '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';
const String visionOsOrigin = 'https://www.youtube.com';
const String visionOsReferer = 'https://www.youtube.com/';

/// ANDROID_VR: segundo cliente de la rotación de resolve.
const String androidVrUserAgent =
    'com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; '
    'eureka-user Build/SQ3A.220605.009.A1) gzip';

const String _androidUserAgent =
    'com.google.android.youtube/21.26.364 (Linux; U; Android 15; en_US; '
    'Pixel 9 Pro; Build/AP4A.250205.002; Cronet/132.0.6834.79) gzip';
const String _iosUserAgent =
    'com.google.ios.youtube/21.26.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)';
const String _tvUserAgent =
    'Mozilla/5.0(SMART-TV; Linux; Tizen 4.0.0.2) AppleWebkit/605.1.15 '
    '(KHTML, like Gecko) SamsungBrowser/9.2 TV Safari/605.1.15';
const String _webUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36';

/// Los headers con los que hay que pedir los bytes de una URL de
/// stream: los del cliente que LA CREÓ (viene en el parámetro `c=` de
/// la URL de googlevideo), no siempre los de VISIONOS. Espejo de
/// `streamClientHeaders` en el Kotlin. El reproductor de Windows debe
/// usarlos al abrir la URL que devuelva el resolve.
Map<String, String> streamClientHeaders(String url) {
  final client = RegExp(r'[?&]c=([^&]+)')
      .firstMatch(url)
      ?.group(1)
      ?.toUpperCase();
  if (client == null) return _visionOsHeaders();
  if (client.startsWith('VISIONOS')) return _visionOsHeaders();
  if (client == 'ANDROID_VR') {
    return <String, String>{
      'User-Agent': androidVrUserAgent,
      'X-YouTube-Client-Name': '28',
      'X-YouTube-Client-Version': '1.65.10',
    };
  }
  if (client.startsWith('ANDROID')) {
    return <String, String>{'User-Agent': _androidUserAgent};
  }
  if (client.startsWith('IOS')) {
    return <String, String>{'User-Agent': _iosUserAgent};
  }
  if (client.startsWith('TVHTML5')) {
    return <String, String>{
      'User-Agent': _tvUserAgent,
      'Origin': visionOsOrigin,
      'Referer': visionOsReferer,
    };
  }
  if (client.startsWith('WEB') || client == 'MWEB') {
    return <String, String>{
      'User-Agent': _webUserAgent,
      'Origin': visionOsOrigin,
      'Referer': visionOsReferer,
    };
  }
  return _visionOsHeaders();
}

Map<String, String> _visionOsHeaders() => <String, String>{
  'User-Agent': visionOsUserAgent,
  'Origin': visionOsOrigin,
  'Referer': visionOsReferer,
};

// ---------------------------------------------------------------------------
// Ayudas defensivas de JSON (equivalentes a optJSONObject/optString)
// ---------------------------------------------------------------------------

JsonMap? _asMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

List<dynamic>? _asList(Object? value) => value is List ? value : null;

String _asString(Object? value) => value is String ? value : '';

String? _nonBlank(Object? value) {
  final text = _asString(value);
  return text.trim().isEmpty ? null : text;
}

int _asInt(Object? value) => value is num ? value.toInt() : 0;

/// Baja por una ruta de claves de mapas anidados; null si algún
/// escalón no es mapa o no existe.
Object? _dig(Object? node, List<String> path) {
  var current = node;
  for (final key in path) {
    final map = _asMap(current);
    if (map == null) return null;
    current = map[key];
  }
  return current;
}

JsonMap? _digMap(Object? node, List<String> path) => _asMap(_dig(node, path));

/// Texto de un objeto con `runs` (o `simpleText`): se concatenan tal
/// cual, los separadores ya vienen en los runs.
String _runsText(JsonMap? obj) {
  if (obj == null) return '';
  final runs = _asList(obj['runs']);
  if (runs == null) return _asString(obj['simpleText']);
  final buffer = StringBuffer();
  for (final run in runs) {
    buffer.write(_asString(_asMap(run)?['text']));
  }
  return buffer.toString();
}

/// "3:15" o "1:02:30" a segundos; lo que no se entienda es 0.
int _parseLengthText(String text) {
  final parts = text
      .trim()
      .split(':')
      .map(int.tryParse)
      .whereType<int>()
      .toList();
  var total = 0;
  for (final part in parts) {
    total = total * 60 + part;
  }
  return total;
}

/// Sube la resolución de una miniatura de googleusercontent a 1080
/// con el sufijo =w1080-h1080-l90-rj; las demás se dejan tal cual.
String _upgradeThumbnailUrl(String url) {
  if (url.isEmpty || !url.contains('googleusercontent.com/')) return url;
  final idx = url.indexOf('=w');
  if (idx < 0) return url;
  return '${url.substring(0, idx)}=w1080-h1080-l90-rj';
}

String _largestThumbnail(List<dynamic>? thumbnails, {bool upgrade = true}) {
  if (thumbnails == null) return '';
  var bestUrl = '';
  var bestWidth = -1;
  for (final raw in thumbnails) {
    final thumb = _asMap(raw);
    if (thumb == null) continue;
    final width = _asInt(thumb['width']);
    final url = _asString(thumb['url']);
    if (url.isNotEmpty && width >= bestWidth) {
      bestWidth = width;
      bestUrl = url;
    }
  }
  return upgrade ? _upgradeThumbnailUrl(bestUrl) : bestUrl;
}

/// La E solo si el renderer trae MUSIC_EXPLICIT_BADGE (o su etiqueta
/// de accesibilidad). Nunca se deduce del título.
bool _hasExplicitBadge(Object? node) {
  if (node is Map) {
    final map = _asMap(node)!;
    if (_asString(map['iconType']) == 'MUSIC_EXPLICIT_BADGE') return true;
    final label = _asString(_asMap(map['accessibilityData'])?['label']);
    if (label.toLowerCase().contains('explícito') ||
        label.toLowerCase().contains('explicit')) {
      return true;
    }
    return map.values.any(_hasExplicitBadge);
  }
  if (node is List) return node.any(_hasExplicitBadge);
  return false;
}

/// Un run de subtítulo con su enlace (artista/álbum/video), si trae.
class _YtmRun {
  const _YtmRun({
    required this.text,
    this.browseId,
    this.browseParams,
    this.pageType,
    this.videoId,
  });

  final String text;
  final String? browseId;
  final String? browseParams;
  final String? pageType;
  final String? videoId;
}

_YtmRun _browseEndpointInfo(JsonMap? endpoint, {String text = ''}) {
  final browse = _asMap(endpoint?['browseEndpoint']);
  final pageType = _nonBlank(
    _asMap(
      _asMap(
        browse?['browseEndpointContextSupportedConfigs'],
      )?['browseEndpointContextMusicConfig'],
    )?['pageType'],
  );
  return _YtmRun(
    text: text,
    browseId: _nonBlank(browse?['browseId']),
    browseParams: _nonBlank(browse?['params']),
    pageType: pageType,
    videoId: _nonBlank(_asMap(endpoint?['watchEndpoint'])?['videoId']),
  );
}

List<_YtmRun> _ytmRuns(JsonMap? obj) {
  final runs = _asList(obj?['runs']);
  if (runs == null) return const <_YtmRun>[];
  return <_YtmRun>[
    for (final raw in runs)
      if (_asMap(raw) != null)
        _browseEndpointInfo(
          _asMap(_asMap(raw)!['navigationEndpoint']),
          text: _asString(_asMap(raw)!['text']),
        ),
  ];
}

/// Parseo puro de las respuestas de youtubei (sin red): espejo de las
/// funciones `parseYtmusic*` / `buildYtmusicItem` / `collection*` /
/// `parseArtistSections` / `parsePlaylistPanelItems` del Kotlin.
/// Público para los tests con fixtures; el cliente lo usa por dentro.
abstract final class InnerTubeParser {
  /// Un ítem de YouTube Music: canción/video (watchEndpoint) o
  /// álbum/playlist/artista/perfil (browseEndpoint), con la E solo
  /// si el renderer la trae, tipo real por pageType y enlaces de
  /// artista/álbum sacados de los runs del subtítulo.
  /// [wrapper] es el objeto que envuelve al renderer
  /// (`musicTwoRowItemRenderer` en tarjetas,
  /// `musicResponsiveListItemRenderer` en listas).
  static MediaItem? parseYtmusicItem(JsonMap wrapper, {String? forcedKind}) {
    final twoRow = _asMap(wrapper['musicTwoRowItemRenderer']);
    if (twoRow != null) {
      final nav = _browseEndpointInfo(_asMap(twoRow['navigationEndpoint']));
      return _buildYtmusicItem(
        title: _runsText(_asMap(twoRow['title'])),
        subtitleRuns: _ytmRuns(_asMap(twoRow['subtitle'])),
        videoId: nav.videoId,
        browseId: nav.browseId,
        browseParams: nav.browseParams,
        pageType: nav.pageType,
        thumbnailUrl: _thumbnailsOf(twoRow, 'thumbnailRenderer'),
        explicit: _hasExplicitBadge(twoRow),
        durationSeconds: 0,
        forcedKind: forcedKind,
      );
    }
    final listItem = _asMap(wrapper['musicResponsiveListItemRenderer']);
    if (listItem != null) {
      final columns = _asList(listItem['flexColumns']);
      JsonMap? column(int index) => columns != null && index < columns.length
          ? _asMap(
              _asMap(
                columns[index],
              )?['musicResponsiveListItemFlexColumnRenderer'],
            )
          : null;
      final col0 = column(0);
      final col1 = column(1);
      final titleRuns = _ytmRuns(_asMap(col0?['text']));
      final nav = _browseEndpointInfo(_asMap(listItem['navigationEndpoint']));
      var videoId =
          nav.videoId ??
          titleRuns.where((run) => run.videoId != null).firstOrNull?.videoId;
      videoId ??= _nonBlank(
        _dig(listItem, <String>[
          'overlay',
          'musicItemThumbnailOverlayRenderer',
          'content',
          'musicPlayButtonRenderer',
          'playNavigationEndpoint',
          'watchEndpoint',
          'videoId',
        ]),
      );
      final titleBrowseRun = titleRuns
          .where((run) => run.browseId != null)
          .firstOrNull;
      // Duración en columna fija (álbum/playlist) si viene.
      var duration = 0;
      final fixed = _asList(listItem['fixedColumns']);
      if (fixed != null) {
        for (final raw in fixed) {
          final text = _runsText(
            _digMap(raw, <String>[
              'musicResponsiveListItemFixedColumnRenderer',
              'text',
            ]),
          );
          final parsed = _parseLengthText(text);
          if (parsed > 0 && text.contains(':')) {
            duration = parsed;
            break;
          }
        }
      }
      return _buildYtmusicItem(
        title: _runsText(_asMap(col0?['text'])),
        subtitleRuns: _ytmRuns(_asMap(col1?['text'])),
        videoId: videoId,
        browseId: nav.browseId ?? titleBrowseRun?.browseId,
        browseParams: nav.browseParams ?? titleBrowseRun?.browseParams,
        pageType: nav.pageType ?? titleBrowseRun?.pageType,
        thumbnailUrl: _thumbnailsOf(listItem, 'thumbnail'),
        explicit: _hasExplicitBadge(listItem),
        durationSeconds: duration,
        forcedKind: forcedKind,
      );
    }
    return null;
  }

  static String _thumbnailsOf(JsonMap renderer, String key) {
    final thumbnails = _asList(
      _asMap(
        _asMap(_asMap(renderer[key])?['musicThumbnailRenderer'])?['thumbnail'],
      )?['thumbnails'],
    );
    return _largestThumbnail(thumbnails);
  }

  static MediaItem? _buildYtmusicItem({
    required String title,
    required List<_YtmRun> subtitleRuns,
    required String? videoId,
    required String? browseId,
    required String? browseParams,
    required String? pageType,
    required String thumbnailUrl,
    required bool explicit,
    required int durationSeconds,
    required String? forcedKind,
  }) {
    if (title.trim().isEmpty && videoId == null && browseId == null) {
      return null;
    }
    final subtitle = subtitleRuns.map((run) => run.text).join().trim();
    final parts = subtitle
        .split(' • ')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    final firstPart = parts.firstOrNull ?? '';
    final year = int.tryParse(
      RegExp(r'\b(19|20)\d{2}\b').firstMatch(subtitle)?.group(0) ?? '',
    );
    var duration = durationSeconds;
    if (duration <= 0) {
      final durationPart = parts
          .where((part) => RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$').hasMatch(part))
          .lastOrNull;
      if (durationPart != null) duration = _parseLengthText(durationPart);
    }

    final String kind;
    if (videoId != null) {
      kind = (forcedKind == 'video' || firstPart == 'Video') ? 'video' : 'song';
    } else if (pageType == 'MUSIC_PAGE_TYPE_ARTIST') {
      kind = 'artist';
    } else if (pageType == 'MUSIC_PAGE_TYPE_USER_CHANNEL') {
      kind = 'profile';
    } else if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
        (browseId?.startsWith('MPRE') ?? false)) {
      kind = switch (firstPart) {
        'Single' || 'Sencillo' => 'single',
        'EP' => 'ep',
        _ => 'album',
      };
    } else if (pageType == 'MUSIC_PAGE_TYPE_PLAYLIST' ||
        (browseId?.startsWith('VL') ?? false) ||
        (browseId?.startsWith('PL') ?? false)) {
      kind = 'playlist';
    } else if (firstPart == 'Artista') {
      kind = 'artist';
    } else if (firstPart == 'Álbum') {
      kind = 'album';
    } else if (firstPart == 'Single' || firstPart == 'Sencillo') {
      kind = 'single';
    } else if (firstPart == 'EP') {
      kind = 'ep';
    } else if (firstPart.startsWith('Lista')) {
      kind = 'playlist';
    } else if (browseId?.startsWith('UC') ?? false) {
      kind = 'profile';
    } else {
      kind = forcedKind ?? 'playlist';
    }

    // 1.0.9+100: todos los artistas estructurados.
    final artistRuns = subtitleRuns
        .where(
          (run) =>
              run.pageType == 'MUSIC_PAGE_TYPE_ARTIST' &&
              run.browseId != null &&
              run.text.trim().isNotEmpty,
        )
        .toList();
    final artistRun = artistRuns.firstOrNull;
    final artists = artistRuns
        .map((run) => ArtistRef(name: run.text.trim(), browseId: run.browseId))
        .toList();
    final albumRun = subtitleRuns
        .where(
          (run) =>
              run.pageType == 'MUSIC_PAGE_TYPE_ALBUM' && run.browseId != null,
        )
        .firstOrNull;
    const typeWords = <String>{
      'Canción',
      'Song',
      'Video',
      'Álbum',
      'Album',
      'Single',
      'Sencillo',
      'EP',
      'Lista de reproducción',
      'Lista',
      'Playlist',
      'Artista',
      'Artist',
      'Perfil',
      'Profile',
    };
    final meaningfulParts = parts.where((part) {
      final lower = part.toLowerCase();
      return !typeWords.contains(part) &&
          !RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$').hasMatch(part) &&
          !RegExp(r'^(19|20)\d{2}$').hasMatch(part) &&
          !lower.contains('oyentes mensuales') &&
          !lower.contains('usuarios mensuales') &&
          !lower.contains('monthly listeners') &&
          !lower.contains('visualizaciones') &&
          !lower.contains('views');
    }).toList();
    final String channel;
    if (artists.isNotEmpty) {
      channel = artists.map((a) => a.name).join(', ');
    } else if (kind == 'artist' || kind == 'profile') {
      final rest = parts.skip(1).join(' • ');
      channel = rest.isEmpty ? subtitle : rest;
    } else {
      channel = meaningfulParts.firstOrNull ?? '';
    }
    final String? albumTitle;
    if (albumRun != null) {
      albumTitle = albumRun.text.trim();
    } else if ((kind == 'song' || kind == 'video') &&
        meaningfulParts.length >= 2) {
      albumTitle = meaningfulParts[1];
    } else {
      albumTitle = null;
    }

    if (videoId != null) {
      return MediaItem(
        id: videoId,
        title: title,
        channel: channel,
        thumbnailUrl: thumbnailUrl,
        webpageUrl: 'https://music.youtube.com/watch?v=$videoId',
        durationMs: duration * 1000,
        isVideo: kind == 'video',
        explicit: explicit,
        kind: kind,
        pageType: pageType,
        artistBrowseId: artistRun?.browseId,
        albumBrowseId: albumRun?.browseId,
        albumTitle: albumTitle,
        year: year,
        subtitle: subtitle.isEmpty ? null : subtitle,
        artists: artists,
      );
    }
    if (browseId != null) {
      final isAlbumKind = kind == 'album' || kind == 'single' || kind == 'ep';
      return MediaItem(
        id: browseId,
        title: title,
        channel: channel,
        thumbnailUrl: thumbnailUrl,
        webpageUrl: kind == 'playlist'
            ? 'https://music.youtube.com/playlist?list='
                  '${browseId.replaceFirst('VL', '')}'
            : 'https://music.youtube.com/browse/$browseId',
        browseId: browseId,
        browseParams: browseParams,
        durationMs: duration * 1000,
        explicit: explicit,
        kind: kind,
        pageType: pageType,
        artistBrowseId: artistRun?.browseId,
        albumBrowseId: isAlbumKind ? browseId : albumRun?.browseId,
        albumTitle: isAlbumKind ? title : albumTitle,
        year: year,
        subtitle: subtitle.isEmpty ? null : subtitle,
        artists: artists,
      );
    }
    return null;
  }

  /// Secciones de una página de browse del inicio (FEmusic_home /
  /// FEmusic_charts): carruseles y estanterías de lista, máx. 20
  /// ítems por sección (la respuesta de charts pesa 3.5 MB).
  /// [source] es el browseId de la página, para que el
  /// pull-to-refresh reemplace solo las de esa página.
  static List<HomeSection> parseHomeSections(
    JsonMap root, {
    required String source,
  }) {
    final out = <HomeSection>[];
    final tabs = _asList(
      _asMap(
        _asMap(root['contents'])?['singleColumnBrowseResultsRenderer'],
      )?['tabs'],
    );
    final contents = tabs == null || tabs.isEmpty
        ? null
        : _asList(
            _dig(tabs.first, <String>[
              'tabRenderer',
              'content',
              'sectionListRenderer',
              'contents',
            ]),
          );
    if (contents == null) return out;
    for (final rawSection in contents) {
      final sectionObj = _asMap(rawSection);
      if (sectionObj == null) continue;
      final isListRenderer = sectionObj['musicShelfRenderer'] is Map;
      final shelf =
          _asMap(sectionObj['musicCarouselShelfRenderer']) ??
          _asMap(sectionObj['musicShelfRenderer']);
      if (shelf == null) continue;
      final title = _shelfTitle(shelf);
      if (title.isEmpty) continue;
      final itemsArray = _asList(shelf['contents']);
      if (itemsArray == null) continue;
      final items = <MediaItem>[];
      for (final rawItem in itemsArray.take(20)) {
        final wrapper = _asMap(rawItem);
        if (wrapper == null) continue;
        final item = parseYtmusicItem(wrapper);
        if (item != null) items.add(item);
      }
      if (items.isEmpty) continue;
      // LISTA si el renderer es de lista, si el título es de los de
      // lista ("Listen again", "Quick picks") o si es la primera
      // estantería y se llama "Recents".
      final isList =
          isListRenderer ||
          title.toLowerCase() == 'listen again' ||
          title.toLowerCase() == 'quick picks' ||
          (out.isEmpty && title.toLowerCase() == 'recents');
      out.add(
        HomeSection(
          title: title,
          items: items,
          source: source,
          isList: isList,
          kind: isList ? 'ytmList' : 'ytmShelf',
        ),
      );
    }
    return out;
  }

  /// Título de una estantería: campo `title` directo o el header del
  /// carrusel/lista.
  static String _shelfTitle(JsonMap shelf) {
    var title = _runsText(_asMap(shelf['title']));
    if (title.trim().isEmpty) {
      final header = _asMap(shelf['header']);
      title = _runsText(
        _asMap(
          _asMap(header?['musicCarouselShelfBasicHeaderRenderer'])?['title'],
        ),
      );
      if (title.trim().isEmpty) {
        title = _runsText(
          _asMap(_asMap(header?['musicShelfHeaderRenderer'])?['title']),
        );
      }
    }
    return title.trim();
  }

  /// Ítems aceptados de UNA página de búsqueda filtrada por
  /// categoría + su token de continuación. La aceptación es la del
  /// Kotlin: canciones/videos sin browseId y de su tipo, álbumes
  /// album/single/ep, playlists playlist, y artistas SOLO con
  /// pageType MUSIC_PAGE_TYPE_ARTIST (un canal/perfil cualquiera
  /// nunca entra como artista).
  static ({List<MediaItem> items, String? continuation}) parseSearchPage(
    JsonMap root, {
    required String forcedKind,
  }) {
    final wrappers = <JsonMap>[];
    _collectSearchWrappers(root, wrappers);
    final items = <MediaItem>[];
    for (final wrapper in wrappers) {
      final item = parseYtmusicItem(wrapper, forcedKind: forcedKind);
      if (item == null) continue;
      final accepted = switch (forcedKind) {
        'song' => item.browseId == null && item.kind == 'song',
        'video' => item.browseId == null && item.kind == 'video',
        'album' =>
          item.kind == 'album' || item.kind == 'single' || item.kind == 'ep',
        'playlist' => item.kind == 'playlist',
        'artist' =>
          item.kind == 'artist' && item.pageType == 'MUSIC_PAGE_TYPE_ARTIST',
        _ => true,
      };
      if (accepted) items.add(item);
    }
    return (items: items, continuation: findContinuationToken(root));
  }

  static void _collectSearchWrappers(Object? node, List<JsonMap> out) {
    if (node is Map) {
      final map = _asMap(node)!;
      if (map['musicResponsiveListItemRenderer'] is Map) {
        out.add(map);
        return;
      }
      for (final value in map.values) {
        _collectSearchWrappers(value, out);
      }
    } else if (node is List) {
      for (final value in node) {
        _collectSearchWrappers(value, out);
      }
    }
  }

  /// Primer token de continuación que aparezca en el JSON
  /// (continuationCommand o nextContinuationData).
  static String? findContinuationToken(Object? node) {
    if (node is Map) {
      final map = _asMap(node)!;
      final token = _nonBlank(_asMap(map['continuationCommand'])?['token']);
      if (token != null) return token;
      final next = _nonBlank(
        _asMap(map['nextContinuationData'])?['continuation'],
      );
      if (next != null) return next;
      for (final value in map.values) {
        final found = findContinuationToken(value);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final value in node) {
        final found = findContinuationToken(value);
        if (found != null) return found;
      }
    }
    return null;
  }

  /// Junta en orden todas las rolas con videoId que haya en
  /// cualquier parte del JSON, sin duplicados (último recurso para
  /// abrir una colección cuando no hay estantería de pistas).
  static List<MediaItem> collectYtmusicSongs(JsonMap root) {
    final out = <MediaItem>[];
    final seen = <String>{};
    void walk(Object? node) {
      if (node is Map) {
        final map = _asMap(node)!;
        final item = parseYtmusicItem(map);
        if (item != null && item.browseId == null && seen.add(item.id)) {
          out.add(item);
        }
        for (final value in map.values) {
          walk(value);
        }
      } else if (node is List) {
        for (final value in node) {
          walk(value);
        }
      }
    }

    walk(root);
    return out;
  }

  // ---- Colección (álbum/single/EP/playlist) y artista ----

  /// Listas de secciones de un browse, en orden: singleColumn
  /// (artista/home), twoColumn (álbum/playlist: las pistas van en
  /// secondaryContents) y la continuación de sectionList.
  static List<List<dynamic>> _browseSectionContents(JsonMap root) {
    final out = <List<dynamic>>[];
    void addSectionList(JsonMap? node) {
      final contents = _asList(
        _dig(node, <String>['sectionListRenderer', 'contents']),
      );
      if (contents != null) out.add(contents);
    }

    void addTabs(List<dynamic>? tabs) {
      if (tabs == null) return;
      for (final tab in tabs) {
        addSectionList(_digMap(tab, <String>['tabRenderer', 'content']));
      }
    }

    final contents = _asMap(root['contents']);
    addTabs(
      _asList(
        _dig(contents, <String>['singleColumnBrowseResultsRenderer', 'tabs']),
      ),
    );
    final twoColumn = _asMap(contents?['twoColumnBrowseResultsRenderer']);
    addSectionList(_asMap(twoColumn?['secondaryContents']));
    addTabs(_asList(twoColumn?['tabs']));
    addSectionList(contents);
    final continuation = _asList(
      _dig(root, <String>[
        'continuationContents',
        'sectionListContinuation',
        'contents',
      ]),
    );
    if (continuation != null) out.add(continuation);
    return out;
  }

  /// Encabezado del browse: en root.header o como primera sección.
  /// El orden de [keys] manda (colección: responsive primero;
  /// artista: inmersivo primero).
  static JsonMap? _browseHeaderRenderer(JsonMap root, List<String> keys) {
    final header = _asMap(root['header']);
    for (final key in keys) {
      final found = _asMap(header?[key]);
      if (found != null) return found;
    }
    for (final contents in _browseSectionContents(root)) {
      for (final raw in contents) {
        final obj = _asMap(raw);
        if (obj == null) continue;
        for (final key in keys) {
          final found = _asMap(obj[key]);
          if (found != null) return found;
        }
      }
    }
    return null;
  }

  /// Portada/foto del encabezado. [upgrade] sube a 1080 (portada
  /// cuadrada de colección); sin upgrade deja el banner del artista
  /// tal cual (el sufijo cuadrado lo recortaría).
  static String _headerThumbnail(JsonMap? header, {required bool upgrade}) {
    if (header == null) return '';
    final thumbnail = _asMap(header['thumbnail']);
    final candidates = <List<dynamic>?>[
      _asList(
        _dig(thumbnail, <String>[
          'musicThumbnailRenderer',
          'thumbnail',
          'thumbnails',
        ]),
      ),
      _asList(
        _dig(thumbnail, <String>[
          'croppedSquareThumbnailRenderer',
          'thumbnail',
          'thumbnails',
        ]),
      ),
      _asList(thumbnail?['thumbnails']),
      _asList(
        _dig(header, <String>[
          'foregroundThumbnail',
          'musicThumbnailRenderer',
          'thumbnail',
          'thumbnails',
        ]),
      ),
    ];
    for (final thumbs in candidates) {
      final url = _largestThumbnail(thumbs, upgrade: upgrade);
      if (url.isNotEmpty) return url;
    }
    return '';
  }

  static String _descriptionShelfText(JsonMap root) {
    for (final contents in _browseSectionContents(root)) {
      for (final raw in contents) {
        final shelf = _asMap(_asMap(raw)?['musicDescriptionShelfRenderer']);
        if (shelf == null) continue;
        final text = _runsText(_asMap(shelf['description'])).trim();
        if (text.isNotEmpty) return text;
      }
    }
    return '';
  }

  static String _headerDescription(JsonMap? header) {
    if (header == null) return '';
    final direct = _runsText(_asMap(header['description'])).trim();
    if (direct.isNotEmpty) return direct;
    return _runsText(
      _digMap(header, <String>['descriptionShelfRenderer', 'description']),
    ).trim();
  }

  /// Token de continuación DE ESTA estantería (nunca el de un
  /// carrusel de sugerencias de la misma página).
  static String? _shelfContinuationToken(JsonMap shelf) {
    final continuations = _asList(shelf['continuations']);
    if (continuations != null) {
      for (final raw in continuations) {
        final token = _nonBlank(
          _dig(raw, <String>['nextContinuationData', 'continuation']),
        );
        if (token != null) return token;
      }
    }
    final items = _asList(shelf['contents']);
    if (items != null) {
      for (final raw in items) {
        final token = _nonBlank(
          _dig(raw, <String>[
            'continuationItemRenderer',
            'continuationEndpoint',
            'continuationCommand',
            'token',
          ]),
        );
        if (token != null) return token;
      }
    }
    return null;
  }

  /// Ítem de la colección desde el encabezado: título, artista o
  /// creador del strapline, año/tipo del subtítulo, portada grande
  /// y la E solo del subtitleBadge del encabezado (o la del seed).
  static MediaItem collectionItemFromHeader(
    MediaItem seed,
    String browseId,
    JsonMap? header,
  ) {
    final subtitleRuns = _ytmRuns(_asMap(header?['subtitle']));
    final subtitleText = subtitleRuns.map((run) => run.text).join().trim();
    final straplineRuns = _ytmRuns(_asMap(header?['straplineTextOne']));
    final straplineText = straplineRuns.map((run) => run.text).join().trim();
    final secondSubtitle = _runsText(_asMap(header?['secondSubtitle']));
    final headerTitle = _runsText(_asMap(header?['title'])).trim();
    final title = headerTitle.isEmpty ? seed.title : headerTitle;
    final subtitleFirst = subtitleText.split(' • ').firstOrNull?.trim() ?? '';
    final String kind;
    if (<String>{'album', 'single', 'ep', 'playlist'}.contains(seed.kind)) {
      kind = seed.kind;
    } else if (subtitleFirst == 'Single' || subtitleFirst == 'Sencillo') {
      kind = 'single';
    } else if (subtitleFirst == 'EP') {
      kind = 'ep';
    } else if (subtitleFirst.startsWith('Lista') ||
        subtitleFirst == 'Playlist') {
      kind = 'playlist';
    } else if (browseId.startsWith('MPRE')) {
      kind = 'album';
    } else {
      // VL/PL y cualquier otro: playlist (mismo default del Kotlin).
      kind = 'playlist';
    }
    final isAlbumKind = kind == 'album' || kind == 'single' || kind == 'ep';
    final year =
        int.tryParse(
          RegExp(r'\b(19|20)\d{2}\b')
                  .firstMatch('$subtitleText $secondSubtitle')
                  ?.group(0) ??
              '',
        ) ??
        seed.year;
    // Artista del strapline; en playlist el strapline es el
    // creador (perfil), y ese NO se marca como artista salvo que
    // YouTube Music lo tipifique como tal.
    final artistRun =
        straplineRuns
            .where(
              (run) =>
                  run.pageType == 'MUSIC_PAGE_TYPE_ARTIST' &&
                  run.browseId != null,
            )
            .firstOrNull ??
        (isAlbumKind
            ? straplineRuns.where((run) => run.browseId != null).firstOrNull
            : null) ??
        subtitleRuns
            .where(
              (run) =>
                  run.pageType == 'MUSIC_PAGE_TYPE_ARTIST' &&
                  run.browseId != null,
            )
            .firstOrNull;
    const typeWords = <String>{
      'Álbum',
      'Album',
      'Single',
      'Sencillo',
      'EP',
      'Lista de reproducción',
      'Lista',
      'Playlist',
    };
    var channel = straplineText;
    if (channel.isEmpty) channel = artistRun?.text.trim() ?? '';
    if (channel.isEmpty) {
      channel =
          subtitleText
              .split(' • ')
              .map((part) => part.trim())
              .where(
                (part) =>
                    part.isNotEmpty &&
                    !typeWords.contains(part) &&
                    !RegExp(r'^(19|20)\d{2}$').hasMatch(part),
              )
              .firstOrNull ??
          '';
    }
    if (channel.isEmpty) channel = seed.channel;
    final explicit =
        _hasExplicitBadge(header?['subtitleBadge']) ||
        _hasExplicitBadge(header?['badges']) ||
        seed.explicit;
    final headerThumb = _headerThumbnail(header, upgrade: true);
    final thumbnailUrl = headerThumb.isEmpty ? seed.thumbnailUrl : headerThumb;
    final typeLabel = switch (kind) {
      'album' => 'Álbum',
      'single' => 'Single',
      'ep' => 'EP',
      'playlist' => 'Lista de reproducción',
      _ => subtitleFirst,
    };
    final subtitle = <String?>[
      typeLabel,
      channel,
      year?.toString(),
    ].where((part) => part != null && part.isNotEmpty).join(' • ');
    return seed.copyWith(
      id: browseId,
      title: title,
      channel: channel,
      thumbnailUrl: thumbnailUrl,
      webpageUrl: kind == 'playlist'
          ? 'https://music.youtube.com/playlist?list='
                '${browseId.replaceFirst('VL', '')}'
          : 'https://music.youtube.com/browse/$browseId',
      browseId: browseId,
      browseParams: seed.browseParams,
      explicit: explicit,
      kind: kind,
      pageType:
          seed.pageType ??
          (kind == 'playlist'
              ? 'MUSIC_PAGE_TYPE_PLAYLIST'
              : 'MUSIC_PAGE_TYPE_ALBUM'),
      artistBrowseId: artistRun?.browseId ?? seed.artistBrowseId,
      albumBrowseId: isAlbumKind ? browseId : seed.albumBrowseId,
      albumTitle: isAlbumKind ? title : seed.albumTitle,
      year: year,
      subtitle: subtitle.isEmpty ? seed.subtitle : subtitle,
      isVideo: false,
    );
  }

  /// Rellena lo que le falte a cada pista desde el encabezado. La E
  /// del encabezado NO se copia: cada pista trae la suya o no trae.
  static List<MediaItem> fillCollectionTracks(
    List<MediaItem> tracks,
    MediaItem item,
  ) {
    final isAlbumKind =
        item.kind == 'album' || item.kind == 'single' || item.kind == 'ep';
    final headerArtistApplies = isAlbumKind || item.artistBrowseId != null;
    return tracks.map((track) {
      return track.copyWith(
        channel: track.channel.trim().isEmpty && headerArtistApplies
            ? item.channel
            : track.channel,
        thumbnailUrl: (track.thumbnailUrl ?? '').isEmpty
            ? item.thumbnailUrl
            : track.thumbnailUrl,
        artistBrowseId:
            track.artistBrowseId ??
            (headerArtistApplies ? item.artistBrowseId : null),
        albumBrowseId: isAlbumKind ? item.browseId : track.albumBrowseId,
        albumTitle: isAlbumKind ? item.title : track.albumTitle,
        year: track.year ?? (isAlbumKind ? item.year : null),
      );
    }).toList();
  }

  /// Pistas de UNA respuesta de colección: solo estanterías de
  /// lista de sección y su continuación; los carruseles de
  /// sugerencias nunca entran. Orden y duplicados se conservan (una
  /// playlist puede repetir rola y numerarla dos veces).
  static ({List<MediaItem> tracks, String? continuation}) collectionTracksFrom(
    JsonMap root,
  ) {
    final tracks = <MediaItem>[];
    String? continuation;
    void addItems(List<dynamic>? items) {
      if (items == null) return;
      for (final raw in items) {
        final wrapper = _asMap(raw);
        if (wrapper == null) continue;
        continuation ??= _nonBlank(
          _dig(wrapper, <String>[
            'continuationItemRenderer',
            'continuationEndpoint',
            'continuationCommand',
            'token',
          ]),
        );
        final item = parseYtmusicItem(wrapper);
        if (item != null &&
            item.browseId == null &&
            item.id.trim().isNotEmpty) {
          tracks.add(item);
        }
      }
    }

    final continuationContents = _asMap(root['continuationContents']);
    if (continuationContents != null) {
      for (final key in <String>[
        'musicPlaylistShelfContinuation',
        'musicShelfContinuation',
      ]) {
        final shelf = _asMap(continuationContents[key]);
        if (shelf == null) continue;
        addItems(_asList(shelf['contents']));
        continuation ??= _shelfContinuationToken(shelf);
      }
    }
    for (final contents in _browseSectionContents(root)) {
      for (final raw in contents) {
        final obj = _asMap(raw);
        if (obj == null) continue;
        final shelf =
            _asMap(obj['musicPlaylistShelfRenderer']) ??
            _asMap(obj['musicShelfRenderer']);
        if (shelf == null) continue;
        addItems(_asList(shelf['contents']));
        continuation ??= _shelfContinuationToken(shelf);
      }
    }
    if (tracks.isEmpty) {
      final actions = _asList(root['onResponseReceivedActions']);
      if (actions != null) {
        for (final raw in actions) {
          addItems(
            _asList(
              _dig(raw, <String>[
                'appendContinuationItemsAction',
                'continuationItems',
              ]),
            ),
          );
        }
      }
    }
    return (tracks: tracks, continuation: continuation);
  }

  /// Encabezado + descripción + primera página de pistas de una
  /// colección abierta (la continuación la sigue el cliente).
  static ({
    MediaItem item,
    List<MediaItem> tracks,
    String? continuation,
    String? description,
  })
  parseCollectionPage(JsonMap root, MediaItem seed, String browseId) {
    final header = _browseHeaderRenderer(root, const <String>[
      'musicResponsiveHeaderRenderer',
      'musicDetailHeaderRenderer',
      'musicImmersiveHeaderRenderer',
      'musicVisualHeaderRenderer',
    ]);
    final item = collectionItemFromHeader(seed, browseId, header);
    var description = _headerDescription(header);
    if (description.isEmpty) description = _descriptionShelfText(root);
    final page = collectionTracksFrom(root);
    return (
      item: item,
      tracks: page.tracks,
      continuation: page.continuation,
      description: description.isEmpty ? null : description,
    );
  }

  /// Página de artista: encabezado inmersivo (nombre, foto ancha sin
  /// subir resolución, oyentes mensuales, descripción), topSongs de
  /// la estantería de canciones populares, las secciones reales que
  /// devuelva el servidor y el último lanzamiento de discografía.
  static ArtistPageData parseArtistPage(
    JsonMap root,
    String browseId, {
    MediaItem? seed,
  }) {
    final header = _browseHeaderRenderer(root, const <String>[
      'musicImmersiveHeaderRenderer',
      'musicVisualHeaderRenderer',
      'musicResponsiveHeaderRenderer',
      'musicDetailHeaderRenderer',
    ]);
    var name = _runsText(_asMap(header?['title'])).trim();
    if (name.isEmpty) name = seed?.title ?? '';
    final headerThumb = _headerThumbnail(header, upgrade: false);
    final thumbnailUrl = headerThumb.isEmpty
        ? (seed?.thumbnailUrl ?? '')
        : headerThumb;
    final subtitleText = _runsText(_asMap(header?['subtitle']));
    var monthly = _runsText(_asMap(header?['monthlyListenerCount'])).trim();
    if (monthly.isEmpty) {
      monthly =
          subtitleText.split(' • ').map((part) => part.trim()).where((part) {
            final lower = part.toLowerCase();
            return lower.contains('oyentes mensuales') ||
                lower.contains('monthly listeners');
          }).firstOrNull ??
          '';
    }
    var description = _headerDescription(header);
    if (description.isEmpty) description = _descriptionShelfText(root);
    final parsed = _parseArtistSections(root, name, browseId);
    final base =
        seed ??
        MediaItem(
          id: browseId,
          title: name,
          channel: monthly,
          thumbnailUrl: thumbnailUrl,
          webpageUrl: 'https://music.youtube.com/browse/$browseId',
        );
    final item = base.copyWith(
      id: browseId,
      title: name.isEmpty ? base.title : name,
      channel: base.channel.trim().isNotEmpty
          ? base.channel
          : (monthly.isEmpty ? 'Artista' : monthly),
      thumbnailUrl: thumbnailUrl.isEmpty ? base.thumbnailUrl : thumbnailUrl,
      webpageUrl: 'https://music.youtube.com/browse/$browseId',
      browseId: browseId,
      explicit: base.explicit,
      kind: 'artist',
      pageType: 'MUSIC_PAGE_TYPE_ARTIST',
      artistBrowseId: browseId,
      subtitle: base.subtitle ?? (monthly.isEmpty ? null : monthly),
      isVideo: false,
    );
    return ArtistPageData(
      item: item,
      monthlyListeners: monthly,
      description: description,
      topSongs: parsed.topSongs,
      sections: parsed.sections,
      latestRelease: parsed.latestRelease,
    );
  }

  static ({
    List<MediaItem> topSongs,
    List<HomeSection> sections,
    MediaItem? latestRelease,
  })
  _parseArtistSections(JsonMap root, String artistName, String browseId) {
    var topSongs = <MediaItem>[];
    final sections = <HomeSection>[];
    bool isPopularTitle(String title) {
      final lower = title.toLowerCase();
      return lower.contains('más escuchadas') ||
          lower.contains('mas escuchadas') ||
          lower.contains('canciones populares') ||
          lower.contains('top songs') ||
          lower.contains('popular songs');
    }

    bool isRelatedTitle(String title) {
      final lower = title.toLowerCase();
      return lower.contains('también te guste') ||
          lower.contains('tambien te guste') ||
          lower.contains('also like') ||
          lower.contains('fans also') ||
          lower.contains('artistas relacionados') ||
          lower.contains('similar artists');
    }

    bool isVideoTitle(String title) {
      final lower = title.toLowerCase();
      return lower.contains('video') ||
          lower.contains('vídeo') ||
          lower.contains('clips');
    }

    bool isDiscographyTitle(String title) {
      final lower = title.toLowerCase();
      return lower.contains('álbum') ||
          lower.contains('album') ||
          lower.contains('single') ||
          lower.contains('sencillo') ||
          lower.contains('discograf') ||
          lower.contains('lanzamiento') ||
          lower.contains('release') ||
          title.trim().toLowerCase() == 'eps' ||
          lower.contains('singles y eps');
    }

    for (final contents in _browseSectionContents(root)) {
      for (final rawSection in contents) {
        final sectionObj = _asMap(rawSection);
        if (sectionObj == null) continue;
        final isListRenderer =
            sectionObj['musicShelfRenderer'] is Map ||
            sectionObj['musicPlaylistShelfRenderer'] is Map;
        final shelf =
            _asMap(sectionObj['musicCarouselShelfRenderer']) ??
            _asMap(sectionObj['musicShelfRenderer']) ??
            _asMap(sectionObj['musicPlaylistShelfRenderer']);
        if (shelf == null) continue;
        final title = _shelfTitle(shelf);
        if (title.isEmpty) continue;
        final itemsArray = _asList(shelf['contents']);
        if (itemsArray == null) continue;
        final related = isRelatedTitle(title);
        final videoSection = isVideoTitle(title);
        final items = <MediaItem>[];
        for (final rawItem in itemsArray.take(20)) {
          final wrapper = _asMap(rawItem);
          if (wrapper == null) continue;
          var item = parseYtmusicItem(wrapper);
          if (item == null) continue;
          if (videoSection && item.browseId == null) {
            item = item.copyWith(kind: 'video', isVideo: true);
          }
          if (!related &&
              <String>{
                'song',
                'video',
                'album',
                'single',
                'ep',
              }.contains(item.kind)) {
            item = item.copyWith(
              channel: item.channel.trim().isEmpty ? artistName : item.channel,
              artistBrowseId: item.artistBrowseId ?? browseId,
            );
          }
          items.add(item);
        }
        if (items.isEmpty) continue;
        if (topSongs.isEmpty && isListRenderer && isPopularTitle(title)) {
          final playable = items
              .where((item) => item.browseId == null)
              .toList();
          if (playable.isNotEmpty) {
            topSongs = playable;
            continue;
          }
        }
        sections.add(
          HomeSection(
            title: title,
            items: items,
            source: '',
            isList: isListRenderer,
            kind: isListRenderer ? 'ytmList' : 'ytmShelf',
          ),
        );
      }
    }
    final latestRelease = sections
        .where((section) => isDiscographyTitle(section.title))
        .firstOrNull
        ?.items
        .where(
          (item) =>
              item.kind == 'album' ||
              item.kind == 'single' ||
              item.kind == 'ep',
        )
        .firstOrNull;
    return (
      topSongs: topSongs,
      sections: sections,
      latestRelease: latestRelease,
    );
  }

  // ---- Autoplay (next) ----

  /// Pestaña "A continuación" de un next: se busca por título; si no
  /// hay título, la primera pestaña con panel.
  static List<dynamic>? upNextPanel(JsonMap root) {
    final tabs = _asList(
      _dig(root, <String>[
        'contents',
        'singleColumnMusicWatchNextResultsRenderer',
        'tabbedRenderer',
        'watchNextTabbedResultsRenderer',
        'tabs',
      ]),
    );
    if (tabs == null) return null;
    List<dynamic>? first;
    for (final rawTab in tabs) {
      final tab = _asMap(_asMap(rawTab)?['tabRenderer']);
      if (tab == null) continue;
      final panel = _asList(
        _dig(tab, <String>[
          'content',
          'musicQueueRenderer',
          'content',
          'playlistPanelRenderer',
          'contents',
        ]),
      );
      if (panel == null) continue;
      first ??= panel;
      final title = _asString(tab['title']).toLowerCase();
      if (title == 'a continuación' || title == 'up next') return panel;
    }
    return first;
  }

  /// El preview del automix: playlistId del mix automático
  /// (RDAMVM + videoId) y sus params, o null si no hay automix.
  static ({String playlistId, String? params})? findAutomixEndpoint(
    List<dynamic> panel,
  ) {
    for (final raw in panel) {
      final endpoint = _digMap(raw, <String>[
        'automixPreviewVideoRenderer',
        'content',
        'automixPlaylistVideoRenderer',
        'navigationEndpoint',
        'watchPlaylistEndpoint',
      ]);
      final playlistId = _nonBlank(endpoint?['playlistId']);
      if (playlistId == null) continue;
      return (playlistId: playlistId, params: _nonBlank(endpoint?['params']));
    }
    return null;
  }

  /// Rolas de un playlistPanelRenderer.contents, sin la actual ni
  /// duplicados, en el orden del servidor (no se baraja).
  static List<MediaItem> parsePlaylistPanelItems(
    List<dynamic> panel, {
    required String videoId,
    required int limit,
  }) {
    final out = <MediaItem>[];
    final seen = <String>{};
    for (final raw in panel) {
      if (out.length >= limit) break;
      final renderer = _asMap(_asMap(raw)?['playlistPanelVideoRenderer']);
      if (renderer == null) continue;
      final id =
          _nonBlank(renderer['videoId']) ??
          _nonBlank(
            _dig(renderer, <String>[
              'navigationEndpoint',
              'watchEndpoint',
              'videoId',
            ]),
          );
      if (id == null || id == videoId || !seen.add(id)) continue;
      final title = _runsText(_asMap(renderer['title']));
      if (title.trim().isEmpty) continue;
      // El artista es el primer run de longBylineText.
      final bylineRuns = _asList(_asMap(renderer['longBylineText'])?['runs']);
      var artist = bylineRuns == null || bylineRuns.isEmpty
          ? ''
          : _asString(_asMap(bylineRuns.first)?['text']);
      if (artist.trim().isEmpty) {
        artist = _runsText(_asMap(renderer['shortBylineText']));
      }
      final thumbs = _asList(_asMap(renderer['thumbnail'])?['thumbnails']);
      final thumbnail = _largestThumbnail(thumbs);
      out.add(
        MediaItem(
          id: id,
          title: title,
          channel: artist.trim().isEmpty ? 'YouTube' : artist,
          thumbnailUrl: thumbnail.isEmpty
              ? 'https://i.ytimg.com/vi/$id/hqdefault.jpg'
              : thumbnail,
          webpageUrl: 'https://music.youtube.com/watch?v=$id',
          durationMs:
              _parseLengthText(_runsText(_asMap(renderer['lengthText']))) *
              1000,
        ),
      );
    }
    return out;
  }

  // ---- Player (resolve de stream) ----

  /// Lo que devolvió un cliente player: URL directa, no reproducible
  /// permanente (borrada/privada/edad/región: reintentar no lo
  /// arregla) o sin URL (fallo del cliente: probar el siguiente).
  static PlayerOutcome parsePlayerResponse(
    JsonMap root, {
    required bool isVideo,
    int bitrateTier = 0,
    bool preferAac = false,
  }) {
    final playability = _asMap(root['playabilityStatus']);
    final status = _asString(playability?['status']);
    if (status != 'OK') {
      final reason = _asString(playability?['reason']);
      if (isPermanentNotPlayable(reason)) {
        return PlayerNotPlayable(reason.isEmpty ? status : reason);
      }
      return PlayerNoUrl(
        '${status.isEmpty ? 'sin estado' : status}'
        '${reason.isEmpty ? '' : ': $reason'}',
      );
    }
    final streamingData = _asMap(root['streamingData']);
    if (streamingData == null) {
      return const PlayerNoUrl('OK sin streamingData');
    }
    final formats = <JsonMap>[
      for (final key in <String>['adaptiveFormats', 'formats'])
        for (final raw in _asList(streamingData[key]) ?? const <dynamic>[])
          if (_asMap(raw) != null) _asMap(raw)!,
    ];
    if (!isVideo) {
      final audio = formats
          .where(
            (format) =>
                _asString(format['mimeType']).startsWith('audio/') &&
                _nonBlank(format['url']) != null,
          )
          .toList();
      // Escalera de itag: tier 0 opus 251 → 250 → aac 140 → 139 →
      // 249 o mayor bitrate; tier 1 (red lenta) 140 → 139 → 249;
      // tier 2 (muy lenta) 139 → 249. En tiers bajos el respaldo es
      // el MENOR bitrate.
      // iPhone (1.0.9+105): AAC/m4a 140 primero. Opus/WebM es el
      // sospechoso de no sonar en WebView/libmpv iOS (misma lección
      // que CineMax); AAC lo decodifica todo el ecosistema Apple.
      final preferred = switch ((bitrateTier, preferAac)) {
        (1, _) => const <int>[140, 139, 249],
        (2, _) => const <int>[139, 249],
        (_, true) => const <int>[140, 139, 251, 250, 249],
        _ => const <int>[251, 250, 140, 139, 249],
      };
      JsonMap? chosen;
      for (final itag in preferred) {
        chosen = audio.where((f) => _asInt(f['itag']) == itag).firstOrNull;
        if (chosen != null) break;
      }
      if (chosen == null && audio.isNotEmpty) {
        chosen = audio.reduce((a, b) {
          final bitrateA = _asInt(a['bitrate']);
          final bitrateB = _asInt(b['bitrate']);
          if (bitrateTier > 0) return bitrateA <= bitrateB ? a : b;
          return bitrateA >= bitrateB ? a : b;
        });
      }
      final url = _nonBlank(chosen?['url']);
      if (url != null) return PlayerUrl(url);
      final cipherCount = formats
          .where(
            (f) =>
                _nonBlank(f['signatureCipher']) != null ||
                _nonBlank(f['cipher']) != null,
          )
          .length;
      return PlayerNoUrl(
        'OK, ${formats.length} formatos, '
        '${audio.length} de audio con URL, $cipherCount con cipher',
      );
    }
    // +134 video con audio: progresivo ≤720p CON pista de audio
    // (mimeType con mp4a). Antes se comparaba el ANCHO contra 720
    // (un 720p mide 1280 de ancho): casi nunca había progresivo y
    // se caía al manifiesto DASH/HLS, que sin soporte en el motor
    // dejaba el video mudo. Ahora manda el ALTO.
    final videoFormats = formats.where((format) {
      final mime = _asString(format['mimeType']);
      final height = _asInt(format['height']);
      return mime.startsWith('video/') &&
          _nonBlank(format['url']) != null &&
          height >= 1 &&
          height <= 720 &&
          mime.contains('mp4a');
    }).toList();
    if (videoFormats.isNotEmpty) {
      final best = videoFormats.reduce(
        (a, b) => _asInt(a['height']) >= _asInt(b['height']) ? a : b,
      );
      return PlayerUrl(_asString(best['url']));
    }
    final manifest =
        _nonBlank(streamingData['dashManifestUrl']) ??
        _nonBlank(streamingData['hlsManifestUrl']);
    if (manifest != null) return PlayerUrl(manifest);
    // Sin progresivo ni manifiesto: al menos el audio suena (nunca
    // un video mudo); la portada sigue en pantalla.
    final audio = formats.where(
      (format) =>
          _asString(format['mimeType']).startsWith('audio/') &&
          _nonBlank(format['url']) != null,
    );
    final audioUrl = audio.isEmpty
        ? null
        : _nonBlank(
            audio.reduce(
              (a, b) => _asInt(a['bitrate']) >= _asInt(b['bitrate']) ? a : b,
            )['url'],
          );
    return audioUrl == null
        ? PlayerNoUrl('OK sin video progresivo (${formats.length} formatos)')
        : PlayerUrl(audioUrl);
  }

  /// Solo los motivos que prueban que la rola no se puede
  /// reproducir son permanentes; LOGIN_REQUIRED o UNPLAYABLE con
  /// "recargar la página" son del cliente/IP, no de la rola.
  static bool isPermanentNotPlayable(String reason) {
    final text = reason.toLowerCase();
    return text.contains('age') ||
        text.contains('edad') ||
        text.contains('unavailable') ||
        text.contains('no disponible') ||
        text.contains('private') ||
        text.contains('privad') ||
        text.contains('removed') ||
        text.contains('eliminad') ||
        text.contains('copyright') ||
        text.contains('derechos') ||
        text.contains('country') ||
        text.contains('país') ||
        text.contains('pais') ||
        text.contains('region') ||
        text.contains('región');
  }

  /// Nombre plegado para comparar artistas: caja, acentos y
  /// espacios. El Kotlin usa Normalizer NFD; Dart no lo trae, así
  /// que se quitan las marcas combinantes (U+0300–U+036F) y se
  /// pliegan las vocales latinas acentuadas más comunes. Las letras
  /// de cualquier otro alfabeto sobreviven, igual que en el Kotlin.
  static String normalizedArtistName(String raw) {
    const fold = <String, String>{
      'à': 'a',
      'á': 'a',
      'â': 'a',
      'ã': 'a',
      'ä': 'a',
      'å': 'a',
      'è': 'e',
      'é': 'e',
      'ê': 'e',
      'ë': 'e',
      'ì': 'i',
      'í': 'i',
      'î': 'i',
      'ï': 'i',
      'ò': 'o',
      'ó': 'o',
      'ô': 'o',
      'õ': 'o',
      'ö': 'o',
      'ø': 'o',
      'ù': 'u',
      'ú': 'u',
      'û': 'u',
      'ü': 'u',
      'ý': 'y',
      'ÿ': 'y',
      'ñ': 'n',
      'ç': 'c',
      'ß': 'ss',
      'æ': 'ae',
      'œ': 'oe',
      'đ': 'd',
      'ł': 'l',
    };
    final buffer = StringBuffer();
    for (final rune in raw.toLowerCase().runes) {
      if (rune >= 0x0300 && rune <= 0x036F) continue;
      final char = String.fromCharCode(rune);
      buffer.write(fold[char] ?? char);
    }
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Si un resultado de búsqueda es el artista pedido, exactamente.
  /// También sin espacios (los canales VEVO pegan el nombre).
  static bool isExactArtistMatch(String answer, String wanted) {
    final name = normalizedArtistName(wanted);
    if (name.isEmpty) return false;
    final ans = normalizedArtistName(answer);
    if (ans == name) return true;
    return ans.replaceAll(' ', '') == name.replaceAll(' ', '');
  }
}

/// Resultado de un cliente player (ver
/// [InnerTubeParser.parsePlayerResponse]).
sealed class PlayerOutcome {
  const PlayerOutcome();
}

final class PlayerUrl extends PlayerOutcome {
  const PlayerUrl(this.url);

  final String url;
}

final class PlayerNotPlayable extends PlayerOutcome {
  const PlayerNotPlayable(this.reason);

  final String reason;
}

final class PlayerNoUrl extends PlayerOutcome {
  const PlayerNoUrl([this.detail = 'sin URL']);

  /// Motivo real de este cliente (1.0.9+106): estado/reason de
  /// playabilityStatus, HTTP, formatos sin URL/cipher o probe.
  /// Antes todo era un "resolve sin URL" mudo en iPhone.
  final String detail;
}

/// Un cliente player de la rotación de resolve (contexto + headers
/// con los que se pide el endpoint). VISIONOS y ANDROID_VR son los
/// dos que hoy devuelven URL directa de audio sin login ni cipher;
/// ANDROID_MUSIC pide login y TVHTML5_SIMPLY/WEB_EMBEDDED están
/// muertos, así que no entran (medido en el Kotlin).
class _PlayerClient {
  const _PlayerClient({
    required this.tag,
    required this.clientName,
    required this.clientVersion,
    required this.deviceMake,
    required this.deviceModel,
    required this.osName,
    required this.osVersion,
    required this.androidSdkVersion,
    required this.userAgent,
    required this.xClientName,
    required this.xClientVersion,
  });

  final String tag;
  final String clientName;
  final String clientVersion;
  final String deviceMake;
  final String deviceModel;
  final String osName;
  final String osVersion;
  final int? androidSdkVersion;
  final String userAgent;

  /// X-YouTube-Client-Name/Version: solo ANDROID_VR los necesita
  /// (VISIONOS hoy resuelve solo con el User-Agent; no tocarlo).
  final String? xClientName;
  final String? xClientVersion;
}

const _visionOsClient = _PlayerClient(
  tag: 'visionOS',
  clientName: 'VISIONOS',
  clientVersion: '1.02',
  deviceMake: 'Apple',
  deviceModel: 'RealityDevice17,1',
  osName: 'visionOS',
  osVersion: '26.5.23O471',
  androidSdkVersion: null,
  userAgent: visionOsUserAgent,
  xClientName: null,
  xClientVersion: null,
);

const _iosClient = _PlayerClient(
  tag: 'iOS',
  clientName: 'IOS',
  clientVersion: '21.26.4',
  deviceMake: 'Apple',
  deviceModel: 'iPhone16,2',
  osName: 'iOS',
  osVersion: '18.3.2.22D82',
  androidSdkVersion: null,
  userAgent: _iosUserAgent,
  xClientName: '5',
  xClientVersion: '21.26.4',
);

const _androidClient = _PlayerClient(
  tag: 'Android',
  clientName: 'ANDROID',
  clientVersion: '21.26.364',
  deviceMake: 'Google',
  deviceModel: 'Pixel 9 Pro',
  osName: 'Android',
  osVersion: '15',
  androidSdkVersion: 35,
  userAgent: _androidUserAgent,
  xClientName: '3',
  xClientVersion: '21.26.364',
);

const _androidVrClient = _PlayerClient(
  tag: 'androidVR',
  clientName: 'ANDROID_VR',
  clientVersion: '1.65.10',
  deviceMake: 'Oculus',
  deviceModel: 'Quest 3',
  osName: 'Android',
  osVersion: '12L',
  androidSdkVersion: 32,
  userAgent: androidVrUserAgent,
  xClientName: '28',
  xClientVersion: '1.65.10',
);

/// Cliente InnerTube para Windows. Las firmas espejan las de
/// `HostChannel` para que la UI comparta el mismo contrato que en
/// Android. Sin login: todo va como WEB_REMIX anónimo (hl/gl del
/// Kotlin: es/MX; se pueden cambiar al construir).
class InnerTubeClient {
  InnerTubeClient({
    Dio? dio,
    this.hl = 'es',
    this.gl = 'MX',
    this.authHeadersProvider,
    this.onAuthRejected,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(seconds: 15),
               // El estado HTTP se revisa a mano, como en el Kotlin:
               // un 4xx de youtubei es un fallo del método, no una
               // excepción de Dio que haya que desenvolver.
               validateStatus: (_) => true,
             ),
           );

  final Dio _dio;
  final String hl;
  final String gl;

  /// Sesión de YouTube (iPhone): headers Cookie + SAPISIDHASH que
  /// el host nativo arma desde Keychain. Null = anónimo. Nunca se
  /// guardan ni se imprimen en Dart; solo viajan en la petición.
  final Future<Map<String, String>?> Function()? authHeadersProvider;

  /// YouTube rechazó la sesión (400/401/403): el host la borra y
  /// todo sigue anónimo, sin envenenar recomendaciones ni resolve.
  final Future<void> Function()? onAuthRejected;

  // Última respuesta buena del inicio en la sesión (el host la sirve
  // si un browse posterior viene vacío).
  List<HomeSection> _lastGoodHomeSections = const <HomeSection>[];

  // Caché de artista resuelto por nombre (32, como el Kotlin).
  final Map<String, MediaItem?> _resolvedArtistCache = <String, MediaItem?>{};

  // Caché corta de URLs de stream (TTL 10 min, máx. 32) y memoria
  // de "no reproducible" (10 min), como el Kotlin.
  final Map<String, ({String url, int atMs})> _streamCache =
      <String, ({String url, int atMs})>{};
  final Map<String, ({String reason, int atMs})> _unplayable =
      <String, ({String reason, int atMs})>{};
  final Map<String, Future<String?>> _inFlightResolves =
      <String, Future<String?>>{};

  static const int _streamCacheTtlMs = 10 * 60 * 1000;

  // visitorData (1.0.9+106, como CineMax): sin él, en IP residencial
  // VISIONOS/ANDROID_VR pueden caer en LOGIN_REQUIRED anti-bot.
  // Android se salva con InnerTubeX/yt-dlp; iPhone no tenía plan B.
  String _visitorData = '';
  Future<String>? _visitorDataInFlight;

  Future<String> _fetchVisitorData() {
    if (_visitorData.isNotEmpty) return Future<String>.value(_visitorData);
    final inFlight = _visitorDataInFlight;
    if (inFlight != null) return inFlight;
    final future = () async {
      try {
        final response = await _dio.get<dynamic>(
          'https://www.youtube.com/',
          options: Options(
            headers: const <String, String>{'User-Agent': _webUserAgent},
            responseType: ResponseType.plain,
            sendTimeout: const Duration(seconds: 5),
            receiveTimeout: const Duration(seconds: 5),
            validateStatus: (_) => true,
          ),
        );
        final html = response.data?.toString() ?? '';
        final match = RegExp(r'"visitorData":"([^"]+)"').firstMatch(html);
        _visitorData = match?.group(1) ?? '';
      } catch (_) {
        _visitorData = '';
      }
      return _visitorData;
    }();
    _visitorDataInFlight = future;
    future.whenComplete(() {
      if (identical(_visitorDataInFlight, future)) {
        _visitorDataInFlight = null;
      }
    }).ignore();
    return future;
  }

  JsonMap _webRemixContext() => <String, dynamic>{
    'context': <String, dynamic>{
      'client': <String, dynamic>{
        'clientName': _webRemixClientName,
        'clientVersion': _webRemixClientVersion,
        'hl': hl,
        'gl': gl,
      },
    },
  };

  static const Map<String, String> _webRemixHeaders = <String, String>{
    'Content-Type': 'application/json',
    'User-Agent': _webRemixUserAgent,
    'Origin': 'https://music.youtube.com',
    'Referer': 'https://music.youtube.com/',
  };

  /// POST a un endpoint youtubei de music.youtube.com. Null si el
  /// servidor no contesta 200 o el cuerpo no es un objeto JSON (el
  /// Kotlin devuelve null en browse/next y error en search; cada
  /// método decide).
  Future<({int status, JsonMap? root})> _postMusicRaw(
    String endpoint,
    JsonMap body, {
    CancelToken? cancelToken,
    bool authenticated = true,
  }) async {
    try {
      final auth = authenticated ? await authHeadersProvider?.call() : null;
      final response = await _dio.post<dynamic>(
        'https://music.youtube.com/youtubei/v1/$endpoint?key=$_youtubeiKey',
        data: body,
        options: Options(
          headers: <String, String>{..._webRemixHeaders, ...?auth},
          contentType: Headers.jsonContentType,
          responseType: ResponseType.json,
        ),
        cancelToken: cancelToken,
      );
      return (
        status: response.statusCode ?? 0,
        root: response.statusCode == 200 ? _decodeJsonMap(response.data) : null,
      );
    } on DioException {
      return (status: 0, root: null);
    }
  }

  /// Con sesión si la hay (recomendaciones/mixes/playlists de la
  /// cuenta); si YouTube la rechaza, se avisa al host para borrarla
  /// y se reintenta ANÓNIMO en la misma llamada: una sesión muerta
  /// jamás tumba Inicio/buscar/radio.
  Future<JsonMap?> _postMusic(
    String endpoint,
    JsonMap body, {
    CancelToken? cancelToken,
  }) async {
    final first = await _postMusicRaw(endpoint, body, cancelToken: cancelToken);
    if (first.root != null) return first.root;
    if (first.status == 400 || first.status == 401 || first.status == 403) {
      await onAuthRejected?.call();
      final anon = await _postMusicRaw(
        endpoint,
        body,
        cancelToken: cancelToken,
        authenticated: false,
      );
      return anon.root;
    }
    return null;
  }

  /// POST que EXIGE cuenta (playlists): sin sesión o con rechazo
  /// lanza motivo real, nunca finge éxito anónimo.
  Future<JsonMap> _postMusicAuth(String endpoint, JsonMap body) async {
    final auth = await authHeadersProvider?.call();
    if (auth == null || auth.isEmpty) {
      throw const InnerTubeException(
        'Conecta tu cuenta de YouTube en Ajustes > Cuenta y integraciones',
      );
    }
    final result = await _postMusicRaw(endpoint, body);
    if (result.status == 400 || result.status == 401 || result.status == 403) {
      await onAuthRejected?.call();
      throw const InnerTubeException(
        'Tu sesión de YouTube venció. Vuelve a conectar tu cuenta.',
      );
    }
    final root = result.root;
    if (root == null) {
      throw InnerTubeException(
        'YouTube no respondió (${result.status}) en $endpoint',
      );
    }
    return root;
  }

  // ---- Playlists de la cuenta (como Android) ----

  Future<List<MediaItem>> getAccountPlaylists() async {
    final out = <MediaItem>[];
    final seen = <String>{};
    for (final browseId in const <String>[
      'FEmusic_liked_playlists',
      'FEmusic_library_landing',
    ]) {
      final body = _webRemixContext()..['browseId'] = browseId;
      final root = await _postMusicAuth('browse', body);
      _collectAccountPlaylists(root, out, seen);
      if (out.isNotEmpty && browseId == 'FEmusic_liked_playlists') break;
    }
    return out;
  }

  static void _collectAccountPlaylists(
    Object? node,
    List<MediaItem> out,
    Set<String> seen,
  ) {
    if (node is Map) {
      final wrapper = Map<String, dynamic>.from(node);
      if (wrapper.containsKey('musicTwoRowItemRenderer') ||
          wrapper.containsKey('musicResponsiveListItemRenderer')) {
        final item = InnerTubeParser.parseYtmusicItem(wrapper);
        final browseId = item?.browseId;
        if (item != null &&
            item.kind == 'playlist' &&
            browseId != null &&
            seen.add(browseId)) {
          out.add(item);
        }
      }
      for (final value in wrapper.values) {
        _collectAccountPlaylists(value, out, seen);
      }
    } else if (node is List) {
      for (final value in node) {
        _collectAccountPlaylists(value, out, seen);
      }
    }
  }

  Future<MediaItem> createAccountPlaylist(
    String title, {
    List<String> videoIds = const <String>[],
  }) async {
    final body = _webRemixContext()
      ..['title'] = title
      ..['privacyStatus'] = 'PRIVATE';
    if (videoIds.isNotEmpty) body['videoIds'] = videoIds;
    final root = await _postMusicAuth('playlist/create', body);
    final playlistId = _findPlaylistId(root);
    if (playlistId == null) {
      throw const InnerTubeException(
        'YouTube no devolvió el id de la playlist',
      );
    }
    return MediaItem(
      id: playlistId,
      title: title,
      channel: 'YouTube',
      thumbnailUrl: '',
      browseId: 'VL$playlistId',
      kind: 'playlist',
    );
  }

  Future<void> addToAccountPlaylist(
    String playlistId,
    List<String> videoIds,
  ) async {
    final cleanId = playlistId.replaceFirst(RegExp(r'^VL'), '');
    final body = _webRemixContext()
      ..['playlistId'] = cleanId
      ..['actions'] = <Map<String, String>>[
        for (final videoId in videoIds)
          <String, String>{
            'action': 'ACTION_ADD_VIDEO',
            'addedVideoId': videoId,
          },
      ];
    await _postMusicAuth('browse/edit_playlist', body);
  }

  static String? _findPlaylistId(Object? node) {
    if (node is Map) {
      final direct = node['playlistId'];
      if (direct is String && direct.isNotEmpty) return direct;
      for (final value in node.values) {
        final found = _findPlaylistId(value);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final value in node) {
        final found = _findPlaylistId(value);
        if (found != null) return found;
      }
    }
    return null;
  }

  static JsonMap? _decodeJsonMap(Object? data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  Future<JsonMap?> _browseJson(
    String browseId,
    String? params, {
    String? continuation,
    String? language,
  }) {
    final body = _webRemixContext()..['browseId'] = browseId;
    if (language != null) {
      ((body['context'] as Map<String, dynamic>)['client']
              as Map<String, dynamic>)['hl'] =
          language;
    }
    if (params != null && params.trim().isNotEmpty) body['params'] = params;
    if (continuation != null && continuation.trim().isNotEmpty) {
      body['continuation'] = continuation;
    }
    return _postMusic('browse', body);
  }

  // ---- Inicio ----

  /// Una página de secciones del inicio (FEmusic_home o
  /// FEmusic_charts). Lanza [InnerTubeException] si no hay respuesta,
  /// como el `fetchYtmusicPage` del Kotlin.
  Future<List<HomeSection>> fetchYtmusicPage(String browseId) async {
    final root = await _browseJson(browseId, null);
    if (root == null) {
      throw InnerTubeException('Sin respuesta de YouTube Music ($browseId)');
    }
    return InnerTubeParser.parseHomeSections(root, source: browseId);
  }

  /// Secciones del inicio: home y charts EN PARALELO, con un
  /// reintento a los 1.5 s si el browse viene vacío y la última
  /// respuesta buena de la sesión como respaldo (espejo de
  /// `MainActivity.getHomeSections`, sin la composición Mornye de
  /// HomeComposer: las secciones van crudas, kind ytmShelf/ytmList).
  Future<List<HomeSection>> getHomeSections() async {
    Future<List<HomeSection>> fetchBrowse() async {
      final results = await Future.wait(<Future<List<HomeSection>>>[
        fetchYtmusicPage('FEmusic_home')
            .catchError((_) => const <HomeSection>[]),
        fetchYtmusicPage('FEmusic_charts')
            .catchError((_) => const <HomeSection>[]),
      ]);
      return <HomeSection>[...results[0], ...results[1]];
    }

    var sections = await fetchBrowse();
    if (sections.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      sections = await fetchBrowse();
    }
    if (sections.isNotEmpty) {
      _lastGoodHomeSections = sections;
      return sections;
    }
    return _lastGoodHomeSections;
  }

  /// Mixes de Radio (1.0.9+99): FEmusic_mixed_for_you (con la
  /// sesión si el cliente la trae) leída en español e inglés
  /// para clasificar; sin mixes ahí, recomendados de home/charts.
  Future<List<RadioMix>> getRadioMixes() async {
    List<MediaItem> collections(JsonMap? root) {
      if (root == null) return const <MediaItem>[];
      final seen = <String>{};
      final out = <MediaItem>[];
      for (final section in InnerTubeParser.parseHomeSections(
        root,
        source: 'FEmusic_mixed_for_you',
      )) {
        for (final item in section.items) {
          final browseId = item.browseId;
          if (browseId != null && seen.add(browseId)) out.add(item);
        }
      }
      return out;
    }

    final shown = collections(await _browseJson('FEmusic_mixed_for_you', null));
    if (shown.isNotEmpty) {
      final english = collections(
        await _browseJson('FEmusic_mixed_for_you', null, language: 'en'),
      );
      final englishTitles = <String, String>{
        for (final item in english) (item.browseId ?? item.title): item.title,
      };
      return shown
          .map(
            (item) => RadioMix(
              item: item,
              englishTitle:
                  englishTitles[item.browseId ?? item.title] ?? item.title,
            ),
          )
          .toList();
    }
    final sections = await getHomeSections();
    final seen = <String>{};
    final mixes = <RadioMix>[];
    for (final section in sections) {
      for (final item in section.items) {
        final browseId = item.browseId;
        if (browseId == null || !seen.add(browseId)) continue;
        final text =
            '${section.title} ${item.title} ${item.channel} ${item.subtitle ?? ''}'
                .toLowerCase();
        if (!text.contains('mix') && !text.contains('radio')) continue;
        mixes.add(RadioMix(item: item, englishTitle: item.title));
      }
    }
    if (mixes.isEmpty) {
      throw InnerTubeException('YouTube Music no devolvió mixes de radio');
    }
    return mixes;
  }

  /// Canciones de un mix de Radio (1.0.9+101): UNA página del
  /// browse, máximo 50, sin seguir continuaciones (un mix es una
  /// cola sin fin; seguirla dejaba la app colgada sin abrir).
  Future<List<MediaItem>> getRadioTracks(MediaItem seed) async {
    final browseId = seed.browseId;
    if (browseId == null || browseId.trim().isEmpty) {
      throw const InnerTubeException('El mix no trae browseId');
    }
    final root = await _browseJson(browseId, seed.browseParams);
    if (root == null) {
      throw const InnerTubeException('Sin respuesta de YouTube Music');
    }
    var tracks = InnerTubeParser.collectionTracksFrom(root).tracks;
    if (tracks.isEmpty) {
      tracks = InnerTubeParser.collectYtmusicSongs(root);
    }
    final item = InnerTubeParser.collectionItemFromHeader(seed, browseId, null);
    return InnerTubeParser.fillCollectionTracks(tracks.take(50).toList(), item);
  }

  /// Sugerencias en vivo (music/get_search_suggestions), espejo
  /// del host Android. Vacío si no contesta.
  Future<List<String>> searchSuggestions(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <String>[];
    final body = _webRemixContext()..['input'] = trimmed;
    final root = await _postMusic('music/get_search_suggestions', body);
    if (root == null) return const <String>[];
    final out = <String>[];
    void walk(Object? node) {
      if (node is Map) {
        final renderer = node['searchSuggestionRenderer'];
        if (renderer is Map) {
          final endpoint = renderer['navigationEndpoint'];
          final search = endpoint is Map ? endpoint['searchEndpoint'] : null;
          final q = search is Map ? search['query'] : null;
          if (q is String && q.isNotEmpty && !out.contains(q)) out.add(q);
        }
        for (final v in node.values) {
          walk(v);
        }
      } else if (node is List) {
        for (final v in node) {
          walk(v);
        }
      }
    }

    walk(root);
    return out.take(8).toList();
  }

  // ---- Búsqueda categorizada ----

  /// Buscar por categorías (5.5): canciones (hasta [limit], con
  /// continuación), videos, álbumes/sencillos, playlists y solo
  /// artistas registrados. Las cinco categorías van en paralelo;
  /// la que falle aporta vacío. Si TODAS vienen vacías lanza
  /// [InnerTubeException] (en Android ahí caía el fallback yt-dlp;
  /// en Windows no hay, y un vacío silencioso se leería como "no
  /// existe esa rola").
  Future<CategorizedSearchResults> searchYtmusicCategorized(
    String query, {
    int limit = 40,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const CategorizedSearchResults();
    final songLimit = limit.clamp(1, 60);
    Future<List<MediaItem>> category(
      String params,
      String forcedKind,
      int categoryLimit,
    ) async {
      try {
        return await _fetchSearchCategory(
          trimmed,
          params,
          forcedKind,
          categoryLimit,
        );
      } catch (_) {
        return const <MediaItem>[];
      }
    }

    final results = await Future.wait(<Future<List<MediaItem>>>[
      category(ytmusicSongsSearchParams, 'song', songLimit),
      category(ytmusicVideosSearchParams, 'video', 20),
      category(ytmusicAlbumsSearchParams, 'album', 20),
      category(ytmusicPlaylistsSearchParams, 'playlist', 20),
      category(ytmusicArtistSearchParams, 'artist', 20),
    ]);
    final categorized = CategorizedSearchResults(
      songs: results[0],
      videos: results[1],
      albums: results[2],
      playlists: results[3],
      artists: results[4],
    );
    if (categorized.isEmpty) {
      throw const InnerTubeException('sin resultados de YouTube Music');
    }
    return categorized;
  }

  /// Una categoría filtrada, siguiendo la continuación hasta el
  /// límite (máx. 5 páginas). La primera página de canciones trae
  /// ~20: sin continuación no se pasa de 25.
  Future<List<MediaItem>> _fetchSearchCategory(
    String query,
    String params,
    String forcedKind,
    int limit,
  ) async {
    final out = <MediaItem>[];
    final seen = <String>{};
    String? continuation;
    var pages = 0;
    while (out.length < limit && pages < 5) {
      final body = _webRemixContext();
      if (continuation == null || continuation.isEmpty) {
        body['query'] = query;
        body['params'] = params;
      } else {
        body['continuation'] = continuation;
      }
      final root = await _postMusic('search', body);
      if (root == null) {
        throw const InnerTubeException('sin respuesta de búsqueda');
      }
      final page = InnerTubeParser.parseSearchPage(
        root,
        forcedKind: forcedKind,
      );
      for (final item in page.items) {
        final key = '${item.kind}:${item.browseId ?? item.id}';
        if (seen.add(key)) out.add(item);
        if (out.length >= limit) break;
      }
      pages++;
      final next = page.continuation;
      if (next == null || next.isEmpty || next == continuation) break;
      continuation = next;
    }
    return out.take(limit).toList();
  }

  // ---- Colección y artista ----

  /// Rolas de una playlist/álbum/artista por browseId, recorriendo
  /// todo el JSON (último recurso de [getCollection]).
  Future<List<MediaItem>> fetchBrowseTracks(
    String browseId,
    String? params,
  ) async {
    final root = await _browseJson(browseId, params);
    if (root == null) {
      throw const InnerTubeException('Sin respuesta de YouTube Music');
    }
    return InnerTubeParser.collectYtmusicSongs(root);
  }

  /// Abre un álbum/single/EP/playlist por su browseId: encabezado
  /// real + descripción + pistas con continuación acotada (máx. 12
  /// páginas / 1000 pistas, guarda de token repetido).
  Future<CollectionPageData> getCollection(MediaItem seed) async {
    final browseId = seed.browseId;
    if (browseId == null || browseId.trim().isEmpty) {
      throw const InnerTubeException('La colección no trae browseId');
    }
    final root = await _browseJson(browseId, seed.browseParams);
    if (root == null) {
      final item = InnerTubeParser.collectionItemFromHeader(
        seed,
        browseId,
        null,
      );
      final fallback = await fetchBrowseTracks(browseId, seed.browseParams);
      return CollectionPageData(
        item: item,
        tracks: InnerTubeParser.fillCollectionTracks(fallback, item),
      );
    }
    final page = InnerTubeParser.parseCollectionPage(root, seed, browseId);
    final tracks = <MediaItem>[...page.tracks];
    var token = page.continuation;
    final seenTokens = <String>{};
    var pages = 0;
    while (token != null &&
        token.isNotEmpty &&
        pages < 12 &&
        tracks.length < 1000) {
      final current = token;
      if (!seenTokens.add(current)) break;
      final nextRoot = await _browseJson(
        browseId,
        seed.browseParams,
        continuation: current,
      );
      if (nextRoot == null) break;
      final more = InnerTubeParser.collectionTracksFrom(nextRoot);
      tracks.addAll(more.tracks);
      pages++;
      if (more.tracks.isEmpty &&
          (more.continuation == null ||
              more.continuation!.isEmpty ||
              more.continuation == current)) {
        break;
      }
      token = more.continuation;
    }
    if (tracks.isEmpty) {
      try {
        tracks.addAll(await fetchBrowseTracks(browseId, seed.browseParams));
      } catch (_) {
        // Sin pistas ni por el último recurso: la colección abre
        // con su encabezado y cero pistas, como en el Kotlin.
      }
    }
    return CollectionPageData(
      item: page.item,
      tracks: InnerTubeParser.fillCollectionTracks(
        tracks.take(1000).toList(),
        page.item,
      ),
      description: page.description,
    );
  }

  /// Perfil real del artista registrado (browse de YouTube Music).
  Future<ArtistPageData> getArtistPage(MediaItem seed) async {
    final browseId = seed.browseId ?? seed.artistBrowseId;
    if (browseId == null || browseId.trim().isEmpty) {
      throw const InnerTubeException('El artista no trae browseId');
    }
    // Los params del seed solo valen si el seed ES este artista.
    final root = await _browseJson(
      browseId,
      seed.browseId == browseId ? seed.browseParams : null,
    );
    if (root == null) {
      throw const InnerTubeException('Sin respuesta de YouTube Music');
    }
    return InnerTubeParser.parseArtistPage(root, browseId, seed: seed);
  }

  /// Resuelve un artista REGISTRADO por su nombre exacto: búsqueda
  /// filtrada de artistas y solo entra quien traiga
  /// MUSIC_PAGE_TYPE_ARTIST y coincida exacto. Null si no hay match
  /// exacto (nunca un canal/perfil cualquiera).
  Future<MediaItem?> resolveArtist(String name) async {
    final trimmed = name.trim();
    final cacheKey = InnerTubeParser.normalizedArtistName(trimmed);
    if (cacheKey.isEmpty) return null;
    if (_resolvedArtistCache.containsKey(cacheKey)) {
      return _resolvedArtistCache[cacheKey];
    }
    final items = await _fetchSearchCategory(
      trimmed,
      ytmusicArtistSearchParams,
      'artist',
      20,
    );
    final found = items
        .where(
          (item) =>
              item.kind == 'artist' &&
              item.pageType == 'MUSIC_PAGE_TYPE_ARTIST' &&
              (item.browseId?.trim().isNotEmpty ?? false) &&
              InnerTubeParser.isExactArtistMatch(item.title, trimmed),
        )
        .firstOrNull;
    if (_resolvedArtistCache.length > 32) _resolvedArtistCache.clear();
    _resolvedArtistCache[cacheKey] = found;
    return found;
  }

  // ---- Autoplay ----

  Future<JsonMap?> _postNext(
    String videoId, {
    String? playlistId,
    String? params,
  }) {
    final body = _webRemixContext()..['videoId'] = videoId;
    if (playlistId != null && playlistId.isNotEmpty) {
      body['playlistId'] = playlistId;
    }
    if (params != null && params.isNotEmpty) body['params'] = params;
    return _postMusic('next', body);
  }

  /// Recomendaciones ("A continuación") a ciegas con la radio
  /// automática RDAMVM + videoId: respaldo del autoplay en dos pasos.
  Future<List<MediaItem>> fetchRecommendations(
    String videoId, {
    int limit = 10,
  }) async {
    final root = await _postNext(videoId, playlistId: 'RDAMVM$videoId');
    if (root == null) return const <MediaItem>[];
    final panel = InnerTubeParser.upNextPanel(root);
    if (panel == null) return const <MediaItem>[];
    return InnerTubeParser.parsePlaylistPanelItems(
      panel,
      videoId: videoId,
      limit: limit,
    );
  }

  /// Autoplay real en dos pasos contra youtubei/v1/next: primero
  /// sin playlistId (rola actual + preview del automix), luego con
  /// el playlistId/params del automix. Si algo falla, cae en
  /// [fetchRecommendations]. Timeout global 20 s; el orden es el
  /// del servidor, no se baraja.
  Future<List<MediaItem>> fetchAutoplay(
    String videoId, {
    int limit = 15,
  }) async {
    try {
      return await _fetchAutoplayInner(
        videoId,
        limit,
      ).timeout(const Duration(seconds: 20));
    } catch (_) {
      return const <MediaItem>[];
    }
  }

  Future<List<MediaItem>> _fetchAutoplayInner(String videoId, int limit) async {
    final first = await _postNext(videoId);
    if (first == null) return fetchRecommendations(videoId, limit: limit);
    final panel = InnerTubeParser.upNextPanel(first);
    if (panel == null) return fetchRecommendations(videoId, limit: limit);
    final direct = InnerTubeParser.parsePlaylistPanelItems(
      panel,
      videoId: videoId,
      limit: limit,
    );
    if (direct.isNotEmpty) return direct;
    final automix = InnerTubeParser.findAutomixEndpoint(panel);
    if (automix == null) return fetchRecommendations(videoId, limit: limit);
    final second = await _postNext(
      videoId,
      playlistId: automix.playlistId,
      params: automix.params,
    );
    if (second == null) return fetchRecommendations(videoId, limit: limit);
    final autoplayPanel = InnerTubeParser.upNextPanel(second);
    if (autoplayPanel == null) {
      return fetchRecommendations(videoId, limit: limit);
    }
    final items = InnerTubeParser.parsePlaylistPanelItems(
      autoplayPanel,
      videoId: videoId,
      limit: limit,
    );
    if (items.isNotEmpty) return items;
    return fetchRecommendations(videoId, limit: limit);
  }

  // ---- Resolve de stream ----

  static bool _isLocalPath(String? url) {
    if (url == null) return false;
    return url.startsWith('file://') ||
        url.startsWith('content://') ||
        (url.startsWith('/') && !url.startsWith('//'));
  }

  static String? _extractVideoId(String? url) {
    if (url == null) return null;
    for (final pattern in <RegExp>[
      RegExp(r'[?&]v=([\w-]{6,})'),
      RegExp(r'youtu\.be/([\w-]{6,})'),
      RegExp(r'youtube\.com/shorts/([\w-]{6,})'),
    ]) {
      final match = pattern.firstMatch(url);
      if (match != null) return match.group(1);
    }
    return null;
  }

  /// Resuelve la URL directa de stream (audio o video progresivo)
  /// con VISIONOS ∥ ANDROID_VR en paralelo: gana la primera URL que
  /// pase el probe de bytes, como la fase 3.3 del Kotlin. Caché de
  /// 10 min, memoria de no-reproducible de 10 min y una sola
  /// resolución en vuelo por rola/tier.
  ///
  /// Devuelve null si ningún cliente dio URL (en Android ahí entraba
  /// yt-dlp; en Windows no hay ese peldaño todavía). Lanza
  /// [InnerTubeException] si la rola es local o no reproducible
  /// permanente (edad/borrada/región), para que la UI lo diga con su
  /// motivo en vez de quedarse cargando. [bitrateTier] es la
  /// escalera de itag del re-resolve en red lenta (0 normal, 1 bajo,
  /// 2 mínimo). [probe] se puede apagar en tests; en producción va
  /// encendido, igual que en Android.
  Future<String?> resolveStreamUrl(
    MediaItem media, {
    bool isVideo = false,
    int bitrateTier = 0,
    bool probe = true,
    bool preferAac = false,
  }) {
    if (media.id.startsWith('local:') || _isLocalPath(media.webpageUrl)) {
      throw const InnerTubeException('Local file, not a stream');
    }
    final baseKey = '${media.id}:${isVideo ? 'v' : 'a'}';
    final cacheKey = '$baseKey:t$bitrateTier${preferAac ? ':aac' : ''}';
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final verdict = _unplayable[baseKey];
    if (verdict != null && nowMs - verdict.atMs < _streamCacheTtlMs) {
      throw InnerTubeException(verdict.reason);
    }
    final cached = _streamCache[cacheKey];
    if (cached != null && nowMs - cached.atMs < _streamCacheTtlMs) {
      return Future<String?>.value(cached.url);
    }
    final inFlight = _inFlightResolves[cacheKey];
    if (inFlight != null) return inFlight;
    final future = _doResolveStreamUrl(
      media,
      isVideo: isVideo,
      bitrateTier: bitrateTier,
      probe: probe,
      preferAac: preferAac,
      baseKey: baseKey,
      cacheKey: cacheKey,
    );
    _inFlightResolves[cacheKey] = future;
    future.whenComplete(() {
      if (identical(_inFlightResolves[cacheKey], future)) {
        _inFlightResolves.remove(cacheKey);
      }
    }).ignore();
    return future;
  }

  /// Saca la URL cacheada de una rola (todos los tiers): el
  /// re-resolve tras un error a media rola tiene que resolver de
  /// nuevo, no devolver la misma URL muerta.
  void invalidateStreamCache(String videoId, {required bool isVideo}) {
    final prefix = '$videoId:${isVideo ? 'v' : 'a'}:';
    _streamCache.removeWhere((key, _) => key.startsWith(prefix));
  }

  Future<String?> _doResolveStreamUrl(
    MediaItem media, {
    required bool isVideo,
    required int bitrateTier,
    required bool probe,
    required bool preferAac,
    required String baseKey,
    required String cacheKey,
  }) async {
    final videoId = RegExp(r'^[\w-]{11}$').hasMatch(media.id)
        ? media.id
        : _extractVideoId(media.webpageUrl);
    if (videoId == null) {
      throw const InnerTubeException('sin videoId de YouTube');
    }
    try {
      String? url;
      try {
        url =
            await _resolveViaPlayerClients(
              videoId,
              isVideo: isVideo,
              bitrateTier: bitrateTier,
              probe: probe,
              preferAac: preferAac,
            ).timeout(
              const Duration(seconds: 25),
              onTimeout: () => throw const InnerTubeException(
                'resolve tardó demasiado (25 s)',
              ),
            );
      } on InnerTubeException catch (firstError) {
        if (firstError.message.startsWith('No reproducible')) rethrow;
        // Plan B (1.0.9+106): otro videoId de la misma canción
        // buscando título + artista. Si también falla, se lanza el
        // motivo real del primer intento, no un genérico.
        url = await _resolveViaSearchFallback(
          media,
          excludeVideoId: videoId,
          isVideo: isVideo,
          bitrateTier: bitrateTier,
          probe: probe,
          preferAac: preferAac,
        );
        if (url == null) rethrow;
      }
      if (url != null) {
        if (_streamCache.length > 32) _streamCache.clear();
        _streamCache[cacheKey] = (
          url: url,
          atMs: DateTime.now().millisecondsSinceEpoch,
        );
      }
      return url;
    } on InnerTubeException catch (e) {
      // Memoria de no-reproducible solo para el fallo permanente.
      if (e.message.startsWith('No reproducible')) {
        if (_unplayable.length > 32) _unplayable.clear();
        _unplayable[baseKey] = (
          reason: e.message,
          atMs: DateTime.now().millisecondsSinceEpoch,
        );
      }
      rethrow;
    }
  }

  Future<String?> _resolveViaSearchFallback(
    MediaItem media, {
    required String excludeVideoId,
    required bool isVideo,
    required int bitrateTier,
    required bool probe,
    required bool preferAac,
  }) async {
    final query = '${media.title} ${media.channel}'.trim();
    if (query.isEmpty) return null;
    try {
      final results = await searchYtmusicCategorized(query, limit: 10);
      final candidates = <String>[];
      for (final item in <MediaItem>[...results.songs, ...results.videos]) {
        if (item.id == excludeVideoId || candidates.contains(item.id)) {
          continue;
        }
        if (!RegExp(r'^[\w-]{11}$').hasMatch(item.id)) continue;
        candidates.add(item.id);
        if (candidates.length >= 3) break;
      }
      for (final candidate in candidates) {
        try {
          final url = await _resolveViaPlayerClients(
            candidate,
            isVideo: isVideo,
            bitrateTier: bitrateTier,
            probe: probe,
            preferAac: preferAac,
          ).timeout(const Duration(seconds: 20));
          if (url != null) return url;
        } catch (_) {
          // Siguiente candidato.
        }
      }
    } catch (_) {
      // La búsqueda también falló: manda el error original.
    }
    return null;
  }

  /// Resolve por clientes player (1.0.9+106). Primera pasada
  /// VISIONOS ∥ ANDROID_VR como siempre; si ninguno da URL usable,
  /// segunda pasada con visitorData (anti-bot, como CineMax) y
  /// clientes IOS/ANDROID de respaldo. Una URL que solo falla el
  /// probe ya NO se tira: se entrega como último recurso (el proxy
  /// de rangos cerrados la pide distinto que el probe y el error
  /// del motor, si lo hay, ya es visible). Si todo falla lanza con
  /// el motivo real por cliente.
  Future<String?> _resolveViaPlayerClients(
    String videoId, {
    required bool isVideo,
    required int bitrateTier,
    required bool probe,
    required bool preferAac,
  }) async {
    final details = <String>[];
    String? probeFailedUrl;

    Future<String?> pass(
      List<_PlayerClient> clients, {
      required String visitorData,
    }) async {
      final outcomes = await Future.wait<PlayerOutcome>(
        clients.map(
          (client) => _resolveViaPlayerClient(
            videoId,
            isVideo: isVideo,
            client: client,
            bitrateTier: bitrateTier,
            preferAac: preferAac,
            visitorData: visitorData,
          ),
        ),
      );
      for (var i = 0; i < clients.length; i++) {
        final outcome = outcomes[i];
        switch (outcome) {
          case PlayerUrl(:final url):
            if (!probe) return url;
            final result = await _probeStreamUrl(url, isVideo: isVideo);
            if (result.ok) return url;
            probeFailedUrl ??= url;
            details.add('${clients[i].clientName}: URL pero ${result.detail}');
          case PlayerNotPlayable(:final reason):
            throw InnerTubeException('No reproducible: $reason');
          case PlayerNoUrl(:final detail):
            details.add('${clients[i].clientName}: $detail');
        }
      }
      return null;
    }

    final first = await pass(const <_PlayerClient>[
      _visionOsClient,
      _androidVrClient,
    ], visitorData: _visitorData);
    if (first != null) return first;
    if (probeFailedUrl != null) return probeFailedUrl;

    final visitorData = await _fetchVisitorData();
    final second = await pass(const <_PlayerClient>[
      _visionOsClient,
      _androidVrClient,
      _iosClient,
      _androidClient,
    ], visitorData: visitorData);
    if (second != null) return second;
    if (probeFailedUrl != null) return probeFailedUrl;
    throw InnerTubeException(details.join(' · '));
  }

  Future<PlayerOutcome> _resolveViaPlayerClient(
    String videoId, {
    required bool isVideo,
    required _PlayerClient client,
    required int bitrateTier,
    required bool preferAac,
    required String visitorData,
  }) async {
    final body = <String, dynamic>{
      'context': <String, dynamic>{
        'client': <String, dynamic>{
          'clientName': client.clientName,
          'clientVersion': client.clientVersion,
          'deviceMake': client.deviceMake,
          'deviceModel': client.deviceModel,
          'osName': client.osName,
          'osVersion': client.osVersion,
          if (client.androidSdkVersion != null)
            'androidSdkVersion': client.androidSdkVersion,
          'hl': hl,
          'gl': gl,
          if (visitorData.isNotEmpty) 'visitorData': visitorData,
        },
      },
      'videoId': videoId,
      'contentCheckOk': true,
      'racyCheckOk': true,
      'playbackContext': <String, dynamic>{
        'contentPlaybackContext': <String, dynamic>{
          'html5Preference': 'HTML5_PREF_WANTS',
        },
      },
    };
    try {
      final response = await _dio.post<dynamic>(
        'https://www.youtube.com/youtubei/v1/player?key=$_youtubeiKey&prettyPrint=false',
        data: body,
        options: Options(
          headers: <String, String>{
            'Content-Type': 'application/json',
            'User-Agent': client.userAgent,
            if (client.xClientName != null)
              'X-YouTube-Client-Name': client.xClientName!,
            if (client.xClientVersion != null)
              'X-YouTube-Client-Version': client.xClientVersion!,
            if (visitorData.isNotEmpty) 'X-Goog-Visitor-Id': visitorData,
          },
          contentType: Headers.jsonContentType,
          responseType: ResponseType.json,
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );
      if (response.statusCode != 200) {
        return PlayerNoUrl('HTTP ${response.statusCode}');
      }
      final root = _decodeJsonMap(response.data);
      if (root == null) return const PlayerNoUrl('respuesta no-JSON');
      return InnerTubeParser.parsePlayerResponse(
        root,
        isVideo: isVideo,
        bitrateTier: bitrateTier,
        preferAac: preferAac,
      );
    } on DioException catch (e) {
      return PlayerNoUrl('red: ${e.type.name} ${e.message ?? ''}'.trim());
    }
  }

  /// Probe de bytes antes de darle la URL al reproductor: rango de
  /// hasta 1 MB (pasado el primer MB si el archivo es largo, que es
  /// donde algunas URLs cortan), headers del cliente creador, y se
  /// exigen 2xx + Content-Type de media + 4 KB reales leídos.
  Future<({bool ok, String detail})> _probeStreamUrl(
    String url, {
    required bool isVideo,
  }) async {
    const boundaryBytes = 1024 * 1024;
    const rangeBytes = 1024 * 1024;
    const readBytes = 4 * 1024;
    final contentLength = int.tryParse(
      RegExp(r'[?&]clen=(\d+)').firstMatch(url)?.group(1) ?? '',
    );
    final rangeStart =
        contentLength != null && contentLength > boundaryBytes + readBytes
        ? boundaryBytes
        : 0;
    var rangeEnd = rangeStart + rangeBytes - 1;
    if (contentLength != null && rangeEnd > contentLength - 1) {
      rangeEnd = contentLength - 1;
    }
    try {
      final response = await _dio.get<ResponseBody>(
        url,
        options: Options(
          headers: <String, String>{
            'Range': 'bytes=$rangeStart-$rangeEnd',
            ...streamClientHeaders(url),
          },
          responseType: ResponseType.stream,
          sendTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 5),
          validateStatus: (_) => true,
        ),
      );
      final code = response.statusCode ?? 0;
      final contentType =
          response.headers.value(Headers.contentTypeHeader) ?? '';
      final okType = isVideo
          ? contentType.startsWith('video/') ||
                contentType.contains('dash') ||
                contentType.contains('mpegurl') ||
                contentType.contains('mpd') ||
                contentType.contains('m3u8')
          : contentType.startsWith('audio/') ||
                contentType.startsWith('video/');
      final declaredLength = int.tryParse(
        response.headers.value(Headers.contentLengthHeader) ?? '',
      );
      final needBytes = declaredLength != null && declaredLength > 0
          ? (declaredLength < readBytes ? declaredLength : readBytes)
          : readBytes;
      var readTotal = 0;
      final body = response.data;
      if (body != null) {
        await for (final chunk in body.stream) {
          readTotal += chunk.length;
          if (readTotal >= needBytes) break;
        }
      }
      final ok = code >= 200 && code < 300 && okType && readTotal >= needBytes;
      return (
        ok: ok,
        detail:
            'probe HTTP $code, tipo ${contentType.isEmpty ? '?' : contentType}, '
            '$readTotal bytes',
      );
    } catch (e) {
      return (ok: false, detail: 'probe falló: $e');
    }
  }
}
