import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../channels/host_channel.dart';
import '../models/media.dart';
import '../stats/wrapped_stats.dart';
import '../windows/windows_host.dart';

/// Providers de la app (Riverpod, el mismo patrón que Mornye).
///
/// En fase 1 el host nativo no está conectado: los providers devuelven
/// estado vacío y la UI lo indica. La fase 2 conecta el host real sin
/// cambiar la forma de los providers (solo su implementación).

/// Canal al host (uno por app). Android: host nativo Kotlin por
/// MethodChannel. Windows: motor Dart completo (InnerTube + media_kit
/// + yt-dlp.exe), mismo contrato, sin canal nativo.
final hostChannelProvider = Provider<HostChannel>(
  // Windows e iPhone comparten el motor Dart (InnerTube + media_kit);
  // en iOS el host apaga yt-dlp/ffmpeg (no hay subprocesos) y descarga
  // directo. Android sigue con su host Kotlin.
  (ref) => (Platform.isWindows || Platform.isIOS)
      ? WindowsHost(innertube: WindowsInnertubeAdapter())
      : HostChannel(),
);

/// Estilo visual: vidrio actual (default) o Material 3 Expressive.
enum DesignStyle { glass, materialExpressive }

final designStyleProvider = NotifierProvider<DesignStyleNotifier, DesignStyle>(
  DesignStyleNotifier.new,
);

class DesignStyleNotifier extends Notifier<DesignStyle> {
  DesignStyleNotifier([this.initial = DesignStyle.glass]);
  final DesignStyle initial;
  static const preferenceKey = 'design_style_v1';
  @override
  DesignStyle build() => initial;
  void set(DesignStyle style) {
    state = style;
    unawaited(
      SharedPreferences.getInstance().then(
        (prefs) => prefs.setString(preferenceKey, style.name),
      ),
    );
  }
}

/// Color semilla Material elegido (iPhone y Android sin dinámico).
final materialSeedProvider = NotifierProvider<MaterialSeedNotifier, int>(
  MaterialSeedNotifier.new,
);

/// Semillas Material elegibles en Android y iPhone.
const materialSeedOptions = <int>[
  0xFF6750A4,
  0xFF006A6A,
  0xFFB3261E,
  0xFF386A20,
  0xFF8E4EC6,
  0xFF005AC1,
  0xFF984061,
  0xFF7D5700,
];

/// De dónde sale el color Material: semilla elegida (default, así
/// cambiarla sí se nota) o dinámico del sistema en Android.
enum MaterialColorMode { seed, dynamic }

final materialColorModeProvider =
    NotifierProvider<MaterialColorModeNotifier, MaterialColorMode>(
      MaterialColorModeNotifier.new,
    );

class MaterialColorModeNotifier extends Notifier<MaterialColorMode> {
  MaterialColorModeNotifier([this.initial = MaterialColorMode.seed]);
  final MaterialColorMode initial;
  static const preferenceKey = 'material_color_mode_v1';
  @override
  MaterialColorMode build() => initial;
  void set(MaterialColorMode mode) {
    state = mode;
    unawaited(
      SharedPreferences.getInstance().then(
        (prefs) => prefs.setString(preferenceKey, mode.name),
      ),
    );
  }
}

class MaterialSeedNotifier extends Notifier<int> {
  MaterialSeedNotifier([this.initial = 0xFF6750A4]);
  final int initial;
  static const preferenceKey = 'material_seed_v1';
  @override
  int build() => initial;
  void set(int seed) {
    state = seed;
    unawaited(
      SharedPreferences.getInstance().then(
        (prefs) => prefs.setInt(preferenceKey, seed),
      ),
    );
  }
}

/// Modo de vidrio (Ajustes → FULL / FROST / OFF, como en Kotlin).
enum GlassMode { full, frost, off }

final glassModeProvider = NotifierProvider<GlassModeNotifier, GlassMode>(
  GlassModeNotifier.new,
);

/// Modo de vidrio: un Notifier simple (Riverpod 3 ya no tiene
/// StateProvider; en Mornye es un StateNotifier equivalente).
class GlassModeNotifier extends Notifier<GlassMode> {
  GlassModeNotifier([this.initial = GlassMode.full]);

  /// Modo inicial según el perfil del dispositivo (configuración de
  /// Mornye, ver main.dart): gama alta FULL, estándar FROST, baja OFF.
  /// El usuario puede cambiarlo en Ajustes cuando quiera.
  final GlassMode initial;

