import 'dart:async';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/media.dart';
import '../../core/providers/providers.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/pocoyi_pressable.dart';

/// Jam +138, rediseño premium +139, validación de sala +140 (Unirse / Crear): escuchar con amigos en salas en tiempo real.
///
/// Sin tablas ni SQL: todo viaja por Realtime broadcast (estado de
/// reproducción del anfitrión) y presencia (quién está en la sala)
/// sobre un canal público por código. La clave es la publicable del
/// proyecto, pensada para ir en el cliente; no da acceso a datos.
abstract final class JamConfig {
  static const url = 'https://coqpjfcnrnjmwsdipqix.supabase.co';
  static const publishableKey =
      'sb_publishable_8AW3uLxeafmVbXTo_vq9-Q_DkL3Xir2';
}

enum JamRole { none, host, guest }

/// +142: quién puede agregar canciones a la cola Jam.
/// Lo elige el anfitrión y se sincroniza a toda la sala.
enum JamAddPermission { everyone, selected, hostOnly }

extension JamAddPermissionLabel on JamAddPermission {
  String get label => switch (this) {
    JamAddPermission.everyone => 'Todos',
    JamAddPermission.selected => 'Personas seleccionadas',
    JamAddPermission.hostOnly => 'Solo el anfitrión',
  };
  String get wire => name;
  static JamAddPermission fromWire(Object? v) =>
      JamAddPermission.values.firstWhere(
        (e) => e.name == v,
        orElse: () => JamAddPermission.everyone,
      );
}

/// +142: ¿puede esta persona agregar a la cola Jam?
bool jamCanAdd({
  required JamAddPermission permission,
  required bool isHost,
  required String memberId,
  required Set<String> selectedIds,
}) {
  if (isHost) return true;
  return switch (permission) {
    JamAddPermission.everyone => true,
    JamAddPermission.selected => selectedIds.contains(memberId),
    JamAddPermission.hostOnly => false,
  };
}

/// +142: foto de la cola personal del usuario antes de entrar a
/// la sala. La cola Jam vive aparte y al salir se restaura esta.
class JamPersonalSnapshot {
  const JamPersonalSnapshot({
    required this.queue,
    required this.currentIndex,
    required this.positionMs,
    required this.isPlaying,
  });
  final List<PlayerTrack> queue;
  final int currentIndex;
  final int positionMs;
  final bool isPlaying;
  PlayerTrack? get current =>
      currentIndex >= 0 && currentIndex < queue.length
      ? queue[currentIndex]
      : null;
}

JamPersonalSnapshot jamSnapshotFromPlayer(PlayerState player) =>
    JamPersonalSnapshot(
      queue: List<PlayerTrack>.unmodifiable(player.queue),
      currentIndex: player.currentIndex,
      positionMs: player.positionMs,
      isPlaying: player.isPlaying,
    );

/// Cola Jam tras agregar: sin duplicar la que ya sigue.
List<PlayerTrack> jamQueueAfterAdd(
  List<PlayerTrack> queue,
  PlayerTrack track,
) {
  if (track.videoId.isEmpty) return queue;
  return <PlayerTrack>[...queue, track];
}

class JamMember {
  const JamMember({required this.id, required this.name, required this.isHost});
  final String id;
  final String name;
  final bool isHost;
}

class JamState {
  const JamState({
    this.role = JamRole.none,
    this.code = '',
    this.members = const <JamMember>[],
    this.connected = false,
    this.busy = false,
    this.error,
    this.hostTrackTitle,
    this.jamQueue = const <PlayerTrack>[],
    this.jamIndex = -1,
    this.personalQueue = const <PlayerTrack>[],
    this.addPermission = JamAddPermission.everyone,
    this.selectedAdders = const <String>{},
  });
  final JamRole role;
  final String code;
  final List<JamMember> members;
  final bool connected;
  final bool busy;
  final String? error;
  final String? hostTrackTitle;

  /// Cola de la sala, aparte de la cola personal del usuario.
  final List<PlayerTrack> jamQueue;
  final int jamIndex;

  /// Cola personal guardada al entrar; se restaura al salir.
  final List<PlayerTrack> personalQueue;
  final JamAddPermission addPermission;
  final Set<String> selectedAdders;
  bool get inRoom => role != JamRole.none;
  JamState copyWith({
    JamRole? role,
    String? code,
    List<JamMember>? members,
    bool? connected,
    bool? busy,
    String? error,
    bool clearError = false,
    String? hostTrackTitle,
    List<PlayerTrack>? jamQueue,
    int? jamIndex,
    List<PlayerTrack>? personalQueue,
    JamAddPermission? addPermission,
    Set<String>? selectedAdders,
  }) => JamState(
    role: role ?? this.role,
    code: code ?? this.code,
    members: members ?? this.members,
    connected: connected ?? this.connected,
    busy: busy ?? this.busy,
    error: clearError ? null : (error ?? this.error),
    hostTrackTitle: hostTrackTitle ?? this.hostTrackTitle,
    jamQueue: jamQueue ?? this.jamQueue,
    jamIndex: jamIndex ?? this.jamIndex,
    personalQueue: personalQueue ?? this.personalQueue,
    addPermission: addPermission ?? this.addPermission,
    selectedAdders: selectedAdders ?? this.selectedAdders,
  );
}

/// Código de sala: 6 caracteres sin ambiguos (sin O/0/I/1).
String jamNewCode([Random? random]) {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = random ?? Random.secure();
  return List.generate(6, (_) => alphabet[r.nextInt(alphabet.length)]).join();
}

String jamNormalizeCode(String raw) =>
    raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// Posición esperada del anfitrión al recibir su estado: suma el
/// tiempo transcurrido desde que lo envió si estaba sonando.
int jamExpectedPositionMs({
  required int positionMs,
  required bool isPlaying,
  required int sentAtEpochMs,
  required int nowEpochMs,
}) {
  if (!isPlaying) return positionMs;
  final elapsed = nowEpochMs - sentAtEpochMs;
  if (elapsed <= 0 || elapsed > 30000) return positionMs;
  return positionMs + elapsed;
}

/// Solo se corrige la posición si la deriva se nota; corregir por
/// menos haría saltos constantes en el invitado.
bool jamNeedsSeek({required int localMs, required int expectedMs}) =>
    (localMs - expectedMs).abs() > 2500;

/// +140: una sala solo existe si su anfitrión está presente.
/// Sin anfitrión, el código es inventado o la sala ya terminó y
/// el invitado no entra a una sala fantasma.
bool jamHasHost(List<JamMember> members, String selfId) =>
    members.any((m) => m.isHost && m.id != selfId);

const jamRoomNotFoundError =
    'No existe una sala con ese código. Revisa el código o pide uno nuevo.';
const jamHostWaitTimeout = Duration(seconds: 5);

