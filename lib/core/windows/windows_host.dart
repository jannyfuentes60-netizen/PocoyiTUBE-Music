/// Host de Windows de PocoyiTUBE Music: el mismo contrato que en
/// Android cumple el host Kotlin por MethodChannel
/// (`lib/core/channels/host_channel.dart`), implementado en Dart puro
/// sin ningún canal de plataforma.
///
/// - Reproductor: media_kit (MIT, libmpv) con la cola gestionada aquí
///   (orden de colección, similar al final, shuffle/repeat/like como
///   en `PlayerManager.kt` + `PlayerHost.kt`).
/// - Descargas: yt-dlp.exe + ffmpeg de Windows descargados en el
///   primer uso desde sus fuentes oficiales a AppData, con progreso
///   parseado, formatos MP3/M4A/OPUS/FLAC/WAV/MP4 y letra+portada
///   incrustadas como en Android (DownloadEmbedder).
/// - Biblioteca del usuario, layout del inicio, historial, likes,
///   carpeta de descargas y registro de descargas: JSON en AppData.
/// - Letras: lrc.red + LRCLIB + Unison en paralelo (los proveedores
///   HTTP gratuitos del Kotlin; YTM/InnerTubeX quedan fuera).
/// - Lo que Windows no tiene se dice honesto: sin Cast (solo la
///   salida del equipo), permisos concedidos (no existen), compartir
///   = copiar al portapapeles, installApk = error claro.
///
/// El cliente InnerTube (youtubei) vive en otro frente
/// (`innertube_client.dart`): aquí se consume por la interfaz
/// [WindowsInnertubeClient], inyectable. Sin cliente inyectado, las
/// funciones de red de YouTube Music devuelven vacío/error honesto y
/// el resto (biblioteca, descargas locales, letras) sigue andando.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart' as file_selector;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:path_provider/path_provider.dart' as path_provider;

import '../channels/host_channel.dart';
import 'innertube_client.dart';
import '../models/media.dart';

// ---------------------------------------------------------------------------
// Contrato con el cliente InnerTube (otro frente: innertube_client.dart)
// ---------------------------------------------------------------------------

/// URL de stream ya resuelta + los headers con los que hay que pedir
/// los bytes (los del cliente que creó la URL; googlevideo estrangula
/// o rechaza con 403 si no coinciden).
class WindowsResolvedStream {
  const WindowsResolvedStream({required this.url, this.httpHeaders});

  final String url;
  final Map<String, String>? httpHeaders;
}

/// Lo mínimo que esta capa espera del cliente InnerTube de Windows.
/// Espejo de los métodos de [HostChannel] que tocan youtubei.
///
/// Contrato de errores: lanzar (con motivo real) en vez de devolver
/// vacío en silencio, salvo donde el tipo ya admite null. En
/// [resolveStreamUrl], un fallo permanente (age gate, borrada,
/// región) debe empezar con `No reproducible` y un timeout global con
/// `timeout`: es la señal que usa el reproductor para no reintentar,
/// igual que en Android.
abstract interface class WindowsInnertubeClient {
  /// Secciones CRUDAS de FEmusic_home + FEmusic_charts (kind
  /// ytmShelf/ytmList). La composición Mornye (Top Picks, Recently
  /// Played…) la hace esta capa con historial/descargas/layout.
  Future<List<HomeSection>> getHomeSections();

  Future<List<RadioMix>> getRadioMixes();

  /// Canciones de un mix de Radio: una página, máx. 50.
  Future<List<MediaItem>> getRadioTracks(MediaItem item);

  Future<CategorizedSearchResults> searchCategorized(
    String query, {
    int limit = 40,
  });

  Future<List<String>> searchSuggestions(String query);

  Future<CollectionPageData?> getCollection(MediaItem item);

  Future<ArtistPageData?> getArtistPage(MediaItem item);

  /// Artista registrado por nombre exacto; null sin match exacto.
  Future<MediaItem?> resolveArtist(String name);

  /// Similares reales (radio RDAMVM) de una canción, en orden del
  /// servidor, sin la propia canción ni duplicados.
  Future<List<MediaItem>> fetchAutoplay(String videoId, {int limit = 15});

  /// URL directa reproducible de la canción/video. Null o throw si no
  /// se pudo; ver el contrato de errores de la interfaz.
  Future<WindowsResolvedStream?> resolveStreamUrl(
    MediaItem media, {
    bool isVideo = false,
  });

  /// Saca la URL cacheada de una canción: el re-resolve tras un error
  /// a media canción tiene que resolver de nuevo, no devolver la misma
  /// URL muerta.
  void invalidateStreamCache(String videoId, {required bool isVideo});
}

/// Adaptador del cliente InnerTube real (`innertube_client.dart`)
/// al contrato de esta capa. Los headers de cada URL salen de
/// [streamClientHeaders]: los del cliente que la creó.
class WindowsInnertubeAdapter implements WindowsInnertubeClient {
  WindowsInnertubeAdapter([InnerTubeClient? client])
    : _client =
          client ??
          InnerTubeClient(
            // iPhone: sesión YouTube desde Keychain (host Swift).
            // En Windows no hay login todavía: anónimo, como antes.
            authHeadersProvider: Platform.isIOS
                ? IosSessionChannel.youtubeAuthHeaders
                : null,
            onAuthRejected: Platform.isIOS
                ? () async {
                    await IosSessionChannel.disconnectYouTube();
                  }
                : null,
          );

  final InnerTubeClient _client;

  Future<List<MediaItem>> getAccountPlaylists() =>
      _client.getAccountPlaylists();

  Future<MediaItem> createAccountPlaylist(
    String title, {
    List<String> videoIds = const <String>[],
  }) => _client.createAccountPlaylist(title, videoIds: videoIds);

  Future<void> addToAccountPlaylist(String playlistId, List<String> videoIds) =>
      _client.addToAccountPlaylist(playlistId, videoIds);

  @override
  Future<List<HomeSection>> getHomeSections() => _client.getHomeSections();

  @override
  Future<List<RadioMix>> getRadioMixes() => _client.getRadioMixes();

  @override
  Future<List<MediaItem>> getRadioTracks(MediaItem item) =>
      _client.getRadioTracks(item);

  @override
  Future<CategorizedSearchResults> searchCategorized(
    String query, {
    int limit = 40,
  }) => _client.searchYtmusicCategorized(query, limit: limit);

  @override
  Future<List<String>> searchSuggestions(String query) =>
      _client.searchSuggestions(query);

  @override
  Future<CollectionPageData?> getCollection(MediaItem item) =>
      _client.getCollection(item);

  @override
  Future<ArtistPageData?> getArtistPage(MediaItem item) =>
      _client.getArtistPage(item);

  @override
  Future<MediaItem?> resolveArtist(String name) => _client.resolveArtist(name);

  @override
  Future<List<MediaItem>> fetchAutoplay(String videoId, {int limit = 15}) =>
      _client.fetchAutoplay(videoId, limit: limit);

  @override
  Future<WindowsResolvedStream?> resolveStreamUrl(
    MediaItem media, {
    bool isVideo = false,
  }) async {
    final url = await _client.resolveStreamUrl(
      media,
      isVideo: isVideo,
      // iPhone: AAC/m4a primero (Opus/WebM sospechoso en iOS).
      preferAac: Platform.isIOS,
    );
    if (url == null || url.isEmpty) return null;
    return WindowsResolvedStream(
      url: url,
      httpHeaders: streamClientHeaders(url),
    );
  }

  @override
  void invalidateStreamCache(String videoId, {required bool isVideo}) =>
      _client.invalidateStreamCache(videoId, isVideo: isVideo);
}

// ---------------------------------------------------------------------------
// Costuras inyectables (tests sin red, sin binarios y sin ventana)
// ---------------------------------------------------------------------------

/// Motor de reproducción mínimo. El real es media_kit/libmpv; los
/// tests meten uno falso y la cola se prueba entera sin audio.
abstract interface class WindowsPlayerEngine {
  Stream<bool> get playingStream;
  Stream<bool> get bufferingStream;

  /// true al llegar al final de la pista abierta.
  Stream<bool> get completedStream;
  Stream<String> get errorStream;

  Duration get position;
  Duration get duration;
  bool get playing;
  bool get buffering;

  /// Datos reales del stream/archivo que suena, si el motor los
  /// sabe. Null = no se saben (nunca se inventan).
  ({int? sampleRateHz, int? bitDepth, int? bitrateKbps})? get audioInfo;

  Future<void> open(String source, {Map<String, String>? httpHeaders});
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);

  /// Volumen 0..1 (como el contrato de la app).
  Future<void> setVolume(double volume);
  Future<void> setRate(double rate);

  /// Audio espacial propio (1.0.13+125): true = cross-feed +
  /// ensanchado en libmpv; false = sin filtro (apagado/sistema).
  Future<void> setSpatialAudio(bool enabled);
  Future<void> dispose();
}

/// Un proceso en curso (yt-dlp/ffmpeg) con su salida por líneas.
abstract interface class WindowsRunningProcess {
  /// stdout + stderr mezclados, línea a línea (yt-dlp escribe el
  /// progreso en stdout y los errores en stderr).
  Stream<String> get lines;
  Future<int> get exitCode;
  void kill();
}

/// Lanzador de procesos. El real usa `dart:io` Process.
abstract interface class WindowsProcessRunner {
  Future<WindowsRunningProcess> start(
    String executable,
    List<String> arguments,
  );
}

/// Respuesta HTTP mínima para las descargas de herramientas, letras
/// y portadas.
class WindowsHttpResponse {
  const WindowsHttpResponse({required this.statusCode, required this.bytes});

  final int statusCode;
  final List<int> bytes;

  bool get ok => statusCode >= 200 && statusCode < 300;
  String get text => utf8.decode(bytes, allowMalformed: true);
}

/// Cliente HTTP mínimo (GET). El real usa `dart:io` HttpClient.
abstract interface class WindowsHttpClient {
  Future<WindowsHttpResponse> get(
    Uri url, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
    void Function(int received, int? total)? onProgress,
  });
}

/// Carpetas del host. En Windows salen de path_provider +
/// %USERPROFILE%; en tests, de un temporal.
class WindowsPaths {
  const WindowsPaths({
    required this.appDataDir,
    required this.musicDir,
    required this.videosDir,
    required this.cacheDir,
  });

  /// AppData de la app: estado JSON, herramientas, registro.
  final String appDataDir;

  /// Carpeta Música del usuario (descargas de audio por defecto:
  /// `Music/PocoyiTUBE Music`).
  final String musicDir;

  /// Carpeta Videos del usuario (descargas de video por defecto:
  /// `Videos/PocoyiTUBE Music`, el Movies de Android).
  final String videosDir;

  /// Caché (actualizaciones, temporales de descarga).
  final String cacheDir;
}

/// Selector de carpeta de descargas. Null = el usuario canceló.
typedef WindowsFolderPicker = Future<String?> Function();

/// Copiar al portapapeles (compartir en Windows).
typedef WindowsClipboardWriter = Future<void> Function(String text);

// ---------------------------------------------------------------------------
// Ayudas puras (probables sin red ni binarios)
// ---------------------------------------------------------------------------

/// Cola inicial de un tap, espejo de `PlayerHost.playStream`:
/// - búsqueda o sin contexto: solo la canción (lo similar entra por
///   autoplay detrás).
/// - colección en orden (álbum/playlist/artista): la canción + TODAS
///   las que siguen en la colección, en su orden, sin tope.
/// - resto: la canción + las siguientes de su lista, máx. 10 de
///   respaldo.
/// Las colecciones (browseId) nunca entran como pista.
List<MediaItem> windowsQueueItems(
  MediaItem item,
  List<MediaItem> queueContext, {
  required bool fromSearch,
  required bool orderedCollection,
}) {
  if (queueContext.isEmpty || fromSearch) return <MediaItem>[item];
  final found = queueContext.indexWhere((entry) => entry.id == item.id);
  final startIndex = found >= 0 ? found : 0;
  final rest = queueContext
      .skip(startIndex + 1)
      .where((entry) => entry.browseId == null && entry.id != item.id);
  return <MediaItem>[item, ...(orderedCollection ? rest : rest.take(10))];
}

/// Ids de sección del inicio en orden de fábrica (Edit Home).
const List<String> windowsHomeSectionIds = <String>[
  'topPicks',
  'recentlyPlayed',
  'quickPlay',
  'recentlyAdded',
  'recommended',
];

/// Layout guardado (`-id` = oculta) a entradas ordenadas: ids
/// desconocidos fuera, los que faltan se añaden visibles al final.
/// Espejo de `parseHomeLayout` en Kotlin.
List<({String id, bool visible})> parseWindowsHomeLayout(List<String> raw) {
  final parsed = <({String id, bool visible})>[];
  for (final token in raw) {
    final hidden = token.startsWith('-');
    final id = hidden ? token.substring(1) : token;
    if (windowsHomeSectionIds.contains(id) &&
        !parsed.any((entry) => entry.id == id)) {
      parsed.add((id: id, visible: !hidden));
    }
  }
  return <({String id, bool visible})>[
    ...parsed,
    for (final id in windowsHomeSectionIds)
      if (!parsed.any((entry) => entry.id == id)) (id: id, visible: true),
  ];
}

/// Composición del inicio estilo Mornye (port de `HomeComposer.kt`):
/// Top Picks (mixes intercalado con Biblioteca), Recently Played
/// (historial real), Quick play (9, rotación diaria), Añadidos
/// recientemente y Recommended (feed reordenado por canales del
/// historial, máx. 3 por artista), en el orden visible del layout, y
/// después las estanterías de YT Music en orden del servidor sin
/// repetir la usada en Top Picks. Solo datos reales; sección sin
/// contenido no deja hueco.
List<HomeSection> composeWindowsHomeSections({
  required List<HomeSection> ytmSections,
  required List<MediaItem> history,
  required List<DownloadEntity> downloads,
  required List<({String id, bool visible})> layout,
  int? nowMs,
}) {
  final completed =
      downloads
          .where(
            (d) =>
                d.status == 'COMPLETED' &&
                ((d.filePath?.isNotEmpty ?? false) ||
                    (d.fileUri?.isNotEmpty ?? false)),
          )
          .toList()
        ..sort((a, b) => (b.createdAtMs ?? 0).compareTo(a.createdAtMs ?? 0));

  MediaItem localItem(DownloadEntity entity) => MediaItem(
    id: 'local:${entity.id}',
    title: entity.title,
    channel: entity.channel,
    thumbnailUrl: entity.thumbnailUrl,
    webpageUrl: entity.filePath ?? entity.fileUri,
    isLocal: true,
    explicit: entity.explicit,
    artistBrowseId: entity.artistBrowseId,
    albumBrowseId: entity.albumBrowseId,
    albumTitle: entity.albumTitle,
    durationMs: entity.durationMs,
  );

  MediaItem? historyItem(MediaItem item) {
    if (!item.id.startsWith('local:')) return item;
    final entity = completed
        .where((d) => 'local:${d.id}' == item.id)
        .firstOrNull;
    return entity == null ? null : localItem(entity);
  }

  final mixesSection =
      ytmSections
          .where((s) => !s.isList && s.title.toLowerCase().contains('mix'))
          .firstOrNull ??
      ytmSections.where((s) => !s.isList).firstOrNull;
  final topPicks = <MediaItem>[];
  {
    final streams = (mixesSection?.items ?? const <MediaItem>[])
        .where((item) => item.browseId == null)
        .take(8)
        .toList();
    final library = completed.take(3).map(localItem).toList();
    var libIdx = 0;
    for (var i = 0; i < streams.length; i++) {
      topPicks.add(streams[i]);
      if ((i + 1) % 2 == 0 && libIdx < library.length) {
        topPicks.add(library[libIdx++]);
      }
    }
    while (libIdx < library.length) {
      topPicks.add(library[libIdx++]);
    }
  }

  final recentlyPlayed = history
      .map(historyItem)
      .whereType<MediaItem>()
      .take(10)
      .toList();

  final quickPlay = <MediaItem>[];
  {
    final pool = <MediaItem>[
      ...completed.map(localItem),
      ...(ytmSections.where((s) => !s.isList).firstOrNull?.items ??
              const <MediaItem>[])
          .where((item) => item.browseId == null),
    ];
    if (pool.isNotEmpty) {
      final day = (nowMs ?? DateTime.now().millisecondsSinceEpoch) ~/ 86400000;
      final start = (day * 31) % pool.length;
      final seen = <String>{};
      for (var i = 0; i < 9; i++) {
        final item = pool[(start + i) % pool.length];
        if (seen.add(item.id)) quickPlay.add(item);
      }
    }
  }

  final recentlyAdded = completed.take(10).map(localItem).toList();

  final recommended = <MediaItem>[];
  {
    final channelScore = <String, int>{};
    for (final item in history) {
      channelScore[item.channel] = (channelScore[item.channel] ?? 0) + 1;
    }
    bool isVideoSection(String title) {
      final lower = title.toLowerCase();
      return lower.contains('video') || lower.contains('vídeo');
    }

    final seen = <String>{};
    final pool = <MediaItem>[
      for (final section in ytmSections)
        if (!isVideoSection(section.title))
          for (final item in section.items)
            if (item.browseId == null && seen.add(item.id)) item,
    ];
    final order = <String, int>{
      for (var i = 0; i < pool.length; i++) pool[i].id: i,
    };
    pool.sort((a, b) {
      final byScore = (channelScore[b.channel] ?? 0).compareTo(
        channelScore[a.channel] ?? 0,
      );
      return byScore != 0 ? byScore : order[a.id]!.compareTo(order[b.id]!);
    });
    final perArtist = <String, int>{};
    for (final item in pool) {
      if (recommended.length >= 12) break;
      final count = perArtist[item.channel] ?? 0;
      if (count >= 3) continue;
      perArtist[item.channel] = count + 1;
      recommended.add(item);
    }
  }

  final curated = <String, HomeSection>{
    'topPicks': HomeSection(
      title: 'Top Picks for You',
      items: topPicks,
      source: '',
      kind: 'topPicks',
    ),
    'recentlyPlayed': HomeSection(
      title: 'Recently Played',
      items: recentlyPlayed,
      source: '',
      kind: 'recentlyPlayed',
    ),
    'quickPlay': HomeSection(
      title: 'Quick play',
      items: quickPlay,
      source: '',
      kind: 'quickPlay',
    ),
    'recentlyAdded': HomeSection(
      title: 'Añadidos recientemente',
      items: recentlyAdded,
      source: '',
      kind: 'recentlyAdded',
    ),
    'recommended': HomeSection(
      title: 'Recommended for you',
      items: recommended,
      source: '',
      kind: 'recommended',
    ),
  };

  final out = <HomeSection>[];
  for (final entry in layout) {
    if (!entry.visible) continue;
    final section = curated[entry.id];
    if (section != null && section.items.isNotEmpty) out.add(section);
  }
  for (final section in ytmSections) {
    if (identical(section, mixesSection)) continue;
    out.add(
      HomeSection(
        title: section.title,
        items: section.items,
        source: section.source,
        isList: section.isList,
        kind: section.isList ? 'ytmList' : 'ytmShelf',
      ),
    );
  }
  return out;
}

/// Nombre de archivo seguro desde el título (espejo de
/// `sanitizeFileBaseName` + reglas de Windows: sin caracteres
/// prohibidos, sin punto/espacio final, sin nombres reservados).
String? sanitizeWindowsFileBaseName(String? raw) {
  if (raw == null) return null;
  var cleaned = raw
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  cleaned = cleaned.replaceAll(RegExp(r'[. ]+$'), '');
  if (cleaned.length > 80) {
    cleaned = cleaned.substring(0, 80).trim().replaceAll(RegExp(r'[. ]+$'), '');
  }
  if (cleaned.isEmpty) return null;
  const reserved = <String>{
    'CON',
    'PRN',
    'AUX',
    'NUL',
    'COM1',
    'COM2',
    'COM3',
    'COM4',
    'COM5',
    'COM6',
    'COM7',
    'COM8',
    'COM9',
    'LPT1',
    'LPT2',
    'LPT3',
    'LPT4',
    'LPT5',
    'LPT6',
    'LPT7',
    'LPT8',
    'LPT9',
  };
  if (reserved.contains(cleaned.toUpperCase())) cleaned = '$cleaned (canción)';
  return cleaned;
}

/// Argumentos de yt-dlp para una descarga, espejo de
/// `buildDownloadRequest` en Kotlin (sin pin de cliente, fragmentos
/// concurrentes, calidad por formato, FLAC con su profundidad) más
/// WAV, que Android no ofrece pero la hoja de Windows sí puede
/// pedir. La salida va a staging con nombre fijo por descarga; el
/// nombre final lo pone esta capa al publicar.
List<String> buildWindowsYtDlpArgs({
  required String url,
  required String outputTemplate,
  required String ffmpegDir,
  required bool isVideo,
  required String audioFormat,
  required String audioBitrate,
  required int? videoHeight,
  required int flacBitDepth,
}) {
  final format = audioFormat.toUpperCase();
  final args = <String>[
    '--no-playlist',
    '--no-warnings',
    '--newline',
    '--progress',
    '--concurrent-fragments',
    '4',
    '--buffer-size',
    '1M',
    '--ffmpeg-location',
    ffmpegDir,
  ];
  if (isVideo) {
    final selector = videoHeight != null
        ? 'bestvideo[height<=$videoHeight]+bestaudio/'
              'best[height<=$videoHeight]/best'
        : 'bestvideo+bestaudio/best';
    args.addAll(<String>['-f', selector, '--merge-output-format', 'mp4']);
  } else {
    final ext = switch (format) {
      'M4A' => 'm4a',
      'OPUS' => 'opus',
      'FLAC' => 'flac',
      'WAV' => 'wav',
      _ => 'mp3',
    };
    args.addAll(<String>['-f', 'bestaudio/best', '-x', '--audio-format', ext]);
    if (format == 'FLAC') {
      final ppArgs = switch (flacBitDepth) {
        24 => '-sample_fmt s32 -bits_per_raw_sample 24',
        32 => '-sample_fmt s32 -bits_per_raw_sample 32 -strict experimental',
        _ => '-sample_fmt s16',
      };
      args.addAll(<String>['--postprocessor-args', 'ffmpeg:$ppArgs']);
    } else if (format != 'WAV') {
      final quality = switch (audioBitrate) {
        '256' => '2',
        '192' => '5',
        '128' => '7',
        _ => '0',
      };
      args.addAll(<String>['--audio-quality', quality]);
    }
  }
  args.addAll(<String>['-o', outputTemplate, url]);
  return args;
}

