import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../../widgets/cover_image.dart';

/// Portadas animadas de álbum (1.0.4).
///
/// Fuente gratis y sin cuenta: Apple Music. El álbum se busca con la
/// API pública de iTunes Search y la portada animada sale de
/// `amp-api.music.apple.com/v1/catalog/PAIS/albums/ID
/// ?extend=editorialVideo`, el mismo endpoint que usa el reproductor
/// web de music.apple.com, con el token anónimo que ese reproductor
/// trae en su JS. Si el álbum no tiene `editorialVideo`, o cualquier
/// paso falla, se devuelve null y el reproductor se queda con la
/// portada normal: nunca se inventa una animación ni se bloquea la
/// reproducción por buscarla.
typedef ArtworkFetcher = Future<({int status, String body})> Function(
  Uri uri,
  Map<String, String> headers,
);

class AnimatedArtworkService {
  AnimatedArtworkService({ArtworkFetcher? fetcher, this._usePrefs = true})
    : _fetcher = fetcher ?? _ioFetch;

  static final AnimatedArtworkService instance = AnimatedArtworkService();

  final ArtworkFetcher _fetcher;
  final bool _usePrefs;

  /// Caché en memoria por álbum (también negativos de la sesión).
  final Map<String, String?> _cache = <String, String?>{};
  final Map<String, Future<String?>> _inFlight = <String, Future<String?>>{};
  String? _token;
  DateTime? _tokenExpiry;
  bool _prefsLoaded = false;

  static const _prefsKey = 'animated_artwork_cache_v1';

  static String cacheKey(String artist, String album) =>
      '${normalize(artist)}|${normalize(album)}';