final jamProvider = NotifierProvider<JamController, JamState>(
  JamController.new,
);

class JamController extends Notifier<JamState> {
  static Future<void>? _initFuture;
  RealtimeChannel? _channel;
  Timer? _heartbeat;
  String _clientId = '';
  String _name = '';
  String _lastSignature = '';
  bool _applying = false;
  JamRole _role = JamRole.none;
  Completer<bool>? _hostFound;
  int _joinGeneration = 0;
  JamPersonalSnapshot? _personal;
  JamAddPermission _addPermission = JamAddPermission.everyone;
  Set<String> _selectedAdders = <String>{};

  @override
  JamState build() {
    ref.listen<PlayerState>(playerStateProvider, (previous, next) {
      if (_role == JamRole.host && state.connected) {
        final signature =
            '${next.videoId}|${next.isPlaying}|${next.currentIndex}|'
            '${next.queue.map((t) => t.videoId).join(',')}';
        state = state.copyWith(jamQueue: next.queue, jamIndex: next.currentIndex);
        if (signature != _lastSignature) {
          _lastSignature = signature;
          unawaited(_broadcastState(next));
        }
      }
    });
    ref.onDispose(() => unawaited(_leaveInternal()));
    return const JamState();
  }

  Future<SupabaseClient> _client() async {
    _initFuture ??= Supabase.initialize(
      url: JamConfig.url,
      publishableKey: JamConfig.publishableKey,
    );
    await _initFuture;
    return Supabase.instance.client;
  }

  Future<void> createRoom(String name) =>
      _join(code: jamNewCode(), name: name, role: JamRole.host);

  Future<void> joinRoom(String rawCode, String name) async {
    final code = jamNormalizeCode(rawCode);
    if (code.length != 6) {
      state = state.copyWith(error: 'El código tiene 6 caracteres.');
      return;
    }
    await _join(code: code, name: name, role: JamRole.guest);
  }

  Future<void> _join({
    required String code,
    required String name,
    required JamRole role,
  }) async {
    if (state.busy) return;
    state = state.copyWith(busy: true, clearError: true);
    try {
      // +142: guarda la cola personal antes de tocar el
      // reproductor; la Jam usa la suya y al salir se restaura.
      _personal ??= jamSnapshotFromPlayer(ref.read(playerStateProvider));
      await _leaveInternal();
      final generation = ++_joinGeneration;
      _role = role;
      _hostFound = role == JamRole.guest ? Completer<bool>() : null;
      _name = name.trim().isEmpty
          ? (role == JamRole.host ? 'Anfitrión' : 'Invitado')
          : name.trim();
      _clientId =
          '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
      final client = await _client();
      final channel = client.channel(
        'jam:$code',
        opts: RealtimeChannelConfig(key: _clientId, enabled: true),
      );
      _channel = channel;
      channel
          .onBroadcast(event: 'state', callback: _onHostState)
          .onBroadcast(event: 'queue_add', callback: _onQueueAdd)
          .onBroadcast(
            event: 'sync_request',
            callback: (_) {
              if (_role == JamRole.host) {
                unawaited(_broadcastState(ref.read(playerStateProvider)));
              }
            },
          )
          .onPresenceSync((_) => _refreshMembers())
          .onPresenceJoin((_) => _refreshMembers())
          .onPresenceLeave((_) => _refreshMembers())
          .subscribe((status, error) async {
            if (generation != _joinGeneration || _channel != channel) return;
            if (status == RealtimeSubscribeStatus.subscribed) {
              await channel.track(<String, dynamic>{
                'id': _clientId,
                'name': _name,
                'host': role == JamRole.host,
              });
              if (generation != _joinGeneration || _channel != channel) return;
              _refreshMembers();
              if (role == JamRole.host) {
                final player = ref.read(playerStateProvider);
                state = state.copyWith(
                  connected: true,
                  busy: false,
                  jamQueue: player.queue,
                  jamIndex: player.currentIndex,
                  personalQueue: _personal?.queue ?? const <PlayerTrack>[],
                  addPermission: _addPermission,
                  selectedAdders: _selectedAdders,
                );
                _lastSignature = '';
                await _broadcastState(ref.read(playerStateProvider));
                _heartbeat?.cancel();
                _heartbeat = Timer.periodic(const Duration(seconds: 2), (_) {
                  unawaited(_broadcastState(ref.read(playerStateProvider)));
                });
              } else {
                // +140: no se entra hasta ver al anfitrión en
                // presencia o recibir su estado. El anfitrión
                // responde al sync_request y late cada 2 s.
                await channel.sendBroadcastMessage(
                  event: 'sync_request',
                  payload: <String, dynamic>{'from': _clientId},
                );
                _refreshMembers();
                final found = await _hostFound!.future.timeout(
                  jamHostWaitTimeout,
                  onTimeout: () => false,
                );
                if (generation != _joinGeneration || _channel != channel) {
                  return;
                }
                if (!found) {
                  await _leaveInternal();
                  await _restorePersonal();
                  state = const JamState(error: jamRoomNotFoundError);
                  return;
                }
                state = JamState(
                  role: JamRole.guest,
                  code: code,
                  members: state.members,
                  connected: true,
                  jamQueue: state.jamQueue,
                  jamIndex: state.jamIndex,
                  personalQueue: _personal?.queue ?? const <PlayerTrack>[],
                  addPermission: state.addPermission,
                  selectedAdders: state.selectedAdders,
                );
                _refreshMembers();
              }
            } else if (status == RealtimeSubscribeStatus.channelError ||
                status == RealtimeSubscribeStatus.timedOut) {
              await _leaveInternal();
              state = const JamState(
                error: 'No se pudo conectar con la sala. Revisa tu conexión.',
              );
            }
          });
      // El invitado sigue en el lobby (buscando) hasta validar al
      // anfitrión; solo el anfitrión entra directo a su sala.
      state = role == JamRole.host
          ? JamState(role: role, code: code, busy: true)
          : const JamState(busy: true);
    } catch (_) {
      await _leaveInternal();
      state = const JamState(
        error: 'No se pudo conectar con la sala. Revisa tu conexión.',
      );
    }
  }

  void _refreshMembers() {
    final channel = _channel;
    if (channel == null) return;
    final members = <JamMember>[];
    for (final entry in channel.presenceState()) {
      for (final presence in entry.presences) {
        final payload = presence.payload;
        members.add(
          JamMember(
            id: payload['id'] as String? ?? entry.key,
            name: payload['name'] as String? ?? 'Invitado',
            isHost: payload['host'] == true,
          ),
        );
      }
    }
    members.sort((a, b) {
      if (a.isHost != b.isHost) return a.isHost ? -1 : 1;
      return a.name.compareTo(b.name);
    });
    state = state.copyWith(members: members);
    if (_role == JamRole.guest &&
        jamHasHost(members, _clientId) &&
        !(_hostFound?.isCompleted ?? true)) {
      _hostFound!.complete(true);
    }
  }