/// Argumentos de yt-dlp para RESOLVER la URL de reproducción
/// (respaldo cuando InnerTube no da URL: LOGIN_REQUIRED/bloqueo
/// anti-bot del cliente). `--dump-single-json` trae la URL directa
/// y los http_headers con los que hay que pedirla. Sin pin de
/// cliente: yt-dlp elige y descifra solo, como en las descargas.
List<String> buildWindowsYtDlpResolveArgs({
  required String url,
  required bool isVideo,
}) {
  return <String>[
    '--no-playlist',
    '--no-warnings',
    '--no-progress',
    // Resolve de reproducción: sin reintentos largos por defecto
    // (yt-dlp reintenta 10 veces y la canción se queda "cargando").
    '--socket-timeout',
    '10',
    '--retries',
    '2',
    '--extractor-retries',
    '1',
    '--dump-single-json',
    '-f',
    isVideo ? 'best[height<=720][acodec!=none]/best' : 'bestaudio/best',
    url,
  ];
}

/// URL + headers del JSON de `yt-dlp --dump-single-json`. Con un
/// solo formato elegido la URL va en `url` y los headers en
/// `http_headers`; con formatos pedidos (video+audio separados)
/// va en `requested_formats`. Null si el JSON no trae URL usable.
WindowsResolvedStream? parseWindowsYtDlpResolveJson(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  Map<String, String>? headersOf(Object? raw) {
    if (raw is! Map || raw.isEmpty) return null;
    return <String, String>{
      for (final entry in raw.entries)
        if (entry.value != null) '${entry.key}': '${entry.value}',
    };
  }

  String? urlOf(Map<dynamic, dynamic> map) {
    final url = map['url'];
    return url is String && url.startsWith('http') ? url : null;
  }

  final direct = urlOf(decoded);
  if (direct != null) {
    return WindowsResolvedStream(
      url: direct,
      httpHeaders: headersOf(decoded['http_headers']),
    );
  }
  final requested = decoded['requested_formats'];
  if (requested is List) {
    for (final raw in requested) {
      if (raw is Map) {
        final url = urlOf(raw);
        if (url != null) {
          return WindowsResolvedStream(
            url: url,
            httpHeaders: headersOf(raw['http_headers']),
          );
        }
      }
    }
  }
  return null;
}

/// Progreso de una línea de yt-dlp (`[download]  42.3% of ...`).
/// Null si la línea no es de progreso. La conversión de ffmpeg
/// (`[ExtractAudio]`, `[Merger]`) cuenta como 99: el 100 solo se
/// enseña al publicar, igual que en Android.
int? parseWindowsYtDlpProgress(String line) {
  final match = RegExp(r'\[download\]\s+(\d+(?:\.\d+)?)%').firstMatch(line);
  if (match != null) {
    final value = double.tryParse(match.group(1)!) ?? 0;
    return value.clamp(0, 99).round();
  }
  if (line.contains('[ExtractAudio]') ||
      line.contains('[Merger]') ||
      line.contains('[VideoConvertor]')) {
    return 99;
  }
  return null;
}