  static const preferenceKey = 'glass_mode_v1';

  @override
  GlassMode build() => initial;

  void set(GlassMode mode) {
    state = mode;
    unawaited(_save(mode));
  }

  Future<void> _save(GlassMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(preferenceKey, mode.name);
  }
}

/// Vidrio armado desde el primer frame (1.0.6+61). Antes arrancaba
/// apagado (flat) y se prendía tras el primer frame por una lección
/// de la v1.12.0 Kotlin (AGSL); en Flutter/Impeller eso dejaba la app
/// clavada en un primer frame sin liquid glass y el armado disparaba
/// la reconstrucción de TODAS las superficies de vidrio + compilación
/// de shaders de golpe en el segundo frame: el trabón al entrar que
/// reportó el usuario. Con el vidrio puesto desde el inicio, el
/// primer frame ya sale completo y no hay reconstrucción masiva.
class GlassArmedNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool value) => state = value;
}

final glassArmedProvider = NotifierProvider<GlassArmedNotifier, bool>(
  GlassArmedNotifier.new,
);

/// Vidrio realmente activo: modo distinto de OFF y ya armado tras el
/// primer frame.
final glassActuallyEnabledProvider = Provider<bool>((ref) {
  final mode = ref.watch(glassModeProvider);
  final armed = ref.watch(glassArmedProvider);
  return ref.watch(designStyleProvider) == DesignStyle.glass &&
      mode != GlassMode.off &&
      armed;
});

/// Estado del reproductor.
///
/// Fase 3: se suscribe al EventChannel `playerState` del host (el ticker
/// nativo emite ~cada 250 ms, solo si algo cambió). Sin conexión, estado
/// vacío y la pastilla no se muestra.
class PlayerStateNotifier extends Notifier<PlayerState> {
  StreamSubscription<PlayerState>? _subscription;

  @override
  PlayerState build() {
    final host = ref.watch(hostChannelProvider);
    _subscription?.cancel();
    _subscription = host.playerStateStream.listen(
      (next) { state = next; ref.read(wrappedStoreProvider.notifier).record(next); },
      // Sin host (o canal caído): quedarse en el estado vacío, sin
      // crashear. El EventChannel emite el error al suscribirse.
      onError: (_) {},
    );
    ref.onDispose(() => _subscription?.cancel());
    return const PlayerState();
  }

  void setState(PlayerState next) => state = next;
}

final playerStateProvider = NotifierProvider<PlayerStateNotifier, PlayerState>(
  PlayerStateNotifier.new,
);

/// Letra de una rola (por videoId; título/artista/duración para los
/// proveedores que buscan por texto). Null si no hay letra.
typedef LyricsRequest = ({
  String videoId,
  String title,
  String artist,
  int durationMs,
});

final lyricsProvider = FutureProvider.family<LyricsResult?, LyricsRequest>((
  ref,
  request,
) async {
  final host = ref.watch(hostChannelProvider);
  return host.fetchLyrics(
    request.videoId,
    request.title,
    request.artist,
    request.durationMs,
  );
});

/// Barra inferior colapsada (MornyeChromeController).
///
/// El shell la observa y pliega la barra con glassMorph; el scroll de
/// cada pestaña la maneja con `MornyeChrome.handleScroll`.
class ChromeCollapsedNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) {
    if (state != value) state = value;
  }
}

final chromeCollapsedProvider = NotifierProvider<ChromeCollapsedNotifier, bool>(
  ChromeCollapsedNotifier.new,
);

/// Ver todo/detalle: pastilla de secciones y pastilla del
/// reproductor visibles completas, sin plegarse con el scroll.
final chromePinnedProvider = NotifierProvider<ChromeCollapsedNotifier, bool>(
  ChromeCollapsedNotifier.new,
);

/// Impulso de aterrizaje de la portada (dip de la pastilla).
///
/// El reproductor completo incrementa el contador al minimizarse; la
/// pastilla lo observa y baja con el spring de aterrizaje (landing
/// 500 ms / 0.22) lo que el cierre haya pasado — el "rebote" de la
/// portada al pegarse a la pastilla (Mornye `landingDip`).
class LandingDipNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void trigger() => state++;
}

final landingDipProvider = NotifierProvider<LandingDipNotifier, int>(
  LandingDipNotifier.new,
);

