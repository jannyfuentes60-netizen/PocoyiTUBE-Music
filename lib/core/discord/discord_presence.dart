import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../channels/host_channel.dart';
import '../models/media.dart';
import '../providers/providers.dart';

/// Discord Rich Presence fijo de PocoyiTUBE Music (1.0.7 prueba).
///
/// Login dentro de la app, como el de YouTube: Conectar abre un
/// WebView propio con la página oficial de Discord para poner
/// correo/usuario y contraseña sin salir de PocoyiTUBE Music.
/// Nada de Chrome externo ni de redirect OAuth2 que registrar en
/// el portal. La contraseña nunca pasa por la app: el host captura
/// la sesión que Discord deja en el WebView, la cifra con Keystore
/// y la presencia sale por el gateway de Discord (op 3) con el
/// Application ID fijo de abajo, que es el que pone el nombre
/// «PocoyiTUBE Music» y el logo. El usuario final no puede cambiar
/// el contenido de la presencia: siempre es el de
/// [buildDiscordActivity].
const String kDiscordApplicationId = '1582563521475121296';

/// Asset key del logo en Rich Presence → Art Assets del portal.
/// OJO: verificado el 2026-12-15 contra la API pública, la app
/// registrada todavía NO tiene ningún asset subido
/// (`/oauth2/applications/<id>/assets` → `[]`) ni icono. Mandar
/// `small_image: pocoyitube` así es mandar una clave que no existe:
/// el logo chiquito se resuelve como asset externo desde el repo
/// público y, si eso también falla, se omite en vez de mandar una
/// clave inválida.
const String kDiscordLogoAssetKey = 'pocoyitube';

/// Logo de la app en el repo público, para resolverlo como asset
/// externo de Discord mientras no exista el asset del portal.
const String kDiscordLogoUrl =
    'https://raw.githubusercontent.com/jannyfuentes60-netizen/'
    'PocoyiTUBE-Music/flutter-2.0/android/app/src/main/res/'
    'mipmap-xxxhdpi/ic_launcher.png';

String _cap128(String value) =>
    value.length <= 128 ? value : value.substring(0, 128);