/// Extrae UNA entrada de un ZIP en memoria (stored o deflate), sin
/// paquete `archive`: el zip de ffmpeg de gyan.dev pesa ~113 MB y
/// solo hacen falta `bin/ffmpeg.exe` y `bin/ffprobe.exe`. Devuelve
/// null si la entrada no está o el zip no se entiende.
List<int>? extractWindowsZipEntry(List<int> zip, String entrySuffix) {
  final bytes = zip is Uint8List ? zip : Uint8List.fromList(zip);
  final data = ByteData.sublistView(bytes);
  // End of central directory: firma PK\x05\x06, buscar desde el final.
  var eocd = -1;
  for (
    var i = bytes.length - 22;
    i >= 0 && i >= bytes.length - 22 - 65536;
    i--
  ) {
    if (data.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) return null;
  final count = data.getUint16(eocd + 10, Endian.little);
  var offset = data.getUint32(eocd + 16, Endian.little);
  for (var entry = 0; entry < count; entry++) {
    if (offset + 46 > bytes.length ||
        data.getUint32(offset, Endian.little) != 0x02014b50) {
      return null;
    }
    final method = data.getUint16(offset + 10, Endian.little);
    final compressedSize = data.getUint32(offset + 20, Endian.little);
    final nameLength = data.getUint16(offset + 28, Endian.little);
    final extraLength = data.getUint16(offset + 30, Endian.little);
    final commentLength = data.getUint16(offset + 32, Endian.little);
    final localOffset = data.getUint32(offset + 42, Endian.little);
    final name = utf8.decode(
      bytes.sublist(offset + 46, offset + 46 + nameLength),
      allowMalformed: true,
    );
    if (name.replaceAll('\\', '/').endsWith(entrySuffix)) {
      if (localOffset + 30 > bytes.length ||
          data.getUint32(localOffset, Endian.little) != 0x04034b50) {
        return null;
      }
      final localNameLength = data.getUint16(localOffset + 26, Endian.little);
      final localExtraLength = data.getUint16(localOffset + 28, Endian.little);
      final start = localOffset + 30 + localNameLength + localExtraLength;
      final end = start + compressedSize;
      if (end > bytes.length) return null;
      final compressed = bytes.sublist(start, end);
      return switch (method) {
        0 => compressed,
        8 => ZLibDecoder(raw: true).convert(compressed),
        _ => null,
      };
    }
    offset += 46 + nameLength + extraLength + commentLength;
  }
  return null;
}

// ---- Letras: parseo puro (espejo de YoutubeDlRepository.kt) ----

const Map<String, String> _diacritics = <String, String>{
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'ã': 'a',
  'å': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ø': 'o',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ý': 'y',
  'ÿ': 'y',
  'ñ': 'n',
  'ç': 'c',
  'ß': 'ss',
  'æ': 'ae',
  'œ': 'oe',
};

/// Minúsculas sin acentos y solo letras/dígitos/espacios: la
/// comparación de grabación de lrc.red (BitChord vía Kotlin).
String normalizeWindowsLyricText(String value) {
  final buffer = StringBuffer();
  for (final rune in value.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    final folded = _diacritics[char] ?? char;
    for (final foldedRune in folded.runes) {
      final isAlnum =
          (foldedRune >= 0x61 && foldedRune <= 0x7A) ||
          (foldedRune >= 0x30 && foldedRune <= 0x39) ||
          foldedRune > 0x7F;
      buffer.write(isAlnum ? String.fromCharCode(foldedRune) : ' ');
    }
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

final RegExp _titleNoise = RegExp(
  r'\((?:from|feat\.?|official|lyrical|video|audio|remix)[^)]*\)|\[[^]]*]|'
  r'\b(?:official (?:video|audio|music video)|lyrical|full song|4k video)\b',
  caseSensitive: false,
);

/// Limpieza de título ruidoso de YouTube para buscar la letra.
String cleanWindowsTrackTitle(String title) {
  final cleaned = title
      .replaceAll(_titleNoise, ' ')
      .split(' | ')
      .first
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return cleaned.isEmpty ? title : cleaned;
}

const Set<String> _versionWords = <String>{
  'live',
  'remix',
  'remixed',
  'mix',
  'acoustic',
  'unplugged',
  'instrumental',
  'karaoke',
  'cappella',
  'acapella',
  'demo',
  'edit',
  'version',
  'cover',
  'sped',
  'slowed',
  'reverb',
  'nightcore',
  'lofi',
  'orchestral',
  'extended',
};

String _coreTitle(String title) {
  final noBracket = title
      .replaceAll(RegExp(r'[(\[][^)\]]*[)\]]'), ' ')
      .split(' - ')
      .first;
  final core = normalizeWindowsLyricText(noBracket);
  return core.isEmpty ? normalizeWindowsLyricText(title) : core;
}

Set<String> _versionWordsOf(String title) {
  final extras = <String>[
    for (final match in RegExp(r'[(\[][^)\]]*[)\]]').allMatches(title))
      match.group(0)!,
    if (title.contains(' - ')) title.split(' - ').skip(1).join(' - '),
  ].join(' ');
  return normalizeWindowsLyricText(extras)
      .split(' ')
      .where(_versionWords.contains)
      .toSet();
}

Set<String> _splitArtists(String artist) => artist
    .split(
      RegExp(
        r'\s*(?:,|&|;|/|\s+and\s+|\s+x\s+|\s+with\s+|\s+feat\.?\s+|\s+ft\.?\s+)\s*',
        caseSensitive: false,
      ),
    )
    .map(normalizeWindowsLyricText)
    .where((name) => name.isNotEmpty)
    .toSet();

/// ¿El hit es la misma grabación? Título base igual, mismas
/// palabras de versión y al menos un artista compartido.
bool windowsSameRecording(
  String hitTitle,
  String title,
  String hitArtist,
  String artist,
) {
  if (_coreTitle(hitTitle) != _coreTitle(title)) return false;
  final hitVersions = _versionWordsOf(hitTitle);
  final versions = _versionWordsOf(title);
  if (hitVersions.length != versions.length ||
      !hitVersions.containsAll(versions)) {
    return false;
  }
  final wanted = _splitArtists(artist);
  if (wanted.isEmpty) return true;
  return _splitArtists(hitArtist).any(wanted.contains);
}

final RegExp _lrcStamp = RegExp(r'\[(\d{1,2}):(\d{2})[.:](\d{2,3})\]');
final RegExp _lrcWordStamp = RegExp(r'<(\d{1,3}):(\d{2})[.:](\d{2,3})>');

int _lrcMs(String minutes, String seconds, String fraction) {
  final fractionMs = switch (fraction.length) {
    2 => int.parse(fraction) * 10,
    3 => int.parse(fraction),
    _ => 0,
  };
  return int.parse(minutes) * 60000 + int.parse(seconds) * 1000 + fractionMs;
}

/// LRC por línea, varios stamps por línea (coro repetido) y stamps
/// de palabra `<mm:ss.xx>` (enhanced A2) agrupados en palabras. El
/// fin de cada palabra es el inicio de la siguiente; sin timing de
/// palabra, la línea va SIN palabras (nunca se inventan tiempos).
List<LyricLine> parseWindowsLrc(String lrc) {
  final raw = <({int startMs, String text, List<LyricWord> words})>[];
  for (final line in lrc.split('\n')) {
    final stamps = _lrcStamp.allMatches(line).toList();
    if (stamps.isEmpty) continue;
    final body = line.substring(stamps.last.end);
    final text = body.replaceAll(_lrcWordStamp, '').trim();
    if (text.isEmpty) continue;
    final words = _parseLrcWords(body);
    for (final match in stamps) {
      raw.add((
        startMs: _lrcMs(match.group(1)!, match.group(2)!, match.group(3)!),
        text: text,
        words: words,
      ));
    }
  }
  raw.sort((a, b) => a.startMs.compareTo(b.startMs));
  return <LyricLine>[
    for (var i = 0; i < raw.length; i++)
      LyricLine(
        text: raw[i].text,
        startMs: raw[i].startMs,
        endMs: i + 1 < raw.length ? raw[i + 1].startMs : null,
        words: <LyricWord>[
          for (var w = 0; w < raw[i].words.length; w++)
            LyricWord(
              text: raw[i].words[w].text,
              startMs: raw[i].words[w].startMs,
              endMs: math.max(
                w + 1 < raw[i].words.length
                    ? raw[i].words[w + 1].startMs
                    : (i + 1 < raw.length
                          ? raw[i + 1].startMs
                          : raw[i].words[w].startMs),
                raw[i].words[w].startMs + 100,
              ),
            ),
        ],
      ),
  ];
}

List<LyricWord> _parseLrcWords(String body) {
  final marks = _lrcWordStamp.allMatches(body).toList();
  if (marks.isEmpty) return const <LyricWord>[];
  final runs = <({int startMs, String text})>[
    for (var i = 0; i < marks.length; i++)
      (
        startMs: _lrcMs(
          marks[i].group(1)!,
          marks[i].group(2)!,
          marks[i].group(3)!,
        ),
        text: body.substring(
          marks[i].end,
          i + 1 < marks.length ? marks[i + 1].start : body.length,
        ),
      ),
  ];
  final words = <LyricWord>[];
  final current = StringBuffer();
  var currentStart = 0;
  var started = false;
  void flush(int endMs) {
    final text = current.toString().trim();
    current.clear();
    if (text.isNotEmpty && started) {
      words.add(LyricWord(text: text, startMs: currentStart, endMs: endMs));
    }
    started = false;
  }

  for (var i = 0; i < runs.length; i++) {
    final run = runs[i];
    if (run.text.trim().isEmpty) continue;
    if (RegExp(r'^\s').hasMatch(run.text) && started) flush(run.startMs);
    if (!started) {
      currentStart = run.startMs;
      started = true;
    }
    current.write(run.text.trim());
    if (RegExp(r'\s$').hasMatch(run.text)) {
      flush(i + 1 < runs.length ? runs[i + 1].startMs : run.startMs);
    }
  }
  flush(runs.last.startMs + 1000);
  return words;
}

/// Reloj TTML: `27.395`, `1:05.20`, `1:02:03.4`, o con `s`/`ms`.
int? parseWindowsTtmlTime(String? value) {
  final raw = value?.trim() ?? '';
  if (raw.isEmpty) return null;
  if (raw.endsWith('ms')) {
    return double.tryParse(raw.substring(0, raw.length - 2))?.toInt();
  }
  final stripped = raw.endsWith('s') ? raw.substring(0, raw.length - 1) : raw;
  final parts = stripped.split(':');
  double? seconds;
  if (parts.length == 1) {
    seconds = double.tryParse(parts[0]);
  } else if (parts.length == 2) {
    final minutes = double.tryParse(parts[0]);
    final secs = double.tryParse(parts[1]);
    if (minutes != null && secs != null) seconds = minutes * 60 + secs;
  } else if (parts.length == 3) {
    final hours = double.tryParse(parts[0]);
    final minutes = double.tryParse(parts[1]);
    final secs = double.tryParse(parts[2]);
    if (hours != null && minutes != null && secs != null) {
      seconds = hours * 3600 + minutes * 60 + secs;
    }
  }
  return seconds == null ? null : (seconds * 1000).toInt();
}

String _xmlUnescape(String text) => text
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAllMapped(
      RegExp(r'&#(\d+);'),
      (match) => String.fromCharCode(int.parse(match.group(1)!)),
    )
    .replaceAll('&amp;', '&');

String? _xmlAttr(String attrs, String name) {
  final match = RegExp('${RegExp.escape(name)}\\s*=\\s*"([^"]*)"')
      .firstMatch(attrs);
  return match?.group(1);
}

/// TTML de Apple (lrc.red/Unison): `<p>` por línea, `<span
/// begin/end>` por sílaba; sílabas pegadas sin espacio = una palabra
/// con sus sílabas. `ttm:agent` = cantante (identificador, no
/// nombre), `ttm:role="x-bg"` = voces traseras. Sin parser XML de
/// paquete: el TTML de estos proveedores es plano y regular.
List<LyricLine> parseWindowsTtml(String ttml) {
  final lines = <LyricLine>[];
  final paragraphPattern = RegExp(r'<p\b([^>]*)>(.*?)</p>', dotAll: true);
  for (final paragraph in paragraphPattern.allMatches(ttml)) {
    final attrs = paragraph.group(1)!;
    final inner = paragraph.group(2)!;
    final agent = _xmlAttr(attrs, 'ttm:agent') ?? _xmlAttr(attrs, 'agent');
    final background = _ttmlBackground(inner);
    final words = _mergeTtmlWords(_ttmlPieces(inner));
    if (words.isEmpty) {
      final text = _xmlUnescape(inner.replaceAll(RegExp(r'<[^>]+>'), ''))
          .trim();
      final begin = parseWindowsTtmlTime(_xmlAttr(attrs, 'begin'));
      if (text.isEmpty || begin == null) continue;
      final end = parseWindowsTtmlTime(_xmlAttr(attrs, 'end'));
      lines.add(
        LyricLine(
          text: text,
          startMs: begin,
          endMs: end != null && end > begin ? end : null,
          singer: agent,
          background: background,
        ),
      );
      continue;
    }
    final begin = parseWindowsTtmlTime(_xmlAttr(attrs, 'begin'));
    lines.add(
      LyricLine(
        text: words.map((word) => word.text).join(' '),
        startMs: math.min(begin ?? words.first.startMs, words.first.startMs),
        endMs: parseWindowsTtmlTime(_xmlAttr(attrs, 'end')),
        words: words,
        singer: agent,
        background: background,
      ),
    );
  }
  lines.sort((a, b) => a.startMs.compareTo(b.startMs));
  return <LyricLine>[
    for (var i = 0; i < lines.length; i++)
      LyricLine(
        text: lines[i].text,
        startMs: lines[i].startMs,
        endMs:
            lines[i].endMs ??
            (i + 1 < lines.length ? lines[i + 1].startMs : null),
        words: lines[i].words,
        singer: lines[i].singer,
        background: lines[i].background,
      ),
  ];
}

String? _ttmlBackground(String inner) {
  final parts = <String>[];
  final pattern = RegExp(
    r'<span\b[^>]*ttm:role\s*=\s*"x-bg"[^>]*>(.*?)</span>',
    dotAll: true,
  );
  for (final match in pattern.allMatches(inner)) {
    final text = _xmlUnescape(
      match.group(1)!.replaceAll(RegExp(r'<[^>]+>'), ''),
    ).trim();
    if (text.isNotEmpty) parts.add(text);
  }
  return parts.isEmpty ? null : parts.join(' ');
}

typedef _TtmlPiece = ({String text, int? startMs, int? endMs});

List<_TtmlPiece> _ttmlPieces(String inner) {
  final pieces = <_TtmlPiece>[];
  final tokenPattern = RegExp(
    r'<span\b([^>]*)>|</span\s*>|[^<]+',
    dotAll: true,
  );
  // Pila de spans abiertos: (rol, begin, end, tieneHijoConTiempo,
  // texto acumulado). Solo las hojas con tiempo son piezas; el
  // texto suelto fuera de span es separador.
  final stack =
      <
        ({
          String role,
          int? begin,
          int? end,
          bool hasTimedChild,
          StringBuffer text,
        })
      >[];
  void closeSpan() {
    if (stack.isEmpty) return;
    final span = stack.removeLast();
    final skipped =
        span.role == 'x-translation' ||
        span.role == 'x-roman' ||
        span.role == 'x-bg';
    if (!skipped &&
        span.begin != null &&
        span.end != null &&
        !span.hasTimedChild) {
      pieces.add((
        text: _xmlUnescape(span.text.toString()),
        startMs: span.begin,
        endMs: span.end,
      ));
      if (stack.isNotEmpty) {
        final parent = stack.removeLast();
        stack.add((
          role: parent.role,
          begin: parent.begin,
          end: parent.end,
          hasTimedChild: true,
          text: parent.text,
        ));
      }
    } else if (stack.isNotEmpty) {
      stack.last.text.write(span.text);
    }
  }

  for (final token in tokenPattern.allMatches(inner)) {
    final text = token.group(0)!;
    if (text.startsWith('<span')) {
      final attrs = token.group(1) ?? '';
      stack.add((
        role: _xmlAttr(attrs, 'ttm:role') ?? '',
        begin: parseWindowsTtmlTime(_xmlAttr(attrs, 'begin')),
        end: parseWindowsTtmlTime(_xmlAttr(attrs, 'end')),
        hasTimedChild: false,
        text: StringBuffer(),
      ));
    } else if (text.startsWith('</span')) {
      closeSpan();
    } else if (stack.isNotEmpty) {
      stack.last.text.write(text);
    } else if (text.isNotEmpty) {
      pieces.add((text: _xmlUnescape(text), startMs: null, endMs: null));
    }
  }
  while (stack.isNotEmpty) {
    closeSpan();
  }
  return pieces;
}

List<LyricWord> _mergeTtmlWords(List<_TtmlPiece> pieces) {
  final words = <LyricWord>[];
  final current = StringBuffer();
  final currentPieces = <LyricWord>[];
  var currentHasUntimed = false;
  var start = 0;
  var end = 0;
  var timed = false;
  void flush() {
    final text = current.toString().trim();
    current.clear();
    if (text.isNotEmpty && timed) {
      words.add(
        LyricWord(
          text: text,
          startMs: start,
          endMs: end,
          syllables: currentPieces.length >= 2 && !currentHasUntimed
              ? List<LyricWord>.of(currentPieces)
              : const <LyricWord>[],
        ),
      );
    }
    currentPieces.clear();
    currentHasUntimed = false;
    timed = false;
  }

  for (final piece in pieces) {
    if (piece.startMs == null) {
      if (piece.text.trim().isEmpty) {
        flush();
      } else if (timed) {
        current.write(piece.text);
        currentHasUntimed = true;
      }
      continue;
    }
    if (piece.text.trim().isEmpty) continue;
    if (RegExp(r'^\s').hasMatch(piece.text)) flush();
    if (current.isEmpty) start = piece.startMs!;
    current.write(piece.text.trim());
    currentPieces.add(
      LyricWord(
        text: piece.text.trim(),
        startMs: piece.startMs!,
        endMs: piece.endMs!,
      ),
    );
    end = piece.endMs!;
    timed = true;
    if (RegExp(r'\s$').hasMatch(piece.text)) flush();
  }
  flush();
  return words;
}

/// Normaliza intervalos (espejo del Kotlin): ordena, funde el
/// duplicado real (mismo inicio y mismo texto; el dueto con texto
/// distinto se queda), respeta el end del proveedor aunque solape,
/// y sin end usa el inicio de la siguiente.
List<LyricLine> normalizeWindowsLyricLines(List<LyricLine> lines) {
  final sorted = lines.where((line) => line.text.trim().isNotEmpty).toList()
    ..sort((a, b) => a.startMs.compareTo(b.startMs));
  final deduped = <LyricLine>[];
  for (final line in sorted) {
    final index = deduped.indexWhere(
      (entry) =>
          entry.startMs == line.startMs &&
          normalizeWindowsLyricText(entry.text) ==
              normalizeWindowsLyricText(line.text),
    );
    if (index < 0) {
      deduped.add(line);
    } else {
      final existing = deduped[index];
      final lineBetter =
          (line.words.isNotEmpty && existing.words.isEmpty) ||
          (line.words.isNotEmpty == existing.words.isNotEmpty &&
              line.text.length > existing.text.length);
      if (lineBetter) deduped[index] = line;
    }
  }
  return <LyricLine>[
    for (var i = 0; i < deduped.length; i++)
      LyricLine(
        text: deduped[i].text,
        startMs: deduped[i].startMs,
        endMs: _normalizedEnd(deduped, i),
        words: deduped[i].words,
        singer: deduped[i].singer,
        background: deduped[i].background,
      ),
  ];
}

int? _normalizedEnd(List<LyricLine> lines, int index) {
  final line = lines[index];
  if (line.endMs != null && line.endMs! > line.startMs) return line.endMs;
  final nextStart = index + 1 < lines.length ? lines[index + 1].startMs : null;
  if (nextStart != null && nextStart > line.startMs) return nextStart;
  final lastWordEnd = line.words
      .map((word) => word.endMs)
      .fold<int?>(null, (a, b) => a == null ? b : math.max(a, b));
  if (lastWordEnd != null && lastWordEnd > line.startMs) return lastWordEnd;
  return null;
}

/// Letra para incrustar en el archivo descargado, tal cual la da el
/// proveedor: barrido si hay palabras, LRC por línea si hay timing,
/// plana si no. Espejo de `DownloadEmbedder.formatLyrics`.
({String text, String kind})? formatWindowsLyricsForEmbed(
  List<LyricLine> lines,
) {
  final usable = lines
      .where(
        (line) =>
            line.text.trim().isNotEmpty ||
            (line.background?.trim().isNotEmpty ?? false),
      )
      .toList();
  if (usable.isEmpty) return null;
  String stamp(int ms) {
    final total = math.max(0, ms);
    final minutes = (total ~/ 60000).toString().padLeft(2, '0');
    final seconds = ((total ~/ 1000) % 60).toString().padLeft(2, '0');
    final millis = (total % 1000).toString().padLeft(3, '0');
    return '$minutes:$seconds.$millis';
  }

  String withBackground(String body, String? background) {
    final bg = background?.trim() ?? '';
    if (bg.isEmpty) return body;
    final wrapped = bg.startsWith('(') && bg.endsWith(')') ? bg : '($bg)';
    if (body.isEmpty) return wrapped;
    if (body.endsWith(wrapped)) return body;
    return '$body $wrapped';
  }

  final hasWords = usable.any(
    (line) => line.words.any((word) => word.text.trim().isNotEmpty),
  );
  final hasLineTiming = usable.any((line) => line.startMs > 0);
  final String text;
  final String kind;
  if (hasWords) {
    kind = 'barrido';
    text = usable
        .map((line) {
          final words = line.words
              .where((word) => word.text.trim().isNotEmpty)
              .toList();
          final body = words.isEmpty
              ? line.text.trim()
              : words
                    .map((word) {
                      final syllables = word.syllables
                          .where((s) => s.text.trim().isNotEmpty)
                          .toList();
                      if (syllables.isEmpty) {
                        return '<${stamp(word.startMs)}>${word.text.trim()}';
                      }
                      return syllables
                          .map((s) => '<${stamp(s.startMs)}>${s.text.trim()}')
                          .join();
                    })
                    .join(' ');
          return '[${stamp(line.startMs)}]'
              '${withBackground(body, line.background)}';
        })
        .join('\n');
  } else if (hasLineTiming) {
    kind = 'sincronizada por línea';
    text = usable
        .map(
          (line) =>
              '[${stamp(line.startMs)}]'
              '${withBackground(line.text.trim(), line.background)}',
        )
        .join('\n');
  } else {
    kind = 'plana';
    text = usable
        .map((line) => withBackground(line.text.trim(), line.background))
        .join('\n');
  }
  return (text: text, kind: kind);
}

// ---------------------------------------------------------------------------
// Registro interno de una descarga (lo que Room guardaba en Android)
// ---------------------------------------------------------------------------

class _DownloadRecord {
  _DownloadRecord({
    required this.id,
    required this.videoId,
    required this.title,
    required this.channel,
    this.thumbnailUrl,
    this.sourceUrl,
    required this.mode,
    required this.format,
    this.audioBitrate = '320',
    this.videoHeight,
    this.flacBitDepth = 16,
    required this.status,
    this.progress = 0,
    this.filePath,
    this.errorMessage,
    this.explicit = false,
    this.artistBrowseId,
    this.albumBrowseId,
    this.albumTitle,
    this.year,
    this.durationMs,
    required this.createdAtMs,
  });

  factory _DownloadRecord.fromJson(Map<String, dynamic> json) =>
      _DownloadRecord(
        id: json['id'] as String? ?? '',
        videoId: json['videoId'] as String? ?? '',
        title: json['title'] as String? ?? '',
        channel: json['channel'] as String? ?? '',
        thumbnailUrl: json['thumbnailUrl'] as String?,
        sourceUrl: json['sourceUrl'] as String?,
        mode: json['mode'] as String? ?? 'AUDIO',
        format: json['format'] as String? ?? 'MP3',
        audioBitrate: json['audioBitrate'] as String? ?? '320',
        videoHeight: (json['videoHeight'] as num?)?.toInt(),
        flacBitDepth: (json['flacBitDepth'] as num?)?.toInt() ?? 16,
        status: json['status'] as String? ?? 'QUEUED',
        progress: (json['progress'] as num?)?.toInt() ?? 0,
        filePath: json['filePath'] as String?,
        errorMessage: json['errorMessage'] as String?,
        explicit: json['explicit'] as bool? ?? false,
        artistBrowseId: json['artistBrowseId'] as String?,
        albumBrowseId: json['albumBrowseId'] as String?,
        albumTitle: json['albumTitle'] as String?,
        year: (json['year'] as num?)?.toInt(),
        durationMs: (json['durationMs'] as num?)?.toInt(),
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'videoId': videoId,
    'title': title,
    'channel': channel,
    'thumbnailUrl': thumbnailUrl,
    'sourceUrl': sourceUrl,
    'mode': mode,
    'format': format,
    'audioBitrate': audioBitrate,
    'videoHeight': videoHeight,
    'flacBitDepth': flacBitDepth,
    'status': status,
    'progress': progress,
    'filePath': filePath,
    'errorMessage': errorMessage,
    'explicit': explicit,
    'artistBrowseId': artistBrowseId,
    'albumBrowseId': albumBrowseId,
    'albumTitle': albumTitle,
    'year': year,
    'durationMs': durationMs,
    'createdAtMs': createdAtMs,
  };

  final String id;
  final String videoId;
  final String title;
  final String channel;
  final String? thumbnailUrl;
  final String? sourceUrl;

  /// AUDIO o VIDEO.
  final String mode;

  /// MP3, M4A, OPUS, FLAC, WAV o MP4. Mutable: en iPhone la
  /// descarga directa guarda el formato real que dio YouTube.
  String format;
  final String audioBitrate;
  final int? videoHeight;
  final int flacBitDepth;
  String status;
  int progress;
  String? filePath;
  String? errorMessage;
  final bool explicit;
  final String? artistBrowseId;
  final String? albumBrowseId;
  final String? albumTitle;
  final int? year;
  final int? durationMs;
  final int createdAtMs;

  bool get isVideo => mode == 'VIDEO';

  DownloadEntity toEntity() => DownloadEntity(
    id: id,
    title: title,
    channel: channel,
    thumbnailUrl: thumbnailUrl,
    status: status,
    progress: progress,
    fileUri: filePath == null ? null : Uri.file(filePath!).toString(),
    filePath: filePath,
    errorMessage: errorMessage,
    videoId: videoId,
    explicit: explicit,
    artistBrowseId: artistBrowseId,
    albumBrowseId: albumBrowseId,
    albumTitle: albumTitle,
    durationMs: durationMs,
    format: format,
    bitrateKbps: isVideo || format == 'FLAC' || format == 'WAV'
        ? null
        : int.tryParse(audioBitrate),
    createdAtMs: createdAtMs,
  );
}

// ---------------------------------------------------------------------------
// El host
// ---------------------------------------------------------------------------

/// Sesiones iOS (YouTube/Discord) del host Swift: WKWebView dentro
/// de la app + Keychain. Dart nunca persiste cookies/token; solo
/// pide headers/token al momento de usarlos.
abstract final class IosSessionChannel {
  static const MethodChannel _channel = MethodChannel(
    'djfaraon.pocoyitube.music/ios-session',
  );

  static Future<Map<String, dynamic>?> _map(
    String method, [
    Map<String, dynamic>? args,
  ]) async {
    try {
      final result = await _channel.invokeMethod<Object?>(method, args);
      if (result is Map) {
        return result.map((k, v) => MapEntry(k.toString(), v));
      }
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<YouTubeAccount> _account(
    String method, [
    Map<String, dynamic>? args,
  ]) async {
    final map = await _map(method, args);
    if (map == null) {
      return const YouTubeAccount(
        error:
            'El inicio de sesión de iPhone no respondió. '
            'Cierra y vuelve a abrir la app.',
      );
    }
    return YouTubeAccount.fromJson(map);
  }

  static Future<YouTubeAccount> youtubeAccount() => _account('youtubeAccount');

  static Future<YouTubeAccount> captureYouTube() => _account('youtubeCapture');

  static Future<YouTubeAccount> saveYouTubeCookie(String cookie) =>
      _account('youtubeSaveCookie', <String, dynamic>{'cookie': cookie});

  static Future<YouTubeAccount> disconnectYouTube() =>
      _account('youtubeDisconnect');

  static Future<Map<String, String>?> youtubeAuthHeaders() async {
    final map = await _map('youtubeAuthHeaders');
    if (map == null || map.isEmpty) return null;
    return map.map((k, v) => MapEntry(k, v.toString()));
  }

  static Future<bool> discordCapture() async {
    try {
      return await _channel.invokeMethod<bool>('discordCapture') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> discordSave(String tokenJson) async {
    try {
      await _channel.invokeMethod<void>('discordSave', <String, dynamic>{
        'token': tokenJson,
      });
    } on MissingPluginException {
      // Sin host iOS no hay dónde guardar: el estado lo dirá.
    } on PlatformException {
      // Igual: nunca tumbar la app por guardar sesión.
    }
  }

  static Future<String?> discordLoad() async {
    try {
      return await _channel.invokeMethod<String>('discordLoad');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<void> discordClear() async {
    try {
      await _channel.invokeMethod<void>('discordClear');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }
}

/// Host completo de Windows. Sobreescribe TODO el contrato de
/// [HostChannel] sin tocar el MethodChannel (el constructor de la
/// base solo registra un handler que nadie llama en Windows).
class WindowsHost extends HostChannel {
  WindowsHost({
    WindowsInnertubeClient? innertube,
    WindowsPlayerEngine? playerEngine,
    WindowsProcessRunner? processRunner,
    WindowsHttpClient? httpClient,
    WindowsPaths? paths,
    WindowsFolderPicker? folderPicker,
    WindowsClipboardWriter? clipboardWriter,
    List<String>? launchArgs,
    String Function()? idGenerator,
  }) : _innertube = innertube, // ignore: prefer_initializing_formals
       _engineOverride = playerEngine,
       _runner = processRunner ?? const _IoProcessRunner(),
       _http = httpClient ?? _IoHttpClient(),
       _pathsOverride = paths,
       _folderPicker =
           folderPicker ??
           (() => file_selector.getDirectoryPath(canCreateDirectories: true)),
       _clipboardWriter =
           clipboardWriter ??
           ((text) => Clipboard.setData(ClipboardData(text: text))),
       _launchArgs = launchArgs ?? Platform.executableArguments,
       // ignore: prefer_initializing_formals
       _idGenerator = idGenerator {
    // iPhone: controles de pantalla bloqueada / AirPods llegan por
    // este canal desde AppDelegate (MPRemoteCommandCenter).
    if (Platform.isIOS) {
      _iosRemoteChannel.setMethodCallHandler((call) async {
        switch (call.method) {
          case 'togglePlay':
            await togglePlay();
          case 'next':
            await next();
          case 'previous':
            await previous();
          case 'seekTo':
            final ms = (call.arguments as num?)?.toInt();
            if (ms != null) await seekTo(ms);
        }
        return null;
      });
    }
  }

  final WindowsInnertubeClient? _innertube;
  final WindowsPlayerEngine? _engineOverride;
  final WindowsProcessRunner _runner;
  final WindowsHttpClient _http;
  final WindowsPaths? _pathsOverride;
  final WindowsFolderPicker _folderPicker;
  final WindowsClipboardWriter _clipboardWriter;
  final List<String> _launchArgs;
  final String Function()? _idGenerator;
  final math.Random _random = math.Random();
  static const MethodChannel _iosRemoteChannel = MethodChannel(
    'djfaraon.pocoyitube.music/ios-remote',
  );
  String? _iosNowPlayingKey;
  int _iosNowPlayingAtMs = 0;

  @override
  bool get isConnected => true;

  bool _spatialAppEnabled = false;

  /// iPhone/Windows (1.0.13+125): el modo propio suena con el
  /// filtro de libmpv; apagado y sistema no meten filtro propio
  /// (en iPhone el audio espacial del sistema es de Apple y no
  /// se detecta desde aquí). El EQ sigue siendo de Android.
  @override
  Future<void> setAudioProcessing(Map<String, dynamic> settings) async {
    _spatialAppEnabled = settings['spatialMode'] == 'app';
    await _engine?.setSpatialAudio(_spatialAppEnabled);
    if (Platform.isIOS) {
      // AirPods: sin filtro propio; iOS aplica el audio espacial
      // de los AirPods compatibles (sesión multicanal nativa).
      try {
        await _iosRemoteChannel.invokeMethod<void>(
          'setAirPodsSpatial',
          settings['spatialMode'] == 'airpods',
        );
      } catch (_) {}
    }
  }

  @override
  Future<DolbyAtmosStatus> getDolbyAtmosStatus() async {
    if (!Platform.isIOS) {
      return const DolbyAtmosStatus(manufacturer: 'Windows');
    }
    try {
      final active = await _iosRemoteChannel.invokeMethod<bool>(
        'getAirPodsSpatialStatus',
      );
      return DolbyAtmosStatus(
        manufacturer: 'Apple',
        airPodsSpatial: active ?? false,
      );
    } catch (_) {
      return const DolbyAtmosStatus(manufacturer: 'Apple');
    }
  }

  @override
  Future<void> openSoundSettings() async {}

  // ---- Cuenta YouTube + Discord (iPhone: WKWebView + Keychain) ----

  @override
  Future<YouTubeAccount> getYouTubeAccount() async {
    if (!Platform.isIOS) {
      return const YouTubeAccount(
        error:
            'En esta computadora todavía no hay inicio de sesión '
            'de YouTube; la música suena sin cuenta.',
      );
    }
    return IosSessionChannel.youtubeAccount();
  }

  @override
  Future<YouTubeAccount> captureYouTubeSession() async {
    if (!Platform.isIOS) return getYouTubeAccount();
    return IosSessionChannel.captureYouTube();
  }

  @override
  Future<YouTubeAccount> saveYouTubeCookie(String cookie) async {
    if (!Platform.isIOS) return getYouTubeAccount();
    return IosSessionChannel.saveYouTubeCookie(cookie);
  }

  @override
  Future<YouTubeAccount> disconnectYouTube() async {
    if (!Platform.isIOS) return const YouTubeAccount();
    return IosSessionChannel.disconnectYouTube();
  }

  @override
  Future<bool> discordCaptureSession() async {
    if (!Platform.isIOS) return false;
    return IosSessionChannel.discordCapture();
  }

  @override
  Future<void> discordSaveToken(String tokenJson) async {
    if (!Platform.isIOS) return;
    await IosSessionChannel.discordSave(tokenJson);
  }

  @override
  Future<String?> discordLoadToken() async {
    if (!Platform.isIOS) return null;
    return IosSessionChannel.discordLoad();
  }

  @override
  Future<void> discordClearToken() async {
    if (!Platform.isIOS) return;
    await IosSessionChannel.discordClear();
  }

  @override
  Future<List<MediaItem>?> getAccountPlaylists() async {
    lastError = null;
    final client = _innertube;
    if (client is! WindowsInnertubeAdapter) {
      lastError =
          'Conecta tu cuenta de YouTube en Ajustes > '
          'Cuenta y integraciones';
      return null;
    }
    try {
      return await client.getAccountPlaylists();
    } catch (error) {
      lastError = '$error';
      await logLine('playlists cuenta FALLO: $error');
      return null;
    }
  }

  @override
  Future<MediaItem?> createAccountPlaylist(
    String title, {
    List<String> videoIds = const <String>[],
  }) async {
    lastError = null;
    final client = _innertube;
    if (client is! WindowsInnertubeAdapter) {
      lastError =
          'Conecta tu cuenta de YouTube en Ajustes > '
          'Cuenta y integraciones';
      return null;
    }
    try {
      return await client.createAccountPlaylist(title, videoIds: videoIds);
    } catch (error) {
      lastError = '$error';
      await logLine('playlists cuenta crear FALLO: $error');
      return null;
    }
  }

  @override
  Future<bool> addToAccountPlaylist(
    String playlistId,
    List<String> videoIds,
  ) async {
    lastError = null;
    final client = _innertube;
    if (client is! WindowsInnertubeAdapter) {
      lastError =
          'Conecta tu cuenta de YouTube en Ajustes > '
          'Cuenta y integraciones';
      return false;
    }
    try {
      await client.addToAccountPlaylist(playlistId, videoIds);
      return true;
    } catch (error) {
      lastError = '$error';
      await logLine('playlists cuenta agregar FALLO: $error');
      return false;
    }
  }

  // ---- Carpetas y estado persistente ----

  WindowsPaths? _paths;
  Future<WindowsPaths>? _pathsFuture;

  Future<WindowsPaths> _resolvePaths() {
    final cached = _paths;
    if (cached != null) return Future<WindowsPaths>.value(cached);
    return _pathsFuture ??= () async {
      final override = _pathsOverride;
      final WindowsPaths resolved;
      if (override != null) {
        resolved = override;
      } else {
        final support = await path_provider.getApplicationSupportDirectory();
        final documents = await path_provider
            .getApplicationDocumentsDirectory();
        final cache = await path_provider.getApplicationCacheDirectory();
        final profile = Platform.environment['USERPROFILE'];
        resolved = WindowsPaths(
          appDataDir: support.path,
          musicDir: profile != null && profile.isNotEmpty
              ? '$profile${Platform.pathSeparator}Music'
              : documents.path,
          videosDir: profile != null && profile.isNotEmpty
              ? '$profile${Platform.pathSeparator}Videos'
              : documents.path,
          cacheDir: cache.path,
        );
      }
      _paths = resolved;
      await Directory(resolved.appDataDir).create(recursive: true);
      await Directory(resolved.cacheDir).create(recursive: true);
      return resolved;
    }();
  }

  String _join(String dir, String name) => '$dir${Platform.pathSeparator}$name';

  // Estado en un solo JSON de AppData (biblioteca del usuario,
  // layout, historial, likes, carpeta y descargas). Escritura
  // atómica (tmp + rename) y serializada: dos guardados a la vez no
  // se pisan.
  bool _stateLoaded = false;
  Future<void>? _stateFuture;
  Future<void> _saveChain = Future<void>.value();
  bool _disposed = false;
  String? _userLibraryJson;
  List<String> _homeLayoutIds = <String>[];
  String? _downloadFolderPath;
  List<MediaItem> _recentlyPlayed = <MediaItem>[];
  final Set<String> _likedKeys = <String>{};
  final List<_DownloadRecord> _downloads = <_DownloadRecord>[];
  int _ytDlpCheckedAtMs = 0;

  Future<void> _ensureState() {
    if (_stateLoaded) return Future<void>.value();
    return _stateFuture ??= () async {
      try {
        final paths = await _resolvePaths();
        final file = File(_join(paths.appDataDir, 'windows_host_state.json'));
        if (await file.exists()) {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is Map<String, dynamic>) {
            _userLibraryJson = decoded['userLibraryJson'] as String?;
            _homeLayoutIds = (decoded['homeLayout'] as List<dynamic>? ?? [])
                .map((e) => e.toString())
                .toList();
            _downloadFolderPath = decoded['downloadFolder'] as String?;
            _recentlyPlayed =
                (decoded['recentlyPlayed'] as List<dynamic>? ?? [])
                    .whereType<Map<dynamic, dynamic>>()
                    .map(
                      (e) => MediaItem.fromJson(Map<String, dynamic>.from(e)),
                    )
                    .toList();
            _likedKeys.addAll(
              (decoded['likedKeys'] as List<dynamic>? ?? []).map(
                (e) => e.toString(),
              ),
            );
            _downloads.addAll(
              (decoded['downloads'] as List<dynamic>? ?? [])
                  .whereType<Map<dynamic, dynamic>>()
                  .map(
                    (e) =>
                        _DownloadRecord.fromJson(Map<String, dynamic>.from(e)),
                  )
                  .where((record) => record.id.isNotEmpty),
            );
            _ytDlpCheckedAtMs =
                (decoded['ytDlpCheckedAtMs'] as num?)?.toInt() ?? 0;
          }
        }
      } catch (error) {
        await logLine('estado Windows: no se pudo leer ($error)');
      }
      // Red de seguridad como en Android: lo que quedó QUEUED o
      // DOWNLOADING al cerrar la app ya no tiene trabajo vivo.
      var stale = false;
      for (final record in _downloads) {
        if (record.status == 'QUEUED' || record.status == 'DOWNLOADING') {
          record.status = 'FAILED';
          record.errorMessage = 'Se interrumpió al cerrar la app';
          stale = true;
        }
      }
      _stateLoaded = true;
      _emitDownloads();
      if (stale) _saveState();
    }();
  }

  void _saveState() {
    if (_disposed) return;
    _saveChain = _saveChain.then((_) async {
      try {
        final paths = await _resolvePaths();
        final file = File(_join(paths.appDataDir, 'windows_host_state.json'));
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(
          jsonEncode(<String, dynamic>{
            'version': 1,
            'userLibraryJson': _userLibraryJson,
            'homeLayout': _homeLayoutIds,
            'downloadFolder': _downloadFolderPath,
            'recentlyPlayed': _recentlyPlayed
                .map((item) => item.toJson())
                .toList(),
            'likedKeys': _likedKeys.toList(),
            'downloads': _downloads.map((record) => record.toJson()).toList(),
            'ytDlpCheckedAtMs': _ytDlpCheckedAtMs,
          }),
          flush: true,
        );
        await tmp.rename(file.path);
      } catch (error) {
        debugPrint('WindowsHost: no se pudo guardar el estado: $error');
      }
    });
  }

  // ---- Registro a archivo (action_plain.log, como en Android) ----

  @override
  Future<void> logLine(String message) async {
    try {
      final paths = await _resolvePaths();
      final now = DateTime.now().toIso8601String();
      await File(_join(paths.appDataDir, 'action_plain.log'))
          .writeAsString('[$now] $message\n', mode: FileMode.append);
    } catch (_) {
      // El registro nunca tumba la app.
    }
  }

  @override
  Future<String?> getLogText() async {
    try {
      final paths = await _resolvePaths();
      final file = File(_join(paths.appDataDir, 'action_plain.log'));
      if (!await file.exists()) return null;
      final text = await file.readAsString();
      const maxChars = 200 * 1024;
      return text.length > maxChars
          ? text.substring(text.length - maxChars)
          : text;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> shareLog() async {
    final text = await getLogText();
    if (text == null || text.isEmpty) return 'No hay registro todavía';
    try {
      await _clipboardWriter(text);
      return null;
    } catch (error) {
      return 'No se pudo copiar el registro: $error';
    }
  }

  // ---- Herramientas: yt-dlp.exe + ffmpeg (primer uso) ----

  static const String _ytDlpUrl =
      'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe';
  static const String _ytDlpSumsUrl =
      'https://github.com/yt-dlp/yt-dlp/releases/latest/download/SHA2-256SUMS';
  // FFmpeg no publica binarios de Windows: su página oficial de
  // descargas enlaza los builds de gyan.dev y BtbN. Essentials trae
  // libmp3lame/libopus y todo lo que yt-dlp necesita.
  static const String _ffmpegZipUrl =
      'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip';
  static const String _ffmpegShaUrl =
      'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip.sha256';

  EngineState _engineState = EngineState.idle;
  Future<EngineState>? _engineFuture;
  String? _toolsDir;
  String? _ytDlpExe;
  String? _ffmpegExe;
  String? _ffprobeExe;

  Future<String> _resolveToolsDir() async {
    final cached = _toolsDir;
    if (cached != null) return cached;
    final paths = await _resolvePaths();
    final dir = Directory(_join(paths.appDataDir, 'tools'));
    await dir.create(recursive: true);
    _toolsDir = dir.path;
    _ytDlpExe = _join(dir.path, 'yt-dlp.exe');
    _ffmpegExe = _join(dir.path, 'ffmpeg.exe');
    _ffprobeExe = _join(dir.path, 'ffprobe.exe');
    return dir.path;
  }

  Future<bool> _toolsPresent() async {
    await _resolveToolsDir();
    return await File(_ytDlpExe!).exists() && await File(_ffmpegExe!).exists();
  }

  @override
  Future<EngineState> ensureEngineReady() {
    // iPhone: no hay subprocesos ni yt-dlp/ffmpeg; el motor es
    // InnerTube Dart + media_kit, listo desde el arranque.
    if (Platform.isIOS) {
      _engineState = EngineState.ready;
      return Future<EngineState>.value(EngineState.ready);
    }
    if (_engineState == EngineState.ready) {
      return Future<EngineState>.value(EngineState.ready);
    }
    return _engineFuture ??= () async {
      try {
        await _ensureState();
        final present = await _toolsPresent();
        _engineState = present ? EngineState.ready : EngineState.initializing;
        if (!present) {
          await logLine('herramientas: descargando yt-dlp y ffmpeg…');
          await _downloadYtDlp();
          await _downloadFfmpeg();
          await logLine('herramientas: listas');
        } else {
          unawaited(_maybeUpdateYtDlp());
        }
        _engineState = EngineState.ready;
      } catch (error) {
        _engineState = EngineState.error;
        await logLine('herramientas FALLO: $error');
      } finally {
        _engineFuture = null;
      }
      return _engineState;
    }();
  }

  Future<void>? _ytDlpDownloadFuture;

  /// Una sola descarga de yt-dlp.exe en vuelo: el precalentado del
  /// arranque y el tap de la primera canción escribían el mismo .tmp.
  Future<void> _downloadYtDlp() {
    return _ytDlpDownloadFuture ??= () async {
      try {
        await _doDownloadYtDlp();
      } finally {
        _ytDlpDownloadFuture = null;
      }
    }();
  }

  Future<void> _doDownloadYtDlp() async {
    await _resolveToolsDir();
    final response = await _http.get(
      Uri.parse(_ytDlpUrl),
      timeout: const Duration(minutes: 5),
    );
    if (!response.ok || response.bytes.isEmpty) {
      throw StateError(
        'No se pudo descargar yt-dlp (HTTP ${response.statusCode})',
      );
    }
    await _verifySha256(
      response.bytes,
      sumsUrl: _ytDlpSumsUrl,
      fileName: 'yt-dlp.exe',
    );
    final tmp = File('${_ytDlpExe!}.tmp');
    await tmp.writeAsBytes(response.bytes, flush: true);
    await tmp.rename(_ytDlpExe!);
    _ytDlpCheckedAtMs = DateTime.now().millisecondsSinceEpoch;
    _saveState();
  }

  Future<void>? _ytDlpOnlyFuture;

  /// Solo yt-dlp.exe, sin ffmpeg: el respaldo de reproducción no
  /// debe esperar la descarga de ffmpeg (~113 MB) para sonar.
  /// Una sola descarga en vuelo aunque tap y precalentado coincidan.
  Future<void> _ensureYtDlpOnly() {
    return _ytDlpOnlyFuture ??= () async {
      try {
        await _resolveToolsDir();
        if (await File(_ytDlpExe!).exists()) return;
        await logLine('herramientas: descargando yt-dlp para reproducir…');
        await _downloadYtDlp();
        await logLine('herramientas: yt-dlp listo');
      } finally {
        _ytDlpOnlyFuture = null;
      }
    }();
  }

  bool _ytDlpPrewarmStarted = false;

  /// Precalienta yt-dlp.exe en segundo plano (solo si falta): la
  /// primera canción no paga la descarga de ~18 MB en el tap. No
  /// bloquea el arranque ni baja ffmpeg.
  void _prewarmYtDlp() {
    // Solo en la app real (sin rutas inyectadas de test).
    if (_ytDlpPrewarmStarted || _pathsOverride != null) return;
    _ytDlpPrewarmStarted = true;
    unawaited(() async {
      try {
        await _ensureYtDlpOnly();
      } catch (error) {
        await logLine('herramientas: precalentado yt-dlp FALLO ($error)');
      }
    }());
  }

  Future<void> _downloadFfmpeg() async {
    await _resolveToolsDir();
    final response = await _http.get(
      Uri.parse(_ffmpegZipUrl),
      timeout: const Duration(minutes: 15),
      onProgress: (received, total) {
        if (total != null &&
            total > 0 &&
            received % (16 * 1024 * 1024) < 65536) {
          unawaited(
            logLine(
              'herramientas: ffmpeg ${(received * 100) ~/ total}% '
              '(${(received / 1048576).toStringAsFixed(0)} MB)',
            ),
          );
        }
      },
    );
    if (!response.ok || response.bytes.isEmpty) {
      throw StateError(
        'No se pudo descargar ffmpeg (HTTP ${response.statusCode})',
      );
    }
    await _verifySha256(response.bytes, sumsUrl: _ffmpegShaUrl);
    final ffmpeg = extractWindowsZipEntry(response.bytes, '/bin/ffmpeg.exe');
    if (ffmpeg == null) {
      throw StateError('El zip de ffmpeg no traía bin/ffmpeg.exe');
    }
    await File(_ffmpegExe!).writeAsBytes(ffmpeg, flush: true);
    final ffprobe = extractWindowsZipEntry(response.bytes, '/bin/ffprobe.exe');
    if (ffprobe != null) {
      await File(_ffprobeExe!).writeAsBytes(ffprobe, flush: true);
    }
  }

  /// SHA-256 contra el archivo oficial de sumas. Si las sumas no se
  /// pueden leer se sigue con aviso en el registro; si se leen y no
  /// coinciden, no se instala nada.
  Future<void> _verifySha256(
    List<int> bytes, {
    required String sumsUrl,
    String? fileName,
  }) async {
    try {
      final response = await _http.get(
        Uri.parse(sumsUrl),
        timeout: const Duration(seconds: 30),
      );
      if (!response.ok) {
        await logLine('herramientas: sin sumas SHA-256 ($sumsUrl)');
        return;
      }
      String? expected;
      for (final line in response.text.split('\n')) {
        final parts = line.trim().split(RegExp(r'\s+'));
        if (parts.isEmpty) continue;
        if (fileName == null || line.contains(fileName)) {
          expected = parts.first.toLowerCase();
          break;
        }
      }
      if (expected == null || expected.length != 64) {
        await logLine('herramientas: sumas SHA-256 no entendidas');
        return;
      }
      final actual = sha256.convert(bytes).toString();
      if (actual != expected) {
        throw StateError('SHA-256 no coincide para $sumsUrl');
      }
    } on StateError {
      rethrow;
    } catch (error) {
      await logLine('herramientas: no se verificó SHA-256 ($error)');
    }
  }

  /// yt-dlp se actualiza solo, máx. 1 vez al día y sin descargas en
  /// vuelo (un exe en uso no se puede reemplazar en Windows). Un
  /// fallo aquí nunca tumba el motor: se sigue con el de ayer.
  Future<void> _maybeUpdateYtDlp() async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - _ytDlpCheckedAtMs < 24 * 60 * 60 * 1000) return;
      if (_activeProcesses.isNotEmpty) return;
      _engineState = EngineState.updating;
      final old = File('${_ytDlpExe!}.old');
      if (await old.exists()) await old.delete();
      await File(_ytDlpExe!).rename(old.path);
      try {
        await _downloadYtDlp();
        await old.delete();
        await logLine('herramientas: yt-dlp actualizado');
      } catch (error) {
        await old.rename(_ytDlpExe!);
        await logLine('herramientas: yt-dlp no se actualizó ($error)');
      }
      _engineState = EngineState.ready;
    } catch (_) {
      _engineState = EngineState.ready;
    }
  }

  // ---- YouTube Music (cliente InnerTube inyectado) ----

  WindowsInnertubeClient get _client {
    final client = _innertube;
    if (client == null) {
      throw StateError('Cliente InnerTube no conectado en Windows');
    }
    return client;
  }

  @override
  Future<List<HomeSection>> getHomeSections() async {
    await _ensureState();
    _prewarmYtDlp();
    List<HomeSection> raw = const <HomeSection>[];
    try {
      raw = await _client.getHomeSections();
    } catch (error) {
      // Como en Android 5.3: un fallo del browse no tira lo local
      // (historial/Biblioteca) ni se convierte en vacío silencioso.
      await logLine('inicio: browse FALLO ($error), se sirve lo local');
    }
    return composeWindowsHomeSections(
      ytmSections: raw,
      history: _recentlyPlayed,
      downloads: _downloads.map((record) => record.toEntity()).toList(),
      layout: parseWindowsHomeLayout(_homeLayoutIds),
    );
  }

  @override
  Future<List<RadioMix>> getRadioMixes() async {
    await _ensureState();
    return _client.getRadioMixes().timeout(const Duration(seconds: 20));
  }

  @override
  Future<List<MediaItem>> getRadioTracks(MediaItem item) async {
    if (item.browseId == null || item.browseId!.isEmpty) {
      return const <MediaItem>[];
    }
    try {
      return await _client
          .getRadioTracks(item)
          .timeout(const Duration(seconds: 15));
    } catch (error) {
      lastError = '$error';
      await logLine('radio mix FALLO (${item.browseId}): $error');
      return const <MediaItem>[];
    }
  }

  /// 1.0.9+102: página del mix en PC desde la misma página única
  /// de canciones; el conteo/duración se calculan de lo cargado.
  @override
  Future<CollectionPageData?> getRadioMixPage(MediaItem item) async {
    final tracks = await getRadioTracks(item);
    if (tracks.isEmpty) return null;
    return CollectionPageData(item: item, tracks: tracks);
  }

  @override
  Future<List<String>> searchSuggestions(String query) async {
    try {
      return await _client.searchSuggestions(query);
    } catch (_) {
      return const <String>[];
    }
  }

  @override
  Future<List<MediaItem>> searchYtmusic(String query, {int limit = 40}) async =>
      (await searchYtmusicCategorized(query, limit: limit)).songs;

  @override
  Future<CategorizedSearchResults> searchYtmusicCategorized(
    String query, {
    int limit = 40,
  }) async {
    try {
      return await _client.searchCategorized(query, limit: limit);
    } catch (error) {
      await logLine('buscar FALLO ($query): $error');
      return const CategorizedSearchResults();
    }
  }

  @override
  Future<CollectionPageData?> getCollection(MediaItem item) async {
    if (item.browseId == null || item.browseId!.isEmpty) return null;
    try {
      return await _client.getCollection(item);
    } catch (error) {
      await logLine('colección FALLO (${item.browseId}): $error');
      return null;
    }
  }

  @override
  Future<ArtistPageData?> getArtistPage(MediaItem item) async {
    final browseId = item.browseId ?? item.artistBrowseId;
    if (browseId == null || browseId.isEmpty) return null;
    try {
      return await _client.getArtistPage(item);
    } catch (error) {
      await logLine('artista FALLO ($browseId): $error');
      return null;
    }
  }

  @override
  Future<MediaItem?> resolveArtist(String name) async {
    if (name.trim().isEmpty) return null;
    try {
      final item = await _client.resolveArtist(name.trim());
      return item?.browseId == null ? null : item;
    } catch (error) {
      await logLine('resolveArtist FALLO ($name): $error');
      return null;
    }
  }

  @override
  Future<List<MediaItem>> fetchAutoplay(String videoId) async {
    try {
      return await _client.fetchAutoplay(videoId, limit: 15);
    } catch (error) {
      await logLine('autoplay FALLO ($videoId): $error');
      return const <MediaItem>[];
    }
  }

  @override
  Future<String?> resolveStreamUrl(
    MediaItem media, {
    bool isVideo = false,
  }) async {
    final resolved = await _resolveStream(media, isVideo: isVideo);
    return resolved?.url;
  }

  /// Hasta cuándo InnerTube se considera sin URL en este equipo
  /// (LOGIN_REQUIRED/bloqueo anti-bot medido en PC real: las canciones
  /// no sonaban). Mientras dure, la canción tocada va DIRECTO a
  /// yt-dlp sin esperar a InnerTube otra vez; al vencer se vuelve
  /// a probar InnerTube primero.
  int _innerTubeNoUrlUntilMs = 0;

  /// Una sola resolución en vuelo por canción: el tap, el pre-buffer
  /// y el prefetch de la siguiente no resuelven dos veces lo mismo.
  final Map<String, Future<WindowsResolvedStream?>> _resolveInFlight =
      <String, Future<WindowsResolvedStream?>>{};

  void _cacheStream(MediaItem media, WindowsResolvedStream resolved) {
    if (resolved.url.isEmpty) return;
    _streamCache[media.id] = (
      stream: resolved,
      expiresAtMs: DateTime.now().millisecondsSinceEpoch + 10 * 60 * 1000,
    );
  }

  Future<WindowsResolvedStream?> _resolveStream(
    MediaItem media, {
    required bool isVideo,
    bool allowYtDlpFallback = true,
  }) {
    final cached = _streamCache[media.id];
    if (cached != null &&
        cached.expiresAtMs > DateTime.now().millisecondsSinceEpoch) {
      return Future<WindowsResolvedStream?>.value(cached.stream);
    }
    final key =
        '${media.id}:${isVideo ? 'v' : 'a'}:'
        '${allowYtDlpFallback ? 'tap' : 'pre'}';
    final inFlight = _resolveInFlight[key];
    if (inFlight != null) return inFlight;
    final future = _doResolveStream(
      media,
      isVideo: isVideo,
      allowYtDlpFallback: allowYtDlpFallback,
    );
    _resolveInFlight[key] = future;
    future.whenComplete(() {
      if (identical(_resolveInFlight[key], future)) {
        _resolveInFlight.remove(key);
      }
    }).ignore();
    return future;
  }

  /// Resultado de un peldaño sin lanzar: URL o error real.
  Future<({WindowsResolvedStream? stream, Object? error})> _innerTubeOutcome(
    MediaItem media, {
    required bool isVideo,
  }) async {
    try {
      final resolved = await _client.resolveStreamUrl(media, isVideo: isVideo);
      if (resolved != null && resolved.url.isNotEmpty) {
        _innerTubeNoUrlUntilMs = 0;
        return (stream: resolved, error: null);
      }
      // Sin URL (LOGIN_REQUIRED/anti-bot): se recuerda 10 min para
      // que la siguiente canción no pague otra vez la espera.
      _innerTubeNoUrlUntilMs =
          DateTime.now().millisecondsSinceEpoch + 10 * 60 * 1000;
      return (stream: null, error: null);
    } catch (error) {
      return (stream: null, error: error);
    }
  }

  Future<({WindowsResolvedStream? stream, Object? error})> _ytDlpOutcome(
    MediaItem media, {
    required bool isVideo,
  }) async {
    try {
      final resolved = await _resolveViaYtDlp(media, isVideo: isVideo);
      return (stream: resolved, error: null);
    } catch (error) {
      return (stream: null, error: error);
    }
  }

  bool _isPermanent(Object? error) =>
      error != null && error.toString().contains('No reproducible');

  /// Resolve de la canción TOCADA sin esperas en serie. Antes era:
  /// InnerTube (sin respaldo) → 1 s de espera → InnerTube OTRA vez
  /// entero → recién ahí yt-dlp. Con InnerTube sin URL en la PC
  /// eso sumaba dos resolves completos + 1 s antes de que yt-dlp
  /// (que solo tarda segundos) empezara: por eso una sola canción
  /// tardaba tanto en sonar.
  ///
  /// Ahora: InnerTube arranca y, si en 900 ms no dio URL, yt-dlp
  /// entra EN PARALELO y gana el primero que dé URL. Si InnerTube
  /// ya falló sin URL hace poco, yt-dlp va directo. Permanente
  /// (edad/borrada/región) corta al instante con su motivo.
  /// Pre-buffer/prefetch (`allowYtDlpFallback: false`) siguen solo
  /// con InnerTube: ningún proceso por canciones no tocadas.
  Future<WindowsResolvedStream?> _doResolveStream(
    MediaItem media, {
    required bool isVideo,
    required bool allowYtDlpFallback,
  }) async {
    final stopwatch = Stopwatch()..start();
    // iPhone: sin yt-dlp, solo InnerTube (VISIONOS/ANDROID_VR).
    if (!allowYtDlpFallback || Platform.isIOS) {
      final outcome = await _innerTubeOutcome(media, isVideo: isVideo);
      if (outcome.stream != null) {
        _cacheStream(media, outcome.stream!);
        return outcome.stream;
      }
      if (outcome.error != null) throw outcome.error!;
      return null;
    }

    final innerTubeBroken =
        DateTime.now().millisecondsSinceEpoch < _innerTubeNoUrlUntilMs;
    if (innerTubeBroken) {
      final yt = await _ytDlpOutcome(media, isVideo: isVideo);
      if (yt.stream != null) {
        _cacheStream(media, yt.stream!);
        await logLine(
          'resolve: ${media.title} por yt-dlp directo en '
          '${stopwatch.elapsedMilliseconds} ms',
        );
        return yt.stream;
      }
      // yt-dlp falló: un intento InnerTube por si ya revivió.
      final inner = await _innerTubeOutcome(media, isVideo: isVideo);
      if (inner.stream != null) {
        _cacheStream(media, inner.stream!);
        return inner.stream;
      }
      if (_isPermanent(inner.error)) throw inner.error!;
      throw yt.error ?? StateError('No se pudo reproducir ${media.title}');
    }

    final innerFuture = _innerTubeOutcome(media, isVideo: isVideo);
    // Hedge: InnerTube tiene 900 ms de ventaja; si no resolvió,
    // yt-dlp corre en paralelo en vez de esperar el timeout entero
    // (hasta 25 s) para recién empezar.
    final first = await Future.any<Object?>(<Future<Object?>>[
      innerFuture,
      Future<void>.delayed(const Duration(milliseconds: 900)),
    ]);
    if (first is ({WindowsResolvedStream? stream, Object? error})) {
      if (first.stream != null) {
        _cacheStream(media, first.stream!);
        await logLine(
          'resolve: ${media.title} por InnerTube en '
          '${stopwatch.elapsedMilliseconds} ms',
        );
        return first.stream;
      }
      if (_isPermanent(first.error)) throw first.error!;
      // Sin URL o error transitorio: yt-dlp ya, sin reintentar
      // InnerTube en serie ni esperar 1 s.
      final yt = await _ytDlpOutcome(media, isVideo: isVideo);
      if (yt.stream != null) {
        _cacheStream(media, yt.stream!);
        await logLine(
          'resolve: ${media.title} por yt-dlp en '
          '${stopwatch.elapsedMilliseconds} ms',
        );
        return yt.stream;
      }
      // Ambos fallaron y el de InnerTube fue transitorio: un
      // reintento InnerTube sin espera (red que parpadeó).
      if (first.error != null) {
        _streamCache.remove(media.id);
        _innertube?.invalidateStreamCache(media.id, isVideo: isVideo);
        final retry = await _innerTubeOutcome(media, isVideo: isVideo);
        if (retry.stream != null) {
          _cacheStream(media, retry.stream!);
          return retry.stream;
        }
        if (_isPermanent(retry.error)) throw retry.error!;
      }
      throw yt.error ?? StateError('No se pudo reproducir ${media.title}');
    }

    // InnerTube sigue en vuelo tras el hedge: carrera real.
    final ytFuture = _ytDlpOutcome(media, isVideo: isVideo);
    final winner = Completer<WindowsResolvedStream?>();
    var remaining = 2;
    Object? lastError;
    void onOutcome(
      ({WindowsResolvedStream? stream, Object? error}) outcome,
      String via,
    ) {
      if (winner.isCompleted) return;
      if (outcome.stream != null) {
        _cacheStream(media, outcome.stream!);
        unawaited(
          logLine(
            'resolve: ${media.title} por $via en '
            '${stopwatch.elapsedMilliseconds} ms',
          ),
        );
        winner.complete(outcome.stream);
        return;
      }
      if (_isPermanent(outcome.error)) {
        winner.completeError(outcome.error!);
        return;
      }
      lastError = outcome.error ?? lastError;
      if (--remaining <= 0) {
        winner.completeError(
          lastError ?? StateError('No se pudo reproducir ${media.title}'),
        );
      }
    }

    unawaited(innerFuture.then((o) => onOutcome(o, 'InnerTube')));
    unawaited(ytFuture.then((o) => onOutcome(o, 'yt-dlp')));
    return winner.future;
  }

  /// Respaldo de resolve con yt-dlp.exe. Lanza con el motivo real
  /// de yt-dlp si tampoco puede: nunca silencio.
  Future<WindowsResolvedStream> _resolveViaYtDlp(
    MediaItem media, {
    required bool isVideo,
  }) async {
    final url = media.webpageUrl != null && media.webpageUrl!.isNotEmpty
        ? media.webpageUrl!
        : (looksLikeYoutubeVideoId(media.id)
              ? 'https://music.youtube.com/watch?v=${media.id}'
              : null);
    if (url == null) {
      throw StateError(
        'No se pudo reproducir ${media.title}: sin enlace de YouTube '
        'para el respaldo yt-dlp',
      );
    }
    await _ensureYtDlpOnly();
    final process = await _runner.start(
      _ytDlpExe!,
      buildWindowsYtDlpResolveArgs(url: url, isVideo: isVideo),
    );
    final out = StringBuffer();
    final tail = <String>[];
    final drained = () async {
      await for (final line in process.lines) {
        out.writeln(line);
        tail.add(line);
        if (tail.length > 20) tail.removeAt(0);
      }
    }();
    final int exitCode;
    try {
      exitCode = await process.exitCode.timeout(const Duration(seconds: 60));
    } on TimeoutException {
      process.kill();
      throw StateError(
        'No se pudo reproducir ${media.title}: el respaldo yt-dlp '
        'tardó demasiado (timeout)',
      );
    }
    await drained;
    final resolved = exitCode == 0
        ? parseWindowsYtDlpResolveJson(out.toString())
        : null;
    if (resolved == null) {
      final errorLine = tail.where((line) => line.contains('ERROR')).lastOrNull;
      final reason =
          errorLine?.replaceFirst(RegExp(r'^ERROR:\s*'), '') ??
          'yt-dlp salió con código $exitCode sin URL';
      await logLine('resolve respaldo yt-dlp FALLO (${media.title}): $reason');
      throw StateError('No se pudo reproducir ${media.title}: $reason');
    }
    await logLine('resolve: respaldo yt-dlp dio URL para ${media.title}');
    return resolved;
  }

  final Map<String, ({WindowsResolvedStream stream, int expiresAtMs})>
  _streamCache = <String, ({WindowsResolvedStream stream, int expiresAtMs})>{};

  int _prebufferGeneration = 0;

  /// Pre-resuelve las primeras canciones visibles (máx. 3) y guarda su
  /// URL 10 min para que el tap suene sin esperar el resolve. Lista
  /// vacía = cancelar el pre-buffer en vuelo. (El primer byte no se
  /// pre-descarga: libmpv no tiene el caché de ExoPlayer; la URL
  /// lista ya quita el resolve del camino del tap.)
  @override
  Future<void> prebufferVisible(List<MediaItem> items) async {
    final generation = ++_prebufferGeneration;
    final playable = items
        .where(
          (item) =>
              item.id.isNotEmpty &&
              item.browseId == null &&
              !item.id.startsWith('local:') &&
              !_queue.any((queued) => queued.id == item.id),
        )
        .take(3)
        .toList();
    // En paralelo, no en serie: las 3 visibles quedan listas a la
    // vez (como Android 3.12). Solo InnerTube: ningún proceso
    // yt-dlp por canciones no tocadas.
    await Future.wait(<Future<void>>[
      for (final item in playable)
        () async {
          if (generation != _prebufferGeneration) return;
          try {
            await _resolveStream(
              item,
              isVideo: item.isVideo,
              allowYtDlpFallback: false,
            );
          } catch (_) {
            // Pre-buffer fallido = tap normal, no peor que antes.
          }
        }(),
    ]);
  }

  // ---- Biblioteca del usuario, layout, compartir, permisos ----

  @override
  Future<String?> getUserLibraryJson() async {
    await _ensureState();
    return _userLibraryJson;
  }

  @override
  Future<bool> saveUserLibraryJson(String json) async {
    await _ensureState();
    _userLibraryJson = json;
    _saveState();
    return true;
  }

  @override
  Future<List<({String id, bool visible})>> getHomeLayout() async {
    await _ensureState();
    return parseWindowsHomeLayout(_homeLayoutIds);
  }

  @override
  Future<void> setHomeLayout(List<String> ids) async {
    await _ensureState();
    _homeLayoutIds = List<String>.of(ids);
    _saveState();
  }

  /// Compartir en Windows = copiar al portapapeles (no hay selector
  /// del sistema en el contrato; la UI ya avisa "copiado" cuando
  /// devuelve true en este frente... el texto lo pone la UI).
  @override
  Future<bool> shareText(String text, {String? title}) async {
    if (text.trim().isEmpty) return false;
    try {
      await _clipboardWriter(text);
      return true;
    } catch (error) {
      await logLine('compartir FALLO: $error');
      return false;
    }
  }

  final StreamController<String> _shareController =
      StreamController<String>.broadcast();
  bool _pendingShareConsumed = false;

  @override
  Stream<String> get shareUrlStream => _shareController.stream;

  /// Enlace de YouTube pasado como argumento al abrir la app
  /// (`PocoyiTUBE.exe https://youtu.be/…`), una sola vez.
  @override
  Future<String?> consumePendingShareUrl() async {
    if (_pendingShareConsumed) return null;
    _pendingShareConsumed = true;
    for (final arg in _launchArgs) {
      if (arg.contains('youtube.com/') || arg.contains('youtu.be/')) {
        return arg;
      }
    }
    return null;
  }

  @override
  Future<InitialPermissions> getInitialPermissions() async =>
      const InitialPermissions(
        mediaGranted: true,
        notificationsGranted: true,
        mediaRequired: false,
        notificationsRequired: false,
      );

  @override
  Future<bool> requestMediaPermission() async => true;

  @override
  Future<bool> requestNotificationPermission() async => true;

  @override
  Future<DownloadFolderSetting> getDownloadFolder() async {
    await _ensureState();
    final custom = _downloadFolderPath;
    if (custom == null || custom.isEmpty) {
      return const DownloadFolderSetting();
    }
    final exists = await Directory(custom).exists();
    return DownloadFolderSetting(
      uri: custom,
      name: custom.split(Platform.pathSeparator).last,
      isCustom: true,
      available: exists,
      error: exists ? null : 'La carpeta ya no existe: $custom',
    );
  }

  @override
  Future<DownloadFolderSetting?> chooseDownloadFolder() async {
    await _ensureState();
    final String? picked;
    try {
      picked = await _folderPicker();
    } catch (error) {
      throw StateError('No se pudo abrir el selector de carpeta: $error');
    }
    if (picked == null || picked.isEmpty) return null;
    if (!await Directory(picked).exists()) {
      throw StateError('Esa carpeta no existe: $picked');
    }
    _downloadFolderPath = picked;
    _saveState();
    return getDownloadFolder();
  }

  @override
  Future<DownloadFolderSetting> clearDownloadFolder() async {
    await _ensureState();
    _downloadFolderPath = null;
    _saveState();
    return const DownloadFolderSetting();
  }

  /// Carpeta destino de una descarga: la elegida, o
  /// Music/Videos `PocoyiTUBE Music` como en Android.
  Future<Directory> _downloadTargetDir({required bool isVideo}) async {
    await _ensureState();
    final custom = _downloadFolderPath;
    final Directory dir;
    if (custom != null && custom.isNotEmpty) {
      dir = Directory(custom);
    } else {
      final paths = await _resolvePaths();
      dir = Directory(
        _join(isVideo ? paths.videosDir : paths.musicDir, 'PocoyiTUBE Music'),
      );
    }
    await dir.create(recursive: true);
    return dir;
  }

  // ---- Reproductor (media_kit + cola propia) ----

  WindowsPlayerEngine? _engine;
  final List<StreamSubscription<dynamic>> _engineSubs =
      <StreamSubscription<dynamic>>[];
  final StreamController<PlayerState> _playerController =
      StreamController<PlayerState>.broadcast();
  Timer? _ticker;
  PlayerState _playerState = const PlayerState();

  List<MediaItem> _queue = <MediaItem>[];
  List<MediaItem> _originalQueue = <MediaItem>[];
  int _currentIndex = -1;
  int _repeatMode = 0; // 0 off, 1 all, 2 one (como el mapa Kotlin)
  bool _shuffle = false;
  double _speed = 1.0;
  double _volume = 1.0;
  bool _pausedByZeroVolume = false; // +141
  bool _isLoadingStream = false;
  bool _isSeeking = false;
  bool _ended = false;
  bool _orderedCollection = false;
  int _playGeneration = 0;
  final Set<String> _refilledSeeds = <String>{};
  bool _refillInFlight = false;
  int _engineErrorRetries = 0;
  String? _currentLocalPath;
  AudioFormatInfo? _currentFormatInfo;
  String? _playbackError;
  // 1.0.9+98 radio infinita (mismo autoplay real que Android).
  int? _restoredPositionMs;
  int _restoredDurationMs = 0;
  bool _radioActive = false;
  String? _radioTitle;
  bool _radioLoading = false;
  String? _radioError;

  StreamRangeProxy? _streamProxy;

  /// URL reproducible para libmpv: si es googlevideo con tamaño
  /// conocido (`clen`), pasa por el proxy local de rangos cerrados;
  /// si no, la directa tal cual.
  Future<String> _proxyStreamUrl(
    String url,
    Map<String, String>? headers,
  ) async {
    final proxy = _streamProxy ??= StreamRangeProxy(
      onLog: (message) => unawaited(logLine(message)),
    );
    try {
      return await proxy.register(url, headers) ?? url;
    } catch (error) {
      await logLine('proxy de rangos FALLO ($error), URL directa');
      return url;
    }
  }

  WindowsPlayerEngine _resolveEngine() {
    final existing = _engine;
    if (existing != null) return existing;
    final engine = _engineOverride ?? _MediaKitEngine();
    _engine = engine;
    if (_spatialAppEnabled) {
      unawaited(engine.setSpatialAudio(true));
    }
    _engineSubs.addAll(<StreamSubscription<dynamic>>[
      engine.playingStream.listen((_) => _emitPlayer()),
      engine.bufferingStream.listen((_) => _emitPlayer()),
      engine.completedStream.listen((completed) {
        if (completed) unawaited(_onTrackCompleted());
      }),
      engine.errorStream.listen((error) => unawaited(_onEngineError(error))),
    ]);
    return engine;
  }

  MediaItem? get _currentItem =>
      _currentIndex >= 0 && _currentIndex < _queue.length
      ? _queue[_currentIndex]
      : null;

  static String _likeKey(String title, String channel) => '$title|$channel';

  PlayerTrack _trackOf(MediaItem item) => PlayerTrack(
    title: item.title,
    channel: item.channel,
    thumbnailUrl: item.thumbnailUrl,
    videoId: looksLikeYoutubeVideoId(item.id) ? item.id : '',
    isVideo: item.isVideo,
    explicit: item.explicit,
    artistBrowseId: item.artistBrowseId,
    albumBrowseId: item.albumBrowseId,
    albumTitle: item.albumTitle,
    artists: item.artists,
  );

  void _emitPlayer() {
    final item = _currentItem;
    final engine = _engine;
    final durationMs = engine != null && engine.duration.inMilliseconds > 0
        ? engine.duration.inMilliseconds
        : (_restoredDurationMs > 0
              ? _restoredDurationMs
              : (item?.durationMs ?? 0));
    final next = PlayerState(
      title: item?.title,
      channel: item?.channel,
      thumbnailUrl: item?.thumbnailUrl,
      videoId: item != null && looksLikeYoutubeVideoId(item.id) ? item.id : '',
      isVideo: item?.isVideo ?? false,
      explicit: item?.explicit ?? false,
      artistBrowseId: item?.artistBrowseId,
      albumBrowseId: item?.albumBrowseId,
      albumTitle: item?.albumTitle,
      artists: item?.artists ?? const <ArtistRef>[],
      durationMs: durationMs,
      positionMs: _restoredPositionMs ?? engine?.position.inMilliseconds ?? 0,
      isPlaying: engine?.playing ?? false,
      isBuffering: _isLoadingStream || (engine?.buffering ?? false),
      isLoadingStream: _isLoadingStream,
      isSeeking: _isSeeking,
      repeatMode: _repeatMode,
      shuffle: _shuffle,
      playbackSpeed: _speed,
      volume: _volume,
      isLiked:
          item != null &&
          _likedKeys.contains(_likeKey(item.title, item.channel)),
      currentIndex: item == null ? -1 : _currentIndex,
      queue: _queue.map(_trackOf).toList(),
      formatInfo: _currentFormatInfo,
      errorMessage: _playbackError,
      radioActive: _radioActive,
      radioTitle: _radioTitle,
      radioLoading: _radioLoading,
      radioError: _radioError,
    );
    _playerState = next;
    if (!_playerController.isClosed) _playerController.add(next);
    _pushIosNowPlaying(next);
  }

  /// Pantalla bloqueada iPhone: título/artista/tiempos al sistema,
  /// con freno (solo cambios o cada 5 s) para no spamear el canal.
  void _pushIosNowPlaying(PlayerState state) {
    if (!Platform.isIOS || state.title == null) return;
    final key = '${state.title}|${state.channel}|${state.isPlaying}';
    final now = DateTime.now().millisecondsSinceEpoch;
    if (key == _iosNowPlayingKey && now - _iosNowPlayingAtMs < 5000) return;
    _iosNowPlayingKey = key;
    _iosNowPlayingAtMs = now;
    unawaited(
      _iosRemoteChannel
          .invokeMethod<void>('nowPlaying', <String, dynamic>{
            'title': state.title,
            'artist': state.channel,
            'durationMs': state.durationMs,
            'positionMs': state.positionMs,
            'isPlaying': state.isPlaying,
          })
          .catchError((Object _) {}),
    );
  }

  void _startTicker() {
    _ticker?.cancel();
    // Ticker de 250 ms como el nativo: la posición que pinta la UI
    // (y el barrido de letra) sale de aquí.
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_currentItem != null) _emitPlayer();
    });
  }

  @override
  Stream<PlayerState> get playerStateStream async* {
    yield _playerState;
    yield* _playerController.stream;
  }

  void _recordPlayed(MediaItem item) {
    unawaited(() async {
      await _ensureState();
      _recentlyPlayed = <MediaItem>[
        item,
        ..._recentlyPlayed.where((entry) => entry.id != item.id),
      ].take(10).toList();
      _saveState();
    }());
  }

  @override
  Future<void> playStream(
    MediaItem media, {
    bool isVideo = false,
    List<MediaItem> queue = const <MediaItem>[],
    bool fromSearch = false,
    bool orderedCollection = false,
    bool radio = false,
    String? radioTitle,
  }) async {
    await _ensureState();
    final generation = ++_playGeneration;
    _refilledSeeds.clear();
    final isLocal = media.isLocal || media.id.startsWith('local:');
    _radioActive = radio && !isLocal;
    _radioTitle = _radioActive ? (radioTitle ?? media.title) : null;
    _radioError = null;
    _radioLoading = _radioActive;
    _orderedCollection = orderedCollection && queue.isNotEmpty && !isLocal;
    _restoredPositionMs = null;
    _queue = isLocal || (_radioActive && queue.isEmpty)
        ? <MediaItem>[media]
        : windowsQueueItems(
            media,
            queue,
            fromSearch: fromSearch,
            orderedCollection: _orderedCollection,
          );
    _originalQueue = List<MediaItem>.of(_queue);
    _shuffle = false;
    _currentIndex = 0;
    _ended = false;
    _recordPlayed(media);

    // Lo similar se pide EN PARALELO al resolve de la actual (como
    // en Android), pero en colección en orden NO: entra solo al
    // llegar al final de la colección.
    if (!isLocal && !_orderedCollection) {
      unawaited(_attachAutoplayTail(media, generation));
    } else if (_radioActive) {
      _radioLoading = false;
    }
    await _openTrack(0, generation: generation, isVideo: isVideo);
  }

  /// +134: convierte la pista actual a video/canción en el mismo
  /// segundo, conservando el resto de la cola.
  @override
  Future<bool> switchCurrentTrack(
    MediaItem media, {
    required bool isVideo,
    required int positionMs,
  }) async {
    await _ensureState();
    if (_currentIndex < 0 || _currentIndex >= _queue.length) return false;
    final wasPlaying = _engine?.playing ?? false;
    final target = media.copyWith(
      isVideo: isVideo,
      kind: isVideo ? 'video' : 'song',
    );
    _queue = <MediaItem>[
      ..._queue.sublist(0, _currentIndex),
      target,
      ..._queue.sublist(_currentIndex + 1),
    ];
    if (!_shuffle) _originalQueue = List<MediaItem>.of(_queue);
    final generation = ++_playGeneration;
    await _openTrack(
      _currentIndex,
      generation: generation,
      isVideo: isVideo,
      startAt: Duration(milliseconds: positionMs),
      autoplay: wasPlaying,
    );
    return _playbackError == null;
  }

  @override
  Future<bool> playNext(MediaItem media) async {
    await _ensureState();
    if (_currentIndex < 0 || _queue.isEmpty) {
      await playStream(media, isVideo: media.isVideo);
      return true;
    }
    // Justo después de la actual; las ya cargadas (radio o cola
    // normal) esperan después, sin borrarse ni reordenarse.
    final insertAt = (_currentIndex + 1).clamp(0, _queue.length);
    if (insertAt < _queue.length && _queue[insertAt].id == media.id) {
      return true;
    }
    _queue = <MediaItem>[
      ..._queue.sublist(0, insertAt),
      media,
      ..._queue.sublist(insertAt).where((item) => item.id != media.id),
    ];
    if (!_shuffle) _originalQueue = List<MediaItem>.of(_queue);
    _emitPlayer();
    return true;
  }

  @override
  Future<void> stopRadio() async {
    _radioActive = false;
    _radioTitle = null;
    _radioLoading = false;
    _radioError = null;
    _emitPlayer();
  }

  @override
  Future<void> retryRadio() async {
    if (!_radioActive) return;
    _radioError = null;
    _refilledSeeds.clear();
    await _maybeRefill();
  }

  @override
  Future<void> loadMoreRadio() async {
    if (!_radioActive || _radioLoading) return;
    if (_queue.length - 1 - _currentIndex >= 15) return;
    _refilledSeeds.clear();
    await _maybeRefill();
  }

  /// Cola no ordenada: detrás de la actual (y de la siguiente
  /// conocida de su lista, si la hay) entra el autoplay real. Sin
  /// autoplay, la cola se queda como venía.
  Future<void> _attachAutoplayTail(MediaItem seed, int generation) async {
    final autoplay = await fetchAutoplay(seed.id);
    if (generation != _playGeneration) return;
    if (autoplay.isEmpty) {
      if (_radioActive) {
        _radioLoading = false;
        _radioError =
            'La radio no encontró canciones parecidas. '
            'Revisa tu conexión y reintenta.';
        _emitPlayer();
      }
      return;
    }
    if (_radioActive) {
      _radioLoading = false;
      _radioError = null;
    }
    if (_currentItem?.id != seed.id || _shuffle) return;
    final head = _queue.take(2).toList();
    final headIds = head.map((item) => item.id).toSet();
    final tail = autoplay.where((item) => !headIds.contains(item.id));
    if (tail.isEmpty) return;
    _queue = <MediaItem>[...head, ...tail];
    _originalQueue = List<MediaItem>.of(_queue);
    _emitPlayer();
    await logLine(
      'autoplay: cola con ${tail.length} similares de ${seed.title}',
    );
  }

  Future<void> _openTrack(
    int index, {
    required int generation,
    bool? isVideo,
    Duration startAt = Duration.zero,
    bool autoplay = true,
  }) async {
    if (index < 0 || index >= _queue.length) return;
    _currentIndex = index;
    _ended = false;
    _engineErrorRetries = 0;
    final item = _queue[index];
    final engine = _resolveEngine();
    _startTicker();
    _isLoadingStream = true;
    _currentLocalPath = null;
    _currentFormatInfo = null;
    _playbackError = null;
    // La pastilla sale AL INSTANTE con la canción y "Cargando…".
    _emitPlayer();
    _recordPlayed(item);

    final isLocal = item.isLocal || item.id.startsWith('local:');
    final loadStopwatch = Stopwatch()..start();
    try {
      if (isLocal) {
        final path = _localPathOf(item);
        if (path == null || !await File(path).exists()) {
          throw StateError('Archivo no encontrado: ${item.title}');
        }
        if (generation != _playGeneration) return;
        _currentLocalPath = path;
        _currentFormatInfo = await _localFormatInfo(path);
        await engine.open(Uri.file(path).toString());
      } else {
        final resolved = await _resolveWithRetry(
          item,
          isVideo: isVideo ?? item.isVideo,
          generation: generation,
        );
        if (generation != _playGeneration) return;
        if (resolved == null) {
          throw StateError('No se pudo cargar la canción: ${item.title}');
        }
        // 1.0.9+105: googlevideo rechaza con 403 el Range abierto
        // (bytes=0-) o sin Range que pide libmpv; solo acepta
        // rangos CERRADOS (medido en Android/CineMax: 1 MB cerrado
        // da 206). Por eso el probe pasaba y la canción no sonaba
        // en iPhone: la URL era buena, el pedido de mpv no. La URL
        // se sirve por un proxy local que traduce cualquier Range
        // de mpv a rangos cerrados de 1 MB hacia googlevideo.
        final playableUrl = await _proxyStreamUrl(
          resolved.url,
          resolved.httpHeaders,
        );
        await logLine(
          'player: abriendo ${item.title} '
          '${playableUrl == resolved.url ? 'directo' : 'vía proxy local de rangos'}',
        );
        await engine.open(
          playableUrl,
          httpHeaders: playableUrl == resolved.url
              ? resolved.httpHeaders
              : null,
        );
      }
      if (generation != _playGeneration) return;
      await engine.setVolume(_volume);
      await engine.setRate(_speed);
      if (startAt > Duration.zero) await engine.seek(startAt);
      // +134: convertir a video/canción en pausa se queda en
      // pausa, en el mismo segundo.
      if (autoplay) {
        await engine.play();
      } else {
        await engine.pause();
      }
      _isLoadingStream = false;
      unawaited(
        logLine(
          'carga: ${item.title} sonando en '
          '${loadStopwatch.elapsedMilliseconds} ms desde el tap',
        ),
      );
      _emitPlayer();
      unawaited(_prefetchNext());
      unawaited(_maybeRefill());
    } catch (error) {
      if (generation != _playGeneration) return;
      _isLoadingStream = false;
      _playbackError = error is StateError ? error.message : '$error';
      await logLine('player fallo al cargar ${item.title}: $error');
      // Como en Android: fallo de carga = se queda sin pista, con
      // el motivo en el registro (no una pastilla muerta).
      _queue = <MediaItem>[];
      _originalQueue = <MediaItem>[];
      _currentIndex = -1;
      try {
        await engine.stop();
      } catch (_) {}
      _emitPlayer();
    }
  }

  String? _localPathOf(MediaItem item) {
    final raw = item.webpageUrl;
    if (raw == null || raw.isEmpty) {
      // local:<id> sin ruta: buscarla en el registro de descargas.
      if (item.id.startsWith('local:')) {
        final record = _downloads
            .where((entry) => entry.id == item.id.substring(6))
            .firstOrNull;
        return record?.filePath;
      }
      return null;
    }
    if (raw.startsWith('file://')) return Uri.parse(raw).toFilePath();
    return raw;
  }

  /// Resolve de la canción tocada: la carrera InnerTube∥yt-dlp de
  /// [_doResolveStream] ya cubre el reintento transitorio sin
  /// esperas en serie. Aquí solo se traduce "sin URL" a error
  /// visible; nunca silencio.
  Future<WindowsResolvedStream?> _resolveWithRetry(
    MediaItem item, {
    required bool isVideo,
    required int generation,
  }) async {
    try {
      final resolved = await _resolveStream(item, isVideo: isVideo);
      if (resolved != null && resolved.url.isNotEmpty) return resolved;
      throw StateError(
        'No se pudo reproducir ${item.title}: ningún cliente dio URL',
      );
    } catch (error) {
      await logLine('carga: ${item.title} resolve FALLO ($error)');
      // Motivo real por cliente (1.0.9+106), no "resolve sin URL".
      if (error is InnerTubeException &&
          !error.message.startsWith('No reproducible')) {
        throw StateError(
          'No se pudo reproducir ${item.title}: ${error.message}',
        );
      }
      rethrow;
    }
  }

  Future<void> _prefetchNext() async {
    final nextIndex = _currentIndex + 1;
    if (nextIndex >= _queue.length) return;
    final next = _queue[nextIndex];
    if (next.isLocal || next.id.startsWith('local:')) return;
    try {
      await _resolveStream(
        next,
        isVideo: next.isVideo,
        allowYtDlpFallback: false,
      );
    } catch (_) {
      // Sin prefetch, el salto resuelve al momento.
    }
  }

  /// Relleno de cola al acercarse al final (quedan ≤2 detrás):
  /// primero el resto de la colección en orden (ya va en la cola en
  /// Windows, así que al acabarla entra lo similar), si no el
  /// autoplay de la que suena. Sin repetición y una vez por canción.
  Future<void> _maybeRefill() async {
    if (_refillInFlight || _repeatMode != 0) return;
    final seed = _currentItem;
    if (seed == null || seed.isLocal || seed.id.startsWith('local:')) {
      return;
    }
    final threshold = _radioActive ? 6 : 2;
    if (_queue.length - 1 - _currentIndex > threshold && !_ended) return;
    if (!_radioActive && _refilledSeeds.contains(seed.id)) return;
    _refillInFlight = true;
    try {
      if (_radioActive) {
        _radioLoading = true;
        _emitPlayer();
      }
      final autoplay = await fetchAutoplay(seed.id);
      final current = _currentItem;
      if (autoplay.isEmpty) {
        if (_radioActive) {
          _radioLoading = false;
          _radioError =
              'La radio no pudo cargar más canciones parecidas. '
              'Revisa tu conexión y reintenta.';
          _emitPlayer();
        }
        return;
      }
      if (!_radioActive && current?.id != seed.id) return;
      if (_queue.length - 1 - _currentIndex > threshold && !_ended) return;
      final queuedIds = _queue.map((item) => item.id).toSet();
      final fresh = autoplay
          .where((item) => item.id != seed.id && !queuedIds.contains(item.id))
          .toList();
      if (fresh.isEmpty) {
        if (_radioActive) {
          _radioLoading = false;
          _radioError =
              'La radio no encontró canciones nuevas parecidas. '
              'Reintenta en un momento.';
          _emitPlayer();
        }
        return;
      }
      _refilledSeeds.add(seed.id);
      if (_radioActive) {
        _radioLoading = false;
        _radioError = null;
      }
      _queue = <MediaItem>[..._queue, ...fresh];
      if (!_shuffle) _originalQueue = List<MediaItem>.of(_queue);
      if (_orderedCollection) {
        _orderedCollection = false;
        await logLine(
          'colección terminada: entra música similar tras ${seed.title}',
        );
      }
      await logLine(
        'autoplay: cola rellenada con ${fresh.length} similares de '
        '${seed.title}',
      );
      _emitPlayer();
      if (_ended && _currentIndex + 1 < _queue.length) {
        await _openTrack(_currentIndex + 1, generation: _playGeneration);
      }
    } finally {
      _refillInFlight = false;
    }
  }

  Future<void> _onTrackCompleted() async {
    if (_currentItem == null || _isLoadingStream) return;
    if (_repeatMode == 2) {
      final engine = _resolveEngine();
      await engine.seek(Duration.zero);
      await engine.play();
      return;
    }
    if (_currentIndex + 1 < _queue.length) {
      await _openTrack(_currentIndex + 1, generation: _playGeneration);
      return;
    }
    if (_repeatMode == 1 && _queue.isNotEmpty) {
      await _openTrack(0, generation: _playGeneration);
      return;
    }
    _ended = true;
    _emitPlayer();
    await _maybeRefill();
  }

  Future<void> _onEngineError(String error) async {
    final item = _currentItem;
    if (item == null) return;
    await logLine('player error (${item.title}): $error');
    if (item.isLocal || item.id.startsWith('local:')) {
      _playbackError = 'No se pudo reproducir ${item.title}: $error';
      _isLoadingStream = false;
      _emitPlayer();
      return;
    }
    if (_engineErrorRetries >= 1) {
      // Error real visible (antes silencio: mini-reproductor mudo).
      _playbackError = 'No se pudo reproducir ${item.title}: $error';
      _isLoadingStream = false;
      _emitPlayer();
      return;
    }
    _engineErrorRetries++;
    // URL muerta a media canción: re-resolver una vez y seguir donde
    // iba (la caché se invalida antes, como en Android).
    final position = _resolveEngine().position;
    _streamCache.remove(item.id);
    _innertube?.invalidateStreamCache(item.id, isVideo: item.isVideo);
    await _openTrack(
      _currentIndex,
      generation: _playGeneration,
      startAt: position,
    );
  }

  @override
  Future<void> restoreSession(Map<String, dynamic> snapshot) async {
    if (_currentItem != null) return;
    final queue = (snapshot['queue'] as List<dynamic>? ?? <dynamic>[])
        .whereType<Map<dynamic, dynamic>>()
        .map((e) => MediaItem.fromJson(Map<String, dynamic>.from(e)))
        .where((item) => item.id.isNotEmpty && item.title.isNotEmpty)
        .toList();
    if (queue.isEmpty) return;
    _queue = queue;
    _originalQueue = List<MediaItem>.of(queue);
    _currentIndex = ((snapshot['currentIndex'] as num?)?.toInt() ?? 0).clamp(
      0,
      queue.length - 1,
    );
    _restoredPositionMs = (snapshot['positionMs'] as num?)?.toInt() ?? 0;
    _restoredDurationMs = (snapshot['durationMs'] as num?)?.toInt() ?? 0;
    _radioActive = snapshot['radioActive'] as bool? ?? false;
    _radioTitle = snapshot['radioTitle'] as String?;
    _radioLoading = false;
    _radioError = null;
    _orderedCollection = _radioActive && queue.length > _currentIndex + 1;
    _emitPlayer();
  }

  @override
  Future<void> togglePlay() async {
    if (_currentItem == null) return;
    final restored = _restoredPositionMs;
    if (restored != null) {
      final item = _currentItem!;
      final queue = _queue.sublist(_currentIndex);
      final radio = _radioActive;
      final radioTitle = _radioTitle;
      _restoredPositionMs = null;
      await playStream(
        item,
        queue: queue,
        orderedCollection: true,
        radio: radio,
        radioTitle: radioTitle,
      );
      if (restored > 0) await seekTo(restored);
      return;
    }
    final engine = _resolveEngine();
    if (_ended) {
      _ended = false;
      await engine.seek(Duration.zero);
      await engine.play();
    } else if (engine.playing) {
      _pausedByZeroVolume = false;
      await engine.pause();
    } else {
      await engine.play();
    }
    _emitPlayer();
  }

  /// Pausa explícita (1.0.13+126, temporizador): solo pausa, no
  /// reanuda ni limpia la cola. Con sesión restaurada sin resolver
  /// no hay nada sonando y la posición guardada se conserva.
  @override
  Future<void> pausePlayback() async {
    _pausedByZeroVolume = false;
    if (_currentItem == null || _restoredPositionMs != null) return;
    final engine = _resolveEngine();
    if (engine.playing) await engine.pause();
    _emitPlayer();
  }

  @override
  Future<void> seekTo(int ms) async {
    if (_currentItem == null) return;
    final engine = _resolveEngine();
    if (engine.playing) _isSeeking = true;
    final durationMs = engine.duration.inMilliseconds;
    final clamped = ms.clamp(0, durationMs > 0 ? durationMs : ms);
    await engine.seek(Duration(milliseconds: clamped));
    _emitPlayer();
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        _isSeeking = false;
        _emitPlayer();
      }),
    );
  }

  @override
  Future<void> next() async {
    if (_currentIndex + 1 < _queue.length) {
      await _openTrack(_currentIndex + 1, generation: _playGeneration);
    } else if (_repeatMode == 1 && _queue.isNotEmpty) {
      await _openTrack(0, generation: _playGeneration);
    }
  }

  @override
  Future<void> previous() async {
    if (_currentItem == null) return;
    final engine = _resolveEngine();
    // Como ExoPlayer: con más de 3 s sonados, "anterior" reinicia
    // la canción; si no, salta a la anterior.
    if (engine.position.inMilliseconds > 3000 || _currentIndex <= 0) {
      await engine.seek(Duration.zero);
      _ended = false;
      await engine.play();
      _emitPlayer();
      return;
    }
    await _openTrack(_currentIndex - 1, generation: _playGeneration);
  }

  @override
  Future<void> cycleRepeatMode() async {
    _repeatMode = (_repeatMode + 1) % 3;
    _emitPlayer();
  }

  @override
  Future<void> toggleShuffle() async {
    final current = _currentItem;
    if (current == null) {
      _shuffle = !_shuffle;
      _emitPlayer();
      return;
    }
    if (!_shuffle) {
      final rest = <MediaItem>[
        for (var i = 0; i < _queue.length; i++)
          if (i != _currentIndex) _queue[i],
      ]..shuffle(_random);
      _queue = <MediaItem>[current, ...rest];
      _currentIndex = 0;
      _shuffle = true;
    } else {
      final restored = List<MediaItem>.of(_originalQueue);
      final index = restored.indexWhere((item) => item.id == current.id);
      _queue = restored;
      _currentIndex = index >= 0 ? index : 0;
      _shuffle = false;
    }
    _emitPlayer();
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    _speed = speed;
    await _resolveEngine().setRate(speed);
    _emitPlayer();
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 1.0);
    final engine = _resolveEngine();
    await engine.setVolume(_volume);
    // +141: 0 pausa; subir aunque sea un poco reanuda solo si
    // la pausa fue por volumen 0, no si fue manual.
    if (_volume <= 0) {
      if (engine.playing) {
        _pausedByZeroVolume = true;
        await engine.pause();
      }
    } else if (_pausedByZeroVolume) {
      _pausedByZeroVolume = false;
      if (_currentItem != null && !engine.playing) await engine.play();
    }
    _emitPlayer();
  }

  @override
  Future<void> playAt(int index) async {
    if (index < 0 || index >= _queue.length) return;
    await _openTrack(index, generation: _playGeneration);
  }

  @override
  Future<void> toggleLike() async {
    final item = _currentItem;
    if (item == null) return;
    final key = _likeKey(item.title, item.channel);
    if (!_likedKeys.remove(key)) _likedKeys.add(key);
    _saveState();
    _emitPlayer();
  }

  @override
  Future<void> setLiked({
    required String title,
    required String channel,
    required bool liked,
  }) async {
    await _ensureState();
    final key = _likeKey(title, channel);
    if (liked) {
      _likedKeys.add(key);
    } else {
      _likedKeys.remove(key);
    }
    _saveState();
    _emitPlayer();
  }

  @override
  Future<void> stopPlayback() async {
    _playGeneration++;
    _queue = <MediaItem>[];
    _originalQueue = <MediaItem>[];
    _currentIndex = -1;
    _shuffle = false;
    _ended = false;
    _isLoadingStream = false;
    _currentLocalPath = null;
    _currentFormatInfo = null;
    _playbackError = null;
    _ticker?.cancel();
    try {
      await _engine?.stop();
    } catch (_) {}
    _emitPlayer();
  }

  /// Libera el motor y los streams (cierre de la app / tests).
  Future<void> dispose() async {
    _disposed = true;
    _ticker?.cancel();
    for (final sub in _engineSubs) {
      await sub.cancel();
    }
    await _streamProxy?.close();
    await _engine?.dispose();
    await _playerController.close();
    await _downloadsController.close();
    await _audioRouteController.close();
    await _shareController.close();
    // Que ninguna escritura de estado quede volando tras el cierre.
    await _saveChain;
  }

  // ---- Descargas (yt-dlp.exe + ffmpeg) ----

  final StreamController<List<DownloadEntity>> _downloadsController =
      StreamController<List<DownloadEntity>>.broadcast();
  final Map<String, WindowsRunningProcess> _activeProcesses =
      <String, WindowsRunningProcess>{};
  final Set<String> _cancelledDownloads = <String>{};

  List<DownloadEntity> _downloadEntities() {
    final sorted = List<_DownloadRecord>.of(_downloads)
      ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
    return sorted.map((record) => record.toEntity()).toList();
  }

  void _emitDownloads() {
    if (!_downloadsController.isClosed) {
      _downloadsController.add(_downloadEntities());
    }
  }

  @override
  Stream<List<DownloadEntity>> get downloadsStream async* {
    await _ensureState();
    yield _downloadEntities();
    yield* _downloadsController.stream;
  }

  @override
  Future<List<DownloadEntity>> getDownloads() async {
    await _ensureState();
    return _downloadEntities();
  }

  String _newDownloadId() {
    final custom = _idGenerator;
    if (custom != null) return custom();
    final suffix = List<String>.generate(
      8,
      (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[_random.nextInt(36)],
    ).join();
    return 'dl_$suffix';
  }

  @override
  Future<String?> startDownload(
    MediaItem media, {
    String mode = 'AUDIO',
    String audioFormat = 'MP3',
    String audioBitrate = '320',
    String videoFormat = 'MP4',
    int? videoHeight,
    int flacBitDepth = 16,
  }) async {
    lastStartDownloadError = null;
    await _ensureState();
    final isVideo = mode.toUpperCase() == 'VIDEO';
    final format = isVideo
        ? videoFormat.toUpperCase()
        : audioFormat.toUpperCase();
    final url = media.webpageUrl != null && media.webpageUrl!.isNotEmpty
        ? media.webpageUrl!
        : (looksLikeYoutubeVideoId(media.id)
              ? 'https://music.youtube.com/watch?v=${media.id}'
              : null);
    if (url == null) {
      lastStartDownloadError =
          'Esta canción no trae enlace de YouTube para descargar.';
      return null;
    }
    // La fila existe ANTES de devolver el id (lección 5.1: si no, el
    // refresco de la UI lee antes de que exista y no aparece).
    final record = _DownloadRecord(
      id: _newDownloadId(),
      videoId: looksLikeYoutubeVideoId(media.id) ? media.id : '',
      title: media.title,
      channel: media.channel,
      thumbnailUrl: media.thumbnailUrl,
      sourceUrl: url,
      mode: isVideo ? 'VIDEO' : 'AUDIO',
      format: format,
      audioBitrate: audioBitrate,
      videoHeight: videoHeight,
      flacBitDepth: flacBitDepth,
      status: 'QUEUED',
      explicit: media.explicit,
      artistBrowseId: media.artistBrowseId,
      albumBrowseId: media.albumBrowseId,
      albumTitle: media.albumTitle,
      year: media.year,
      durationMs: media.durationMs,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _downloads.add(record);
    _saveState();
    _emitDownloads();
    unawaited(_runDownload(record, media));
    return record.id;
  }

  Future<void> _runDownload(_DownloadRecord record, MediaItem media) async {
    final id = record.id;
    record.status = 'DOWNLOADING';
    record.progress = 0;
    _saveState();
    _emitDownloads();

    // Letra y portada en paralelo con la bajada (solo audio), como
    // el DownloadEmbedder de Android: no frenan la ruta rápida y la
    // incrustación espera acotado al final.
    Future<LyricsResult?>? pendingLyrics;
    Future<List<int>?>? pendingCover;
    if (!record.isVideo) {
      pendingLyrics = fetchLyrics(
        record.videoId,
        record.title,
        record.channel,
        record.durationMs ?? 0,
      );
      pendingCover = _downloadCoverBytes(record.thumbnailUrl);
    }

    Directory? staging;
    try {
      if (Platform.isIOS) {
        await _runDownloadIosDirect(record, media);
        return;
      }
      final engineState = await ensureEngineReady();
      if (engineState != EngineState.ready) {
        throw StateError(
          'No se pudieron preparar yt-dlp/ffmpeg en este equipo',
        );
      }
      if (_cancelledDownloads.contains(id)) {
        throw const _DownloadCancelled();
      }
      final paths = await _resolvePaths();
      staging = Directory(_join(_join(paths.cacheDir, 'downloads'), id));
      await staging.create(recursive: true);
      final ext = record.format.toLowerCase();
      final template = _join(staging.path, 'download.%(ext)s');
      final args = buildWindowsYtDlpArgs(
        url: record.sourceUrl!,
        outputTemplate: template,
        ffmpegDir: _toolsDir!,
        isVideo: record.isVideo,
        audioFormat: record.format,
        audioBitrate: record.audioBitrate,
        videoHeight: record.videoHeight,
        flacBitDepth: record.flacBitDepth,
      );
      final process = await _runner.start(_ytDlpExe!, args);
      _activeProcesses[id] = process;
      if (_cancelledDownloads.contains(id)) process.kill();
      final tail = <String>[];
      var lastEmitMs = 0;
      await for (final line in process.lines) {
        tail.add(line);
        if (tail.length > 30) tail.removeAt(0);
        final progress = parseWindowsYtDlpProgress(line);
        if (progress != null && progress != record.progress) {
          record.progress = progress;
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - lastEmitMs > 320 || progress >= 99) {
            lastEmitMs = now;
            _emitDownloads();
          }
        }
      }
      final exitCode = await process.exitCode;
      _activeProcesses.remove(id);
      if (_cancelledDownloads.contains(id)) {
        throw const _DownloadCancelled();
      }
      if (exitCode != 0) {
        final errorLine = tail
            .where((line) => line.contains('ERROR'))
            .lastOrNull;
        throw StateError(
          errorLine?.replaceFirst(RegExp(r'^ERROR:\s*'), '') ??
              'yt-dlp salió con código $exitCode',
        );
      }
      final produced = await staging
          .list()
          .where((entity) => entity is File)
          .cast<File>()
          .where(
            (file) =>
                file.path.toLowerCase().endsWith('.$ext') &&
                !file.path.endsWith('.part'),
          )
          .toList();
      if (produced.isEmpty) {
        throw StateError('yt-dlp no produjo el archivo .$ext');
      }
      var file = produced.first;

      if (!record.isVideo && ext != 'wav') {
        record.progress = 99;
        _emitDownloads();
        file = await _embedMetadata(
          record: record,
          media: media,
          file: file,
          staging: staging,
          pendingLyrics: pendingLyrics,
          pendingCover: pendingCover,
        );
      }
      if (_cancelledDownloads.contains(id)) {
        throw const _DownloadCancelled();
      }

      final targetDir = await _downloadTargetDir(isVideo: record.isVideo);
      final baseName =
          sanitizeWindowsFileBaseName(record.title) ?? 'PocoyiTUBE Music';
      var destination = File(_join(targetDir.path, '$baseName.$ext'));
      var counter = 2;
      while (await destination.exists()) {
        destination = File(_join(targetDir.path, '$baseName ($counter).$ext'));
        counter++;
      }
      await file.copy(destination.path);
      record.status = 'COMPLETED';
      record.progress = 100;
      record.filePath = destination.path;
      record.errorMessage = null;
      await logLine(
        'descarga: completada $id (${record.title}) -> '
        '${destination.path.split(Platform.pathSeparator).last}',
      );
    } on _DownloadCancelled {
      record.status = 'CANCELLED';
      record.errorMessage = null;
      await logLine('descarga: cancelada $id (${record.title})');
    } catch (error) {
      if (_cancelledDownloads.contains(id)) {
        record.status = 'CANCELLED';
        record.errorMessage = null;
      } else {
        record.status = 'FAILED';
        record.errorMessage = error is StateError
            ? error.message
            : error.toString();
        await logLine('descarga: FALLO $id (${record.title}): $error');
      }
    } finally {
      _activeProcesses.remove(id);
      _cancelledDownloads.remove(id);
      if (staging != null) {
        try {
          await staging.delete(recursive: true);
        } catch (_) {}
      }
      _saveState();
      _emitDownloads();
    }
  }

  /// Descarga directa iPhone: resuelve el stream por InnerTube y
  /// baja los bytes en rangos cerrados de 1 MB (googlevideo rechaza
  /// rango abierto con 403, lección PocoyiTUBE general). Sin ffmpeg
  /// no hay conversión: se guarda el formato real (m4a/opus/mp4) y
  /// la etiqueta lo dice honesto.
  Future<void> _runDownloadIosDirect(
    _DownloadRecord record,
    MediaItem media,
  ) async {
    final id = record.id;
    try {
      final resolved = await _resolveStream(
        media,
        isVideo: record.isVideo,
        allowYtDlpFallback: false,
      );
      if (resolved == null) {
        throw StateError('No se pudo resolver la canción para descargar');
      }
      final uri = Uri.parse(resolved.url);
      final itag = uri.queryParameters['itag'];
      final ext = switch (itag) {
        '140' || '139' || '141' => 'm4a',
        '251' || '250' || '249' => 'opus',
        '18' || '22' => 'mp4',
        _ => record.isVideo ? 'mp4' : 'm4a',
      };
      record.format = ext.toUpperCase();
      final targetDir = await _downloadTargetDir(isVideo: record.isVideo);
      final baseName =
          sanitizeWindowsFileBaseName(record.title) ?? 'PocoyiTUBE Music';
      var destination = File(_join(targetDir.path, '$baseName.$ext'));
      var counter = 2;
      while (await destination.exists()) {
        destination = File(_join(targetDir.path, '$baseName ($counter).$ext'));
        counter++;
      }
      final sink = destination.openWrite();
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 30);
      try {
        var start = 0;
        int? total;
        var lastEmitMs = 0;
        while (true) {
          if (_cancelledDownloads.contains(id)) {
            throw const _DownloadCancelled();
          }
          final end = start + 1024 * 1024 - 1;
          final request = await client
              .getUrl(uri)
              .timeout(const Duration(seconds: 30));
          resolved.httpHeaders?.forEach(request.headers.set);
          request.headers.set('Range', 'bytes=$start-$end');
          final response = await request.close().timeout(
            const Duration(seconds: 60),
          );
          if (response.statusCode != 206 && response.statusCode != 200) {
            await response.drain<void>();
            throw StateError('La descarga falló (HTTP ${response.statusCode})');
          }
          final range = response.headers.value('content-range');
          final totalMatch = range == null
              ? null
              : RegExp(r'/(\d+)$').firstMatch(range);
          if (totalMatch != null) {
            total = int.tryParse(totalMatch.group(1)!);
          }
          var got = 0;
          await for (final chunk in response) {
            sink.add(chunk);
            got += chunk.length;
          }
          start += got;
          if (total != null && total > 0) {
            record.progress = (start * 100 ~/ total).clamp(0, 99);
            final now = DateTime.now().millisecondsSinceEpoch;
            if (now - lastEmitMs > 320) {
              lastEmitMs = now;
              _emitDownloads();
            }
          }
          if (got == 0 || (total != null && start >= total)) break;
          if (response.statusCode == 200) break;
        }
      } finally {
        client.close(force: true);
        await sink.close();
      }
      if (_cancelledDownloads.contains(id)) {
        try {
          await destination.delete();
        } catch (_) {}
        throw const _DownloadCancelled();
      }
      record.status = 'COMPLETED';
      record.progress = 100;
      record.filePath = destination.path;
      record.errorMessage = null;
      await logLine('descarga iPhone: completada $id (${record.title})');
    } on _DownloadCancelled {
      record.status = 'CANCELLED';
      record.errorMessage = null;
    } catch (error) {
      if (_cancelledDownloads.contains(id)) {
        record.status = 'CANCELLED';
        record.errorMessage = null;
      } else {
        record.status = 'FAILED';
        record.errorMessage = error is StateError
            ? error.message
            : error.toString();
        await logLine('descarga iPhone: FALLO $id (${record.title}): $error');
      }
    } finally {
      _cancelledDownloads.remove(id);
      _saveState();
      _emitDownloads();
    }
  }

  Future<List<int>?> _downloadCoverBytes(String? url) async {
    if (url == null || !url.startsWith('http')) return null;
    // Portada en buena calidad: maxresdefault con reintento a
    // hqdefault (regla de la app).
    final candidates = <String>[url];
    if (url.contains('hqdefault')) {
      candidates.insert(0, url.replaceAll('hqdefault', 'maxresdefault'));
    }
    for (final candidate in candidates) {
      try {
        final response = await _http.get(
          Uri.parse(candidate),
          timeout: const Duration(seconds: 15),
        );
        if (response.ok && response.bytes.length > 1024) {
          return response.bytes;
        }
      } catch (_) {}
    }
    return null;
  }

  /// Incrusta metadata + letra + portada con ffmpeg en copia (sin
  /// recodificar), espejo de DownloadEmbedder. Si algo falla se
  /// publica el archivo original: la incrustación nunca tumba la
  /// descarga. WAV no admite portada/letra en el contenedor: se
  /// publica tal cual (el llamador ya lo salta).
  Future<File> _embedMetadata({
    required _DownloadRecord record,
    required MediaItem media,
    required File file,
    required Directory staging,
    required Future<LyricsResult?>? pendingLyrics,
    required Future<List<int>?>? pendingCover,
  }) async {
    try {
      final lyrics = pendingLyrics == null
          ? null
          : await pendingLyrics.timeout(
              const Duration(seconds: 20),
              onTimeout: () => null,
            );
      final coverBytes = pendingCover == null
          ? null
          : await pendingCover.timeout(
              const Duration(seconds: 15),
              onTimeout: () => null,
            );
      final formatted = lyrics == null
          ? null
          : formatWindowsLyricsForEmbed(lyrics.lines);
      final ext = record.format.toLowerCase();
      File? coverFile;
      if (coverBytes != null && ext != 'opus') {
        coverFile = File(_join(staging.path, 'cover.jpg'));
        await coverFile.writeAsBytes(coverBytes, flush: true);
      }
      final embedded = File(_join(staging.path, 'embedded.$ext'));
      final args = <String>['-y', '-i', file.path];
      if (coverFile != null) args.addAll(<String>['-i', coverFile.path]);
      args.addAll(<String>['-map', '0:a']);
      if (coverFile != null) {
        args.addAll(<String>['-map', '1:v']);
      } else if (ext != 'opus') {
        args.addAll(<String>['-map', '0:v?']);
      }
      args.addAll(<String>['-c:a', 'copy']);
      if (ext != 'opus') {
        args.addAll(<String>[
          '-c:v',
          'mjpeg',
          '-disposition:v',
          'attached_pic',
        ]);
      }
      args.addAll(<String>['-map_metadata', '-1']);
      final metadata = <(String, String)>[
        if (record.title.trim().isNotEmpty) ('title', record.title.trim()),
        if (_cleanArtist(record.channel).isNotEmpty)
          ('artist', _cleanArtist(record.channel)),
        if ((record.albumTitle ?? '').trim().isNotEmpty)
          ('album', record.albumTitle!.trim()),
        if (record.year != null && record.year! >= 1000 && record.year! <= 9999)
          ('date', '${record.year}'),
        if (formatted != null)
          (
            ext == 'flac' || ext == 'opus' ? 'LYRICS' : 'lyrics',
            formatted.text,
          ),
        if (ext == 'opus' && coverBytes != null)
          ('METADATA_BLOCK_PICTURE', _opusPictureBlock(coverBytes)),
      ];
      for (final (key, value) in metadata) {
        args.addAll(<String>['-metadata', '$key=$value']);
      }
      if (ext == 'mp3') {
        args.addAll(<String>['-id3v2_version', '3', '-write_id3v1', '0']);
      }
      args.add(embedded.path);
      final process = await _runner.start(_ffmpegExe!, args);
      _activeProcesses[record.id] = process;
      await process.lines.drain<void>();
      final exitCode = await process.exitCode;
      _activeProcesses.remove(record.id);
      if (_cancelledDownloads.contains(record.id)) {
        throw const _DownloadCancelled();
      }
      if (exitCode != 0 || !await embedded.exists()) {
        await logLine(
          'incrustar: ffmpeg salió $exitCode, se publica el original '
          '(${record.id})',
        );
        return file;
      }
      await logLine(
        'incrustar: letra=${formatted?.kind ?? 'sin letra'} '
        'portada=${coverBytes != null ? 'sí' : 'no'} ${record.id}',
      );
      return embedded;
    } on _DownloadCancelled {
      rethrow;
    } catch (error) {
      await logLine('incrustar FALLO (${record.id}): $error');
      return file;
    }
  }

  static String _cleanArtist(String channel) =>
      channel.trim().replaceAll(RegExp(r'\s*[-–]\s*Topic$'), '').trim();

  /// Bloque FLAC picture (tipo 3, JPEG) en base64 para Opus. Las
  /// dimensiones salen del SOF del JPEG; si no se leen, 0 (los
  /// reproductores lo toleran y la portada se ve igual).
  static String _opusPictureBlock(List<int> jpeg) {
    var width = 0;
    var height = 0;
    for (var i = 0; i + 9 < jpeg.length; i++) {
      if (jpeg[i] == 0xFF && (jpeg[i + 1] == 0xC0 || jpeg[i + 1] == 0xC2)) {
        height = (jpeg[i + 5] << 8) | jpeg[i + 6];
        width = (jpeg[i + 7] << 8) | jpeg[i + 8];
        break;
      }
    }
    final out = BytesBuilder();
    void u32(int value) {
      out.add(<int>[
        (value >> 24) & 0xFF,
        (value >> 16) & 0xFF,
        (value >> 8) & 0xFF,
        value & 0xFF,
      ]);
    }

    final mime = utf8.encode('image/jpeg');
    u32(3);
    u32(mime.length);
    out.add(mime);
    u32(0);
    u32(width);
    u32(height);
    u32(24);
    u32(0);
    u32(jpeg.length);
    out.add(jpeg);
    return base64Encode(out.toBytes());
  }

  @override
  Future<void> cancelDownload(String downloadId) async {
    await _ensureState();
    _cancelledDownloads.add(downloadId);
    _activeProcesses[downloadId]?.kill();
    final record = _downloads
        .where((entry) => entry.id == downloadId)
        .firstOrNull;
    if (record != null &&
        (record.status == 'QUEUED' || record.status == 'DOWNLOADING')) {
      record.status = 'CANCELLED';
      record.errorMessage = null;
      _saveState();
      _emitDownloads();
    }
  }

  @override
  Future<void> deleteDownload(String downloadId) async {
    await _ensureState();
    _cancelledDownloads.add(downloadId);
    _activeProcesses[downloadId]?.kill();
    final record = _downloads
        .where((entry) => entry.id == downloadId)
        .firstOrNull;
    if (record?.filePath != null) {
      try {
        final file = File(record!.filePath!);
        if (await file.exists()) await file.delete();
      } catch (error) {
        await logLine('descarga: no se borró el archivo ($error)');
      }
    }
    _downloads.removeWhere((entry) => entry.id == downloadId);
    _saveState();
    _emitDownloads();
  }

  @override
  Future<String?> retryDownload(String downloadId) async {
    await _ensureState();
    final record = _downloads
        .where((entry) => entry.id == downloadId)
        .firstOrNull;
    if (record == null) return null;
    if (record.status != 'FAILED' && record.status != 'CANCELLED') {
      return null;
    }
    if (record.videoId.isEmpty && (record.sourceUrl ?? '').isEmpty) {
      return null;
    }
    return startDownload(
      MediaItem(
        id: record.videoId,
        title: record.title,
        channel: record.channel,
        thumbnailUrl: record.thumbnailUrl,
        webpageUrl: record.sourceUrl,
        explicit: record.explicit,
        artistBrowseId: record.artistBrowseId,
        albumBrowseId: record.albumBrowseId,
        albumTitle: record.albumTitle,
        year: record.year,
        durationMs: record.durationMs,
      ),
      mode: record.mode,
      audioFormat: record.isVideo ? 'MP3' : record.format,
      audioBitrate: record.audioBitrate,
      videoFormat: record.isVideo ? record.format : 'MP4',
      videoHeight: record.videoHeight,
      flacBitDepth: record.flacBitDepth,
    );
  }

  /// Datos de un enlace de YouTube con yt-dlp `--dump-single-json`
  /// (la hoja flotante al abrir la app con un enlace).
  @override
  Future<MediaItem?> fetchVideoDetails(String url) async {
    try {
      final engineState = await ensureEngineReady();
      if (engineState != EngineState.ready) return null;
      final process = await _runner.start(_ytDlpExe!, <String>[
        '--no-playlist',
        '--no-warnings',
        '--dump-single-json',
        url,
      ]);
      final lines = await process.lines.toList();
      final exitCode = await process.exitCode;
      if (exitCode != 0) return null;
      final decoded = jsonDecode(lines.join('\n'));
      if (decoded is! Map<String, dynamic>) return null;
      final id = decoded['id'] as String? ?? '';
      final title = decoded['title'] as String? ?? '';
      if (id.isEmpty || title.isEmpty) return null;
      String? thumbnail;
      final thumbnails = decoded['thumbnails'] as List<dynamic>?;
      if (thumbnails != null && thumbnails.isNotEmpty) {
        var bestWidth = -1;
        for (final raw in thumbnails.whereType<Map<dynamic, dynamic>>()) {
          final width = (raw['width'] as num?)?.toInt() ?? 0;
          final thumbUrl = raw['url'] as String?;
          if (thumbUrl != null && width >= bestWidth) {
            bestWidth = width;
            thumbnail = thumbUrl;
          }
        }
      }
      thumbnail ??= 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
      final durationSeconds = (decoded['duration'] as num?)?.toInt();
      return MediaItem(
        id: id,
        title: title,
        channel:
            decoded['channel'] as String? ??
            decoded['uploader'] as String? ??
            '',
        thumbnailUrl: thumbnail,
        webpageUrl:
            decoded['webpage_url'] as String? ??
            'https://www.youtube.com/watch?v=$id',
        durationMs: durationSeconds == null ? null : durationSeconds * 1000,
        kind: 'video',
        isVideo: true,
      );
    } catch (error) {
      await logLine('fetchVideoDetails FALLO ($url): $error');
      return null;
    }
  }

  /// En Windows no hay descargas de la versión Kotlin que importar.
  @override
  Future<int> importKotlinDownloads() async => 0;

  // ---- Letras (lrc.red + LRCLIB + Unison en paralelo) ----

  static const String _lyricsUserAgent =
      'PocoyiTUBE (https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music)';

  Future<String?> _lyricsGetText(Uri url) async {
    try {
      final response = await _http.get(
        url,
        headers: const <String, String>{
          'User-Agent': _lyricsUserAgent,
          'Accept': 'application/json',
        },
        timeout: const Duration(seconds: 6),
      );
      return response.ok ? response.text : null;
    } catch (_) {
      return null;
    }
  }

  /// Misma cadena que Android sin YTM/InnerTubeX (esos dos necesitan
  /// el cliente InnerTube): gana el primer resultado con tiempos
  /// por palabra, si no el primer line-synced, si no el plano. Si
  /// el ganador con barrido empieza tarde (>3 s) se le antepone el
  /// prefijo de una fuente line-synced.
  @override
  Future<LyricsResult?> fetchLyrics(
    String videoId,
    String title,
    String artist,
    int durationMs,
  ) async {
    try {
      final results = await Future.wait<List<LyricLine>?>(
        <Future<List<LyricLine>?>>[
          _fetchLyricsLrcRed(title, artist, durationMs),
          _fetchLyricsLrclib(title, artist, durationMs),
          _fetchLyricsUnison(title, artist, durationMs),
        ],
      );
      List<LyricLine>? picked;
      var pickedIndex = -1;
      for (var i = 0; i < results.length && picked == null; i++) {
        final lines = results[i];
        if (lines != null &&
            lines.isNotEmpty &&
            lines.any((line) => line.words.isNotEmpty)) {
          picked = lines;
          pickedIndex = i;
        }
      }
      for (var i = 0; i < results.length && picked == null; i++) {
        final lines = results[i];
        if (lines != null &&
            lines.isNotEmpty &&
            lines.any((line) => line.startMs > 0)) {
          picked = lines;
          pickedIndex = i;
        }
      }
      for (var i = 0; i < results.length && picked == null; i++) {
        final lines = results[i];
        if (lines != null && lines.isNotEmpty) {
          picked = lines;
          pickedIndex = i;
        }
      }
      if (picked == null) return null;
      final source = switch (pickedIndex) {
        0 => 'lrc.red',
        1 => 'LRCLIB',
        _ => 'Unison',
      };
      var merged = picked;
      final firstStart = picked
          .map((line) => line.startMs)
          .fold<int>(1 << 62, math.min);
      if (picked.any((line) => line.words.isNotEmpty) && firstStart > 3000) {
        final lineSynced = results
            .whereType<List<LyricLine>>()
            .where(
              (lines) =>
                  lines.isNotEmpty &&
                  lines.every((line) => line.words.isEmpty) &&
                  lines.any((line) => line.startMs > 0),
            )
            .firstOrNull;
        if (lineSynced != null) {
          final firstText = normalizeWindowsLyricText(
            picked.reduce((a, b) => a.startMs <= b.startMs ? a : b).text,
          );
          final prefix = lineSynced
              .where(
                (line) =>
                    line.startMs < firstStart &&
                    normalizeWindowsLyricText(line.text) != firstText,
              )
              .toList();
          if (prefix.isNotEmpty) merged = <LyricLine>[...prefix, ...picked];
        }
      }
      final normalized = normalizeWindowsLyricLines(merged);
      await logLine(
        'letras $source: $videoId -> ${normalized.length} líneas '
        '(wordSync=${normalized.any((line) => line.words.isNotEmpty)})',
      );
      return LyricsResult(lines: normalized, source: source);
    } catch (error) {
      await logLine('letras FALLO ($videoId): $error');
      return null;
    }
  }

  Future<List<LyricLine>?> _fetchLyricsLrclib(
    String title,
    String artist,
    int durationMs,
  ) async {
    final cleanTitle = cleanWindowsTrackTitle(title);
    final cleanArtist = artist.trim();
    if (cleanTitle.isEmpty || cleanArtist.isEmpty) return null;
    final seconds = durationMs ~/ 1000;
    List<LyricLine>? parseRecord(Object? raw) {
      if (raw is! Map<String, dynamic>) return null;
      final synced = raw['syncedLyrics'] as String?;
      if (synced != null && synced.trim().isNotEmpty) {
        final lines = parseWindowsLrc(synced);
        return lines.isEmpty ? null : lines;
      }
      final plain = raw['plainLyrics'] as String?;
      if (plain == null || plain.trim().isEmpty) return null;
      final lines = plain
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .map((line) => LyricLine(text: line, startMs: 0))
          .toList();
      return lines.isEmpty ? null : lines;
    }

    final exact = await _lyricsGetText(
      Uri.https('lrclib.net', '/api/get', <String, String>{
        'track_name': cleanTitle,
        'artist_name': cleanArtist,
        'duration': '$seconds',
      }),
    );
    var lines = exact == null
        ? null
        : parseRecord(jsonDecode(exact) as Object?);
    if (lines == null || lines.isEmpty) {
      final body = await _lyricsGetText(
        Uri.https('lrclib.net', '/api/search', <String, String>{
          'track_name': cleanTitle,
          'artist_name': cleanArtist,
        }),
      );
      if (body == null) return null;
      final hits = jsonDecode(body);
      if (hits is! List<dynamic>) return null;
      List<LyricLine>? best;
      var bestDiff = double.infinity;
      for (final hit in hits.whereType<Map<String, dynamic>>()) {
        final parsed = parseRecord(hit);
        if (parsed == null) continue;
        final hitDuration = (hit['duration'] as num?)?.toDouble() ?? 0;
        final diff = seconds > 0 ? (hitDuration - seconds).abs() : 0.0;
        if (diff < bestDiff) {
          bestDiff = diff;
          best = parsed;
        }
      }
      lines = best;
    }
    return lines == null || lines.isEmpty ? null : lines;
  }

  Future<List<LyricLine>?> _fetchLyricsLrcRed(
    String title,
    String artist,
    int durationMs,
  ) async {
    final query = '${cleanWindowsTrackTitle(title)} ${artist.trim()}'.trim();
    if (query.isEmpty) return null;
    final body = await _lyricsGetText(
      Uri.https('lrc.red', '/search.json', <String, String>{'q': query}),
    );
    if (body == null) return null;
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    final hits = decoded['hits'] as List<dynamic>?;
    if (hits == null) return null;
    final isrcPattern = RegExp(r'^[A-Z]{2}[A-Z0-9]{3}\d{7}$');
    final seconds = durationMs / 1000.0;
    Map<String, dynamic>? best;
    var bestDiff = double.infinity;
    for (final hit in hits.whereType<Map<String, dynamic>>()) {
      final isrc = hit['isrc'] as String? ?? '';
      if (!isrcPattern.hasMatch(isrc)) continue;
      if (!windowsSameRecording(
        hit['title'] as String? ?? '',
        title,
        hit['artist'] as String? ?? '',
        artist,
      )) {
        continue;
      }
      final hitDuration = (hit['duration'] as num?)?.toDouble() ?? -1;
      final diff = durationMs > 0 && hitDuration > 0
          ? (hitDuration - seconds).abs()
          : 0.0;
      if (diff > 3.0) continue;
      if (diff < bestDiff) {
        bestDiff = diff;
        best = hit;
      }
    }
    final isrc = best?['isrc'] as String?;
    if (isrc == null) return null;
    final ttml = await _lyricsGetText(Uri.https('lrc.red', '/s/$isrc.ttml'));
    if (ttml == null) return null;
    final lines = parseWindowsTtml(ttml);
    return lines.isEmpty ? null : lines;
  }

  Future<List<LyricLine>?> _fetchLyricsUnison(
    String title,
    String artist,
    int durationMs,
  ) async {
    final seconds = durationMs ~/ 1000;
    final body = await _lyricsGetText(
      Uri.https('unison.boidu.dev', '/lyrics', <String, String>{
        'song': cleanWindowsTrackTitle(title),
        'artist': artist.trim(),
        if (seconds > 0) 'duration': '$seconds',
      }),
    );
    if (body == null) return null;
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic> || decoded['success'] != true) {
      return null;
    }
    final data = decoded['data'] as Map<String, dynamic>?;
    final lyrics = data?['lyrics'] as String?;
    if (data == null || lyrics == null || lyrics.trim().isEmpty) return null;
    final format = (data['format'] as String? ?? '').toLowerCase();
    final syncType = (data['syncType'] as String? ?? '').toLowerCase();
    final lines = switch ((format, syncType)) {
      ('ttml', _) => parseWindowsTtml(lyrics),
      (_, 'plain') =>
        lyrics
            .split('\n')
            .map((line) => line.trim())
            .where((line) => line.isNotEmpty)
            .map((line) => LyricLine(text: line, startMs: 0))
            .toList(),
      _ => parseWindowsLrc(lyrics),
    };
    return lines.isEmpty ? null : lines;
  }

  // ---- Salida de audio: solo el equipo, sin Cast (honesto) ----

  static const AudioRoute _computerRoute = AudioRoute(
    id: 'windows-computer',
    name: 'Este equipo',
    kind: 'PHONE',
    isSelected: true,
  );

  final StreamController<AudioRoutes?> _audioRouteController =
      StreamController<AudioRoutes?>.broadcast();

  @override
  Future<AudioRoutes?> getAudioRoutes() async => const AudioRoutes(
    current: _computerRoute,
    routes: <AudioRoute>[_computerRoute],
  );

  @override
  Future<bool> selectAudioRoute(String routeId) async =>
      routeId == _computerRoute.id;

  @override
  Future<void> castDisconnect() async {
    // Sin Cast en Windows: nada que desconectar.
  }

  @override
  Stream<AudioRoutes?> get audioRouteStream async* {
    yield await getAudioRoutes();
    yield* _audioRouteController.stream;
  }

  @override
  Future<bool> showSystemOutputSwitcher() async {
    // Windows no expone un selector por app desde Flutter: la salida
    // se cambia en el mezclador del sistema. False = la UI lo dice.
    return false;
  }

  // ---- Info de audio (ffprobe si ya está; si no, extensión) ----

  static String? _formatFromExtension(String path) {
    final ext = path.split('.').last.toLowerCase();
    return switch (ext) {
      'mp3' => 'MP3',
      'm4a' || 'aac' || 'mp4' => 'M4A',
      'flac' => 'FLAC',
      'opus' => 'OPUS',
      'ogg' => 'OGG',
      'wav' => 'WAV',
      _ => null,
    };
  }

  static String? _codecFromFormat(String? format) => switch (format) {
    'MP3' => 'MP3',
    'M4A' => 'AAC',
    'FLAC' => 'FLAC',
    'OPUS' => 'Opus',
    'OGG' => 'Vorbis',
    'WAV' => 'PCM',
    _ => null,
  };

  Future<Map<String, dynamic>?> _probeAudioInfo(String path) async {
    final format = _formatFromExtension(path);
    if (format == null) return null;
    final info = <String, dynamic>{
      'format': format,
      'codec': _codecFromFormat(format),
      'sampleRateHz': null,
      'bitDepth': null,
      'bitrateKbps': null,
      'durationMs': null,
      'location': 'local',
    };
    try {
      await _resolveToolsDir();
      if (!await File(_ffprobeExe!).exists()) return info;
      final process = await _runner.start(_ffprobeExe!, <String>[
        '-v',
        'error',
        '-select_streams',
        'a:0',
        '-show_entries',
        'stream=codec_name,sample_rate,bits_per_raw_sample,bits_per_sample,bit_rate',
        '-show_entries',
        'format=duration,bit_rate',
        '-of',
        'json',
        path,
      ]);
      final lines = await process.lines.toList();
      if (await process.exitCode != 0) return info;
      final decoded = jsonDecode(lines.join('\n'));
      if (decoded is! Map<String, dynamic>) return info;
      final streams = decoded['streams'] as List<dynamic>?;
      final stream = streams?.whereType<Map<String, dynamic>>().firstOrNull;
      if (stream != null) {
        final codec = stream['codec_name'] as String?;
        if (codec != null && codec.isNotEmpty) {
          info['codec'] = switch (codec) {
            'mp3' => 'MP3',
            'aac' => 'AAC',
            'flac' => 'FLAC',
            'opus' => 'Opus',
            'vorbis' => 'Vorbis',
            _ => codec.startsWith('pcm') ? 'PCM' : codec.toUpperCase(),
          };
        }
        info['sampleRateHz'] = int.tryParse(
          stream['sample_rate']?.toString() ?? '',
        );
        final bits =
            int.tryParse(stream['bits_per_raw_sample']?.toString() ?? '') ??
            int.tryParse(stream['bits_per_sample']?.toString() ?? '');
        info['bitDepth'] = bits != null && bits > 0 ? bits : null;
        final bitRate = int.tryParse(stream['bit_rate']?.toString() ?? '');
        if (bitRate != null && bitRate > 0) {
          info['bitrateKbps'] = bitRate ~/ 1000;
        }
      }
      final formatJson = decoded['format'] as Map<String, dynamic>?;
      final duration = double.tryParse(
        formatJson?['duration']?.toString() ?? '',
      );
      if (duration != null) info['durationMs'] = (duration * 1000).round();
      if (info['bitrateKbps'] == null) {
        final bitRate = int.tryParse(formatJson?['bit_rate']?.toString() ?? '');
        if (bitRate != null && bitRate > 0) {
          info['bitrateKbps'] = bitRate ~/ 1000;
        }
      }
    } catch (_) {
      // Sin ffprobe se sirve lo de la extensión; nada inventado.
    }
    return info;
  }

  Future<AudioFormatInfo?> _localFormatInfo(String path) async {
    final info = await _probeAudioInfo(path);
    if (info == null) return null;
    return AudioFormatInfo(
      format: info['format'] as String?,
      sampleRateHz: info['sampleRateHz'] as int?,
      bitDepth: info['bitDepth'] as int?,
      bitrateKbps: info['bitrateKbps'] as int?,
    );
  }

  @override
  Future<Map<String, dynamic>?> getLocalAudioInfo(String uri) async {
    final path = uri.startsWith('file://') ? Uri.parse(uri).toFilePath() : uri;
    if (!await File(path).exists()) return null;
    return _probeAudioInfo(path);
  }

  @override
  Future<Map<String, dynamic>?> getAudioInfo() async {
    final item = _currentItem;
    if (item == null) return <String, dynamic>{'source': 'none'};
    final isLocal = _currentLocalPath != null;
    final result = <String, dynamic>{
      'source': isLocal ? 'local' : 'stream',
      'durationMs': _playerState.durationMs > 0
          ? _playerState.durationMs
          : null,
    };
    if (isLocal) {
      final local = await _probeAudioInfo(_currentLocalPath!);
      if (local != null) result.addAll(local);
      result['source'] = 'local';
      if (_playerState.durationMs > 0) {
        result['durationMs'] = _playerState.durationMs;
      }
    } else {
      final engineInfo = _engine?.audioInfo;
      if (engineInfo != null) {
        result['sampleRateHz'] = engineInfo.sampleRateHz;
        result['bitDepth'] = engineInfo.bitDepth;
        result['bitrateKbps'] = engineInfo.bitrateKbps;
      }
    }
    return result;
  }

  // ---- Actualización: en Windows no hay APK que instalar ----

  @override
  Future<({bool ok, String? error})> installApk(String path) async => (
    ok: false,
    error:
        'En Windows no se instalan APK: la actualización llega '
        'como instalador de Windows.',
  );

  @override
  Future<List<String>> deviceAbis() async => const <String>['x86_64'];

  @override
  Future<String?> updateApkPath() async {
    final paths = await _resolvePaths();
    final dir = Directory(_join(paths.cacheDir, 'updates'));
    await dir.create(recursive: true);
    return _join(dir.path, 'pocoyitube-update.apk');
  }

  @override
  Future<bool> canInstallPackages() async => false;

  @override
  Future<void> openUnknownSourcesSettings() async {
    // No existe ese ajuste en Windows.
  }
}