/// Secciones del inicio (YT Music real, vía host).
///
/// 5.3: si la primera carga viene vacía (la red aún no estaba lista
/// al abrir, o el browse falló una vez), se reintenta UNA vez tras
/// 1.5 s antes de mostrar el estado vacío. Antes un solo vacío
/// dejaba el placeholder de desarrollo para siempre, aunque la red
/// volviera un segundo después: el proveedor es de una sola carga y
/// nada lo volvía a pedir. Sin datos de verdad no se inventan
/// secciones: el inicio muestra su estado vacío con Reintentar.
final homeSectionsProvider = FutureProvider<List<HomeSection>>((ref) async {
  final host = ref.watch(hostChannelProvider);
  // Calienta el motor yt-dlp SIN competir con el arranque
  // (1.0.6+61): inicializar Python/Chaquopy es trabajo pesado de
  // CPU y hacerlo en el primer frame clavaba la entrada y las
  // primeras animaciones. Inicio no lo necesita (InnerTube); se
  // calienta a los 4 s, ya con la app asentada. Buscar/descargar
  // lo piden al momento si el usuario llega antes.
  unawaited(
    Future<void>.delayed(
      const Duration(seconds: 8),
      () => host.ensureEngineReady(),
    ),
  );
  final first = await host.getHomeSections();
  if (first.isNotEmpty) return first;
  await Future<void>.delayed(const Duration(milliseconds: 1500));
  return host.getHomeSections();
});

/// Mixes de Radio (1.0.9+99): FEmusic_mixed_for_you con cuenta,
/// recomendados sin sesión. Error real si YouTube no devuelve.
final radioMixesProvider = FutureProvider<List<RadioMix>>((ref) async {
  final host = ref.watch(hostChannelProvider);
  return host.getRadioMixes();
});

/// Contador para forzar una re-lectura de las descargas: al encolar,
/// borrar, cancelar o reintentar, `DownloadsNotifier` re-lee Room y
/// actualiza la lista en el sitio (5.0: ya NO recrea el provider ni
/// pasa por `loading`, que era el parpadeo/reinicio de Biblioteca).
/// (Riverpod 3 ya no tiene StateProvider: es un Notifier, como el resto.)
final downloadsRefreshProvider =
    NotifierProvider<DownloadsRefreshNotifier, int>(
      DownloadsRefreshNotifier.new,
    );

class DownloadsRefreshNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// Descargas (Room en nativo, vía EventChannel).
///
/// 5.0 — arreglo de la Biblioteca en vivo. Antes esto era un
/// `StreamProvider` que observaba `downloadsRefreshProvider`: cada
/// `bump()` (al encolar, borrar, cancelar, reintentar y al montar las
/// secciones de Biblioteca) RECREABA el stream y el estado pasaba a
/// `AsyncLoading`, así que la Biblioteca reemplazaba la lista por el
/// spinner ("parece que se reinicia"), las secciones se desmontaban y
/// al volver los datos se remontaban y volvían a hacer `bump()`: un
/// ciclo de parpadeo/reinicio, y el cambio solo se veía al cambiar de
/// pestaña. El canal nativo (SharedFlow replay=1 de la 4.4) ya emitía
/// bien; el problema era esta recreación en Dart.
///
/// Ahora es un Notifier con UNA sola suscripción al stream compartido:
/// siembra con la foto actual de Room, cada emisión actualiza el
/// estado EN EL SITIO (nunca vuelve a `loading` si ya hay datos) y el
/// `bump()` de refresco solo re-lee Room y actualiza en el sitio, sin
/// recrear la suscripción ni desmontar la lista.
class DownloadsNotifier extends Notifier<AsyncValue<List<DownloadEntity>>> {
  StreamSubscription<List<DownloadEntity>>? _subscription;

  @override
  AsyncValue<List<DownloadEntity>> build() {
    final host = ref.watch(hostChannelProvider);
    // El refresco manual (encolar/borrar/cancelar/reintentar) re-lee
    // Room SIN recrear este provider: la lista se actualiza en el
    // sitio, sin spinner ni reinicio de la pantalla.
    ref.listen(downloadsRefreshProvider, (previous, next) {
      if (previous != next) unawaited(refresh());
    });
    _subscription?.cancel();
    _subscription = host.downloadsStream.listen(
      _apply,
      onError: (Object error, StackTrace stackTrace) {
        // Sin datos todavía, el error se muestra; con datos, se
        // conserva la lista y el siguiente cambio la corrige.
        if (state.value == null) state = AsyncError(error, stackTrace);
      },
    );
    ref.onDispose(() => _subscription?.cancel());
    unawaited(_seed(host));
    return const AsyncLoading<List<DownloadEntity>>();
  }

