import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../channels/host_channel.dart';
import '../models/media.dart';
import '../providers/providers.dart';

/// Discord Rich Presence fijo de PocoyiTUBE Music (1.0.7 prueba).
///
/// Vía real y gratuita en Android, sin servidor propio ni Supabase:
/// OAuth2 authorization-code + PKCE como cliente público de Discord
/// (scope oficial `sdk.social_layer_presence`, el del Social SDK) y
/// presencia por el gateway de Discord (op 3). No se usa el AAR
/// propietario del Social SDK (su descarga está detrás del portal y
/// sus términos no permiten redistribuirlo en el repo público), ni
/// token de usuario pegado a mano.
///
/// Lo único que Discord exige registrar es la APLICACIÓN: el
/// Application ID de PocoyiTUBE Music en el Developer Portal, con
/// Public Client encendido, el redirect de abajo y el asset de Rich
/// Presence `pocoyitube` (el logo) subido. El ID se pega una vez en
/// Ajustes → Conexiones → Discord (o se fija aquí abajo en código
/// para la oficial); el usuario final no puede cambiar el contenido
/// de la presencia: siempre es el de [buildDiscordActivity].
const String kDiscordApplicationId = '';

/// Redirect OAuth2 loopback: se registra tal cual en el portal
/// (OAuth2 → Redirects). La app escucha solo en 127.0.0.1 mientras
/// dura el login y se apaga al recibir el código.
const String kDiscordRedirectUri = 'http://127.0.0.1:9384/callback';

/// Asset key del logo en Rich Presence → Art Assets del portal.
const String kDiscordLogoAssetKey = 'pocoyitube';

const String _scope = 'identify sdk.social_layer_presence';

/// Actividad FIJA: nombre de la app, rola, artista, portada grande,
/// logo chiquito y tiempo de reproducción (start/end). Pausado: sin
/// temporizador y estado «Pausado». Nada de esto lo edita el usuario.
Map<String, dynamic> buildDiscordActivity({
  required String applicationId,
  required PlayerState player,
  required int nowMs,
  String? largeImage,
}) {
  final title = (player.title ?? '').trim();
  final artist = (player.channel ?? '').trim();
  final playing = player.isPlaying && !player.isBuffering;
  final activity = <String, dynamic>{
    'name': 'PocoyiTUBE Music',
    'type': 2, // Listening
    'application_id': applicationId,
    'details': title.isEmpty ? 'PocoyiTUBE Music' : title,
    'state': playing
        ? (artist.isEmpty ? 'Escuchando' : artist)
        : (artist.isEmpty ? 'Pausado' : 'Pausado · $artist'),
    'assets': <String, dynamic>{
      if (largeImage != null && largeImage.isNotEmpty)
        'large_image': largeImage,
      'large_text': (player.albumTitle?.trim().isNotEmpty ?? false)
          ? player.albumTitle!.trim()
          : title,
      'small_image': kDiscordLogoAssetKey,
      'small_text': 'PocoyiTUBE Music',
    },
  };
  if (playing && player.durationMs > 0) {
    final startMs = nowMs - player.positionMs;
    activity['timestamps'] = <String, dynamic>{
      'start': startMs ~/ 1000,
      'end': (startMs + player.durationMs) ~/ 1000,
    };
  }
  return activity;
}

class DiscordPresenceState {
  const DiscordPresenceState({
    this.applicationId = kDiscordApplicationId,
    this.connected = false,
    this.enabled = true,
    this.username,
    this.avatarUrl,
    this.status = 'Sin conectar',
    this.busy = false,
  });

  final String applicationId;
  final bool connected;
  final bool enabled;
  final String? username;
  final String? avatarUrl;

  /// Estado visible y honesto: Jalando / Sin conectar / motivo real.
  final String status;
  final bool busy;

  bool get configured => applicationId.trim().isNotEmpty;

  DiscordPresenceState copyWith({
    String? applicationId,
    bool? connected,
    bool? enabled,
    String? username,
    String? avatarUrl,
    String? status,
    bool? busy,
  }) => DiscordPresenceState(
    applicationId: applicationId ?? this.applicationId,
    connected: connected ?? this.connected,
    enabled: enabled ?? this.enabled,
    username: username ?? this.username,
    avatarUrl: avatarUrl ?? this.avatarUrl,
    status: status ?? this.status,
    busy: busy ?? this.busy,
  );
}