class _DownloadCancelled implements Exception {
  const _DownloadCancelled();
}

// ---------------------------------------------------------------------------
// Adaptadores reales
// ---------------------------------------------------------------------------

/// Reproductor media_kit (libmpv). La cola la manda [WindowsHost]:
/// aquí solo suena UNA pista cada vez (PlaylistMode.none), así el
/// orden/shuffle/repeat/similar es el de la app y no el de mpv.
class _MediaKitEngine implements WindowsPlayerEngine {
  _MediaKitEngine() {
    mk.MediaKit.ensureInitialized();
    _player = mk.Player();
  }

  late final mk.Player _player;

  @override
  Stream<bool> get playingStream => _player.stream.playing;

  @override
  Stream<bool> get bufferingStream => _player.stream.buffering;

  @override
  Stream<bool> get completedStream => _player.stream.completed;

  @override
  Stream<String> get errorStream => _player.stream.error;

  @override
  Duration get position => _player.state.position;

  @override
  Duration get duration => _player.state.duration;

  @override
  bool get playing => _player.state.playing;

  @override
  bool get buffering => _player.state.buffering;

  @override
  ({int? sampleRateHz, int? bitDepth, int? bitrateKbps})? get audioInfo {
    final params = _player.state.audioParams;
    final bitrate = _player.state.audioBitrate;
    final sampleRate = params.sampleRate;
    if (sampleRate == null && bitrate == null) return null;
    // audioParams.format es el formato de muestra de mpv (s16, s32,
    // float…): de ahí sale la profundidad, no el códec.
    final bitDepth = switch (params.format) {
      's16' || 'u16' => 16,
      's24' => 24,
      's32' || 'u32' => 32,
      _ => null,
    };
    return (
      sampleRateHz: sampleRate,
      bitDepth: bitDepth,
      // mpv da el bitrate en bits/s.
      bitrateKbps: bitrate == null || bitrate <= 0
          ? null
          : (bitrate / 1000).round(),
    );
  }

