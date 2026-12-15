import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Addons lossless compatibles con el protocolo abierto de BitChord
/// (manifest.json + search + stream, todo GET/JSON). PocoyiTUBE trae
/// su fuente lossless integrada, sin servidor propio ni API en la
/// nube: resuelve directo desde un índice público que entrega FLAC
/// real verificado por bytes. El usuario puede apagarla o quitarla,
/// y agregar más addons por URL en Ajustes → Conexiones.
///
/// Compatibilidad real: los addons cuyo manifest declara
/// `"bitchordAuth": true` solo aceptan la app oficial de BitChord
/// (prueba de hardware atada a su llave de firma); desde PocoyiTUBE
/// responden 401 y aquí se reporta ese motivo tal cual, sin fingir
/// que funcionan. Los addons sin esa exigencia sí son compatibles.
/// Fuente lossless integrada de PocoyiTUBE: sin pegar link, sin
/// nube propia y sin Supabase. El índice público de fondo puede
/// caerse o no tener una rola; en ese caso suena YouTube normal.
const builtInLosslessAddon = LosslessAddon(
  baseUrl:
      'https://stream.pencarimovie.com/66ff097863dedb7ccd8401d5ffe616f3/music',
  id: 'pocoyitube-lossless',
  name: 'PocoyiTUBE Lossless',
  version: '1',
);

class LosslessAddon {
  const LosslessAddon({
    required this.baseUrl,
    required this.id,
    required this.name,
    this.version,
    this.allowDownloads = true,
    this.bitchordAuth = false,
    this.qualityOptions = const <AddonQualityOption>[],
    this.selectedQuality,
    this.enabled = true,
    this.lastHealth,
    this.lastError,
  });

  factory LosslessAddon.fromJson(Map<String, dynamic> json) => LosslessAddon(
    baseUrl: json['baseUrl'] as String? ?? '',
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    version: json['version'] as String?,
    allowDownloads: json['allowDownloads'] as bool? ?? true,
    bitchordAuth: json['bitchordAuth'] as bool? ?? false,
    qualityOptions: (json['qualityOptions'] as List<dynamic>? ?? <dynamic>[])
        .map(
          (e) => AddonQualityOption.fromJson(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .toList(),
    selectedQuality: json['selectedQuality'] as String?,
    enabled: json['enabled'] as bool? ?? true,
    lastHealth: json['lastHealth'] as String?,
    lastError: json['lastError'] as String?,
  );

  /// Raíz del addon sin barra final (la carpeta del manifest.json).
  final String baseUrl;
  final String id;
  final String name;
  final String? version;
  final bool allowDownloads;

  /// El manifest exige la app oficial de BitChord: aquí no va a
  /// resolver y se le dice al usuario el motivo real.
  final bool bitchordAuth;
  final List<AddonQualityOption> qualityOptions;
  final String? selectedQuality;
  final bool enabled;

  /// Último estado probado: 'ok' o null si nunca se probó.
  final String? lastHealth;
  final String? lastError;

  /// Calidad que se manda en search/stream: la elegida, o la primera
  /// opción del manifest (la mejor, según el protocolo), o LOSSLESS.
  String get quality {
    final selected = selectedQuality;
    if (selected != null &&
        qualityOptions.any((option) => option.value == selected)) {
      return selected;
    }
    if (qualityOptions.isNotEmpty) return qualityOptions.first.value;
    return 'LOSSLESS';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'baseUrl': baseUrl,
    'id': id,
    'name': name,
    'version': version,
    'allowDownloads': allowDownloads,
    'bitchordAuth': bitchordAuth,
    'qualityOptions': qualityOptions.map((o) => o.toJson()).toList(),
    'selectedQuality': selectedQuality,
    'enabled': enabled,
    'lastHealth': lastHealth,
    'lastError': lastError,
  };

  LosslessAddon copyWith({
    String? selectedQuality,
    bool? enabled,
    String? lastHealth,
    String? lastError,
    bool clearError = false,
  }) => LosslessAddon(
    baseUrl: baseUrl,
    id: id,
    name: name,
    version: version,
    allowDownloads: allowDownloads,
    bitchordAuth: bitchordAuth,
    qualityOptions: qualityOptions,
    selectedQuality: selectedQuality ?? this.selectedQuality,
    enabled: enabled ?? this.enabled,
    lastHealth: lastHealth ?? this.lastHealth,
    lastError: clearError ? null : (lastError ?? this.lastError),
  );
}

class AddonQualityOption {
  const AddonQualityOption({required this.value, required this.label});

  factory AddonQualityOption.fromJson(Map<String, dynamic> json) =>
      AddonQualityOption(
        value: json['value']?.toString() ?? '',
        label: json['label']?.toString() ?? json['value']?.toString() ?? '',
      );

  final String value;
  final String label;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'value': value,
    'label': label,
  };
}

/// Una fila de `search` del addon.
class AddonTrack {
  const AddonTrack({
    required this.id,
    required this.title,
    this.artist = '',
    this.album,
    this.durationSeconds,
    this.artworkUrl,
    this.streamUrl,
  });