  Future<void> _broadcastState(PlayerState player) async {
    final channel = _channel;
    if (channel == null || _role != JamRole.host) return;
    await channel.sendBroadcastMessage(
      event: 'state',
      payload: <String, dynamic>{
        'from': _clientId,
        'videoId': player.videoId,
        'title': player.title,
        'channel': player.channel,
        'thumbnailUrl': player.thumbnailUrl,
        'isVideo': player.isVideo,
        'positionMs': player.positionMs,
        'durationMs': player.durationMs,
        'isPlaying': player.isPlaying,
        'currentIndex': player.currentIndex,
        'queue': player.queue.map((t) => t.toJson()).toList(),
        'addPermission': _addPermission.wire,
        'selectedAdders': _selectedAdders.toList(),
        'sentAt': DateTime.now().millisecondsSinceEpoch,
      },
    );
  }

  Future<void> _onHostState(Map<String, dynamic> payload) async {
    if (_role != JamRole.guest) return;
    if (payload['from'] != _clientId &&
        !(_hostFound?.isCompleted ?? true)) {
      _hostFound!.complete(true);
    }
    if (_applying) return;
    final videoId = payload['videoId'] as String? ?? '';
    final title = payload['title'] as String?;
    final jamQueue = ((payload['queue'] as List<dynamic>?) ?? const [])
        .whereType<Map<dynamic, dynamic>>()
        .map(
          (e) => PlayerTrack.fromJson(
            e.map((k, v) => MapEntry(k.toString(), v)),
          ),
        )
        .where((t) => t.videoId.isNotEmpty)
        .toList();
    _addPermission = JamAddPermissionLabel.fromWire(
      payload['addPermission'],
    );
    _selectedAdders = ((payload['selectedAdders'] as List<dynamic>?) ??
            const [])
        .whereType<String>()
        .toSet();
    state = state.copyWith(
      hostTrackTitle: title,
      jamQueue: jamQueue,
      jamIndex: (payload['currentIndex'] as num?)?.toInt() ?? -1,
      addPermission: _addPermission,
      selectedAdders: _selectedAdders,
    );
    if (videoId.isEmpty) return;
    _applying = true;
    try {
      final host = ref.read(hostChannelProvider);
      final local = ref.read(playerStateProvider);
      final isPlaying = payload['isPlaying'] == true;
      final expected = jamExpectedPositionMs(
        positionMs: (payload['positionMs'] as num?)?.toInt() ?? 0,
        isPlaying: isPlaying,
        sentAtEpochMs: (payload['sentAt'] as num?)?.toInt() ?? 0,
        nowEpochMs: DateTime.now().millisecondsSinceEpoch,
      );
      if (local.videoId != videoId) {
        final queue = jamQueue.map((t) => t.toMediaItem()).toList();
        final media = MediaItem(
          id: videoId,
          title: title ?? '',
          channel: payload['channel'] as String? ?? '',
          thumbnailUrl: payload['thumbnailUrl'] as String?,
          webpageUrl: 'https://music.youtube.com/watch?v=$videoId',
          isVideo: payload['isVideo'] == true,
          kind: payload['isVideo'] == true ? 'video' : 'song',
        );
        await host.playStream(
          media,
          isVideo: media.isVideo,
          queue: queue,
          orderedCollection: true,
        );
        if (expected > 3000) {
          await Future<void>.delayed(const Duration(milliseconds: 1200));
          await host.seekTo(expected);
        }
        if (!isPlaying) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          await host.pausePlayback();
        }
      } else {
        if (jamNeedsSeek(localMs: local.positionMs, expectedMs: expected) &&
            !local.isBuffering &&
            !local.isLoadingStream) {
          await host.seekTo(expected);
        }
        if (isPlaying && !local.isPlaying && !local.isLoadingStream) {
          await host.togglePlay();
        } else if (!isPlaying && local.isPlaying) {
          await host.pausePlayback();
        }
      }
    } catch (_) {
      // Un fallo de sincronía no tumba la sala: el siguiente latido
      // del anfitrión lo reintenta.
    } finally {
      _applying = false;
    }
  }

  bool get canAddToJamQueue => jamCanAdd(
    permission: _addPermission,
    isHost: _role == JamRole.host,
    memberId: _clientId,
    selectedIds: _selectedAdders,
  );

  /// Anfitrión: cambia quién puede agregar y lo sincroniza ya.
  Future<void> setAddPermission(JamAddPermission permission) async {
    if (_role != JamRole.host) return;
    _addPermission = permission;
    state = state.copyWith(addPermission: permission);
    await _broadcastState(ref.read(playerStateProvider));
  }

  /// Anfitrión: marca o desmarca a una persona autorizada.
  Future<void> toggleSelectedAdder(String memberId) async {
    if (_role != JamRole.host) return;
    _selectedAdders = <String>{..._selectedAdders};
    if (!_selectedAdders.remove(memberId)) _selectedAdders.add(memberId);
    state = state.copyWith(selectedAdders: _selectedAdders);
    await _broadcastState(ref.read(playerStateProvider));
  }

  /// Agrega una canción a la cola Jam (colaborativa según el
  /// permiso del anfitrión). No toca la cola personal guardada.
  Future<bool> addToJamQueue(PlayerTrack track) async {
    if (!state.inRoom || !canAddToJamQueue || track.videoId.isEmpty) {
      return false;
    }
    if (_role == JamRole.host) {
      return ref.read(hostChannelProvider).playNext(track.toMediaItem());
    }
    final channel = _channel;
    if (channel == null) return false;
    await channel.sendBroadcastMessage(
      event: 'queue_add',
      payload: <String, dynamic>{
        'from': _clientId,
        'track': track.toJson(),
      },
    );
    return true;
  }

  Future<void> _onQueueAdd(Map<String, dynamic> payload) async {
    if (_role != JamRole.host) return;
    final from = payload['from'] as String? ?? '';
    if (!jamCanAdd(
      permission: _addPermission,
      isHost: false,
      memberId: from,
      selectedIds: _selectedAdders,
    )) {
      return;
    }
    final raw = payload['track'];
    if (raw is! Map<dynamic, dynamic>) return;
    final track = PlayerTrack.fromJson(
      raw.map((k, v) => MapEntry(k.toString(), v)),
    );
    if (track.videoId.isEmpty) return;
    await ref.read(hostChannelProvider).playNext(track.toMediaItem());
    await _broadcastState(ref.read(playerStateProvider));
  }

  /// +142: al salir, vuelve la cola personal tal como estaba
  /// (canción, cola, segundo y pausa), no la de la sala.
  Future<void> _restorePersonal() async {
    final snapshot = _personal;
    _personal = null;
    if (snapshot == null) return;
    final host = ref.read(hostChannelProvider);
    final current = snapshot.current;
    try {
      if (current == null || current.videoId.isEmpty) {
        await host.pausePlayback();
        return;
      }
      await host.playStream(
        current.toMediaItem(),
        isVideo: current.isVideo,
        queue: snapshot.queue.map((t) => t.toMediaItem()).toList(),
        orderedCollection: true,
      );
      if (snapshot.positionMs > 3000) {
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        await host.seekTo(snapshot.positionMs);
      }
      if (!snapshot.isPlaying) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        await host.pausePlayback();
      }
    } catch (_) {}
  }

  Future<void> leave() async {
    await _leaveInternal();
    await _restorePersonal();
    _addPermission = JamAddPermission.everyone;
    _selectedAdders = <String>{};
    state = const JamState();
  }

  Future<void> _leaveInternal() async {
    _joinGeneration++;
    _role = JamRole.none;
    if (!(_hostFound?.isCompleted ?? true)) _hostFound!.complete(false);
    _hostFound = null;
    _heartbeat?.cancel();
    _heartbeat = null;
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        await channel.untrack();
        await Supabase.instance.client.removeChannel(channel);
      } catch (_) {}
    }
  }
}