  @override
  Future<void> open(String source, {Map<String, String>? httpHeaders}) =>
      _player.open(mk.Media(source, httpHeaders: httpHeaders));

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) =>
      _player.setVolume(volume.clamp(0.0, 1.0) * 100);

  @override
  Future<void> setRate(double rate) => _player.setRate(rate);

  @override
  Future<void> setSpatialAudio(bool enabled) async {
    final platform = _player.platform;
    if (platform is! mk.NativePlayer) return;
    // crossfeed + extrastereo de ffmpeg vía lavfi de mpv: el
    // mismo efecto propio que Android (ensanchado + cross-feed).
    await platform.setProperty(
      'af',
      enabled
          ? 'lavfi=[crossfeed=strength=0.18:range=0.5,extrastereo=m=2.2:c=0]'
          : '',
    );
  }

  @override
  Future<void> dispose() => _player.dispose();
}

class _IoRunningProcess implements WindowsRunningProcess {
  _IoRunningProcess(this._process) {
    final controller = StreamController<String>();
    _lines = controller.stream;
    var openStreams = 2;
    void onDone() {
      if (--openStreams == 0 && !controller.isClosed) {
        unawaited(controller.close());
      }
    }

    for (final stream in <Stream<List<int>>>[
      _process.stdout,
      _process.stderr,
    ]) {
      stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) {
              if (!controller.isClosed) controller.add(line);
            },
            onError: (Object _) {},
            onDone: onDone,
          );
    }
  }

  final Process _process;
  late final Stream<String> _lines;

  @override
  Stream<String> get lines => _lines;

  @override
  Future<int> get exitCode => _process.exitCode;

  @override
  void kill() {
    // yt-dlp lanza ffmpeg como hijo: matar el árbol en Windows.
    if (Platform.isWindows) {
      unawaited(
        Process.run('taskkill', <String>[
          '/PID',
          '${_process.pid}',
          '/T',
          '/F',
        ]).catchError((Object _) => ProcessResult(0, 1, '', '')),
      );
    }
    _process.kill(ProcessSignal.sigkill);
  }
}

