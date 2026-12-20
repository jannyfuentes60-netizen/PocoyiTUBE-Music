import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/media.dart';
import '../../core/providers/providers.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/pocoyi_pressable.dart';
import 'dj_ai.dart';
import 'dj_voices.dart';
import '../../widgets/pocoyi_icon.dart';

/// DJ Pocoyin IA +114: NO hay pantalla DJ separada. La sesión vive
/// en el reproductor normal de siempre: DJ Pocoyin IA aparece como
/// una pista más en la fila (A continuación) y en el reproductor
/// (título + bola verde que pulsa según la voz), pero no es una
/// canción: al terminar de hablar sigue la canción normal en el
/// mismo reproductor. Hola solo la primera vez, luego una voz cada
/// 3 canciones, sesión infinita con la radio existente de relleno.
class DjSessionState {
  const DjSessionState({
    this.active = false,
    this.starting = false,
    this.speaking = false,
    this.amplitude = 0,
    this.script = '',
    this.playedCount = 0,
  });

  final bool active;
  final bool starting;

  /// Pocoyin está hablando: el reproductor normal lo muestra como
  /// la pista actual (bola verde en vez de portada).
  final bool speaking;
  final double amplitude;
  final String script;

  /// Canciones que van en la sesión (1 = la primera). La voz toca
  /// en 1 (hola), 4, 7, 10... sin fin.
  final int playedCount;

  DjSessionState copyWith({
    bool? active,
    bool? starting,
    bool? speaking,
    double? amplitude,
    String? script,
    int? playedCount,
  }) => DjSessionState(
    active: active ?? this.active,
    starting: starting ?? this.starting,
    speaking: speaking ?? this.speaking,
    amplitude: amplitude ?? this.amplitude,
    script: script ?? this.script,
    playedCount: playedCount ?? this.playedCount,
  );
}

/// Posiciones (índice en la lista de siguientes) antes de las que
/// va una fila DJ Pocoyin IA en A continuación: la voz toca antes
/// de las canciones 4, 7, 10... de la sesión. Pura, para probarla.
List<int> djRowPositions(int playedCount, int upcomingCount) {
  final positions = <int>[];
  for (var i = 0; i < upcomingCount; i++) {
    final songNumber = playedCount + 1 + i;
    if (songNumber > 1 && djVoiceDue(songNumber)) positions.add(i);
  }
  return positions;
}

class DjSessionNotifier extends Notifier<DjSessionState> {
  int _announcement = 0;
  String _lastVideoId = '';
  String _language = 'es';
  double? _volumeBeforeDuck;
  DjEnvelopes? _envelopes;
  Timer? _ampTimer;
  final Stopwatch _voiceClock = Stopwatch();
  String _voiceKey = '';
  final Set<int> _announced = <int>{};

  @override
  DjSessionState build() {
    ref.listen(playerStateProvider, (_, next) => _onPlayerChanged(next));
    ref.onDispose(() => _ampTimer?.cancel());
    return const DjSessionState();
  }

  /// Arranca la sesión en el reproductor normal. Devuelve error
  /// legible o null si ya suena (la UI abre /player).
  Future<String?> start(String languageCode) async {
    if (state.starting) return null;
    _language = languageCode;
    state = state.copyWith(starting: true);
    try {
      final host = ref.read(hostChannelProvider);
      final queue = buildDjQueue(await _loadCandidates());
      if (queue.isEmpty) {
        state = state.copyWith(starting: false);
        return 'Todavía no hay historial ni mixes para armar tu sesión. '
            'Escucha algunas canciones y vuelve.';
      }
      _announcement = 0;
      _announced
        ..clear()
        ..add(1);
      _lastVideoId = queue.tracks.first.id;
      state = DjSessionState(
        active: true,
        script: djVoiceClip(0, _language).text,
        playedCount: 1,
      );
      await host.playStream(
        queue.tracks.first,
        isVideo: queue.tracks.first.isVideo,
        queue: queue.tracks,
        radio: true,
        radioTitle: 'DJ Pocoyin IA',
      );
      unawaited(_speakClip(0));
      return null;
    } catch (error) {
      state = const DjSessionState();
      return 'No se pudo armar la sesión: $error';
    }
  }

  Future<List<DjCandidate>> _loadCandidates() async {
    final host = ref.read(hostChannelProvider);
    final candidates = <DjCandidate>[];
    final sections = await host.getHomeSections().timeout(
      const Duration(seconds: 20),
      onTimeout: () => const <HomeSection>[],
    );
    for (final section in sections) {
      final weight = switch (section.kind) {
        'recentlyPlayed' => 5.0,
        'topPicks' => 3.0,
        'quickPlay' => 2.5,
        _ => 1.5,
      };
      final source = section.kind == 'recentlyPlayed' ? 'historial' : 'mix';
      for (final item in section.items.where((i) => i.isSong)) {
        candidates.add(DjCandidate(item, source: source, weight: weight));
      }
    }
    final library = ref.read(userLibraryProvider);
    for (final item in library.favorites) {
      candidates.add(DjCandidate(item, source: 'favoritos', weight: 6));
    }
    for (final playlist in library.playlists) {
      for (final item in playlist.tracks) {
        candidates.add(DjCandidate(item, source: 'listas', weight: 3));
      }
    }
    final downloads = ref.read(downloadCatalogProvider);
    for (final entry in downloads.where((d) => d.status == 'COMPLETED')) {
      candidates.add(
        DjCandidate(entry.toMediaItem(), source: 'descargas', weight: 4),
      );
    }
    try {
      final mixes = await host.getRadioMixes().timeout(
        const Duration(seconds: 20),
      );
      final trackLists = await Future.wait(
        mixes
            .take(4)
            .map(
              (mix) => host
                  .getRadioTracks(mix.item)
                  .timeout(
                    const Duration(seconds: 15),
                    onTimeout: () => const <MediaItem>[],
                  )
                  .catchError((_) => const <MediaItem>[]),
            ),
      );
      for (final tracks in trackLists) {
        for (final item in tracks.take(15)) {
          candidates.add(DjCandidate(item, source: 'mix', weight: 3.5));
        }
      }
    } catch (_) {
      // Sin mixes el DJ sigue con lo local.
    }
    return candidates;
  }