  /// Siembra con la foto actual de Room (la fila aparece al abrir la
  /// pantalla aunque el EventChannel no haya emitido todavía). No
  /// pisa datos más recientes que ya haya traído el stream.
  Future<void> _seed(HostChannel host) async {
    try {
      final items = await host.getDownloads();
      if (state.value == null) _apply(items);
    } catch (_) {
      // Sin host conectado el stream corrige al emitir (replay=1).
    }
  }

  /// Re-lectura manual de Room tras una acción (descargar/borrar/…):
  /// actualiza la lista en el sitio, sin pasar por `loading`.
  Future<void> refresh() async {
    try {
      _apply(await ref.read(hostChannelProvider).getDownloads());
    } catch (_) {
      // Si la re-lectura falla, el stream en vivo sigue mandando.
    }
  }

  void _apply(List<DownloadEntity> items) {
    final current = state.value;
    if (current != null && _sameDownloads(current, items)) return;
    state = AsyncData<List<DownloadEntity>>(items);
  }

  static bool _sameDownloads(List<DownloadEntity> a, List<DownloadEntity> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (x.id != y.id ||
          x.status != y.status ||
          x.progress != y.progress ||
          x.title != y.title ||
          x.channel != y.channel ||
          x.thumbnailUrl != y.thumbnailUrl ||
          x.filePath != y.filePath ||
          x.fileUri != y.fileUri ||
          x.errorMessage != y.errorMessage) {
        return false;
      }
    }
    return true;
  }
}

final downloadsProvider =
    NotifierProvider<DownloadsNotifier, AsyncValue<List<DownloadEntity>>>(
      DownloadsNotifier.new,
    );

/// Catálogo de descargas sin progreso: Biblioteca/Inicio solo pintan
/// título, artista, álbum y portada. Los ticks de progreso de una
/// descarga no deben reconstruir listas enteras ni remapear filas;
/// este provider solo cambia cuando cambia el catálogo visible.
class DownloadCatalogNotifier extends Notifier<List<DownloadEntity>> {
  @override
  List<DownloadEntity> build() {
    ref.listen(downloadsProvider, (_, next) {
      final items = next.value;
      if (items != null) _apply(items);
    });
    return ref.read(downloadsProvider).value ?? const <DownloadEntity>[];
  }

  void _apply(List<DownloadEntity> items) {
    if (_sameCatalog(state, items)) return;
    state = items;
  }

  static bool _sameCatalog(List<DownloadEntity> a, List<DownloadEntity> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (x.id != y.id ||
          x.status != y.status ||
          x.title != y.title ||
          x.channel != y.channel ||
          x.thumbnailUrl != y.thumbnailUrl ||
          x.filePath != y.filePath ||
          x.fileUri != y.fileUri ||
          x.format != y.format ||
          x.artistBrowseId != y.artistBrowseId ||
          x.albumBrowseId != y.albumBrowseId ||
          x.albumTitle != y.albumTitle ||
          x.explicit != y.explicit) {
        return false;
      }
    }
    return true;
  }
}

final downloadCatalogProvider =
    NotifierProvider<DownloadCatalogNotifier, List<DownloadEntity>>(
      DownloadCatalogNotifier.new,
    );

/// Una descarga por id (1.0.8+92 fluidez): cada fila de Descargas
/// se suscribe solo a SU descarga. Antes cada fila visible escuchaba
/// la lista entera y hacía `where` sobre todas en cada tick de
/// progreso: O(visibles × total) por tick mientras se desliza.
final downloadByIdProvider = Provider.family<DownloadEntity?, String>((
  ref,
  id,
) {
  return ref.watch(
    downloadsProvider.select(
      (async) => async.value?.where((d) => d.id == id).firstOrNull,
    ),
  );
});

/// Orden/visibilidad de las secciones del inicio (Edit Home).
///
/// Sin host conectado viene vacío y el inicio usa el orden de fábrica
/// (Top Picks, Recently Played, Quick play, Añadidos recientemente,
/// Recommended for you).
/// Cuenta de YouTube conectada (Conexiones). Al conectar/desconectar
/// se invalida Inicio para que las recomendaciones sean las de la
/// cuenta (o vuelvan a las anónimas).
class YouTubeAccountNotifier extends Notifier<YouTubeAccount> {
  @override
  YouTubeAccount build() {
    unawaited(refresh());
    return const YouTubeAccount();
  }