/// Actividad FIJA: nombre de la app, canción, artista, portada grande,
/// logo chiquito y tiempo de reproducción (start/end). Pausado: sin
/// temporizador y estado «Pausado». Nada de esto lo edita el usuario.
Map<String, dynamic> buildDiscordActivity({
  required String applicationId,
  required PlayerState player,
  required int nowMs,
  String? largeImage,
  String? smallImage = kDiscordLogoAssetKey,
}) {
  final title = (player.title ?? '').trim();
  final artist = (player.channel ?? '').trim();
  final playing = player.isPlaying && !player.isBuffering;
  final activity = <String, dynamic>{
    'name': 'PocoyiTUBE Music',
    'type': 2, // Listening
    'application_id': applicationId,
    'details': _cap128(title.isEmpty ? 'PocoyiTUBE Music' : title),
    'state': _cap128(
      playing
          ? (artist.isEmpty ? 'Escuchando' : artist)
          : (artist.isEmpty ? 'Pausado' : 'Pausado · $artist'),
    ),
    'assets': <String, dynamic>{
      if (largeImage != null && largeImage.isNotEmpty)
        'large_image': largeImage,
      'large_text': _cap128(
        (player.albumTitle?.trim().isNotEmpty ?? false)
            ? player.albumTitle!.trim()
            : title,
      ),
      if (smallImage != null && smallImage.isNotEmpty)
        'small_image': smallImage,
      'small_text': 'PocoyiTUBE Music',
    },
  };
  if (playing && player.durationMs > 0) {
    // Discord espera los timestamps de la actividad en
    // MILISEGUNDOS unix. En segundos (como iban) el inicio quedaba
    // en 1970 y el fin ya vencido: la canción «ya había terminado».
    final startMs = nowMs - player.positionMs;
    activity['timestamps'] = <String, dynamic>{
      'start': startMs,
      'end': startMs + player.durationMs,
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

  /// Estado visible y honesto: Funcionando / Sin conectar / motivo real.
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
  Timer? _reconnectTimer;
  int? _seq;
  String? _sessionId;
  String? _resumeUrl;
  String? _accessToken;
  String _kind = 'user';
  String? _refreshToken;
  DateTime? _expiresAt;
  String? _lastSentKey;
  final Map<String, String> _externalAssets = <String, String>{};
  bool _started = false;

  /// Solo tras READY/RESUMED se puede mandar op 3. Antes, Discord
  /// cierra el socket con 4003 (Not authenticated): eso era lo que
  /// pasaba, porque _publish mandaba el op 3 apenas abría el
  /// socket, antes de Hello/Identify, y cada intento moría igual
  /// sin que el estado lo dijera (decía «Funcionando» sin publicar).
  bool _gatewayReady = false;
  bool _connecting = false;
  bool _disposed = false;
  Map<String, dynamic>? _pendingActivity;
  bool _hasPending = false;
  int _reconnectAttempt = 0;
  DateTime? _lastPresenceSentAt;
  bool? _logoAssetExists;

  @override
  DiscordPresenceState build() {
    // La presencia sigue al reproductor: cambio de canción, play/pausa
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
      _disposed = true;
      _debounce?.cancel();
      _heartbeat?.cancel();
      _reconnectTimer?.cancel();
      unawaited(_socket?.close());
    });
    unawaited(_restore());
    return const DiscordPresenceState();
  }

  HostChannel get _host => ref.read(hostChannelProvider);

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    const appId = kDiscordApplicationId;
    final enabled = prefs.getBool('discord_presence_enabled') ?? true;
    final raw = await _host.discordLoadToken();
    if (raw != null && raw.isNotEmpty) {
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        _accessToken = json['access'] as String?;
        _kind = (json['kind'] as String?) ?? 'oauth';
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

  /// Termina el login tras el navegador interno: el host ya
  /// capturó y cifró la sesión del WebView; aquí se carga, se
  /// trae el perfil y se publica la presencia.
  Future<String?> finishConnect() async {
    if (state.busy) return null;
    state = state.copyWith(busy: true, status: 'Conectando con Discord…');
    try {
      final raw = await _host.discordLoadToken();
      if (raw == null || raw.isEmpty) {
        return 'Discord no dejó sesión. Inicia sesión y toca Listo.';
      }
      final json = jsonDecode(raw) as Map<String, dynamic>;
      _accessToken = json['access'] as String?;
      _kind = (json['kind'] as String?) ?? 'user';
      _refreshToken = json['refresh'] as String?;
      final exp = json['expiresAt'] as int?;
      _expiresAt = exp == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(exp);
      if (_accessToken == null) {
        return 'Discord no dejó sesión. Inicia sesión y toca Listo.';
      }
      _lastSentKey = null;
      state = state.copyWith(connected: true, status: 'Conectado');
      await _fetchMe();
      _schedulePublish();
      return null;
    } catch (e) {
      return 'Login de Discord falló: $e';
    } finally {
      state = state.copyWith(busy: false);
    }
  }

  /// Encabezado de autorización según el tipo de sesión: la del
  /// navegador interno va pelona, la OAuth2 vieja con Bearer.
  String get _authHeader =>
      _kind == 'user' ? '$_accessToken' : 'Bearer $_accessToken';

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
        'kind': _kind,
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
      options: Options(headers: {'Authorization': _authHeader}),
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
    } else if (response.statusCode == 401) {
      // Sesión capturada pero Discord ya no la acepta: decirlo en
      // vez de fingir «Conectado» sin publicar nada.
      state = state.copyWith(
        connected: false,
        status: 'Sesión de Discord no válida. Vuelve a conectar.',
      );
    } else {
      state = state.copyWith(
        status: 'Discord no respondió el perfil (${response.statusCode})',
      );
    }
  }

  Future<bool> _ensureToken() async {
    if (_accessToken == null) return false;
    if (_kind == 'user') return true;
    if (_expiresAt != null &&
        DateTime.now().isAfter(
          _expiresAt!.subtract(const Duration(minutes: 5)),
        )) {
      return _refresh();
    }
    return true;
  }

  Future<void> disconnect() async {
    _reconnectTimer?.cancel();
    await _publish(clear: true);
    _gatewayReady = false;
    _hasPending = false;
    _pendingActivity = null;
    await _socket?.close();
    _socket = null;
    _accessToken = null;
    _kind = 'user';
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
      final logo = await _smallLogo();
      activity = buildDiscordActivity(
        applicationId: state.applicationId.trim(),
        player: player,
        nowMs: DateTime.now().millisecondsSinceEpoch,
        largeImage: cover,
        smallImage: logo,
      );
    }
    _pendingActivity = activity;
    _hasPending = true;
    if (!_gatewayReady) {
      // Todavía no hay sesión del gateway: se conecta y el op 3
      // sale en cuanto llegue READY/RESUMED. Mandarlo antes era
      // el bug: Discord cerraba con 4003 y nunca se publicaba.
      state = state.copyWith(status: 'Conectando con Discord…');
      await _ensureGateway();
      return;
    }
    _sendPending();
  }

  /// Manda la actividad pendiente (op 3), solo con el gateway ya
  /// identificado. Discord limita a 5 presencias por 20 s: si el
  /// último envío fue hace menos de 4 s, se coalesce el cambio.
  void _sendPending() {
    if (!_gatewayReady || !_hasPending || _socket == null) return;
    final last = _lastPresenceSentAt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 4)) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 4), _sendPending);
      return;
    }
    final activity = _pendingActivity;
    final key = jsonEncode(activity);
    if (key == _lastSentKey) {
      state = state.copyWith(
        status: activity == null ? 'Conectado' : 'Funcionando',
      );
      return;
    }
    _lastSentKey = key;
    _lastPresenceSentAt = DateTime.now();
    _send({
      'op': 3,
      'd': {
        'since': null,
        'activities': activity == null ? [] : [activity],
        'status': 'online',
        'afk': false,
      },
    });
    state = state.copyWith(status: activity == null ? 'Conectado' : 'Funcionando');
  }

  /// Logo chiquito: el asset del portal si ya existe; si no, el
  /// logo del repo como asset externo; si tampoco, se omite (una
  /// clave inexistente no se manda).
  Future<String?> _smallLogo() async {
    if (_logoAssetExists == null) {
      try {
        final response = await _dio.get<dynamic>(
          'https://discord.com/api/v10/oauth2/applications/'
          '${state.applicationId.trim()}/assets',
        );
        final data = response.data;
        _logoAssetExists =
            data is List &&
            data.any(
              (a) => a is Map && a['name']?.toString() == kDiscordLogoAssetKey,
            );
      } catch (_) {
        _logoAssetExists = false;
      }
    }
    if (_logoAssetExists == true) return kDiscordLogoAssetKey;
    return _externalAsset(kDiscordLogoUrl);
  }

  /// Portada de la canción como asset externo de Discord (mp:external/…).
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
          headers: {'Authorization': _authHeader},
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

  Future<void> _ensureGateway() async {
    if (_socket != null || _connecting || _disposed) return;
    _connecting = true;
    try {
      final url = _resumeUrl ?? 'wss://gateway.discord.gg/?v=10&encoding=json';
      final socket = await WebSocket.connect(url);
      if (_disposed) {
        await socket.close();
        return;
      }
      _socket = socket;
      socket.listen(
        _onGatewayMessage,
        onDone: () => _onGatewayClosed(socket),
        onError: (Object e) => _onGatewayClosed(socket, error: e),
      );
    } catch (e) {
      state = state.copyWith(status: 'Discord no responde: $e');
      _scheduleReconnect();
    } finally {
      _connecting = false;
    }
  }

  void _onGatewayClosed(WebSocket socket, {Object? error}) {
    if (!identical(_socket, socket)) return;
    _socket = null;
    _gatewayReady = false;
    _heartbeat?.cancel();
    _lastSentKey = null;
    if (_disposed || _accessToken == null || !state.enabled) return;
    final code = socket.closeCode;
    final reason = socket.closeReason;
    if (code == 4004) {
      // Authentication failed: la sesión capturada ya no vale.
      state = state.copyWith(
        connected: false,
        status: 'Sesión de Discord no válida. Vuelve a conectar.',
      );
      return;
    }
    if (code == 4010 ||
        code == 4011 ||
        code == 4012 ||
        code == 4013 ||
        code == 4014) {
      state = state.copyWith(
        status:
            'Discord cerró la conexión ($code)'
            '${reason != null && reason.isNotEmpty ? ': $reason' : ''}',
      );
      return;
    }
    state = state.copyWith(
      status:
          'Discord cerró la conexión'
          '${code != null ? ' ($code)' : ''}. Reconectando…',
    );
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed || _accessToken == null || !state.enabled) return;
    _reconnectTimer?.cancel();
    _reconnectAttempt++;
    final seconds = _reconnectAttempt > 5 ? 30 : _reconnectAttempt * 2;
    _reconnectTimer = Timer(Duration(seconds: seconds), () {
      unawaited(_publish());
    });
  }

  void _onGatewayMessage(dynamic raw) {
    try {
      final json = jsonDecode(raw as String) as Map<String, dynamic>;
      final op = json['op'] as int?;
      if (json['s'] is int) _seq = json['s'] as int;
      switch (op) {
        case 10: // Hello: heartbeat + identify/resume
          final interval = ((json['d'] as Map)['heartbeat_interval'] as num)
              .toInt();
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
            // Identify como cliente Android (igual que BitChord vía
            // KizzyRPC), sin presencia adentro: la actividad sale
            // con op 3 en cuanto llega READY.
            _send({
              'op': 2,
              'd': {
                'token': _accessToken,
                'properties': {
                  'os': 'Android',
                  'browser': 'Discord Android',
                  'device': 'Android',
                },
                'compress': false,
                'large_threshold': 250,
              },
            });
          }
        case 0:
          if (json['t'] == 'READY') {
            final d = json['d'] as Map;
            _sessionId = d['session_id']?.toString();
            final resume = d['resume_gateway_url']?.toString();
            _resumeUrl = resume == null ? null : '$resume/?v=10&encoding=json';
            _gatewayReady = true;
            _reconnectAttempt = 0;
            _lastSentKey = null;
            if (_hasPending) {
              _sendPending();
            } else {
              state = state.copyWith(status: 'Conectado');
              _schedulePublish();
            }
          } else if (json['t'] == 'RESUMED') {
            _gatewayReady = true;
            _reconnectAttempt = 0;
            _lastSentKey = null;
            if (_hasPending) _sendPending();
          }
        case 1: // Discord pide heartbeat ya
          _send({'op': 1, 'd': _seq});
        case 7: // Reconnect
          _gatewayReady = false;
          unawaited(_socket?.close(4000));
          _socket = null;
          _lastSentKey = null;
          _scheduleReconnect();
        case 9: // Invalid session: identify de nuevo desde cero
          _gatewayReady = false;
          _sessionId = null;
          _seq = null;
          _resumeUrl = null;
          unawaited(_socket?.close());
          _socket = null;
          _lastSentKey = null;
          _scheduleReconnect();
      }
    } catch (_) {
      // Frame no-JSON o parcial: se ignora, el heartbeat sigue.
    }
  }

  void _send(Map<String, dynamic> payload) {
    _socket?.add(jsonEncode(payload));
  }
}