  void _onPlayerChanged(PlayerState player) {
    if (!state.active || player.videoId.isEmpty) return;
    // El usuario puso otra cosa: la sesión DJ se apaga sola.
    if (!player.radioActive && player.videoId != _lastVideoId) {
      unawaited(stop());
      return;
    }
    if (player.videoId == _lastVideoId) return;
    _lastVideoId = player.videoId;
    final played = state.playedCount + 1;
    state = state.copyWith(playedCount: played);
    if (!djVoiceDue(played) || !_announced.add(played)) return;
    _announcement++;
    unawaited(_speakClip(_announcement));
  }

  Future<void> _speakClip(int announcement) async {
    if (state.speaking) return;
    final host = ref.read(hostChannelProvider);
    final clip = djVoiceClip(announcement, _language);
    final currentVolume = ref.read(playerStateProvider).volume;
    _volumeBeforeDuck = currentVolume;
    _voiceKey = clip.key;
    state = state.copyWith(speaking: true, script: clip.text, amplitude: 0);
    _envelopes ??= await DjEnvelopes.load().catchError((_) => DjEnvelopes({}));
    _voiceClock
      ..reset()
      ..start();
    _ampTimer?.cancel();
    _ampTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      state = state.copyWith(
        amplitude: _envelopes?.amplitudeAt(_voiceKey, _voiceClock.elapsed) ?? 0,
      );
    });
    try {
      await host.setVolume((currentVolume * 0.25).clamp(0.05, 1.0));
      var spoken = await host.playDjVoice(clip.asset);
      if (!spoken) spoken = await host.speakDj(clip.text);
    } finally {
      _ampTimer?.cancel();
      _voiceClock.stop();
      state = state.copyWith(speaking: false, amplitude: 0);
      final restore = _volumeBeforeDuck;
      _volumeBeforeDuck = null;
      if (restore != null) await host.setVolume(restore);
    }
  }

  Future<void> stop() async {
    _ampTimer?.cancel();
    final host = ref.read(hostChannelProvider);
    await host.stopDjVoice();
    final restore = _volumeBeforeDuck;
    _volumeBeforeDuck = null;
    if (restore != null) await host.setVolume(restore);
    state = const DjSessionState();
  }
}

final djSessionProvider = NotifierProvider<DjSessionNotifier, DjSessionState>(
  DjSessionNotifier.new,
);

/// Bola verde de Pocoyin: crece/encoge según la amplitud real de
/// la voz grabada. Va en el reproductor normal, en el lugar de la
/// portada, mientras habla.
class DjOrb extends StatelessWidget {
  const DjOrb({super.key, required this.amplitude, this.baseSize = 150});
  final double amplitude;
  final double baseSize;

  @override
  Widget build(BuildContext context) {
    final amp = amplitude.clamp(0.0, 1.0);
    final size = baseSize + amp * baseSize * 0.6;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          colors: <Color>[
            Color(0xFF7CFFB2),
            Color(0xFF00C853),
            Color(0xFF007A33),
          ],
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF00E676).withValues(alpha: 0.35 + amp * 0.4),
            blurRadius: 30 + amp * 50,
            spreadRadius: amp * 18,
          ),
        ],
      ),
    );
  }
}

/// Entrada visible del DJ Pocoyin IA (tarjeta de vidrio en Radio).
/// +114: arranca la sesión y abre el reproductor NORMAL (/player),
/// nada de pantalla DJ separada.
class DjAiEntryCard extends ConsumerWidget {
  const DjAiEntryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final starting = ref.watch(djSessionProvider.select((s) => s.starting));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      child: PocoyiPressable(
        onTap: () async {
          final language =
              WidgetsBinding.instance.platformDispatcher.locale.languageCode;
          final error = await ref
              .read(djSessionProvider.notifier)
              .start(language);
          if (!context.mounted) return;
          if (error != null) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(error)));
            return;
          }
          context.push('/player');
        },
        child: MornyeGlassPanel.overlay(
          radius: 28,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: <Widget>[
                if (starting)
                  const CupertinoActivityIndicator(radius: 16)
                else
                  const PocoyiIcon(CupertinoIcons.waveform, size: 36),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'DJ Pocoyin IA',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Música según tu historial y tus gustos, '
                        'presentada con voz.',
                        style: TextStyle(fontSize: 14),
                      ),
                    ],
                  ),
                ),
                const PocoyiIcon(CupertinoIcons.chevron_forward, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
