import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/media.dart';

/// Carpeta de descargas según el host (5.4).
///
/// Sin carpeta elegida: `isCustom=false`, `available=true` y el host
/// publica en Music/Movies PocoyiTUBE Music. Con carpeta SAF:
/// `name` es el nombre visible del árbol elegido; si el permiso se
/// revocó o la carpeta ya no existe, `available=false` y `error`
/// trae el motivo para mostrarlo en Ajustes.
class DownloadFolderSetting {
  const DownloadFolderSetting({
    this.uri,
    this.name,
    this.isCustom = false,
    this.available = true,
    this.error,
  });

  factory DownloadFolderSetting.fromJson(Map<String, dynamic> json) =>
      DownloadFolderSetting(
        uri: json['uri'] as String?,
        name: json['name'] as String?,
        isCustom: json['isCustom'] as bool? ?? false,
        available: json['available'] as bool? ?? true,
        error: json['error'] as String?,
      );

  final String? uri;
  final String? name;
  final bool isCustom;
  final bool available;
  final String? error;
}

/// Puente con el host nativo Android (Kotlin).
///
/// Espejo del patrón de Mornye: su `CastOutput` habla con la plataforma por
/// `MethodChannel 'com.zarz.mornye/cast'` + `EventChannel`
/// (`v1.12.0-mornye-investigacion.md` §10.5). Aquí el canal es
/// `djfaraon.pocoyitube.music/host` (+ `.../playerState`,
/// `.../downloads`, `.../audioRoute` para los streams).
///
/// Los métodos y eventos son 1:1 con las funciones reales del Kotlin
/// (ver el mapa en `flutter-migracion-plan.md` §4). En fase 1 el host
/// nativo aún NO implementa estos canales: cada llamada que falle con
/// [MissingPluginException] devuelve `null` / vacío y la UI lo muestra
/// como "motor no conectado", sin crashear. La fase 2 conecta el host
/// real (motor yt-dlp, InnerTubeX, ExoPlayer, Room, Cast) sin tocar Dart.
///
/// El canal NUNCA se usa para el audio en sí: el audio lo reproduce
/// ExoPlayer en nativo; Dart solo pide y muestra.
/// Estado de permisos de la configuración inicial (5.4).
class InitialPermissions {
  const InitialPermissions({
    this.mediaGranted = false,
    this.notificationsGranted = false,
    this.mediaRequired = true,
    this.notificationsRequired = true,
  });

  factory InitialPermissions.fromJson(Map<String, dynamic> json) =>
      InitialPermissions(
        mediaGranted: json['mediaGranted'] as bool? ?? false,
        notificationsGranted: json['notificationsGranted'] as bool? ?? false,
        mediaRequired: json['mediaRequired'] as bool? ?? true,
        notificationsRequired: json['notificationsRequired'] as bool? ?? true,
      );

  final bool mediaGranted;
  final bool notificationsGranted;
  final bool mediaRequired;
  final bool notificationsRequired;
}

/// Cuenta de YouTube conectada (Conexiones). Solo nombre/foto/estado:
/// las cookies de sesión nunca cruzan a Dart.
class YouTubeAccount {
  const YouTubeAccount({
    this.connected = false,
    this.name,
    this.photoUrl,
    this.handle,
    this.error,
  });

  factory YouTubeAccount.fromJson(Map<String, dynamic> json) => YouTubeAccount(
    connected: json['connected'] as bool? ?? false,
    name: json['name'] as String?,
    photoUrl: json['photoUrl'] as String?,
    handle: json['handle'] as String?,
    error: json['error'] as String?,
  );

  final bool connected;
  final String? name;
  final String? photoUrl;
  final String? handle;
  final String? error;
}

/// Estado Dolby Atmos del sistema (1.0.13+125): detección honesta.
/// [manufacturer] fabricante, [dolbyDecoder] decodificador Dolby
/// (E-AC-3 JOC / AC-4) presente, [spatializer] Spatializer de
/// Android disponible, [systemEnabled] interruptor del sistema
/// cuando se puede leer (null = no legible desde la app).
class DolbyAtmosStatus {
  const DolbyAtmosStatus({
    this.manufacturer = '',
    this.dolbyDecoder = false,
    this.spatializerAvailable = false,
    this.systemEnabled,
    this.airPodsSpatial = false,
  });

  factory DolbyAtmosStatus.fromJson(Map<String, dynamic> json) =>
      DolbyAtmosStatus(
        manufacturer: json['manufacturer'] as String? ?? '',
        dolbyDecoder: json['dolbyDecoder'] as bool? ?? false,
        spatializerAvailable: json['spatializerAvailable'] as bool? ?? false,
        systemEnabled: json['systemEnabled'] as bool?,
        airPodsSpatial: json['airPodsSpatial'] as bool? ?? false,
      );

  final String manufacturer;
  final bool dolbyDecoder;
  final bool spatializerAvailable;
  final bool? systemEnabled;
  final bool airPodsSpatial;

  bool get systemAtmos => dolbyDecoder || spatializerAvailable;
}

class HostChannel {
  HostChannel({MethodChannel? methodChannel})
    : _methods = methodChannel ?? const MethodChannel(hostChannelName) {
    _methods.setMethodCallHandler((call) async {
      if (call.method == 'onShareUrl') {
        final url = call.arguments as String?;
        if (url != null && url.isNotEmpty) _shareUrlController.add(url);
      }
      return null;
    });
  }