  /// Minúsculas, sin acentos ni puntuación, sin "feat." ni sufijos
  /// tipo "(Deluxe)" para comparar contra iTunes sin falsos negativos.
  static String normalize(String value) {
    var v = value.toLowerCase();
    const accents = <String, String>{
      'á': 'a',
      'é': 'e',
      'í': 'i',
      'ó': 'o',
      'ú': 'u',
      'ü': 'u',
      'ñ': 'n',
      'à': 'a',
      'è': 'e',
      'ì': 'i',
      'ò': 'o',
      'ù': 'u',
      'â': 'a',
      'ê': 'e',
      'î': 'i',
      'ô': 'o',
      'û': 'u',
      'ç': 'c',
    };
    accents.forEach((k, r) => v = v.replaceAll(k, r));
    v = v.replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), ' ');
    v = v.split(RegExp(r'\b(feat|ft|featuring)\b')).first;
    v = v.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    return v.replaceAll(RegExp(r'\s+'), ' ');
  }

  static bool _matches(String a, String b) {
    final na = normalize(a);
    final nb = normalize(b);
    if (na.isEmpty || nb.isEmpty) return false;
    return na == nb || na.contains(nb) || nb.contains(na);
  }

  /// Elige el resultado de iTunes que de verdad es ese álbum de ese
  /// artista. Sin coincidencia clara devuelve null: mejor portada
  /// normal que la animación de otro álbum.
  @visibleForTesting
  static int? matchAlbumId(
    List<dynamic> results, {
    required String artist,
    required String album,
  }) {
    for (final raw in results) {
      if (raw is! Map) continue;
      final resultArtist = raw['artistName']?.toString() ?? '';
      final resultAlbum =
          (raw['collectionName'] ?? raw['trackName'])?.toString() ?? '';
      final id = (raw['collectionId'] as num?)?.toInt();
      if (id == null) continue;
      if (_matches(resultArtist, artist) && _matches(resultAlbum, album)) {
        return id;
      }
    }
    return null;
  }

  /// Extrae el JWT anónimo del bundle JS del reproductor web.
  @visibleForTesting
  static String? extractJwt(String js) {
    final pattern = RegExp(
      r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+',
    );
    String? best;
    var bestExpiry = 0;
    for (final match in pattern.allMatches(js)) {
      final token = match.group(0)!;
      final expiry = jwtExpiry(token);
      if (expiry != null && expiry > bestExpiry) {
        bestExpiry = expiry;
        best = token;
      }
    }
    return best;
  }

  @visibleForTesting
  static int? jwtExpiry(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final json = jsonDecode(payload) as Map<String, dynamic>;
      return (json['exp'] as num?)?.toInt();
    } catch (_) {
      return null;
    }
  }

  /// URLs m3u8 de `editorialVideo`, tall primero (portrait).
  @visibleForTesting
  static List<String> editorialVideoUrls(Object? editorialVideo) {
    if (editorialVideo is! Map) return const <String>[];
    final urls = <String>[];
    for (final key in const <String>[
      'motionDetailTall',
      'motionDetailSquare',
      'motionSquareVideo1x1',
      'motionTallVideo3x4',
    ]) {
      final variant = editorialVideo[key];
      if (variant is Map) {
        final video = variant['video']?.toString();
        if (video != null && video.startsWith('http')) urls.add(video);
      }
    }
    return urls;
  }

  /// Del master m3u8 elige la variante más grande hasta 1080 de
  /// ancho y la pasa a mp4 directo (`x.m3u8` → `x-.mp4`,
  /// `x_-.m3u8` → `x_-.mp4`), que es como Apple publica el archivo.
  @visibleForTesting
  static String? pickVariantMp4(String masterPlaylist, Uri masterUri) {
    final lines = masterPlaylist.split('\n');
    String? bestUri;
    var bestWidth = -1;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
      final res = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(line);
      final width = res == null ? 0 : int.parse(res.group(1)!);
      String? uri;
      for (var j = i + 1; j < lines.length; j++) {
        final next = lines[j].trim();
        if (next.isEmpty || next.startsWith('#')) continue;
        uri = next;
        break;
      }
      if (uri == null) continue;
      final score = width <= 1080 ? width : 1080 - (width - 1080);
      if (score > bestWidth) {
        bestWidth = score;
        bestUri = uri;
      }
    }
    if (bestUri == null) return null;
    final resolved = masterUri.resolve(bestUri).toString();
    if (resolved.endsWith('_-.m3u8')) {
      return resolved.replaceFirst(RegExp(r'\.m3u8$'), '.mp4');
    }
    if (resolved.endsWith('.m3u8')) {
      return resolved.replaceFirst(RegExp(r'\.m3u8$'), '-.mp4');
    }
    return resolved;
  }

  Future<String?> animatedArtworkUrl({
    required String artist,
    required String album,
  }) {
    final key = cacheKey(artist, album);
    if (_cache.containsKey(key)) return Future<String?>.value(_cache[key]);
    return _inFlight.putIfAbsent(key, () async {
      try {
        await _loadPrefs();
        if (_cache.containsKey(key)) return _cache[key];
        final url = await _lookup(
          artist,
          album,
        ).timeout(const Duration(seconds: 20));
        _cache[key] = url;
        if (url != null) unawaited(_savePrefs());
        return url;
      } catch (error) {
        // Error real al log, portada normal en pantalla.
        debugPrint('Portada animada no disponible ($artist / $album): $error');
        _cache[key] = null;
        return null;
      } finally {
        _inFlight.remove(key);
      }
    });
  }

  Future<void> _loadPrefs() async {
    if (!_usePrefs || _prefsLoaded) return;
    _prefsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      decoded.forEach((key, value) {
        if (value is String) _cache[key] = value;
      });
    } catch (error) {
      debugPrint('Caché de portadas animadas ilegible: $error');
    }
  }

  Future<void> _savePrefs() async {
    if (!_usePrefs) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final entries = _cache.entries
          .where((e) => e.value != null)
          .take(200)
          .map((e) => MapEntry(e.key, e.value));
      await prefs.setString(
        _prefsKey,
        jsonEncode(Map<String, String?>.fromEntries(entries)),
      );
    } catch (error) {
      debugPrint('No se pudo guardar la caché de portadas animadas: $error');
    }
  }

  Future<String?> _lookup(String artist, String album) async {
    if (artist.trim().isEmpty || album.trim().isEmpty) return null;
    int? albumId;
    var country = 'mx';
    for (final cc in const <String>['mx', 'us']) {
      final uri = Uri.https('itunes.apple.com', '/search', <String, String>{
        'term': '$artist $album',
        'entity': 'album',
        'country': cc,
        'limit': '10',
      });
      final response = await _fetcher(uri, const <String, String>{});
      if (response.status != 200) continue;
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final results = (json['results'] as List<dynamic>?) ?? const [];
      albumId = matchAlbumId(results, artist: artist, album: album);
      if (albumId != null) {
        country = cc;
        break;
      }
    }
    if (albumId == null) return null;

    final token = await _webToken();
    if (token == null) return null;
    final uri = Uri.https(
      'amp-api.music.apple.com',
      '/v1/catalog/$country/albums/$albumId',
      const <String, String>{'extend': 'editorialVideo'},
    );
    final response = await _fetcher(uri, <String, String>{
      'Authorization': 'Bearer $token',
      'Origin': 'https://music.apple.com',
      'Referer': 'https://music.apple.com/',
    });
    if (response.status != 200) {
      debugPrint('amp-api editorialVideo respondió ${response.status}');
      return null;
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final data = (json['data'] as List<dynamic>?) ?? const [];
    if (data.isEmpty || data.first is! Map) return null;
    final attributes =
        (data.first as Map)['attributes'] as Map<dynamic, dynamic>?;
    final urls = editorialVideoUrls(attributes?['editorialVideo']);
    for (final master in urls) {
      final masterUri = Uri.parse(master);
      final playlist = await _fetcher(masterUri, const <String, String>{});
      if (playlist.status != 200) continue;
      final mp4 = pickVariantMp4(playlist.body, masterUri);
      if (mp4 != null) return mp4;
    }
    return null;
  }

  Future<String?> _webToken() async {
    final now = DateTime.now();
    if (_token != null &&
        _tokenExpiry != null &&
        _tokenExpiry!.isAfter(now.add(const Duration(minutes: 5)))) {
      return _token;
    }
    final page = await _fetcher(
      Uri.parse('https://music.apple.com/us/browse'),
      const <String, String>{'User-Agent': 'Mozilla/5.0'},
    );
    if (page.status != 200) return null;
    final scripts = RegExp(r'''src="([^"]+\.js)"''')
        .allMatches(page.body)
        .map((m) => m.group(1)!);
    for (final src in scripts) {
      final uri = Uri.parse('https://music.apple.com/').resolve(src);
      final bundle = await _fetcher(uri, const <String, String>{});
      if (bundle.status != 200) continue;
      final token = extractJwt(bundle.body);
      if (token == null) continue;
      final expiry = jwtExpiry(token);
      if (expiry == null) continue;
      _token = token;
      _tokenExpiry = DateTime.fromMillisecondsSinceEpoch(expiry * 1000);
      return token;
    }
    return null;
  }

  static Future<({int status, String body})> _ioFetch(
    Uri uri,
    Map<String, String> headers,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(uri);
      headers.forEach(request.headers.set);
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      return (status: response.statusCode, body: body);
    } finally {
      client.close(force: true);
    }
  }
}