  final String id;
  final String title;
  final String artist;
  final String? album;
  final double? durationSeconds;
  final String? artworkUrl;
  final String? streamUrl;
}

/// Stream resuelto por un addon, ya verificado contra los bytes
/// reales cuando el contenedor lo permite (FLAC/WAV/ALAC).
class AddonStream {
  const AddonStream({
    required this.url,
    required this.codec,
    this.sampleRateHz,
    this.bitDepth,
    this.bitrateKbps,
    this.verifiedLossless = false,
  });

  final String url;

  /// Codec real (flac/alac/wav), en minúsculas.
  final String codec;
  final int? sampleRateHz;
  final int? bitDepth;
  final int? bitrateKbps;

  /// Solo true si los primeros bytes del stream confirman el codec
  /// lossless. La insignia lossless depende de esto, nunca de la
  /// etiqueta que mande el addon.
  final bool verifiedLossless;

  String get badgeLabel {
    final parts = <String>[codec.toUpperCase()];
    if ((bitDepth ?? 0) > 0) parts.add('$bitDepth-bit');
    if ((sampleRateHz ?? 0) > 0) {
      final khz = sampleRateHz! / 1000;
      parts.add(
        khz == khz.truncateToDouble()
            ? '${khz.toInt()} kHz'
            : '${khz.toStringAsFixed(1)} kHz',
      );
    }
    return parts.join('  ·  ');
  }
}

class AddonException implements Exception {
  const AddonException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Transporte HTTP inyectable para probar con un addon mock local.
typedef AddonHttpGet =
    Future<({int statusCode, List<int> bytes})> Function(
      Uri url,
      Map<String, String> headers,
    );

Future<({int statusCode, List<int> bytes})> _ioGet(
  Uri url,
  Map<String, String> headers,
) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final request = await client.getUrl(url);
    headers.forEach(request.headers.set);
    final response = await request.close().timeout(
      const Duration(seconds: 10),
    );
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
      if (builder.length > 2 * 1024 * 1024) break;
    }
    return (statusCode: response.statusCode, bytes: builder.takeBytes());
  } finally {
    client.close(force: true);
  }
}

/// Cliente del protocolo de addons (manifest/search/stream).
class LosslessAddonClient {
  LosslessAddonClient({AddonHttpGet? get}) : _get = get ?? _ioGet;

  final AddonHttpGet _get;

  static const _headers = <String, String>{
    'Accept': 'application/json',
    'User-Agent': 'PocoyiTUBE Music (addon client)',
  };