class _IoProcessRunner implements WindowsProcessRunner {
  const _IoProcessRunner();

  @override
  Future<WindowsRunningProcess> start(
    String executable,
    List<String> arguments,
  ) async {
    final process = await Process.start(executable, arguments);
    return _IoRunningProcess(process);
  }
}

class _IoHttpClient implements WindowsHttpClient {
  @override
  Future<WindowsHttpResponse> get(
    Uri url, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 30),
    void Function(int received, int? total)? onProgress,
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(url).timeout(timeout);
      headers?.forEach(request.headers.set);
      final response = await request.close().timeout(timeout);
      final total = response.contentLength >= 0 ? response.contentLength : null;
      final builder = BytesBuilder(copy: false);
      var received = 0;
      await for (final chunk in response.timeout(timeout)) {
        builder.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      return WindowsHttpResponse(
        statusCode: response.statusCode,
        bytes: builder.toBytes(),
      );
    } finally {
      client.close(force: true);
    }
  }
}

// ---------------------------------------------------------------------------
// Proxy local de rangos cerrados (1.0.9+105, iPhone/Windows)
// ---------------------------------------------------------------------------

/// googlevideo solo acepta rangos CERRADOS (`bytes=a-b`, máx. ~1 MB
/// por pedido); el Range abierto (`bytes=0-`) o sin Range que pide
/// libmpv recibe 403 y la canción queda muda aunque el resolve y el
/// probe (rango cerrado) hayan pasado. Este proxy escucha en
/// 127.0.0.1 y traduce cualquier pedido de mpv a rangos cerrados de
/// 1 MB hacia googlevideo, con los headers del cliente que creó la
/// URL. Seek incluido: mpv pide el rango que quiere y aquí se
/// rebanan los pedidos cerrados que hagan falta.
class StreamRangeProxy {
  StreamRangeProxy({this.onLog});