/// Fondo del reproductor como la referencia: la portada va arriba,
/// más cuadrada y sin agrandar de más, pero sin que se vea el
/// cuadrado (sin márgenes ni bordes): a todo el ancho y fundida
/// hacia abajo, donde sus colores continúan con blur hasta los
/// controles. Si el álbum tiene portada
/// animada, el video en bucle y sin sonido ocupa el lugar de la
/// imagen nítida; si no, la portada normal. [sharpOpacity] baja la
/// capa nítida en letra/cola y en PC para que el texto se lea.
class FullBleedArtworkBackground extends StatefulWidget {
  const FullBleedArtworkBackground({
    super.key,
    required this.thumbnailUrl,
    required this.videoId,
    required this.artist,
    required this.album,
    required this.title,
    required this.isPlaying,
    this.sharpOpacity = 1,
    this.service,
    this.nextThumbnailUrl,
    this.nextVideoId,
    this.mixProgress = 0,
  });

  final String? thumbnailUrl;
  final String? videoId;
  final String artist;
  final String? album;
  final String title;
  final bool isPlaying;
  final double sharpOpacity;
  final AnimatedArtworkService? service;

  /// Portada entrante de AutoMix y avance del fundido: el fondo
  /// completo (blur + capa nítida) se desvanece a la siguiente
  /// justo durante la transición.
  final String? nextThumbnailUrl;
  final String? nextVideoId;
  final double mixProgress;