  /// Normaliza lo que pegue el usuario: raíz o URL del manifest.
  /// Solo https (http solo para pruebas locales 127.0.0.1/localhost).
  static String normalizeBaseUrl(String raw) {
    var value = raw.trim();
    if (value.isEmpty) throw const AddonException('Pega la URL del addon.');
    if (!value.contains('://')) value = 'https://$value';
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) {
      throw const AddonException('Esa URL no se entiende.');
    }
    final local =
        uri.host == '127.0.0.1' || uri.host == 'localhost' || uri.host == '::1';
    if (uri.scheme != 'https' && !(local && uri.scheme == 'http')) {
      throw const AddonException('El addon tiene que ser https.');
    }
    var path = uri.path;
    if (path.endsWith('/manifest.json')) {
      path = path.substring(0, path.length - '/manifest.json'.length);
    }
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return uri.replace(path: path, query: null, fragment: null).toString();
  }

  Future<LosslessAddon> fetchManifest(String rawUrl) async {
    final base = normalizeBaseUrl(rawUrl);
    final json = await _getJson(Uri.parse('$base/manifest.json'));
    final id = (json['id'] as String? ?? '').trim();
    if (id.isEmpty) {
      throw const AddonException(
        'El manifest no trae id: no es un addon válido.',
      );
    }
    final resources = (json['resources'] as List<dynamic>? ?? <dynamic>[])
        .map((e) => e.toString())
        .toList();
    if (resources.isNotEmpty && !resources.contains('search')) {
      throw const AddonException('Ese addon no ofrece búsqueda de música.');
    }
    return LosslessAddon(
      baseUrl: base,
      id: id,
      name: (json['name'] as String? ?? '').trim().isEmpty
          ? uriHost(base)
          : (json['name'] as String).trim(),
      version: json['version']?.toString(),
      allowDownloads: _truthy(json['allowDownloads'], fallback: true),
      bitchordAuth: _truthy(json['bitchordAuth'], fallback: false),
      qualityOptions: _qualityOptions(json),
      lastHealth: 'ok',
    );
  }

  static String uriHost(String base) => Uri.parse(base).host;

  static bool _truthy(Object? value, {required bool fallback}) {
    if (value == null) return fallback;
    if (value is bool) return value;
    if (value is num) return value != 0;
    final text = value.toString().toLowerCase();
    if (text == 'true' || text == '1') return true;
    if (text == 'false' || text == '0') return false;
    return fallback;
  }

  static List<AddonQualityOption> _qualityOptions(
    Map<String, dynamic> manifest,
  ) {
    final settings = manifest['settings'] as List<dynamic>? ?? <dynamic>[];
    for (final raw in settings) {
      if (raw is! Map) continue;
      final setting = Map<String, dynamic>.from(raw);
      if (setting['key'] != 'quality') continue;
      final options = setting['options'] as List<dynamic>? ?? <dynamic>[];
      return options
          .whereType<Map<dynamic, dynamic>>()
          .map(
            (e) => AddonQualityOption.fromJson(Map<String, dynamic>.from(e)),
          )
          .where((option) => option.value.isNotEmpty)
          .toList();
    }
    return const <AddonQualityOption>[];
  }

  /// Prueba de estado: manifest alcanzable. Devuelve el addon con el
  /// manifest fresco o lanza [AddonException] con el motivo real.
  Future<LosslessAddon> checkHealth(LosslessAddon addon) async {
    final fresh = await fetchManifest(addon.baseUrl);
    return LosslessAddon(
      baseUrl: fresh.baseUrl,
      id: fresh.id,
      name: fresh.name,
      version: fresh.version,
      allowDownloads: fresh.allowDownloads,
      bitchordAuth: fresh.bitchordAuth,
      qualityOptions: fresh.qualityOptions,
      selectedQuality: addon.selectedQuality,
      enabled: addon.enabled,
      lastHealth: 'ok',
    );
  }

  Future<List<AddonTrack>> search(LosslessAddon addon, String query) async {
    final url = Uri.parse('${addon.baseUrl}/search').replace(
      queryParameters: <String, String>{'q': query, 'quality': addon.quality},
    );
    final json = await _getJson(url);
    final tracks = json['tracks'] as List<dynamic>? ?? <dynamic>[];
    return tracks
        .whereType<Map<dynamic, dynamic>>()
        .map((raw) {
          final row = Map<String, dynamic>.from(raw);
          return AddonTrack(
            id: row['id']?.toString() ?? '',
            title: row['title']?.toString() ?? '',
            artist: row['artist']?.toString() ?? '',
            album: row['album']?.toString(),
            durationSeconds: (row['duration'] as num?)?.toDouble(),
            artworkUrl:
                (row['artworkURL'] ?? row['albumArtworkURL'])?.toString(),
            streamUrl: row['streamURL']?.toString(),
          );
        })
        .where((track) => track.id.isNotEmpty && track.title.isNotEmpty)
        .toList();
  }

  /// Resuelve el stream de una fila. Null si el addon no la tiene
  /// (404 limpio); [AddonException] con motivo real si truena.
  Future<AddonStream?> stream(LosslessAddon addon, AddonTrack track) async {
    final url = Uri.parse(
      '${addon.baseUrl}/stream/${Uri.encodeComponent(track.id)}',
    ).replace(queryParameters: <String, String>{'quality': addon.quality});
    Map<String, dynamic> json;
    try {
      json = await _getJson(url);
    } on AddonException catch (error) {
      if (error.statusCode == 404) {
        final direct = track.streamUrl;
        if (direct == null || direct.isEmpty) return null;
        json = <String, dynamic>{'url': direct};
      } else {
        rethrow;
      }
    }
    if (json['encrypted'] == true) return null;
    final mediaUrl = (json['url'] as String? ?? '').trim();
    final uri = Uri.tryParse(mediaUrl);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      return null;
    }
    final codec = (json['codec'] ?? json['format'] ?? '')
        .toString()
        .toLowerCase()
        .trim();
    var sampleRate = _sampleRate(json['sampleRate']);
    var bitDepth = (json['bitDepth'] as num?)?.toInt();
    final bitrate = _bitrateKbps(json['bitrate']);
    // Verificación real: los primeros bytes mandan. Una etiqueta
    // lossless sobre un stream con pérdida NO crea insignia.
    final verified = await _verifyLossless(uri, codec);
    if (verified != null) {
      sampleRate ??= verified.sampleRateHz;
      bitDepth ??= verified.bitDepth;
    }
    return AddonStream(
      url: mediaUrl,
      codec: verified?.codec ?? codec,
      sampleRateHz: sampleRate,
      bitDepth: bitDepth,
      bitrateKbps: bitrate,
      verifiedLossless: verified != null,
    );
  }

  static int? _sampleRate(Object? value) {
    final number = (value as num?)?.toDouble();
    if (number == null || number <= 0) return null;
    // El protocolo acepta Hz o kHz (< 1000 se normaliza).
    return number < 1000 ? (number * 1000).round() : number.round();
  }

  static int? _bitrateKbps(Object? value) {
    final number = (value as num?)?.toDouble();
    if (number == null || number <= 0) return null;
    return number > 10000 ? (number / 1000).round() : number.round();
  }

  Future<({String codec, int? sampleRateHz, int? bitDepth})?> _verifyLossless(
    Uri url,
    String declaredCodec,
  ) async {
    if (!const <String>{'flac', 'alac', 'wav', 'wave', ''}.contains(
      declaredCodec,
    )) {
      return null;
    }
    try {
      final response = await _get(url, const <String, String>{
        'Range': 'bytes=0-8191',
        'User-Agent': 'PocoyiTUBE Music (addon client)',
      });
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      return verifyLosslessHeader(response.bytes);
    } catch (_) {
      return null;
    }
  }

  /// Lee la cabecera real: FLAC (STREAMINFO), WAV (RIFF/fmt) o ALAC
  /// (caja alac en MP4). Null si los bytes no confirman lossless.
  static ({String codec, int? sampleRateHz, int? bitDepth})?
  verifyLosslessHeader(List<int> bytes) {
    if (bytes.length >= 42 &&
        bytes[0] == 0x66 && // f
        bytes[1] == 0x4C && // L
        bytes[2] == 0x61 && // a
        bytes[3] == 0x43) {
      // C — STREAMINFO empieza en el byte 8 (tras fLaC + cabecera de
      // bloque de 4 bytes): sampleRate 20 bits en offset 18,
      // bitDepth-1 5 bits tras canales.
      final sampleRate =
          (bytes[18] << 12) | (bytes[19] << 4) | (bytes[20] >> 4);
      final bitDepth = (((bytes[20] & 0x01) << 4) | (bytes[21] >> 4)) + 1;
      return (
        codec: 'flac',
        sampleRateHz: sampleRate > 0 ? sampleRate : null,
        bitDepth: bitDepth > 1 ? bitDepth : null,
      );
    }
    if (bytes.length >= 44 &&
        String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
        String.fromCharCodes(bytes.skip(8).take(4)) == 'WAVE') {
      final data = ByteData.sublistView(Uint8List.fromList(bytes));
      final audioFormat = data.getUint16(20, Endian.little);
      // 1 = PCM, 3 = float: sin pérdida. Otros formatos RIFF no.
      if (audioFormat != 1 && audioFormat != 3) return null;
      return (
        codec: 'wav',
        sampleRateHz: data.getUint32(24, Endian.little),
        bitDepth: data.getUint16(34, Endian.little),
      );
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.skip(4).take(4)) == 'ftyp' &&
        _containsAscii(bytes, 'alac')) {
      return (codec: 'alac', sampleRateHz: null, bitDepth: null);
    }
    return null;
  }

  static bool _containsAscii(List<int> bytes, String needle) {
    final codes = needle.codeUnits;
    for (var i = 0; i + codes.length <= bytes.length; i++) {
      var match = true;
      for (var j = 0; j < codes.length; j++) {
        if (bytes[i + j] != codes[j]) {
          match = false;
          break;
        }
      }
      if (match) return true;
    }
    return false;
  }

  /// Busca la misma grabación en el addon y resuelve su stream
  /// lossless verificado. Null si no está o no es lossless real:
  /// el llamador sigue con YouTube Music normal.
  Future<AddonStream?> resolveLossless(
    LosslessAddon addon, {
    required String title,
    required String artist,
    int? durationSeconds,
  }) async {
    final query = artist.isEmpty ? title : '$title $artist';
    final results = await search(addon, query);
    final match = bestMatch(
      results,
      title: title,
      artist: artist,
      durationSeconds: durationSeconds,
    );
    if (match == null) return null;
    final resolved = await stream(addon, match);
    if (resolved == null || !resolved.verifiedLossless) return null;
    return resolved;
  }

  /// Emparejado estricto: título y artista normalizados deben
  /// coincidir y la duración, si se conoce, dentro de ±10 s. Nunca
  /// se elige la primera fila por ser la primera.
  static AddonTrack? bestMatch(
    List<AddonTrack> results, {
    required String title,
    required String artist,
    int? durationSeconds,
  }) {
    final wantTitle = normalizeForMatch(title);
    final wantArtist = normalizeForMatch(artist);
    AddonTrack? best;
    var bestScore = -1;
    for (final track in results) {
      final gotTitle = normalizeForMatch(track.title);
      final gotArtist = normalizeForMatch(track.artist);
      if (gotTitle != wantTitle) continue;
      final artistOk =
          wantArtist.isEmpty ||
          gotArtist == wantArtist ||
          gotArtist.contains(wantArtist) ||
          wantArtist.contains(gotArtist);
      if (!artistOk || gotArtist.isEmpty && wantArtist.isNotEmpty) continue;
      var score = 2;
      final duration = track.durationSeconds;
      if (durationSeconds != null && durationSeconds > 0 && duration != null) {
        final diff = (duration - durationSeconds).abs();
        if (diff > 10) continue;
        score += diff <= 3 ? 2 : 1;
      }
      if (score > bestScore) {
        bestScore = score;
        best = track;
      }
    }
    return best;
  }

  static String normalizeForMatch(String value) {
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
    // Fuera coletillas que YouTube agrega y el catálogo no trae.
    text = text.replaceAll(
      RegExp(r'\((official|video|audio|lyric|visualizer)[^)]*\)'),
      ' ',
    );
    text = text.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
    text = text.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    return text.replaceAll(RegExp(r'\s+'), ' ');
  }

  Future<Map<String, dynamic>> _getJson(Uri url) async {
    final ({int statusCode, List<int> bytes}) response;
    try {
      response = await _get(url, _headers);
    } on TimeoutException {
      throw const AddonException('El addon tardó demasiado en responder.');
    } on SocketException catch (error) {
      throw AddonException('Sin conexión con el addon: ${error.message}');
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw AddonException(
        'Ese addon solo acepta la app oficial de BitChord '
        '(HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AddonException(
        'El addon respondió HTTP ${response.statusCode}.',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bytes));
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // Cae al error de abajo con motivo real.
    }
    throw const AddonException('El addon no respondió JSON válido.');
  }
}