  Future<void> refresh() async {
    state = await ref.read(hostChannelProvider).getYouTubeAccount();
  }

  void setAccount(YouTubeAccount account) {
    state = account;
    ref.invalidate(homeSectionsProvider);
  }
}

final youTubeAccountProvider =
    NotifierProvider<YouTubeAccountNotifier, YouTubeAccount>(
      YouTubeAccountNotifier.new,
    );

final homeLayoutProvider = FutureProvider<List<({String id, bool visible})>>((
  ref,
) async {
  final host = ref.watch(hostChannelProvider);
  return host.getHomeLayout();
});

// ---- Ajustes abiertos, búsquedas recientes y perfil ----

/// Creador de transiciones abierto: mientras su menú deslizante
/// está arriba, el shell esconde la pastilla de secciones y la
/// del reproductor (viven juntas en la barra inferior).
class TransitionEditorOpenNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

final transitionEditorOpenProvider =
    NotifierProvider<TransitionEditorOpenNotifier, bool>(
      TransitionEditorOpenNotifier.new,
    );

/// Búsquedas recientes de la pestaña Buscar (fase 3.4).
///
/// Historial LOCAL de consultas: se guarda la consulta que el usuario
/// envía (máx. 10, la más reciente primero, sin duplicados) y se
/// muestra en "Recientes" hasta que se borra con "Eliminar todo".
///
/// NO es el historial del host: el host sí guarda cada búsqueda en
/// Room (`search_history`, `ORDER BY lastUsedAt DESC LIMIT 12`) pero
/// no hay canal Dart para leerlo ni borrarlo. Pendiente (frente del
/// host): exponer `getSearchHistory`/`clearSearchHistory` y entonces
/// este provider se alimenta de ahí en vez de empezar vacío.
class RecentSearchesNotifier extends Notifier<List<String>> {
  static const _key = 'recent_searches_v1';
  static const _max = 10;
  bool _disposed = false;

  @override
  List<String> build() {
    ref.onDispose(() => _disposed = true);
    unawaited(_load());
    return const <String>[];
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (_disposed) return;
    state = prefs.getStringList(_key) ?? const <String>[];
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, state);
  }

  void add(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    // Ya es la más reciente: no se toca nada.
    if (state.isNotEmpty && state.first == trimmed) return;
    final next = <String>[
      trimmed,
      ...state.where((entry) => entry != trimmed),
    ].take(_max).toList();
    state = next;
    unawaited(_save());
  }

  void remove(String query) {
    if (!state.contains(query)) return;
    state = state.where((entry) => entry != query).toList();
    unawaited(_save());
  }

  void clear() {
    if (state.isEmpty) return;
    state = const <String>[];
    unawaited(_save());
  }
}

final recentSearchesProvider =
    NotifierProvider<RecentSearchesNotifier, List<String>>(
      RecentSearchesNotifier.new,
    );

/// Nombre para mostrar del perfil (fase 3.4).
///
/// Lo escribe el usuario en la pantalla Perfil y se guarda en el
/// dispositivo. No hay cuenta ni foto: la foto queda pendiente (no hay
/// selector de imágenes en la app).
class ProfileNameNotifier extends Notifier<String> {
  static const _key = 'profile_name';
  bool _disposed = false;

  @override
  String build() {
    ref.onDispose(() => _disposed = true);
    unawaited(_load());
    return '';
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (_disposed) return;
    state = prefs.getString(_key) ?? '';
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, state);
  }

  void set(String name) {
    final value = name.trim();
    if (state == value) return;
    state = value;
    unawaited(_save());
  }
}

final profileNameProvider = NotifierProvider<ProfileNameNotifier, String>(
  ProfileNameNotifier.new,
);

/// Una lista propia del usuario (5.5): nombre + rolas en orden.
class UserPlaylist {
  const UserPlaylist({
    required this.id,
    required this.name,
    this.tracks = const <MediaItem>[],
    this.createdAtMs = 0,
  });