  @override
  State<FullBleedArtworkBackground> createState() =>
      _FullBleedArtworkBackgroundState();
}

class _FullBleedArtworkBackgroundState
    extends State<FullBleedArtworkBackground> {
  String? _animatedUrl;
  String? _lookupKey;

  AnimatedArtworkService get _service =>
      widget.service ?? AnimatedArtworkService.instance;

  Timer? _lookupTimer;

  @override
  void initState() {
    super.initState();
    // 1.0.8+92 fluidez: la búsqueda de portada animada (prefs +
    // iTunes + amp-api) y el initialize/play del video NO corren
    // durante la entrada del reproductor (420 ms): competían con el
    // primer frame y el deslizamiento. Se difiere a que la entrada
    // asiente; la portada normal ya se ve desde el primer frame.
    _lookupTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) _lookup();
    });
  }

  @override
  void dispose() {
    _lookupTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(FullBleedArtworkBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_lookupTimer?.isActive ?? false) return;
    _lookup();
  }

  void _lookup() {
    // La animación es del álbum: sin título de álbum se busca por la
    // rola, y el match exige artista + álbum/rola exactos.
    final album = (widget.album?.trim().isNotEmpty ?? false)
        ? widget.album!.trim()
        : widget.title.trim();
    final key = AnimatedArtworkService.cacheKey(widget.artist, album);
    if (key == _lookupKey) return;
    _lookupKey = key;
    _animatedUrl = null;
    if (widget.artist.trim().isEmpty || album.isEmpty) return;
    // Solo donde video_player puede reproducirla; en PC queda la
    // portada normal a pantalla completa con blur.
    if (!Platform.isAndroid && !Platform.isIOS) return;
    unawaited(
      _service.animatedArtworkUrl(artist: widget.artist, album: album).then((
        url,
      ) {
        if (!mounted || _lookupKey != key) return;
        if (url != null) setState(() => _animatedUrl = url);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final sharpHeight = constraints.maxWidth.clamp(
          0.0,
          constraints.maxHeight,
        );
        final hasNext =
            widget.mixProgress > 0 &&
            (widget.nextThumbnailUrl != null ||
                (widget.nextVideoId?.isNotEmpty ?? false));
        return Stack(
          key: const ValueKey('player-fullbleed-artwork'),
          fit: StackFit.expand,
          children: <Widget>[
            _layer(
              thumbnailUrl: widget.thumbnailUrl,
              videoId: widget.videoId,
              sharpHeight: sharpHeight,
              animatedUrl: _animatedUrl,
            ),
            if (hasNext)
              Positioned.fill(
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: widget.mixProgress.clamp(0.0, 1.0)),
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.linear,
                  builder: (context, progress, child) =>
                      Opacity(opacity: progress, child: child),
                  child: _layer(
                    thumbnailUrl: widget.nextThumbnailUrl,
                    videoId: widget.nextVideoId,
                    sharpHeight: sharpHeight,
                    animatedUrl: null,
                    keySuffix: '-next',
                  ),
                ),
              ),
            // Velo inferior para que título y controles se lean
            // sobre cualquier portada.
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Color(0x33000000),
                    Colors.transparent,
                    Color(0x8C000000),
                  ],
                  stops: <double>[0, 0.35, 1],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _maybeOpacity(double opacity, Widget child) {
    final value = opacity.clamp(0.0, 1.0);
    // Opacity a 1.0 igual crea saveLayer en Impeller; sin ella la
    // portada nítida pinta directo en reposo.
    return value >= 0.999 ? child : Opacity(opacity: value, child: child);
  }

  Widget _layer({
    required String? thumbnailUrl,
    required String? videoId,
    required double sharpHeight,
    required String? animatedUrl,
    String keySuffix = '',
  }) {
    final cover = CoverImage(url: thumbnailUrl, videoId: videoId, iconSize: 96);
    // La continuación va con blur sigma 48: decodificarla a 96 dp
    // se ve igual y ahorra una pasada de imagen gigante por frame
    // en gama baja. La capa nítida conserva su tamaño completo.
    final blurredCover = CoverImage(
      url: thumbnailUrl,
      videoId: videoId,
      iconSize: 96,
      decodeLogicalSize: 96,
    );
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        // Continuación de colores: la misma portada, estirada y
        // con blur fuerte, es lo que se ve abajo tras los
        // controles.
        RepaintBoundary(
          child: ImageFiltered(
            key: ValueKey('player-artwork-blur-continuation$keySuffix'),
            imageFilter: ui.ImageFilter.blur(sigmaX: 48, sigmaY: 48),
            child: Transform.scale(scale: 1.3, child: blurredCover),
          ),
        ),
        const ColoredBox(color: Color(0x59000000)),
        // Capa nítida (o animada) cuadrada arriba, desvanecida
        // hacia el blur sin borde visible.
        Positioned(
          key: ValueKey('player-artwork-sharp-square$keySuffix'),
          top: 0,
          left: 0,
          right: 0,
          height: sharpHeight,
          child: _maybeOpacity(
            widget.sharpOpacity,
            ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Colors.white, Colors.white, Colors.transparent],
                stops: <double>[0, 0.72, 1],
              ).createShader(rect),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  cover,
                  if (animatedUrl != null)
                    _AnimatedArtworkVideo(
                      key: ValueKey('animated-artwork-$animatedUrl'),
                      url: animatedUrl,
                      isPlaying: widget.isPlaying,
                      onError: () {
                        if (mounted) setState(() => _animatedUrl = null);
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AnimatedArtworkVideo extends StatefulWidget {
  const _AnimatedArtworkVideo({
    super.key,
    required this.url,
    required this.isPlaying,
    required this.onError,
  });

  final String url;
  final bool isPlaying;
  final VoidCallback onError;

  @override
  State<_AnimatedArtworkVideo> createState() => _AnimatedArtworkVideoState();
}

class _AnimatedArtworkVideoState extends State<_AnimatedArtworkVideo> {
  VideoPlayerController? _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    final controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _controller = controller;
    try {
      await controller.initialize();
      await controller.setLooping(true);
      await controller.setVolume(0);
      if (!mounted) return;
      setState(() => _ready = true);
      if (widget.isPlaying) unawaited(controller.play());
    } catch (error) {
      debugPrint('Portada animada no se pudo reproducir: $error');
      widget.onError();
    }
  }

  @override
  void didUpdateWidget(_AnimatedArtworkVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controller = _controller;
    if (controller == null || !_ready) return;
    if (widget.isPlaying && !controller.value.isPlaying) {
      unawaited(controller.play());
    } else if (!widget.isPlaying && controller.value.isPlaying) {
      unawaited(controller.pause());
    }
  }

  @override
  void dispose() {
    unawaited(_controller?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null || !_ready) return const SizedBox.expand();
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: controller.value.size.width,
        height: controller.value.size.height,
        child: VideoPlayer(controller),
      ),
    );
  }
}
