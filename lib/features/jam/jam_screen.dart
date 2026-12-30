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

/// Jam +138: escuchar con amigos en salas en tiempo real.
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
  });
  final JamRole role;
  final String code;
  final List<JamMember> members;
  final bool connected;
  final bool busy;
  final String? error;
  final String? hostTrackTitle;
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
  }) => JamState(
    role: role ?? this.role,
    code: code ?? this.code,
    members: members ?? this.members,
    connected: connected ?? this.connected,
    busy: busy ?? this.busy,
    error: clearError ? null : (error ?? this.error),
    hostTrackTitle: hostTrackTitle ?? this.hostTrackTitle,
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

  @override
  JamState build() {
    ref.listen<PlayerState>(playerStateProvider, (previous, next) {
      if (state.role == JamRole.host && state.connected) {
        final signature =
            '${next.videoId}|${next.isPlaying}|${next.currentIndex}';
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
      await _leaveInternal();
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
          .onBroadcast(
            event: 'sync_request',
            callback: (_) {
              if (state.role == JamRole.host) {
                unawaited(_broadcastState(ref.read(playerStateProvider)));
              }
            },
          )
          .onPresenceSync((_) => _refreshMembers())
          .onPresenceJoin((_) => _refreshMembers())
          .onPresenceLeave((_) => _refreshMembers())
          .subscribe((status, error) async {
            if (status == RealtimeSubscribeStatus.subscribed) {
              await channel.track(<String, dynamic>{
                'id': _clientId,
                'name': _name,
                'host': role == JamRole.host,
              });
              state = state.copyWith(connected: true, busy: false);
              _refreshMembers();
              if (role == JamRole.host) {
                _lastSignature = '';
                await _broadcastState(ref.read(playerStateProvider));
                _heartbeat?.cancel();
                _heartbeat = Timer.periodic(const Duration(seconds: 2), (_) {
                  unawaited(_broadcastState(ref.read(playerStateProvider)));
                });
              } else {
                await channel.sendBroadcastMessage(
                  event: 'sync_request',
                  payload: <String, dynamic>{'from': _clientId},
                );
              }
            } else if (status == RealtimeSubscribeStatus.channelError ||
                status == RealtimeSubscribeStatus.timedOut) {
              state = state.copyWith(
                connected: false,
                busy: false,
                error: 'No se pudo conectar con la sala. Revisa tu conexión.',
              );
            }
          });
      state = JamState(role: role, code: code, busy: true);
    } catch (_) {
      state = state.copyWith(
        busy: false,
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
  }

  Future<void> _broadcastState(PlayerState player) async {
    final channel = _channel;
    if (channel == null || state.role != JamRole.host) return;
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
        'sentAt': DateTime.now().millisecondsSinceEpoch,
      },
    );
  }

  Future<void> _onHostState(Map<String, dynamic> payload) async {
    if (state.role != JamRole.guest || _applying) return;
    final videoId = payload['videoId'] as String? ?? '';
    final title = payload['title'] as String?;
    state = state.copyWith(hostTrackTitle: title);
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
        final queue = ((payload['queue'] as List<dynamic>?) ?? const [])
            .whereType<Map<dynamic, dynamic>>()
            .map(
              (e) => PlayerTrack.fromJson(
                e.map((k, v) => MapEntry(k.toString(), v)),
              ).toMediaItem(),
            )
            .where((m) => m.id.isNotEmpty)
            .toList();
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

  Future<void> leave() async {
    await _leaveInternal();
    state = const JamState();
  }

  Future<void> _leaveInternal() async {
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

class JamScreen extends ConsumerStatefulWidget {
  const JamScreen({super.key});
  @override
  ConsumerState<JamScreen> createState() => _JamScreenState();
}

class _JamScreenState extends ConsumerState<JamScreen> {
  final _nameController = TextEditingController();
  final _codeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_loadName());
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
    _nameController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final jam = ref.watch(jamProvider);
    final player = ref.watch(playerStateProvider);
    final material =
        ref.watch(designStyleProvider) == DesignStyle.materialExpressive;
    final theme = Theme.of(context);
    Widget box(Widget child) => material
        ? MaterialGroupedBox(margin: EdgeInsets.zero, child: child)
        : Container(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.45,
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
              ),
            ),
            child: child,
          );
    return Scaffold(
      appBar: AppBar(title: const Text('Jam')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 140),
        children: <Widget>[
          Text(
            'Escucha con amigos',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            jam.inRoom
                ? (jam.role == JamRole.host
                      ? 'Eres el anfitrión: lo que reproduzcas suena para todos.'
                      : 'Estás siguiendo al anfitrión en tiempo real.')
                : 'Crea una sala y comparte el código, o únete con el código de un amigo.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          if (!jam.inRoom) ...<Widget>[
            box(
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    TextField(
                      controller: _nameController,
                      decoration: const InputDecoration(
                        labelText: 'Tu nombre en la sala',
                        prefixIcon: Icon(CupertinoIcons.person),
                      ),
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: jam.busy
                          ? null
                          : () async {
                              await _saveName();
                              await ref
                                  .read(jamProvider.notifier)
                                  .createRoom(_nameController.text);
                            },
                      icon: const Icon(CupertinoIcons.person_2),
                      label: const Text('Crear sala'),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _codeController,
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 6,
                      decoration: const InputDecoration(
                        labelText: 'Código de la sala',
                        prefixIcon: Icon(CupertinoIcons.number),
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: jam.busy
                          ? null
                          : () async {
                              await _saveName();
                              await ref
                                  .read(jamProvider.notifier)
                                  .joinRoom(
                                    _codeController.text,
                                    _nameController.text,
                                  );
                            },
                      icon: const Icon(CupertinoIcons.arrow_right_circle),
                      label: const Text('Unirse a la sala'),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...<Widget>[
            box(
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          jam.connected
                              ? CupertinoIcons.dot_radiowaves_left_right
                              : CupertinoIcons.clock,
                          color: jam.connected
                              ? const Color(0xFF30D158)
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          jam.connected ? 'Sala en vivo' : 'Conectando…',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Copiar código',
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: jam.code),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Código copiado')),
                              );
                            }
                          },
                          icon: const Icon(CupertinoIcons.doc_on_doc),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      jam.code,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.displayMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                        letterSpacing: 8,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      jam.role == JamRole.host
                          ? (player.title == null || player.title!.isEmpty
                                ? 'Reproduce una canción y sonará para todos.'
                                : 'Sonando para todos: ${player.title}')
                          : (jam.hostTrackTitle == null ||
                                    jam.hostTrackTitle!.isEmpty
                                ? 'Esperando a que el anfitrión reproduzca algo.'
                                : 'El anfitrión está escuchando: ${jam.hostTrackTitle}'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (jam.role == JamRole.host) ...<Widget>[
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          IconButton.filledTonal(
                            onPressed: () =>
                                ref.read(hostChannelProvider).previous(),
                            icon: const Icon(CupertinoIcons.backward_fill),
                          ),
                          const SizedBox(width: 12),
                          IconButton.filled(
                            onPressed: () =>
                                ref.read(hostChannelProvider).togglePlay(),
                            icon: Icon(
                              player.isPlaying
                                  ? CupertinoIcons.pause_fill
                                  : CupertinoIcons.play_fill,
                            ),
                          ),
                          const SizedBox(width: 12),
                          IconButton.filledTonal(
                            onPressed: () =>
                                ref.read(hostChannelProvider).next(),
                            icon: const Icon(CupertinoIcons.forward_fill),
                          ),
                        ],
                      ),
                    ] else ...<Widget>[
                      const SizedBox(height: 12),
                      Text(
                        'El anfitrión controla la reproducción.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            box(
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'En la sala (${jam.members.length})',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (jam.members.isEmpty)
                      const Text(
                        'Todavía no se ve a nadie. Comparte el código.',
                      )
                    else
                      for (final member in jam.members)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            child: Text(
                              member.name.isEmpty
                                  ? '?'
                                  : member.name.characters.first.toUpperCase(),
                            ),
                          ),
                          title: Text(member.name),
                          trailing: member.isHost
                              ? const Chip(label: Text('Anfitrión'))
                              : null,
                        ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => ref.read(jamProvider.notifier).leave(),
              icon: const Icon(CupertinoIcons.xmark_circle),
              label: const Text('Salir de la sala'),
            ),
          ],
          if (jam.error != null) ...<Widget>[
            const SizedBox(height: 16),
            Text(jam.error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
        ],
      ),
    );
  }
}