  factory UserPlaylist.fromJson(Map<String, dynamic> json) => UserPlaylist(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    tracks: (json['tracks'] as List<dynamic>? ?? <dynamic>[])
        .map((e) => MediaItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList(),
    createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'tracks': tracks.map((track) => track.toJson()).toList(),
    'createdAtMs': createdAtMs,
  };

  final String id;
  final String name;
  final List<MediaItem> tracks;
  final int createdAtMs;

  MediaItem? get coverTrack => tracks.isEmpty ? null : tracks.first;

  UserPlaylist copyWith({String? name, List<MediaItem>? tracks}) =>
      UserPlaylist(
        id: id,
        name: name ?? this.name,
        tracks: tracks ?? this.tracks,
        createdAtMs: createdAtMs,
      );
}

/// Favoritos + lista de deseos + listas propias. Se guarda como
/// JSON en DataStore nativo (host) y espejo en SharedPreferences
/// para que nunca se pierda si el host tarda en responder.
class UserLibraryState {
  const UserLibraryState({
    this.favorites = const <MediaItem>[],
    this.wishlist = const <MediaItem>[],
    this.playlists = const <UserPlaylist>[],
    this.loaded = false,
  });

  factory UserLibraryState.fromJson(Map<String, dynamic> json) {
    List<MediaItem> items(String key) =>
        (json[key] as List<dynamic>? ?? <dynamic>[])
            .map((e) => MediaItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
    return UserLibraryState(
      favorites: items('favorites'),
      wishlist: items('wishlist'),
      playlists: (json['playlists'] as List<dynamic>? ?? <dynamic>[])
          .map(
            (e) => UserPlaylist.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .where((playlist) => playlist.id.isNotEmpty)
          .toList(),
      loaded: true,
    );
  }

  static UserLibraryState decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const UserLibraryState(loaded: true);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return UserLibraryState.fromJson(decoded);
      }
      if (decoded is Map) {
        return UserLibraryState.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      // JSON dañado: se empieza vacío, no se crashea la biblioteca.
    }
    return const UserLibraryState(loaded: true);
  }

  String encode() => jsonEncode(<String, dynamic>{
    'version': 1,
    'favorites': favorites.map((item) => item.toJson()).toList(),
    'wishlist': wishlist.map((item) => item.toJson()).toList(),
    'playlists': playlists.map((playlist) => playlist.toJson()).toList(),
  });

  final List<MediaItem> favorites;
  final List<MediaItem> wishlist;
  final List<UserPlaylist> playlists;
  final bool loaded;

  static String keyOf(MediaItem item) =>
      '${item.kind}:${item.browseId ?? item.id}';

  bool isFavorite(MediaItem item) =>
      favorites.any((entry) => keyOf(entry) == keyOf(item));

  bool isWishlisted(MediaItem item) =>
      wishlist.any((entry) => keyOf(entry) == keyOf(item));

  UserPlaylist? playlistById(String id) {
    for (final playlist in playlists) {
      if (playlist.id == id) return playlist;
    }
    return null;
  }

  UserLibraryState copyWith({
    List<MediaItem>? favorites,
    List<MediaItem>? wishlist,
    List<UserPlaylist>? playlists,
    bool? loaded,
  }) => UserLibraryState(
    favorites: favorites ?? this.favorites,
    wishlist: wishlist ?? this.wishlist,
    playlists: playlists ?? this.playlists,
    loaded: loaded ?? this.loaded,
  );
}

class UserLibraryNotifier extends Notifier<UserLibraryState> {
  static const _prefsKey = 'user_library_v1';
  bool _disposed = false;
  bool _dirtyBeforeLoad = false;
  int _counter = 0;

  @override
  UserLibraryState build() {
    ref.onDispose(() => _disposed = true);
    unawaited(_load());
    return const UserLibraryState();
  }

  Future<void> _load() async {
    String? raw;
    try {
      raw = await ref.read(hostChannelProvider).getUserLibraryJson();
    } catch (_) {
      raw = null;
    }
    if (raw == null || raw.trim().isEmpty) {
      final prefs = await SharedPreferences.getInstance();
      raw = prefs.getString(_prefsKey);
    }
    if (_disposed) return;
    final loaded = UserLibraryState.decode(raw);
    if (!_dirtyBeforeLoad) {
      state = loaded;
      return;
    }
    // El usuario tocó algo antes de que cargara: se une lo guardado
    // con lo nuevo, sin pisar ninguna de las dos partes.
    List<MediaItem> union(List<MediaItem> a, List<MediaItem> b) {
      final seen = <String>{};
      return <MediaItem>[
        for (final item in <MediaItem>[...b, ...a])
          if (seen.add(UserLibraryState.keyOf(item))) item,
      ];
    }

    final playlistIds = state.playlists.map((p) => p.id).toSet();
    state = UserLibraryState(
      favorites: union(loaded.favorites, state.favorites),
      wishlist: union(loaded.wishlist, state.wishlist),
      playlists: <UserPlaylist>[
        ...state.playlists,
        ...loaded.playlists.where((p) => !playlistIds.contains(p.id)),
      ],
      loaded: true,
    );
    _save();
  }