  final void Function(String message)? onLog;

  static const int _chunkBytes = 1024 * 1024;

  HttpServer? _server;
  final Map<
    String,
    ({String url, Map<String, String> headers, int length, String contentType})
  >
  _entries =
      <
        String,
        ({
          String url,
          Map<String, String> headers,
          int length,
          String contentType,
        })
      >{};
  int _counter = 0;

  /// Registra una URL de googlevideo y devuelve la URL local para
  /// mpv. Null si la URL no trae tamaño conocido (`clen`): ahí no
  /// hay proxy posible y se usa la directa.
  Future<String?> register(String url, Map<String, String>? headers) async {
    final uri = Uri.tryParse(url);
    final length = int.tryParse(uri?.queryParameters['clen'] ?? '');
    if (uri == null || length == null || length <= 0) return null;
    final mime = uri.queryParameters['mime'] ?? 'audio/mp4';
    final server = _server ??= await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    if (_entries.isEmpty) {
      server.listen(
        (request) => unawaited(_handle(request)),
        onError: (Object error) => onLog?.call('proxy de rangos: $error'),
      );
    }
    // Solo las últimas pistas: la actual y la siguiente precargada.
    while (_entries.length >= 4) {
      _entries.remove(_entries.keys.first);
    }
    final token = '${++_counter}';
    _entries[token] = (
      url: url,
      headers: headers ?? const <String, String>{},
      length: length,
      contentType: mime,
    );
    return 'http://127.0.0.1:${server.port}/$token';
  }