/// Jam +139: dos secciones separadas, Unirse y Crear, con un
/// segmentado animado (pastilla Material que se desliza con
/// resorte / lente de vidrio), paneles que entran con eje
/// compartido, iconos que se intercambian con [MaterialGlyphSwap]
/// y la sala en vivo con código escalonado y miembros que
/// aparecen. La lógica de salas, presencia y sincronía no cambia;
/// solo cambia la presentación, en Material y en vidrio.
class JamScreen extends ConsumerStatefulWidget {
  const JamScreen({super.key});
  @override
  ConsumerState<JamScreen> createState() => _JamScreenState();
}

class _JamScreenState extends ConsumerState<JamScreen> {
  final _nameController = TextEditingController();
  final _codeController = TextEditingController();
  final _codeFocus = FocusNode();

  /// 0 = Unirse, 1 = Crear.
  int _tab = 0;
  bool _copied = false;
  Timer? _copyTimer;

  @override
  void initState() {
    super.initState();
    _codeController.addListener(_onCodeChanged);
    unawaited(_loadName());
  }

  void _onCodeChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadName() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('jam_name') ?? '';
    final profile = ref.read(profileNameProvider);
    if (mounted) {
      _nameController.text = saved.isNotEmpty ? saved : profile;
    }
  }

  Future<void> _saveName() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('jam_name', _nameController.text.trim());
  }

  @override
  void dispose() {
    _copyTimer?.cancel();
    _codeController.removeListener(_onCodeChanged);
    _nameController.dispose();
    _codeController.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  void _selectTab(int tab) {
    if (tab == _tab) return;
    HapticFeedback.selectionClick();
    setState(() => _tab = tab);
  }

  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    HapticFeedback.selectionClick();
    if (!mounted) return;
    setState(() => _copied = true);
    _copyTimer?.cancel();
    _copyTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _copied = false);
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Código copiado')));
  }

  @override
  Widget build(BuildContext context) {
    final jam = ref.watch(jamProvider);
    final player = ref.watch(playerStateProvider);
    final material =
        ref.watch(designStyleProvider) == DesignStyle.materialExpressive;
    final reduced = MaterialMotion.reduced(context);
    // +142 vidrio: sin AppBar sólido (el rectángulo feo arriba).
    // Fondo continuo y encabezado flotante de vidrio; Material
    // conserva su barra.
    return Scaffold(
      backgroundColor: material
          ? null
          : Theme.of(context).scaffoldBackgroundColor,
      appBar: material ? AppBar(title: const Text('Jam')) : null,
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          20,
          material ? 12 : MediaQuery.paddingOf(context).top + 12,
          20,
          140,
        ),
        children: <Widget>[
          if (!material) ...<Widget>[
            Row(
              children: <Widget>[
                MornyeGlassPanel(
                  radius: 22,
                  child: IconButton(
                    tooltip: 'Atrás',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(CupertinoIcons.chevron_back),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'Jam',
                  style: Theme.of(context).textTheme.headlineMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 18),
          ],
          _JamReveal(index: 0, child: _hero(context, jam, material)),
          const SizedBox(height: 22),
          AnimatedSwitcher(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 480),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.035),
                  end: Offset.zero,
                ).animate(animation),
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.985, end: 1).animate(
                    CurvedAnimation(
                      parent: animation,
                      curve: Curves.easeOutBack,
                    ),
                  ),
                  child: child,
                ),
              ),
            ),
            child: jam.inRoom
                ? KeyedSubtree(
                    key: const ValueKey<String>('jam-room'),
                    child: _room(context, jam, player, material),
                  )
                : KeyedSubtree(
                    key: const ValueKey<String>('jam-lobby'),
                    child: _lobby(context, jam, material),
                  ),
          ),
          AnimatedSwitcher(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 380),
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SizeTransition(
                sizeFactor: animation,
                alignment: const Alignment(0, -1),
                child: child,
              ),
            ),
            child: jam.error == null
                ? const SizedBox.shrink(key: ValueKey<String>('jam-ok'))
                : Padding(
                    key: const ValueKey<String>('jam-error'),
                    padding: const EdgeInsets.only(top: 16),
                    child: _errorBanner(context, jam.error!, material),
                  ),
          ),
        ],
      ),
    );
  }

  /// Encabezado: mosaico expresivo cuyo icono se intercambia según
  /// la sección o el estado de la sala, título y subtítulo que se
  /// cruzan con un deslizamiento corto.
  Widget _hero(BuildContext context, JamState jam, bool material) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final icon = jam.inRoom
        ? (material
              ? Icons.sensors_rounded
              : CupertinoIcons.dot_radiowaves_left_right)
        : _tab == 0
        ? (material ? Icons.group_add_rounded : CupertinoIcons.person_2)
        : (material ? Icons.add_circle_rounded : CupertinoIcons.plus_circle);
    final subtitle = jam.inRoom
        ? (jam.role == JamRole.host
              ? 'Eres el anfitrión: lo que reproduzcas suena para todos.'
              : 'Estás siguiendo al anfitrión en tiempo real.')
        : _tab == 0
        ? 'Entra con el código que te compartieron y escucha lo mismo, al mismo tiempo.'
        : 'Crea tu sala, comparte el código y controla la música para todos.';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        AnimatedContainer(
          duration: MaterialMotion.reduced(context)
              ? Duration.zero
              : MaterialMotion.fold,
          curve: MaterialMotion.foldCurve,
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: material
                ? scheme.primaryContainer
                : Colors.pink.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(material ? 22 : 20),
          ),
          child: MaterialGlyphSwap(
            child: Icon(
              icon,
              key: ValueKey<IconData>(icon),
              size: 32,
              color: material ? scheme.onPrimaryContainer : Colors.white,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Escucha con amigos',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              AnimatedSwitcher(
                duration: MaterialMotion.reduced(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 340),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.25),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: Text(
                  subtitle,
                  key: ValueKey<String>(subtitle),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Caja de sección: agrupada Material de radio grande o panel
  /// de vidrio, según el diseño elegido.
  Widget _box({
    required bool material,
    required Widget child,
    double radius = 32,
  }) {
    return material
        ? MaterialGroupedBox(
            margin: EdgeInsets.zero,
            radius: radius,
            child: child,
          )
        : MornyeGlassPanel(radius: radius, child: child);
  }

  InputDecoration _fieldDecoration(
    BuildContext context, {
    required bool material,
    required String label,
    required IconData icon,
    String? helper,
    Widget? suffix,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return InputDecoration(
      labelText: label,
      helperText: helper,
      prefixIcon: Icon(icon),
      suffixIcon: suffix,
      filled: true,
      fillColor: material
          ? scheme.surfaceContainerHighest.withValues(alpha: 0.55)
          : scheme.onSurface.withValues(alpha: 0.06),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
    );
  }

  Widget _lobby(BuildContext context, JamState jam, bool material) {
    final reduced = MaterialMotion.reduced(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _JamReveal(
          index: 1,
          child: _box(
            material: material,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: TextField(
                controller: _nameController,
                decoration: _fieldDecoration(
                  context,
                  material: material,
                  label: 'Tu nombre en la sala',
                  helper: 'Así te verán tus amigos.',
                  icon: material
                      ? Icons.person_outline_rounded
                      : CupertinoIcons.person,
                ),
                textInputAction: TextInputAction.next,
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        _JamReveal(
          index: 2,
          child: material
              ? _materialSegmented(context)
              : MornyeSegmentedControl(
                  labels: const <String>['Unirse', 'Crear'],
                  selectedIndex: _tab,
                  onChanged: _selectTab,
                ),
        ),
        const SizedBox(height: 16),
        _JamReveal(
          index: 3,
          child: _jamQueueBox(context, jam, material),
        ),
        const SizedBox(height: 18),
        _JamReveal(
          index: 4,
          child: AnimatedSize(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 460),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 420),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (currentChild, previousChildren) => Stack(
                alignment: Alignment.topCenter,
                children: <Widget>[...previousChildren, ?currentChild],
              ),
              transitionBuilder: (child, animation) {
                final incoming = (child.key as ValueKey<int>?)?.value == _tab;
                final direction = incoming
                    ? (_tab == 0 ? -1.0 : 1.0)
                    : (_tab == 0 ? 1.0 : -1.0);
                return FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: Offset(0.09 * direction, 0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                );
              },
              child: KeyedSubtree(
                key: ValueKey<int>(_tab),
                child: _tab == 0
                    ? _joinPanel(context, jam, material)
                    : _createPanel(context, jam, material),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Segmentado Material: pastilla que se desliza con el resorte
  /// de la barra flotante y iconos que pasan de contorno a
  /// relleno con [MaterialGlyphSwap].
  Widget _materialSegmented(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final reduced = MaterialMotion.reduced(context);
    const segments = <(String, IconData, IconData)>[
      ('Unirse', Icons.group_add_outlined, Icons.group_add_rounded),
      ('Crear', Icons.add_circle_outline_rounded, Icons.add_circle_rounded),
    ];
    return Container(
      height: 60,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segmentWidth = constraints.maxWidth / segments.length;
          return Stack(
            children: <Widget>[
              AnimatedPositioned(
                duration: reduced ? Duration.zero : MaterialMotion.bar,
                curve: MaterialMotion.barCurve,
                left: segmentWidth * _tab,
                top: 0,
                bottom: 0,
                width: segmentWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(25),
                  ),
                ),
              ),
              Row(
                children: <Widget>[
                  for (var i = 0; i < segments.length; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == _tab,
                        label: segments[i].$1,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(25),
                          onTap: () => _selectTab(i),
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                MaterialGlyphSwap(
                                  child: Icon(
                                    i == _tab ? segments[i].$3 : segments[i].$2,
                                    key: ValueKey<String>(
                                      'jam-seg-$i-${i == _tab}',
                                    ),
                                    size: 22,
                                    color: i == _tab
                                        ? scheme.onPrimaryContainer
                                        : scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                AnimatedDefaultTextStyle(
                                  duration: reduced
                                      ? Duration.zero
                                      : const Duration(milliseconds: 260),
                                  curve: Curves.easeOutCubic,
                                  style:
                                      theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: i == _tab
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                        color: i == _tab
                                            ? scheme.onPrimaryContainer
                                            : scheme.onSurfaceVariant,
                                      ) ??
                                      const TextStyle(),
                                  child: Text(segments[i].$1),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _joinPanel(BuildContext context, JamState jam, bool material) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final code = jamNormalizeCode(_codeController.text);
    final complete = code.length == 6;
    return _box(
      material: material,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Unirse a una sala',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Escribe el código de 6 caracteres que te compartieron.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 20),
            _codeSlots(context, code, material),
            const SizedBox(height: 16),
            TextField(
              controller: _codeController,
              focusNode: _codeFocus,
              textCapitalization: TextCapitalization.characters,
              maxLength: 6,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: 6,
              ),
              decoration: _fieldDecoration(
                context,
                material: material,
                label: 'Código de la sala',
                icon: material ? Icons.tag_rounded : CupertinoIcons.number,
                suffix: AnimatedSwitcher(
                  duration: MaterialMotion.reduced(context)
                      ? Duration.zero
                      : MaterialMotion.glyph,
                  switchInCurve: MaterialMotion.glyphCurve,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: animation,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: _codeController.text.isEmpty
                      ? const SizedBox.shrink(
                          key: ValueKey<String>('jam-code-clear-off'),
                        )
                      : IconButton(
                          key: const ValueKey<String>('jam-code-clear-on'),
                          tooltip: 'Borrar código',
                          onPressed: () {
                            _codeController.clear();
                            _codeFocus.requestFocus();
                          },
                          icon: Icon(
                            material
                                ? Icons.cancel_rounded
                                : CupertinoIcons.clear_circled_solid,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                ),
              ).copyWith(counterText: ''),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (complete && !jam.busy) unawaited(_join());
              },
            ),
            const SizedBox(height: 10),
            AnimatedSwitcher(
              duration: MaterialMotion.reduced(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 300),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.3),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: Row(
                key: ValueKey<bool>(complete),
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  MaterialGlyphSwap(
                    child: Icon(
                      complete
                          ? (material
                                ? Icons.check_circle_rounded
                                : CupertinoIcons.checkmark_circle_fill)
                          : (material
                                ? Icons.info_outline_rounded
                                : CupertinoIcons.info_circle),
                      key: ValueKey<bool>(complete),
                      size: 17,
                      color: complete
                          ? const Color(0xFF30D158)
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    complete
                        ? 'Listo para entrar.'
                        : 'Faltan ${6 - code.length} caracteres.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            _actionButton(
              context,
              material: material,
              busy: jam.busy,
              enabled: complete,
              icon: material
                  ? Icons.arrow_circle_right_rounded
                  : CupertinoIcons.arrow_right_circle_fill,
              label: 'Unirse a la sala',
              busyLabel: 'Buscando la sala…',
              onPressed: () => unawaited(_join()),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _join() async {
    await _saveName();
    await ref
        .read(jamProvider.notifier)
        .joinRoom(_codeController.text, _nameController.text);
  }

  /// Seis casillas que se llenan con resorte conforme se escribe
  /// el código; tocarlas enfoca el campo.
  Widget _codeSlots(BuildContext context, String code, bool material) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final reduced = MaterialMotion.reduced(context);
    return GestureDetector(
      onTap: () => _codeFocus.requestFocus(),
      child: Row(
        children: <Widget>[
          for (var i = 0; i < 6; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: AnimatedContainer(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 320),
                curve: Curves.easeOutBack,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i < code.length
                      ? (material
                            ? scheme.primaryContainer
                            : Colors.pink.withValues(alpha: 0.28))
                      : (material
                            ? scheme.surfaceContainerHighest.withValues(
                                alpha: 0.5,
                              )
                            : scheme.onSurface.withValues(alpha: 0.05)),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: i == code.length
                        ? scheme.primary.withValues(alpha: 0.65)
                        : scheme.outlineVariant.withValues(alpha: 0.35),
                    width: i == code.length ? 1.6 : 1,
                  ),
                ),
                child: AnimatedSwitcher(
                  duration: reduced ? Duration.zero : MaterialMotion.glyph,
                  switchInCurve: MaterialMotion.glyphCurve,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: Tween<double>(begin: 0.4, end: 1).animate(animation),
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: Text(
                    i < code.length ? code[i] : '·',
                    key: ValueKey<String>(
                      'jam-slot-$i-${i < code.length ? code[i] : ''}',
                    ),
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                      color: i < code.length
                          ? (material
                                ? scheme.onPrimaryContainer
                                : scheme.onSurface)
                          : scheme.onSurfaceVariant.withValues(alpha: 0.5),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _createPanel(BuildContext context, JamState jam, bool material) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rows = <(IconData, String)>[
      (
        material ? Icons.tag_rounded : CupertinoIcons.number,
        'Tu sala recibe un código de 6 caracteres para compartir.',
      ),
      (
        material ? Icons.play_circle_rounded : CupertinoIcons.play_circle,
        'Tú controlas la reproducción: lo que suene, suena para todos.',
      ),
      (
        material ? Icons.groups_rounded : CupertinoIcons.person_2,
        'Tus amigos escuchan lo mismo, al mismo tiempo.',
      ),
    ];
    return _box(
      material: material,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Crear una sala',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Sé el anfitrión y lleva la música de la sesión.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 18),
            for (var i = 0; i < rows.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 12),
              _JamReveal(
                index: i + 1,
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: material
                            ? scheme.secondaryContainer
                            : Colors.pink.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        rows[i].$1,
                        size: 21,
                        color: material
                            ? scheme.onSecondaryContainer
                            : scheme.onSurface,
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Text(
                        rows[i].$2,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 22),
            _actionButton(
              context,
              material: material,
              busy: jam.busy,
              enabled: true,
              icon: material
                  ? Icons.add_circle_rounded
                  : CupertinoIcons.plus_circle_fill,
              label: 'Crear sala',
              onPressed: () async {
                await _saveName();
                await ref
                    .read(jamProvider.notifier)
                    .createRoom(_nameController.text);
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Botón principal premium: pastilla alta con respuesta táctil,
  /// icono que se intercambia por el indicador al conectar y
  /// etiqueta que se cruza.
  Widget _actionButton(
    BuildContext context, {
    required bool material,
    required bool busy,
    required bool enabled,
    required IconData icon,
    required String label,
    String busyLabel = 'Conectando…',
    required VoidCallback onPressed,
  }) {
    final theme = Theme.of(context);
    final active = enabled && !busy;
    return PocoyiPressable(
      visualOnly: true,
      enabled: active,
      pressedScale: 0.97,
      borderRadius: BorderRadius.circular(28),
      child: FilledButton(
        onPressed: active ? onPressed : null,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 56),
          shape: const StadiumBorder(),
          textStyle: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            MaterialGlyphSwap(
              child: busy
                  ? const SizedBox(
                      key: ValueKey<String>('jam-busy'),
                      width: 21,
                      height: 21,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : Icon(icon, key: ValueKey<IconData>(icon), size: 22),
            ),
            const SizedBox(width: 10),
            AnimatedSwitcher(
              duration: MaterialMotion.reduced(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.35),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: Text(
                busy ? busyLabel : label,
                key: ValueKey<String>(busy ? busyLabel : label),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _room(
    BuildContext context,
    JamState jam,
    PlayerState player,
    bool material,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final host = jam.role == JamRole.host;
    final nowPlaying = host
        ? (player.title == null || player.title!.isEmpty
              ? 'Reproduce una canción y sonará para todos.'
              : 'Sonando para todos: ${player.title}')
        : (jam.hostTrackTitle == null || jam.hostTrackTitle!.isEmpty
              ? 'Esperando a que el anfitrión reproduzca algo.'
              : 'El anfitrión está escuchando: ${jam.hostTrackTitle}');
    final playing = host && player.isPlaying;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _JamReveal(
          index: 1,
          child: _box(
            material: material,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      _JamPulseDot(active: jam.connected),
                      const SizedBox(width: 9),
                      MaterialGlyphSwap(
                        child: Icon(
                          jam.connected
                              ? (material
                                    ? Icons.sensors_rounded
                                    : CupertinoIcons.dot_radiowaves_left_right)
                              : (material
                                    ? Icons.schedule_rounded
                                    : CupertinoIcons.clock),
                          key: ValueKey<bool>(jam.connected),
                          size: 20,
                          color: jam.connected
                              ? const Color(0xFF30D158)
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedSwitcher(
                        duration: MaterialMotion.reduced(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 300),
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.3),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: Text(
                          jam.connected ? 'Sala en vivo' : 'Conectando…',
                          key: ValueKey<bool>(jam.connected),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Spacer(),
                      PocoyiPressable(
                        visualOnly: true,
                        pressedScale: 0.92,
                        borderRadius: BorderRadius.circular(24),
                        child: IconButton.filledTonal(
                          tooltip: 'Copiar código',
                          onPressed: () => unawaited(_copyCode(jam.code)),
                          icon: MaterialGlyphSwap(
                            child: Icon(
                              _copied
                                  ? (material
                                        ? Icons.check_rounded
                                        : CupertinoIcons.checkmark_alt)
                                  : (material
                                        ? Icons.content_copy_rounded
                                        : CupertinoIcons.doc_on_doc),
                              key: ValueKey<bool>(_copied),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Código de la sala',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        for (var i = 0; i < jam.code.length; i++)
                          _JamReveal(
                            index: i + 1,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                              ),
                              child: Text(
                                jam.code[i],
                                style: theme.textTheme.displayMedium?.copyWith(
                                  fontWeight: FontWeight.w900,
                                  color: material
                                      ? scheme.primary
                                      : scheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  AnimatedContainer(
                    duration: MaterialMotion.reduced(context)
                        ? Duration.zero
                        : MaterialMotion.fold,
                    curve: MaterialMotion.foldCurve,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: material
                          ? scheme.surfaceContainerHighest.withValues(
                              alpha: 0.55,
                            )
                          : scheme.onSurface.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: <Widget>[
                        MaterialGlyphSwap(
                          child: Icon(
                            playing
                                ? (material
                                      ? Icons.graphic_eq_rounded
                                      : CupertinoIcons.waveform)
                                : (material
                                      ? Icons.music_note_rounded
                                      : CupertinoIcons.music_note),
                            key: ValueKey<bool>(playing),
                            size: 21,
                            color: material
                                ? scheme.primary
                                : const Color(0xFFFF6482),
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: MaterialMotion.reduced(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 320),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: const Offset(0, 0.25),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                            child: Text(
                              nowPlaying,
                              key: ValueKey<String>(nowPlaying),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (host) ...<Widget>[
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        _transportButton(
                          context,
                          material: material,
                          filled: false,
                          icon: material
                              ? Icons.skip_previous_rounded
                              : CupertinoIcons.backward_fill,
                          tooltip: 'Anterior',
                          onPressed: () =>
                              ref.read(hostChannelProvider).previous(),
                        ),
                        const SizedBox(width: 16),
                        _transportButton(
                          context,
                          material: material,
                          filled: true,
                          large: true,
                          icon: player.isPlaying
                              ? (material
                                    ? Icons.pause_rounded
                                    : CupertinoIcons.pause_fill)
                              : (material
                                    ? Icons.play_arrow_rounded
                                    : CupertinoIcons.play_fill),
                          tooltip: player.isPlaying ? 'Pausar' : 'Reproducir',
                          onPressed: () =>
                              ref.read(hostChannelProvider).togglePlay(),
                        ),
                        const SizedBox(width: 16),
                        _transportButton(
                          context,
                          material: material,
                          filled: false,
                          icon: material
                              ? Icons.skip_next_rounded
                              : CupertinoIcons.forward_fill,
                          tooltip: 'Siguiente',
                          onPressed: () => ref.read(hostChannelProvider).next(),
                        ),
                      ],
                    ),
                  ] else ...<Widget>[
                    const SizedBox(height: 14),
                    Text(
                      'El anfitrión controla la reproducción.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _JamReveal(
          index: 2,
          child: _box(
            material: material,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        material
                            ? Icons.groups_rounded
                            : CupertinoIcons.person_2,
                        size: 21,
                        color: material
                            ? scheme.primary
                            : const Color(0xFFFF6482),
                      ),
                      const SizedBox(width: 9),
                      Text(
                        'En la sala',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedSwitcher(
                        duration: MaterialMotion.reduced(context)
                            ? Duration.zero
                            : MaterialMotion.glyph,
                        switchInCurve: MaterialMotion.glyphCurve,
                        switchOutCurve: Curves.easeIn,
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(
                              scale: animation,
                              child: FadeTransition(
                                opacity: animation,
                                child: child,
                              ),
                            ),
                        child: Container(
                          key: ValueKey<int>(jam.members.length),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: material
                                ? scheme.primaryContainer
                                : Colors.pink.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${jam.members.length}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: material
                                  ? scheme.onPrimaryContainer
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  AnimatedSize(
                    duration: MaterialMotion.reduced(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 420),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: jam.members.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text(
                              'Todavía no se ve a nadie. Comparte el código.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          )
                        : Column(
                            children: <Widget>[
                              for (var i = 0; i < jam.members.length; i++)
                                _JamReveal(
                                  key: ValueKey<String>(
                                    'jam-member-${jam.members[i].id}',
                                  ),
                                  index: i + 1,
                                  child: _memberRow(
                                    context,
                                    jam.members[i],
                                    material,
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        _JamReveal(
          index: 3,
          child: PocoyiPressable(
            visualOnly: true,
            pressedScale: 0.97,
            borderRadius: BorderRadius.circular(28),
            child: OutlinedButton.icon(
              onPressed: () => ref.read(jamProvider.notifier).leave(),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 54),
                shape: const StadiumBorder(),
                foregroundColor: scheme.error,
                side: BorderSide(color: scheme.error.withValues(alpha: 0.45)),
                textStyle: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              icon: Icon(
                material ? Icons.logout_rounded : CupertinoIcons.xmark_circle,
                size: 21,
              ),
              label: const Text('Salir de la sala'),
            ),
          ),
        ),
      ],
    );
  }


  /// +142: cola de la sala (aparte de la personal), permiso de
  /// agregar elegido por el anfitrión y canciones de tu cola
  /// guardada para sumar a la Jam.
  Widget _jamQueueBox(BuildContext context, JamState jam, bool material) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final host = jam.role == JamRole.host;
    final controller = ref.read(jamProvider.notifier);
    final canAdd = controller.canAddToJamQueue;
    return _box(
      material: material,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  material
                      ? Icons.queue_music_rounded
                      : CupertinoIcons.music_note_list,
                  size: 21,
                  color: material
                      ? scheme.primary
                      : const Color(0xFFFF6482),
                ),
                const SizedBox(width: 9),
                Text(
                  'Cola de la sala',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Es una cola aparte: tu cola personal se guarda y vuelve cuando salgas.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (jam.jamQueue.isEmpty)
              Text(
                'Todavía no hay canciones en la cola de la sala.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              )
            else
              for (var i = 0; i < jam.jamQueue.length; i++)
                _jamTrackRow(
                  context,
                  jam.jamQueue[i],
                  material,
                  current: i == jam.jamIndex,
                ),
            const SizedBox(height: 16),
            Text(
              'Quién puede agregar canciones',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            if (host)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final option in JamAddPermission.values)
                    ChoiceChip(
                      label: Text(option.label),
                      selected: jam.addPermission == option,
                      onSelected: (_) =>
                          unawaited(controller.setAddPermission(option)),
                    ),
                ],
              )
            else
              Text(
                switch (jam.addPermission) {
                  JamAddPermission.everyone =>
                    'Todos pueden agregar canciones.',
                  JamAddPermission.selected =>
                    canAdd
                        ? 'El anfitrión te autorizó a agregar canciones.'
                        : 'Solo las personas seleccionadas por el anfitrión pueden agregar.',
                  JamAddPermission.hostOnly =>
                    'Solo el anfitrión puede agregar canciones.',
                },
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            if (host &&
                jam.addPermission == JamAddPermission.selected) ...<Widget>[
              const SizedBox(height: 10),
              for (final member in jam.members.where((m) => !m.isHost))
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(member.name),
                  subtitle: const Text('Puede agregar canciones'),
                  value: jam.selectedAdders.contains(member.id),
                  onChanged: (_) =>
                      unawaited(controller.toggleSelectedAdder(member.id)),
                ),
              if (jam.members.where((m) => !m.isHost).isEmpty)
                Text(
                  'Cuando entre alguien podrás seleccionarlo aquí.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
            if (jam.personalQueue.isNotEmpty) ...<Widget>[
              const SizedBox(height: 16),
              Text(
                'Agregar desde tu cola guardada',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              for (final track in jam.personalQueue)
                _jamTrackRow(
                  context,
                  track,
                  material,
                  trailing: IconButton.filledTonal(
                    tooltip: canAdd
                        ? 'Agregar a la cola de la sala'
                        : 'No tienes permiso para agregar',
                    onPressed: canAdd
                        ? () => unawaited(controller.addToJamQueue(track))
                        : null,
                    icon: Icon(
                      material
                          ? Icons.playlist_add_rounded
                          : CupertinoIcons.add,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _jamTrackRow(
    BuildContext context,
    PlayerTrack track,
    bool material, {
    bool current = false,
    Widget? trailing,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: <Widget>[
          Icon(
            current
                ? (material
                      ? Icons.graphic_eq_rounded
                      : CupertinoIcons.waveform)
                : (material
                      ? Icons.music_note_rounded
                      : CupertinoIcons.music_note),
            size: 20,
            color: current
                ? (material ? scheme.primary : const Color(0xFFFF6482))
                : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: current ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
                if (track.channel.isNotEmpty)
                  Text(
                    track.channel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  Widget _transportButton(
    BuildContext context, {
    required bool material,
    required bool filled,
    bool large = false,
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    final size = large ? 68.0 : 52.0;
    final glyph = MaterialGlyphSwap(
      child: Icon(icon, key: ValueKey<IconData>(icon), size: large ? 34 : 26),
    );
    return PocoyiPressable(
      visualOnly: true,
      pressedScale: 0.92,
      borderRadius: BorderRadius.circular(size / 2),
      child: SizedBox(
        width: size,
        height: size,
        child: filled
            ? IconButton.filled(
                tooltip: tooltip,
                onPressed: onPressed,
                icon: glyph,
              )
            : IconButton.filledTonal(
                tooltip: tooltip,
                onPressed: onPressed,
                icon: glyph,
              ),
      ),
    );
  }

  Widget _memberRow(BuildContext context, JamMember member, bool material) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final containers = <(Color, Color)>[
      (scheme.primaryContainer, scheme.onPrimaryContainer),
      (scheme.secondaryContainer, scheme.onSecondaryContainer),
      (scheme.tertiaryContainer, scheme.onTertiaryContainer),
    ];
    final glassColors = <Color>[
      const Color(0xFFFF6482),
      const Color(0xFFBF5AF2),
      const Color(0xFF64D2FF),
      const Color(0xFF30D158),
    ];
    final pick = member.name.hashCode.abs();
    final (bg, fg) = containers[pick % containers.length];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        radius: 21,
        backgroundColor: material
            ? bg
            : glassColors[pick % glassColors.length].withValues(alpha: 0.85),
        child: Text(
          member.name.isEmpty
              ? '?'
              : member.name.characters.first.toUpperCase(),
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: material ? fg : Colors.white,
          ),
        ),
      ),
      title: Text(
        member.name,
        style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      trailing: member.isHost
          ? Chip(
              avatar: Icon(
                material ? Icons.star_rounded : CupertinoIcons.star_fill,
                size: 16,
              ),
              label: const Text('Anfitrión'),
              visualDensity: VisualDensity.compact,
            )
          : null,
    );
  }

  Widget _errorBanner(BuildContext context, String error, bool material) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: material
            ? scheme.errorContainer
            : scheme.error.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.error.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            material
                ? Icons.error_outline_rounded
                : CupertinoIcons.exclamationmark_circle,
            color: material ? scheme.onErrorContainer : scheme.error,
            size: 21,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              error,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: material ? scheme.onErrorContainer : scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Entrada escalonada compartida por Material y vidrio: sube,
/// aparece y se asienta con un resorte suave, una sola vez por
/// montaje. Con movimiento reducido el hijo va tal cual.
class _JamReveal extends StatelessWidget {
  const _JamReveal({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MaterialMotion.reduced(context)) return child;
    final delay = 55 * index.clamp(0, 6);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: 520 + delay),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) {
        final local = ((t * (520 + delay) - delay) / 520).clamp(0.0, 1.0);
        final eased = Curves.easeOutBack.transform(local);
        return Opacity(
          opacity: local.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, 20 * (1 - eased)),
            child: Transform.scale(scale: 0.98 + 0.02 * eased, child: child),
          ),
        );
      },
      child: child,
    );
  }
}

/// Punto de «en vivo» que respira mientras la sala está
/// conectada; quieto y atenuado al conectar o con movimiento
/// reducido.
class _JamPulseDot extends StatefulWidget {
  const _JamPulseDot({required this.active});

  final bool active;

  @override
  State<_JamPulseDot> createState() => _JamPulseDotState();
}

class _JamPulseDotState extends State<_JamPulseDot>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null || MaterialMotion.reduced(context)) return;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.active
        ? const Color(0xFF30D158)
        : Theme.of(context).colorScheme.onSurfaceVariant;
    Widget dot(double t) => Container(
      width: 11,
      height: 11,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: widget.active
            ? <BoxShadow>[
                BoxShadow(
                  color: color.withValues(alpha: 0.35 + 0.3 * t),
                  blurRadius: 6 + 7 * t,
                  spreadRadius: 1 + 2.5 * t,
                ),
              ]
            : null,
      ),
    );
    final controller = _controller;
    if (controller == null || !widget.active) return dot(0);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) =>
          dot(Curves.easeInOut.transform(controller.value)),
    );
  }
}