  /// Enlace de YouTube compartido a la app (ACTION_SEND): el host lo
  /// empuja por el canal cuando la app ya está abierta; el arranque
  /// en frío se consume con [consumePendingShareUrl].
  final StreamController<String> _shareUrlController =
      StreamController<String>.broadcast();
  Stream<String> get shareUrlStream => _shareUrlController.stream;

  static const String hostChannelName = 'djfaraon.pocoyitube.music/host';
  static const String playerStateChannelName =
      'djfaraon.pocoyitube.music/playerState';
  static const String downloadsChannelName =
      'djfaraon.pocoyitube.music/downloads';
  static const String audioRouteChannelName =
      'djfaraon.pocoyitube.music/audioRoute';

  final MethodChannel _methods;

  /// ¿Está el host nativo conectado? (false hasta la fase 2).
  bool get isConnected => _connected;
  bool _connected = false;

  /// Motivo real del último fallo del host (para mostrarlo, no
  /// tragarlo): lo llena _call cuando llega PlatformException.
  String? lastError;

  Future<T?> _call<T>(String method, [Map<String, dynamic>? args]) async {
    try {
      final result = await _methods.invokeMethod<T>(method, args);
      _connected = true;
      return result;
    } on MissingPluginException {
      _connected = false;
      return null;
    } on PlatformException catch (e) {
      debugPrint('HostChannel.$method falló: $e');
      lastError = e.message;
      return null;
    }
  }