final discordPresenceProvider =
    NotifierProvider<DiscordPresenceNotifier, DiscordPresenceState>(
      DiscordPresenceNotifier.new,
    );

class DiscordPresenceNotifier extends Notifier<DiscordPresenceState> {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      validateStatus: (_) => true,
    ),
  );

  WebSocket? _socket;
  Timer? _heartbeat;
  Timer? _debounce;
  int? _seq;
  String? _sessionId;
  String? _resumeUrl;
  String? _accessToken;
  String? _refreshToken;
  DateTime? _expiresAt;
  String? _lastSentKey;
  final Map<String, String> _externalAssets = <String, String>{};
  bool _started = false;

  @override
  DiscordPresenceState build() {
    // La presencia sigue al reproductor: cambio de rola, play/pausa
    // y seek (salto de posición) re-publican con debounce corto.
    ref.listen<PlayerState>(playerStateProvider, (previous, next) {
      if (!_started) return;
      final jumped =
          previous != null &&
          previous.videoId == next.videoId &&
          (next.positionMs - previous.positionMs).abs() > 4000;
      if (previous?.videoId != next.videoId ||
          previous?.isPlaying != next.isPlaying ||
          previous?.title != next.title ||
          jumped) {
        _schedulePublish();
      }
    });
    ref.onDispose(() {
      _debounce?.cancel();
      _heartbeat?.cancel();
      unawaited(_socket?.close());
    });
    unawaited(_restore());
    return const DiscordPresenceState();
  }

  HostChannel get _host => ref.read(hostChannelProvider);

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final appId = prefs.getString('discord_application_id') ??
        kDiscordApplicationId;
    final enabled = prefs.getBool('discord_presence_enabled') ?? true;
    final raw = await _host.discordLoadToken();
    if (raw != null && raw.isNotEmpty) {
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        _accessToken = json['access'] as String?;
        _refreshToken = json['refresh'] as String?;
        final exp = json['expiresAt'] as int?;
        _expiresAt = exp == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(exp);
      } catch (_) {
        _accessToken = null;
      }
    }
    _started = true;
    state = state.copyWith(
      applicationId: appId,
      enabled: enabled,
      connected: _accessToken != null,
      status: appId.trim().isEmpty
          ? 'Falta el Application ID de Discord'
          : _accessToken != null
          ? 'Conectado'
          : 'Sin conectar',
    );
    if (_accessToken != null && enabled) {
      await _fetchMe();
      _schedulePublish();
    }
  }

  Future<void> setApplicationId(String value) async {
    final id = value.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('discord_application_id', id);
    state = state.copyWith(
      applicationId: id,
      status: id.isEmpty
          ? 'Falta el Application ID de Discord'
          : state.connected
          ? state.status
          : 'Sin conectar',
    );
  }

  Future<void> setEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('discord_presence_enabled', value);
    state = state.copyWith(enabled: value);
    if (!value) {
      await _publish(clear: true);
    } else {
      _schedulePublish();
    }
  }

  /// Login: abre Discord (app o navegador) con PKCE y recibe el
  /// código en loopback. La contraseña nunca pasa por la app.
  Future<String?> connect() async {
    final appId = state.applicationId.trim();
    if (appId.isEmpty) return 'Primero pega el Application ID de Discord.';
    if (state.busy) return null;
    state = state.copyWith(busy: true, status: 'Esperando a Discord…');
    HttpServer? server;
    try {
      final verifier = _randomUrlSafe(64);
      final challenge = base64Url
          .encode(sha256.convert(ascii.encode(verifier)).bytes)
          .replaceAll('=', '');
      final authState = _randomUrlSafe(24);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 9384);
      final codeFuture = _waitForCode(server, authState);
      final authorize = Uri.https('discord.com', '/oauth2/authorize', {
        'client_id': appId,
        'response_type': 'code',
        'redirect_uri': kDiscordRedirectUri,
        'scope': _scope,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'state': authState,
      });
      final opened = await _host.openExternalUrl(authorize.toString());
      if (!opened) return 'No se pudo abrir Discord para iniciar sesión.';
      final code = await codeFuture.timeout(const Duration(minutes: 3));
      if (code == null) return 'Discord no devolvió el código de acceso.';
      final ok = await _exchangeCode(code, verifier);
      if (!ok) return state.status;
      await _fetchMe();
      _schedulePublish();
      return null;
    } on TimeoutException {
      return 'Se acabó el tiempo de espera del login de Discord.';
    } catch (e) {
      return 'Login de Discord falló: $e';
    } finally {
      await server?.close(force: true);
      state = state.copyWith(busy: false);
    }
  }

  Future<String?> _waitForCode(HttpServer server, String authState) async {
    await for (final request in server) {
      final params = request.uri.queryParameters;
      final ok = params['state'] == authState && params['code'] != null;
      request.response
        ..statusCode = 200
        ..headers.contentType = ContentType.html
        ..write(
          '<html><body style="font-family:sans-serif;background:#111;'
          'color:#fff;text-align:center;padding-top:20%">'
          '<h2>${ok ? 'Discord conectado a PocoyiTUBE Music' : 'No se pudo conectar'}</h2>'
          '<p>Ya puedes volver a la app.</p></body></html>',
        );
      await request.response.close();
      return ok ? params['code'] : null;
    }
    return null;
  }

  Future<bool> _exchangeCode(String code, String verifier) async {
    final response = await _dio.post<dynamic>(
      'https://discord.com/api/oauth2/token',
      data: {
        'client_id': state.applicationId.trim(),
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': kDiscordRedirectUri,
        'code_verifier': verifier,
      },
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
      ),
    );
    return _saveTokenResponse(response);
  }

  Future<bool> _refresh() async {
    if (_refreshToken == null) return false;
    final response = await _dio.post<dynamic>(
      'https://discord.com/api/oauth2/token',
      data: {
        'client_id': state.applicationId.trim(),
        'grant_type': 'refresh_token',
        'refresh_token': _refreshToken,
      },
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    return _saveTokenResponse(response);
  }

  Future<bool> _saveTokenResponse(Response<dynamic> response) async {
    final data = response.data;
    if (response.statusCode != 200 || data is! Map) {
      final detail = data is Map
          ? (data['error_description'] ?? data['error'] ?? '')
          : '';
      state = state.copyWith(
        status: 'Discord rechazó el login (${response.statusCode}) $detail',
      );
      return false;
    }
    _accessToken = data['access_token'] as String?;
    _refreshToken = data['refresh_token'] as String? ?? _refreshToken;
    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 604800;
    _expiresAt = DateTime.now().add(Duration(seconds: expiresIn));
    await _host.discordSaveToken(
      jsonEncode({
        'access': _accessToken,
        'refresh': _refreshToken,
        'expiresAt': _expiresAt!.millisecondsSinceEpoch,
      }),
    );
    state = state.copyWith(connected: true, status: 'Conectado');
    return _accessToken != null;
  }

  Future<void> _fetchMe() async {
    if (!await _ensureToken()) return;
    final response = await _dio.get<dynamic>(
      'https://discord.com/api/users/@me',
      options: Options(headers: {'Authorization': 'Bearer $_accessToken'}),
    );
    final data = response.data;
    if (response.statusCode == 200 && data is Map) {
      final id = data['id']?.toString();
      final avatar = data['avatar']?.toString();
      state = state.copyWith(
        username: (data['global_name'] ?? data['username'])?.toString(),
        avatarUrl: (id != null && avatar != null)
            ? 'https://cdn.discordapp.com/avatars/$id/$avatar.png?size=128'
            : null,
      );
    }
  }

  Future<bool> _ensureToken() async {
    if (_accessToken == null) return false;
    if (_expiresAt != null &&
        DateTime.now().isAfter(
          _expiresAt!.subtract(const Duration(minutes: 5)),
        )) {
      return _refresh();
    }
    return true;
  }

  Future<void> disconnect() async {
    await _publish(clear: true);
    await _socket?.close();
    _socket = null;
    _accessToken = null;
    _refreshToken = null;
    _sessionId = null;
    await _host.discordClearToken();
    state = state.copyWith(
      connected: false,
      username: null,
      avatarUrl: null,
      status: 'Sin conectar',
    );
  }

  void _schedulePublish() {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 600),
      () => unawaited(_publish()),
    );
  }

  Future<void> _publish({bool clear = false}) async {
    if (!state.configured || _accessToken == null) return;
    if (!clear && !state.enabled) return;
    if (!await _ensureToken()) return;
    final player = ref.read(playerStateProvider);
    Map<String, dynamic>? activity;
    if (!clear && player.hasTrack) {
      final cover = await _externalAsset(player.thumbnailUrl);
      activity = buildDiscordActivity(
        applicationId: state.applicationId.trim(),
        player: player,
        nowMs: DateTime.now().millisecondsSinceEpoch,
        largeImage: cover,
      );
    }
    final key = jsonEncode(activity);
    // Sin cambios reales (el ticker emite cada 250 ms) no se manda:
    // el tiempo ya corre solo con los timestamps.
    if (key == _lastSentKey && _socket != null) return;
    _lastSentKey = key;
    try {
      await _ensureGateway(activity);
      _send({
        'op': 3,
        'd': {
          'since': null,
          'activities': activity == null ? [] : [activity],
          'status': 'online',
          'afk': false,
        },
      });
      state = state.copyWith(
        status: activity == null ? 'Conectado' : 'Jalando',
      );
    } catch (e) {
      state = state.copyWith(status: 'Discord no responde: $e');
    }
  }

  /// Portada de la rola como asset externo de Discord (mp:external/…).
  Future<String?> _externalAsset(String? url) async {
    if (url == null || !url.startsWith('http')) return null;
    final cached = _externalAssets[url];
    if (cached != null) return cached;
    try {
      final response = await _dio.post<dynamic>(
        'https://discord.com/api/v9/applications/'
        '${state.applicationId.trim()}/external-assets',
        data: {
          'urls': [url],
        },
        options: Options(
          headers: {'Authorization': 'Bearer $_accessToken'},
          contentType: Headers.jsonContentType,
        ),
      );
      final data = response.data;
      if (response.statusCode == 200 && data is List && data.isNotEmpty) {
        final path = (data.first as Map)['external_asset_path']?.toString();
        if (path != null && path.isNotEmpty) {
          final asset = 'mp:$path';
          _externalAssets[url] = asset;
          return asset;
        }
      }
    } catch (_) {
      // Sin portada externa la presencia sale igual, con el logo.
    }
    return null;
  }

  Future<void> _ensureGateway(Map<String, dynamic>? activity) async {
    if (_socket != null) return;
    final url = _resumeUrl ?? 'wss://gateway.discord.gg/?v=10&encoding=json';
    final socket = await WebSocket.connect(url);
    _socket = socket;
    socket.listen(
      (raw) => _onGatewayMessage(raw, activity),
      onDone: () {
        if (identical(_socket, socket)) _socket = null;
        _heartbeat?.cancel();
      },
      onError: (_) {
        if (identical(_socket, socket)) _socket = null;
        _heartbeat?.cancel();
      },
    );
  }

  void _onGatewayMessage(dynamic raw, Map<String, dynamic>? activity) {
    try {
      final json = jsonDecode(raw as String) as Map<String, dynamic>;
      final op = json['op'] as int?;
      if (json['s'] is int) _seq = json['s'] as int;
      switch (op) {
        case 10: // Hello: heartbeat + identify/resume
          final interval =
              ((json['d'] as Map)['heartbeat_interval'] as num).toInt();
          _heartbeat?.cancel();
          _heartbeat = Timer.periodic(
            Duration(milliseconds: interval),
            (_) => _send({'op': 1, 'd': _seq}),
          );
          if (_sessionId != null && _seq != null) {
            _send({
              'op': 6,
              'd': {
                'token': _accessToken,
                'session_id': _sessionId,
                'seq': _seq,
              },
            });
          } else {
            _send({
              'op': 2,
              'd': {
                'token': _accessToken,
                'properties': {
                  'os': 'Android',
                  'browser': 'PocoyiTUBE Music',
                  'device': 'Android',
                },
                'presence': {
                  'since': null,
                  'activities': activity == null ? [] : [activity],
                  'status': 'online',
                  'afk': false,
                },
                'intents': 0,
              },
            });
          }
        case 0:
          if (json['t'] == 'READY') {
            final d = json['d'] as Map;
            _sessionId = d['session_id']?.toString();
            _resumeUrl = d['resume_gateway_url']?.toString();
            state = state.copyWith(status: 'Jalando');
          }
        case 7: // Reconnect
          unawaited(_socket?.close());
          _socket = null;
          _schedulePublish();
        case 9: // Invalid session: identify de nuevo
          _sessionId = null;
          _seq = null;
          unawaited(_socket?.close());
          _socket = null;
          _lastSentKey = null;
          _schedulePublish();
      }
    } catch (_) {
      // Frame no-JSON o parcial: se ignora, el heartbeat sigue.
    }
  }

  void _send(Map<String, dynamic> payload) {
    _socket?.add(jsonEncode(payload));
  }

  String _randomUrlSafe(int length) {
    final random = Random.secure();
    final bytes = List<int>.generate(length, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}