  void _set(UserLibraryState next) {
    if (!state.loaded) _dirtyBeforeLoad = true;
    state = next;
    _save();
  }

  void _save() {
    final raw = state.encode();
    unawaited(() async {
      try {
        await ref.read(hostChannelProvider).saveUserLibraryJson(raw);
      } catch (_) {
        // El espejo de SharedPreferences queda igual.
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, raw);
    }());
  }

  /// Alterna favorito. Devuelve true si quedó como favorito.
  bool toggleFavorite(MediaItem item) {
    final key = UserLibraryState.keyOf(item);
    if (state.isFavorite(item)) {
      _set(
        state.copyWith(
          favorites: state.favorites
              .where((entry) => UserLibraryState.keyOf(entry) != key)
              .toList(),
        ),
      );
      return false;
    }
    _set(state.copyWith(favorites: <MediaItem>[item, ...state.favorites]));
    return true;
  }

  /// Alterna lista de deseos. Devuelve true si quedó en deseos.
  bool toggleWishlist(MediaItem item) {
    final key = UserLibraryState.keyOf(item);
    if (state.isWishlisted(item)) {
      _set(
        state.copyWith(
          wishlist: state.wishlist
              .where((entry) => UserLibraryState.keyOf(entry) != key)
              .toList(),
        ),
      );
      return false;
    }
    _set(state.copyWith(wishlist: <MediaItem>[item, ...state.wishlist]));
    return true;
  }

  UserPlaylist createPlaylist(String name, {MediaItem? firstTrack}) {
    _counter++;
    final playlist = UserPlaylist(
      id: 'pl_${DateTime.now().millisecondsSinceEpoch}_$_counter',
      name: name.trim(),
      tracks: firstTrack == null
          ? const <MediaItem>[]
          : <MediaItem>[firstTrack],
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _set(
      state.copyWith(playlists: <UserPlaylist>[playlist, ...state.playlists]),
    );
    return playlist;
  }

  /// Añade una rola a una lista. False si ya estaba (no se duplica).
  bool addToPlaylist(String playlistId, MediaItem item) {
    final playlist = state.playlistById(playlistId);
    if (playlist == null) return false;
    final key = UserLibraryState.keyOf(item);
    if (playlist.tracks.any((track) => UserLibraryState.keyOf(track) == key)) {
      return false;
    }
    _set(
      state.copyWith(
        playlists: <UserPlaylist>[
          for (final entry in state.playlists)
            if (entry.id == playlistId)
              entry.copyWith(tracks: <MediaItem>[...entry.tracks, item])
            else
              entry,
        ],
      ),
    );
    return true;
  }

  void removeFromPlaylist(String playlistId, MediaItem item) {
    final key = UserLibraryState.keyOf(item);
    _set(
      state.copyWith(
        playlists: <UserPlaylist>[
          for (final entry in state.playlists)
            if (entry.id == playlistId)
              entry.copyWith(
                tracks: entry.tracks
                    .where((track) => UserLibraryState.keyOf(track) != key)
                    .toList(),
              )
            else
              entry,
        ],
      ),
    );
  }

  void renamePlaylist(String playlistId, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _set(
      state.copyWith(
        playlists: <UserPlaylist>[
          for (final entry in state.playlists)
            if (entry.id == playlistId)
              entry.copyWith(name: trimmed)
            else
              entry,
        ],
      ),
    );
  }

  void deletePlaylist(String playlistId) {
    _set(
      state.copyWith(
        playlists: state.playlists
            .where((entry) => entry.id != playlistId)
            .toList(),
      ),
    );
  }
}

final userLibraryProvider =
    NotifierProvider<UserLibraryNotifier, UserLibraryState>(
      UserLibraryNotifier.new,
    );