  Future<void> close() async {
    _entries.clear();
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _handle(HttpRequest request) async {
    final token = request.uri.pathSegments.isEmpty
        ? ''
        : request.uri.pathSegments.first;
    final entry = _entries[token];
    if (entry == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final length = entry.length;
    var start = 0;
    var end = length - 1;
    var partial = false;
    final range = request.headers.value(HttpHeaders.rangeHeader);
    final match = range == null
        ? null
        : RegExp(r'bytes=(\d*)-(\d*)').firstMatch(range);
    if (match != null) {
      final first = match.group(1) ?? '';
      final last = match.group(2) ?? '';
      if (first.isEmpty && last.isNotEmpty) {
        final suffix = int.parse(last);
        start = suffix >= length ? 0 : length - suffix;
      } else if (first.isNotEmpty) {
        start = int.parse(first);
        if (last.isNotEmpty) end = int.parse(last);
      }
      partial = true;
    }
    if (start >= length) {
      request.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      request.response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes */$length',
      );
      await request.response.close();
      return;
    }
    if (end >= length) end = length - 1;
    final response = request.response;
    response.statusCode = partial ? HttpStatus.partialContent : HttpStatus.ok;
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    response.headers.set(HttpHeaders.contentTypeHeader, entry.contentType);
    response.headers.contentLength = end - start + 1;
    if (partial) {
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$length',
      );
    }
    if (request.method == 'HEAD') {
      await response.close();
      return;
    }
    final client = HttpClient();
    try {
      var offset = start;
      while (offset <= end) {
        final chunkEnd = offset + _chunkBytes - 1 > end
            ? end
            : offset + _chunkBytes - 1;
        final upstream = await client.getUrl(Uri.parse(entry.url));
        entry.headers.forEach(upstream.headers.set);
        // Rango CERRADO de máximo 1 MB: lo único que googlevideo
        // acepta sin 403.
        upstream.headers.set('Range', 'bytes=$offset-$chunkEnd');
        final upstreamResponse = await upstream.close();
        if (upstreamResponse.statusCode != HttpStatus.partialContent &&
            upstreamResponse.statusCode != HttpStatus.ok) {
          onLog?.call(
            'proxy de rangos: googlevideo respondió '
            '${upstreamResponse.statusCode} en bytes=$offset-$chunkEnd',
          );
          await upstreamResponse.drain<void>();
          break;
        }
        await response.addStream(upstreamResponse);
        offset = chunkEnd + 1;
      }
    } catch (error) {
      // mpv cerró el pedido (seek/salto de canción): normal.
      onLog?.call('proxy de rangos: pedido cerrado ($error)');
    } finally {
      client.close(force: true);
      try {
        await response.close();
      } catch (_) {}
    }
  }
}