  /// Convierte un valor que cruzó el MethodChannel a tipos Dart puros.
  ///
  /// Los mapas anidados llegan como `Map<Object?, Object?>` y el cast
  /// directo `as Map<String, dynamic>` truena: eso era lo que vaciaba
  /// el inicio (el error de tipo `_Map` que salía en la pantalla).
  /// Se aplica al resultado COMPLETO antes de parsearlo, no solo al
  /// nivel de arriba.
  static dynamic _deepCast(dynamic value) {
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key.toString(): _deepCast(entry.value),
      };
    }
    if (value is List) return value.map(_deepCast).toList();
    return value;
  }

  // ---- Motor / streaming (YoutubeDlRepository en Kotlin) ----

  Future<EngineState> ensureEngineReady() async {
    final raw = await _call<String>('ensureEngineReady');
    return switch (raw) {
      'Ready' => EngineState.ready,
      'Initializing' => EngineState.initializing,
      'UpdatingYtDlp' => EngineState.updating,
      'Error' => EngineState.error,
      _ => EngineState.idle,
    };
  }

  Future<String?> resolveStreamUrl(
    MediaItem media, {
    bool isVideo = false,
  }) async {
    final result = await _call<Map<Object?, Object?>>(
      'resolveStreamUrl',
      <String, dynamic>{...media.toJson(), 'isVideo': isVideo},
    );
    if (result == null) return null;
    return (_deepCast(result) as Map<String, dynamic>)['url'] as String?;
  }

  /// Pre-resuelve + pre-bufferea las primeras rolas visibles de
  /// Inicio/Buscar (fase 3.12): el host resuelve su URL (caché de
  /// 10 min) y descarga el primer pedazo al caché de ExoPlayer, para
  /// que el tap suene al instante en vez de esperar los ~5-7 s del
  /// primer byte. Fire-and-forget: no se espera respuesta (el host
  /// contesta al recibir). Lista vacía = cancelar el pre-buffer en
  /// vuelo (la lista cambió o el usuario navegó a otra pantalla).
  /// Máx. 3 rolas, 256 KB cada una: el host acota, pero Dart tampoco
  /// manda más.
  Future<void> prebufferVisible(List<MediaItem> items) => _call<void>(
    'prebufferVisible',
    <String, dynamic>{'items': items.map((item) => item.toJson()).toList()},
  );

  /// Mixes de Radio (1.0.9+99): FEmusic_mixed_for_you con la
  /// cuenta iniciada; sin sesión, mixes recomendados reales.
  Future<List<RadioMix>> getRadioMixes() async {
    // 1.0.9+101: timeout duro; Radio restaurada al abrir no se
    // queda en spinner infinito, sale error real con Reintentar.
    final result = await _call<List<Object?>>('getRadioMixes').timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        lastError = 'YouTube Music tardó demasiado en responder';
        return null;
      },
    );
    if (result == null) {
      throw StateError(lastError ?? 'No se pudieron cargar los mixes');
    }
    return (_deepCast(result) as List<dynamic>)
        .map((e) => RadioMix.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Restaura la sesión guardada (1.0.9+99): cola/posición/radio
  /// en pausa, sin autoplay. Solo si el host no tiene rola viva.
  /// Canciones de un mix de Radio (1.0.9+101): UNA sola página,
  /// máximo 50, sin continuaciones. Antes se abría con
  /// getCollection, que sigue hasta 12 continuaciones / 1000
  /// pistas: en un mix (cola sin fin) eso tardaba tanto que la
  /// app parecía congelada y el mix nunca abría. Timeout duro:
  /// si el host no contesta, error real en lastError.
  Future<List<MediaItem>> getRadioTracks(MediaItem item) async {
    final browseId = item.browseId;
    if (browseId == null || browseId.isEmpty) return const <MediaItem>[];
    final result =
        await _call<List<Object?>>('getRadioTracks', <String, dynamic>{
          ...item.toJson(),
          'browseId': browseId,
          'browseParams': item.browseParams,
        }).timeout(
          const Duration(seconds: 15),
          onTimeout: () {
            lastError = 'YouTube Music tardó demasiado en responder';
            return null;
          },
        );
    if (result == null) return const <MediaItem>[];
    return (_deepCast(result) as List<dynamic>)
        .map((e) => MediaItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Página de un mix de Radio (1.0.9+102), como BitChord: tocar
  /// el mix abre su página tipo lista (portada, artistas, conteo y
  /// duración reales, canciones), no reproduce a ciegas. UNA sola
  /// página del servidor, sin continuaciones: carga rápida.
  Future<CollectionPageData?> getRadioMixPage(MediaItem item) async {
    final browseId = item.browseId;
    if (browseId == null || browseId.isEmpty) return null;
    final result =
        await _call<Map<Object?, Object?>>('getRadioMixPage', <String, dynamic>{
          ...item.toJson(),
          'browseId': browseId,
          'browseParams': item.browseParams,
        }).timeout(
          const Duration(seconds: 15),
          onTimeout: () {
            lastError = 'YouTube Music tardó demasiado en responder';
            return null;
          },
        );
    if (result == null) return null;
    return CollectionPageData.fromJson(
      _deepCast(result) as Map<String, dynamic>,
    );
  }

  Future<void> restoreSession(Map<String, dynamic> snapshot) =>
      _call<void>('restoreSession', snapshot);

  Future<List<HomeSection>> getHomeSections() async {
    final result = await _call<List<Object?>>('getHomeSections');
    if (result == null) return <HomeSection>[];
    return (_deepCast(result) as List<dynamic>)
        .map((e) => HomeSection.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Sugerencias en vivo de YouTube Music mientras se escribe
  /// (music/get_search_suggestions). Vacío si el host no contesta:
  /// las sugerencias nunca bloquean la búsqueda.
  Future<List<String>> searchSuggestions(String query) async {
    if (query.trim().isEmpty) return const <String>[];
    final result = await _call<List<Object?>>(
      'searchSuggestions',
      <String, dynamic>{'query': query.trim()},
    );
    if (result == null) return const <String>[];
    return result.whereType<String>().toList();
  }

  Future<List<MediaItem>> searchYtmusic(String query, {int limit = 40}) async {
    final result = await searchYtmusicCategorized(query, limit: limit);
    return result.songs;
  }

  /// Buscar por categorías (5.5): canciones (más de 25, con
  /// continuación en el host), videos, álbumes/sencillos, playlists
  /// y SOLO artistas registrados en YouTube Music.
  Future<CategorizedSearchResults> searchYtmusicCategorized(
    String query, {
    int limit = 40,
  }) async {
    final result = await _call<Map<Object?, Object?>>(
      'searchYtmusic',
      <String, dynamic>{'query': query, 'limit': limit},
    );
    if (result == null) return const CategorizedSearchResults();
    return CategorizedSearchResults.fromJson(
      _deepCast(result) as Map<String, dynamic>,
    );
  }

  /// Abre un álbum/playlist por su browseId: encabezado real
  /// (título, artista, año, portada, E) + pistas numerables.
  Future<CollectionPageData?> getCollection(MediaItem item) async {
    final browseId = item.browseId;
    if (browseId == null || browseId.isEmpty) return null;
    final result = await _call<Map<Object?, Object?>>(
      'getCollection',
      <String, dynamic>{
        ...item.toJson(),
        'browseId': browseId,
        'browseParams': item.browseParams,
      },
    );
    if (result == null) return null;
    return CollectionPageData.fromJson(
      _deepCast(result) as Map<String, dynamic>,
    );
  }

  /// Perfil real del artista (browse de YouTube Music).
  Future<ArtistPageData?> getArtistPage(MediaItem item) async {
    final browseId = item.browseId ?? item.artistBrowseId;
    if (browseId == null || browseId.isEmpty) return null;
    final result = await _call<Map<Object?, Object?>>(
      'getArtistPage',
      <String, dynamic>{...item.toJson(), 'browseId': browseId},
    );
    if (result == null) return null;
    return ArtistPageData.fromJson(_deepCast(result) as Map<String, dynamic>);
  }

  /// Resuelve un artista registrado por nombre exacto cuando la
  /// rola no traía su browseId. Null si no hay match exacto.
  Future<MediaItem?> resolveArtist(String name) async {
    if (name.trim().isEmpty) return null;
    final result = await _call<Map<Object?, Object?>>(
      'resolveArtist',
      <String, dynamic>{'name': name.trim()},
    );
    if (result == null) return null;
    final decoded = _deepCast(result) as Map<String, dynamic>;
    if (decoded.isEmpty) return null;
    final item = MediaItem.fromJson(decoded);
    return item.browseId == null ? null : item;
  }

  /// Compartir real con el selector del sistema (ACTION_SEND).
  Future<bool> shareText(String text, {String? title}) async {
    if (text.trim().isEmpty) return false;
    return await _call<bool>('shareText', <String, dynamic>{
          'text': text,
          'title': title,
        }) ??
        false;
  }

  /// Biblioteca del usuario (favoritos, deseos y listas propias)
  /// como JSON guardado en DataStore nativo (5.5).
  Future<String?> getUserLibraryJson() => _call<String>('getUserLibrary');

  Future<bool> saveUserLibraryJson(String json) async =>
      await _call<bool>('saveUserLibrary', <String, dynamic>{'json': json}) ??
      false;

  Future<List<({String id, bool visible})>> getHomeLayout() async {
    final result = await _call<List<Object?>>('getHomeLayout');
    if (result == null) return <({String id, bool visible})>[];
    return (_deepCast(result) as List<dynamic>).map((e) {
      final map = e as Map<String, dynamic>;
      return (
        id: map['id'] as String? ?? '',
        visible: map['visible'] as bool? ?? true,
      );
    }).toList();
  }

  Future<void> setHomeLayout(List<String> ids) =>
      _call<void>('setHomeLayout', <String, dynamic>{'ids': ids});

  /// Playlists de la cuenta de YouTube conectada. Null + lastError
  /// con el motivo si no hay cuenta o YouTube falló.
  Future<List<MediaItem>?> getAccountPlaylists() async {
    lastError = null;
    final result = await _call<List<Object?>>('getAccountPlaylists');
    if (result == null) return null;
    return (_deepCast(result) as List<dynamic>)
        .map((e) => MediaItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Crea una playlist EN la cuenta de YouTube, opcionalmente ya
  /// con rolas. Null + lastError si falló.
  Future<MediaItem?> createAccountPlaylist(
    String title, {
    List<String> videoIds = const <String>[],
  }) async {
    lastError = null;
    final result = await _call<Map<Object?, Object?>>(
      'createAccountPlaylist',
      <String, dynamic>{'title': title, 'videoIds': videoIds},
    );
    if (result == null) return null;
    return MediaItem.fromJson(_deepCast(result) as Map<String, dynamic>);
  }

  Future<bool> addToAccountPlaylist(
    String playlistId,
    List<String> videoIds,
  ) async {
    lastError = null;
    return await _call<bool>('addToAccountPlaylist', <String, dynamic>{
          'playlistId': playlistId,
          'videoIds': videoIds,
        }) ??
        false;
  }

  Future<List<MediaItem>> fetchAutoplay(String videoId) async {
    final result = await _call<List<Object?>>(
      'fetchAutoplay',
      <String, dynamic>{'videoId': videoId, 'limit': 15},
    );
    if (result == null) return <MediaItem>[];
    return (_deepCast(result) as List<dynamic>)
        .map((e) => MediaItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  // ---- Reproductor (PlayerManager + PlaybackService en Kotlin) ----

  Future<void> playStream(
    MediaItem media, {
    bool isVideo = false,
    List<MediaItem> queue = const <MediaItem>[],
    bool fromSearch = false,
    bool orderedCollection = false,
    bool radio = false,
    String? radioTitle,
  }) async {
    await _call<void>('playStream', <String, dynamic>{
      ...media.toJson(),
      'isVideo': isVideo,
      'queue': queue.map((item) => item.toJson()).toList(),
      'fromSearch': fromSearch,
      // 1.0: álbum/playlist/artista suena EN ORDEN; la música
      // similar entra solo al llegar al final de la colección.
      'orderedCollection': orderedCollection,
      // 1.0.9+98 radio infinita: cola solo de similares reales,
      // relleno anticipado y estado visible en PlayerState.
      'radio': radio,
      'radioTitle': radioTitle,
    });
  }

  /// Reproducir siguiente (1.0.9+101): mete la canción justo
  /// después de la actual sin cortarla; en radio, las ya cargadas
  /// esperan después de ella. True si quedó en cola.
  Future<bool> playNext(MediaItem media) async {
    final result =
        await _call<bool>('playNext', <String, dynamic>{
          ...media.toJson(),
          'isVideo': media.isVideo,
        }).timeout(
          const Duration(seconds: 20),
          onTimeout: () {
            lastError = 'YouTube Music tardó demasiado en responder';
            return null;
          },
        );
    return result ?? false;
  }

  /// +134: convierte la pista que suena a video (o de vuelta a
  /// canción) conservando cola y posición en el mismo segundo.
  /// [media] es el destino ya elegido (video oficial o la canción
  /// original); [isVideo] manda el tipo de stream a resolver.
  Future<bool> switchCurrentTrack(
    MediaItem media, {
    required bool isVideo,
    required int positionMs,
  }) async {
    final result =
        await _call<bool>('switchCurrentTrack', <String, dynamic>{
          ...media.toJson(),
          'isVideo': isVideo,
          'positionMs': positionMs,
        }).timeout(
          const Duration(seconds: 30),
          onTimeout: () {
            lastError = 'YouTube Music tardó demasiado en responder';
            return null;
          },
        );
    return result ?? false;
  }

  /// Sale de la radio: la cola que ya está sigue sonando y el
  /// autoplay normal retoma el relleno.
  Future<void> stopRadio() => _call<void>('stopRadio');

  /// Reintenta cargar más rolas de radio tras un fallo real.
  Future<void> retryRadio() => _call<void>('retryRadio');

  /// Pide más rolas de radio ya (al bajar en A continuación).
  Future<void> loadMoreRadio() => _call<void>('loadMoreRadio');

  /// DJ Pocoyin IA (1.0.11+111): voz local del teléfono (TTS español).
  /// True si la presentación sonó; false si el equipo no tiene voz
  /// disponible (la música sigue igual, sin taparla).
  Future<bool> speakDj(String text) async =>
      await _call<bool>('speakDj', <String, dynamic>{'text': text}) ?? false;

  /// DJ Pocoyin IA (+112): reproduce el MP3 grabado del asset.
  /// True si sonó completo; false si el host no pudo (Dart cae
  /// al TTS con el mismo texto).
  Future<bool> playDjVoice(String asset) async =>
      await _call<bool>('playDjVoice', <String, dynamic>{'asset': asset}) ??
      false;

  Future<void> stopDjVoice() => _call<void>('stopDjVoice');

  Future<void> togglePlay() => _call<void>('togglePlay');

  /// Pausa explícita (1.0.13+126, temporizador): pausa si suena y
  /// no hace nada si ya estaba en pausa. Nunca reanuda, a
  /// diferencia de [togglePlay], y no limpia la cola como
  /// [stopPlayback].
  Future<void> pausePlayback() => _call<void>('pausePlayback');
  Future<void> seekTo(int ms) =>
      _call<void>('seekTo', <String, dynamic>{'ms': ms});
  Future<void> next() => _call<void>('next');
  Future<void> previous() => _call<void>('previous');
  Future<void> cycleRepeatMode() => _call<void>('cycleRepeatMode');
  Future<void> toggleShuffle() => _call<void>('toggleShuffle');
  Future<void> setPlaybackSpeed(double speed) =>
      _call<void>('setPlaybackSpeed', <String, dynamic>{'speed': speed});
  Future<void> setVolume(double volume) =>
      _call<void>('setVolume', <String, dynamic>{'volume': volume});

  /// AutoMix (1.0.6): mezcla tipo DJ entre rolas. Apagado, el
  /// motor ni analiza ni mezcla: reproducción normal de siempre.
  Future<void> setAutoMix({
    required bool enabled,
    required int seconds,
    required bool harmonic,
  }) => _call<void>('setAutoMix', <String, dynamic>{
    'enabled': enabled,
    'seconds': seconds,
    'harmonic': harmonic,
  });

  /// Ecualizador Dinámico/Manual + mejora DSP por rola (1.0.8+95):
  /// el mapa completo va al procesador nativo de ambos decks.
  Future<void> setAudioProcessing(Map<String, dynamic> settings) =>
      _call<void>('setAudioProcessing', settings);

  Future<DolbyAtmosStatus> getDolbyAtmosStatus() async {
    final result = await _call<Map<Object?, Object?>>('getDolbyAtmosStatus');
    if (result == null) return const DolbyAtmosStatus();
    return DolbyAtmosStatus.fromJson(_deepCast(result) as Map<String, dynamic>);
  }

  /// Abre Ajustes de sonido del sistema (ahí vive el interruptor
  /// Dolby Atmos del celular; la app no puede encenderlo).
  Future<void> openSoundSettings() => _call<void>('openSoundSettings');

  /// Transiciones creadas por el usuario entre dos rolas de una
  /// playlist (tipo Spotify Mix): se aplican a ese par aunque
  /// AutoMix general esté apagado.
  Future<void> setCustomTransitions(List<Map<String, dynamic>> transitions) =>
      _call<void>('setCustomTransitions', <String, dynamic>{
        'transitions': transitions,
      });

  /// BPM/tonalidad ya analizados en el teléfono para una rola
  /// (null si aún no se analiza; se analiza al reproducirla).
  Future<Map<String, dynamic>?> getAutoMixAnalysis(String videoId) async {
    final result = await _call<Map<Object?, Object?>>(
      'getAutoMixAnalysis',
      <String, dynamic>{'videoId': videoId},
    );
    if (result == null) return null;
    return _deepCast(result) as Map<String, dynamic>;
  }

  Future<void> playAt(int index) =>
      _call<void>('playAt', <String, dynamic>{'index': index});
  Future<void> toggleLike() => _call<void>('toggleLike');

  Future<void> setLiked({
    required String title,
    required String channel,
    required bool liked,
  }) => _call<void>('setLiked', <String, dynamic>{
    'title': title,
    'channel': channel,
    'liked': liked,
  });
  Future<void> stopPlayback() => _call<void>('stopPlayback');

  /// Letra de la rola (5 proveedores en paralelo en el repo; gana el
  /// primero con tiempos por palabra). Null si no hay letra.
  Future<LyricsResult?> fetchLyrics(
    String videoId,
    String title,
    String artist,
    int durationMs,
  ) async {
    final result = await _call<Map<Object?, Object?>>(
      'fetchLyrics',
      <String, dynamic>{
        'videoId': videoId,
        'title': title,
        'artist': artist,
        'durationMs': durationMs,
      },
    );
    if (result == null) return null;
    return LyricsResult.fromJson(_deepCast(result) as Map<String, dynamic>);
  }

  /// Stream del estado del reproductor (lo emite el ticker nativo, ~250 ms).
  Stream<PlayerState> get playerStateStream =>
      const EventChannel(playerStateChannelName).receiveBroadcastStream().map(
        (event) =>
            PlayerState.fromJson(_deepCast(event) as Map<String, dynamic>),
      );

  // ---- Descargas (DownloadManager en Kotlin) ----

  /// Motivo real de la última vez que `startDownload` no pudo
  /// arrancar (null si arrancó o no se ha intentado). `_call` traga
  /// la PlatformException y devuelve null, así que el motivo se
  /// perdía y la hoja solo podía decir "No se pudo iniciar la
  /// descarga."; aquí se guarda para mostrarlo al usuario y en el
  /// registro. Se lee justo después de llamar a [startDownload].
  String? lastStartDownloadError;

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
    try {
      final result = await _methods.invokeMethod<String>(
        'startDownload',
        <String, dynamic>{
          ...media.toJson(),
          'mode': mode,
          'audioFormat': audioFormat,
          'audioBitrate': audioBitrate,
          'videoFormat': videoFormat,
          // Null = mejor calidad (el host usa el primer default).
          'videoHeight': videoHeight,
          'flacBitDepth': flacBitDepth,
        },
      );
      _connected = true;
      return result;
    } on MissingPluginException {
      _connected = false;
      lastStartDownloadError = 'El host no responde.';
      return null;
    } on PlatformException catch (e) {
      debugPrint('HostChannel.startDownload falló: $e');
      lastStartDownloadError = (e.message != null && e.message!.isNotEmpty)
          ? e.message
          : 'No se pudo iniciar la descarga.';
      return null;
    }
  }

  Future<InitialPermissions> getInitialPermissions() async {
    final result = await _call<Map<Object?, Object?>>('getInitialPermissions');
    if (result == null) return const InitialPermissions();
    return InitialPermissions.fromJson(
      _deepCast(result) as Map<String, dynamic>,
    );
  }

  Future<bool> requestMediaPermission() async =>
      await _call<bool>('requestMediaPermission') ?? false;

  Future<bool> requestNotificationPermission() async =>
      await _call<bool>('requestNotificationPermission') ?? false;

  /// Carpeta actual de descargas (predeterminada o SAF elegida).
  Future<DownloadFolderSetting> getDownloadFolder() async {
    final result = await _call<Map<Object?, Object?>>('getDownloadFolder');
    if (result == null) return const DownloadFolderSetting();
    return DownloadFolderSetting.fromJson(
      _deepCast(result) as Map<String, dynamic>,
    );
  }

  /// Abre el selector de carpeta del sistema (SAF). Null = el
  /// usuario canceló. Si el selector o el permiso persistente
  /// fallan, lanza [StateError] con el motivo real del host.
  Future<DownloadFolderSetting?> chooseDownloadFolder() async {
    try {
      final result = await _methods.invokeMethod<Map<Object?, Object?>>(
        'chooseDownloadFolder',
      );
      _connected = true;
      if (result == null) return null;
      return DownloadFolderSetting.fromJson(
        _deepCast(result) as Map<String, dynamic>,
      );
    } on MissingPluginException {
      _connected = false;
      throw StateError('El host no responde.');
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'No se pudo elegir esa carpeta.');
    }
  }

  /// Vuelve a Music/Movies PocoyiTUBE Music y suelta el permiso SAF.
  Future<DownloadFolderSetting> clearDownloadFolder() async {
    try {
      final result = await _methods.invokeMethod<Map<Object?, Object?>>(
        'clearDownloadFolder',
      );
      _connected = true;
      if (result == null) return const DownloadFolderSetting();
      return DownloadFolderSetting.fromJson(
        _deepCast(result) as Map<String, dynamic>,
      );
    } on MissingPluginException {
      _connected = false;
      throw StateError('El host no responde.');
    } on PlatformException catch (e) {
      throw StateError(
        e.message ?? 'No se pudo volver a la carpeta predeterminada.',
      );
    }
  }

  Future<void> cancelDownload(String downloadId) => _call<void>(
    'cancelDownload',
    <String, dynamic>{'downloadId': downloadId},
  );

  Future<void> deleteDownload(String downloadId) => _call<void>(
    'deleteDownload',
    <String, dynamic>{'downloadId': downloadId},
  );

  Future<String?> retryDownload(String downloadId) => _call<String>(
    'retryDownload',
    <String, dynamic>{'downloadId': downloadId},
  );

  /// Datos del video de un enlace de YouTube (yt-dlp
  /// `--dump-single-json`): la hoja de descarga flotante lo usa al
  /// compartir desde YouTube.
  Future<MediaItem?> fetchVideoDetails(String url) async {
    final result = await _call<Map<Object?, Object?>>(
      'fetchVideoDetails',
      <String, dynamic>{'url': url},
    );
    if (result == null) return null;
    return MediaItem.fromJson(_deepCast(result) as Map<String, dynamic>);
  }

  /// Enlace compartido del arranque en frío (una sola vez: el host
  /// lo borra al entregarlo). Null = la app no se abrió por compartir.
  Future<String?> consumePendingShareUrl() =>
      _call<String>('getPendingShareUrl');

  /// Importa las descargas de la versión Kotlin (una sola vez, con
  /// bandera en DataStore). Devuelve cuántos archivos se importaron.
  Future<int> importKotlinDownloads() async {
    final result = await _call<Map<Object?, Object?>>('importKotlinDownloads');
    if (result == null) return 0;
    return ((_deepCast(result) as Map<String, dynamic>)['imported'] as num?)
            ?.toInt() ??
        0;
  }

  /// Escribe una línea en action_plain.log (el registro del
  /// teléfono): el actualizador deja ahí el motivo real del fallo.
  Future<void> logLine(String message) =>
      _call<void>('logLine', <String, dynamic>{'message': message});

  // ---- Salida de audio (AudioOutputManager en Kotlin) ----

  Future<AudioRoutes?> getAudioRoutes() async {
    final result = await _call<Map<Object?, Object?>>('getAudioRoutes');
    if (result == null) return null;
    return AudioRoutes.fromJson(_deepCast(result) as Map<String, dynamic>);
  }

  Future<bool> selectAudioRoute(String routeId) async {
    final result = await _call<bool>('selectAudioRoute', <String, dynamic>{
      'routeId': routeId,
    });
    return result ?? false;
  }

  Future<void> castDisconnect() => _call<void>('castDisconnect');

  /// Rutas de salida en vivo (el host emite al suscribirse y en cada
  /// cambio de ruta/dispositivo descubierto).
  Stream<AudioRoutes?> get audioRouteStream =>
      const EventChannel(audioRouteChannelName).receiveBroadcastStream().map((
        event,
      ) {
        if (event == null) return null;
        return AudioRoutes.fromJson(_deepCast(event) as Map<String, dynamic>);
      });

  /// Foto actual de las descargas en Room (4.3): el EventChannel emite
  /// en vivo, pero si su job murió o el provider se re-suscribe, la
  /// lista actual se pide directo para no depender del siguiente cambio.
  /// Sin host conectado viene vacía y el stream la corrige al emitir.
  Future<List<DownloadEntity>> getDownloads() async {
    final result = await _call<List<Object?>>('getDownloads');
    if (result == null) return <DownloadEntity>[];
    return (_deepCast(result) as List<dynamic>)
        .map((e) => DownloadEntity.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Stream ÚNICO de descargas (4.2): un solo `receiveBroadcastStream`.
  ///
  /// Cada `receiveBroadcastStream()` crea su propio controlador y
  /// registra SU handler por nombre de canal en el BinaryMessenger:
  /// el segundo suscriptor PISABA el handler del primero y cada
  /// `cancel` lo BORRABA, así que con 4 suscriptores independientes
  /// (el provider + 3 en la pantalla de descargas) solo el último
  /// recibía eventos y la UI no se actualizaba en vivo: la descarga
  /// sí bajaba pero no aparecía hasta reiniciar, y al borrar pasaba
  /// lo mismo. Con UN solo stream compartido, la suscripción de
  /// plataforma es una sola y TODOS los que escuchan reciben cada
  /// cambio. El provider (`downloadsProvider`) es la única
  /// suscripción: las pantallas leen de él (con `ref.listen`), nunca
  /// del canal directo.
  late final Stream<List<DownloadEntity>> downloadsStream =
      const EventChannel(downloadsChannelName)
          .receiveBroadcastStream()
          .map((event) {
            final list = _deepCast(event) as List<dynamic>? ?? <dynamic>[];
            return list
                .map((e) => DownloadEntity.fromJson(e as Map<String, dynamic>))
                .toList();
          });

  // ---- Audio local y salida de audio (fase 5) ----

  // ---- Actualización dentro de la app (sideload desde GitHub) ----
  //
  // El APK se descarga en Dart (Dio, al caché de la app) y el host abre
  // el instalador del sistema con FileProvider. Sin Play Store: el
  // paquete in_app_update no sirve aquí.

  /// Abre el instalador del sistema para el APK en [path].
  ///
  /// 1.0: devuelve el motivo REAL si falla. Antes pasaba por `_call`,
  /// que traga la PlatformException y devuelve null: la UI solo podía
  /// decir el genérico "no se pudo abrir el instalador" sin saber si
  /// era el archivo, el permiso, la URI o que no hay instalador.
  Future<({bool ok, String? error})> installApk(String path) async {
    try {
      final result = await _methods.invokeMethod<bool>(
        'installApk',
        <String, dynamic>{'path': path},
      );
      _connected = true;
      return (ok: result ?? false, error: null);
    } on PlatformException catch (e) {
      return (ok: false, error: e.message ?? e.code);
    } on MissingPluginException {
      _connected = false;
      return (ok: false, error: 'El motor nativo no respondió.');
    }
  }

  /// Arquitecturas del equipo, en orden de preferencia
  /// (Build.SUPPORTED_ABIS). Vacío si el host no responde.
  Future<List<String>> deviceAbis() async {
    final result = await _call<List<Object?>>('deviceAbis');
    return result?.map((e) => e.toString()).toList() ?? const <String>[];
  }

  /// Ruta en el caché interno de la app para descargar la
  /// actualización. La da el host (cacheDir real) para que el
  /// FileProvider siempre pueda servirla; Directory.systemTemp no
  /// garantiza ese directorio en todos los equipos.
  Future<String?> updateApkPath() => _call<String>('updateApkPath');

  /// ¿Puede esta app pedir instalar APKs? (Ajuste "Instalar apps
  /// desconocidas"). Sin canal, se asume que sí y el sistema decide.
  Future<bool> canInstallPackages() async {
    final result = await _call<bool>('canInstallPackages');
    return result ?? true;
  }

  /// Abre Ajustes del sistema en "Instalar apps desconocidas" para esta
  /// app.
  Future<void> openUnknownSourcesSettings() =>
      _call<void>('openUnknownSourcesSettings');

  Future<Map<String, dynamic>?> getLocalAudioInfo(String uri) async {
    final result = await _call<Map<Object?, Object?>>(
      'getLocalAudioInfo',
      <String, dynamic>{'uri': uri},
    );
    if (result == null) return null;
    return _deepCast(result) as Map<String, dynamic>;
  }

  /// Info técnica de la rola que suena, para la hoja Audio info
  /// (fase 3.4, `lib/features/player/audio_info_sheet.dart`).
  ///
  /// Comparte el registro de la app (Ajustes > Registros, fase 3.5).
  /// El host copia `action_plain.log` al caché y lo manda con
  /// ACTION_SEND. Null = se abrió el selector; String = motivo real
  /// del fallo (fase 3.10: antes volvía bool y la app mostraba un
  /// mensaje genérico aunque el archivo existiera, así que el fallo
  /// quedaba sin diagnosticar; ahora el host deja el motivo en el
  /// registro y lo devuelve).
  Future<String?> shareLog() async {
    final result = await _call<Map<Object?, Object?>>('shareLog');
    if (result == null) return 'No respondió el host';
    if (result['ok'] == true) return null;
    return (result['reason'] as String?) ?? 'No se pudo compartir';
  }

  /// Lee el registro para copiarlo (fase 3.10): el host devuelve el
  /// texto de `action_plain.log` (últimos ~200 KB). Null si no hay
  /// registro o no se pudo leer. No depende del chooser ni de la app
  /// receptora: si Compartir falla, este es el camino que funciona.
  Future<String?> getLogText() async {
    final result = await _call<String>('getLogText');
    return result;
  }

  /// Local: metadata real del archivo (MediaMetadataRetriever: formato,
  /// códec, muestreo, bitDepth, bitrate, duración) + ubicación
  /// (`shared` = carpeta compartida, `local` = almacenamiento del
  /// dispositivo). Stream: formato real del track de ExoPlayer — el
  /// resolve solo devuelve la URL, sin metadata de formato. Null si no
  /// hay rola o el host no responde. Los campos que no se saben vienen
  /// null: la hoja los muestra como "No disponible", nunca inventados.
  Future<Map<String, dynamic>?> getAudioInfo() async {
    final result = await _call<Map<Object?, Object?>>('getAudioInfo');
    if (result == null) return null;
    return _deepCast(result) as Map<String, dynamic>;
  }

  /// Selector de salida de audio del sistema (teléfono/Bluetooth).
  ///
  /// Devuelve true solo si el host lo abrió. El host lo implementa
  /// desde la fase 3.5 con el diálogo de MediaRouter
  /// (`MainActivity.showSystemOutputSwitcher`); sin rutas o si el
  /// diálogo falla, devuelve false y el botón lo dice con un mensaje
  /// honesto, nunca muere en silencio. El Cast/DLNA/FCast real llega
  /// en fase 5.
  Future<YouTubeAccount> getYouTubeAccount() async {
    final result = await _call<Map<Object?, Object?>>('getYouTubeAccount');
    if (result == null) return const YouTubeAccount();
    return YouTubeAccount.fromJson(_deepCast(result) as Map<String, dynamic>);
  }

  /// Tras iniciar sesión en el navegador interno: el host captura las
  /// cookies del WebView, las cifra en el teléfono y devuelve la
  /// cuenta real (nombre/foto) si la sesión quedó completa.
  Future<YouTubeAccount> captureYouTubeSession() async {
    final result = await _call<Map<Object?, Object?>>('captureYouTubeSession');
    if (result == null) return const YouTubeAccount(error: 'waiting');
    return YouTubeAccount.fromJson(_deepCast(result) as Map<String, dynamic>);
  }

  /// Respaldo si Google bloquea el navegador interno: cookie pegada
  /// por el usuario; el host la cifra y valida la cuenta.
  Future<YouTubeAccount> saveYouTubeCookie(String cookie) async {
    final result = await _call<Map<Object?, Object?>>(
      'saveYouTubeCookie',
      <String, dynamic>{'cookie': cookie},
    );
    if (result == null) return const YouTubeAccount(error: 'waiting');
    return YouTubeAccount.fromJson(_deepCast(result) as Map<String, dynamic>);
  }

  Future<YouTubeAccount> disconnectYouTube() async {
    final result = await _call<Map<Object?, Object?>>('disconnectYouTube');
    if (result == null) return const YouTubeAccount();
    return YouTubeAccount.fromJson(_deepCast(result) as Map<String, dynamic>);
  }

  /// Tras iniciar sesión en el navegador interno de Discord: el
  /// host captura la sesión que Discord dejó en el WebView, la
  /// cifra en el teléfono y devuelve true si quedó completa. La
  /// contraseña nunca pasa por la app.
  Future<bool> discordCaptureSession() async {
    final result = await _call<bool>('discordCaptureSession');
    return result ?? false;
  }

  /// Sesión de Discord cifrada en el teléfono (AES-GCM + Keystore
  /// en el host); Dart solo la pide para hablar con Discord y
  /// nunca se imprime en registros.
  Future<void> discordSaveToken(String tokenJson) async {
    await _call<Object?>('discordSaveToken', <String, dynamic>{
      'token': tokenJson,
    });
  }

  Future<String?> discordLoadToken() => _call<String>('discordLoadToken');

  Future<void> discordClearToken() async {
    await _call<Object?>('discordClearToken');
  }

  /// Sincroniza los addons lossless con el host nativo: la
  /// reproducción y las descargas corren en Kotlin, así que el host
  /// guarda su copia y resuelve contra los addons antes de YouTube.
  Future<void> setLosslessAddons(String addonsJson) async {
    await _call<Object?>('setLosslessAddons', <String, dynamic>{
      'addonsJson': addonsJson,
    });
  }

  Future<bool> showSystemOutputSwitcher() async {
    try {
      await _methods.invokeMethod<void>('showSystemOutputSwitcher');
      _connected = true;
      return true;
    } on MissingPluginException {
      _connected = false;
      return false;
    } on PlatformException catch (e) {
      debugPrint('HostChannel.showSystemOutputSwitcher falló: $e');
      return false;
    }
  }
}
