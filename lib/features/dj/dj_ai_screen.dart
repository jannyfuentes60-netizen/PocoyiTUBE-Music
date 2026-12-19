import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/media.dart';
import '../../core/providers/providers.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/pocoyi_pressable.dart';
import 'dj_ai.dart';

/// Pantalla DJ Pocoyin IA (1.0.11+111, prueba), tipo Spotify AI DJ pero
/// con vidrio Mornye y sin API pagada: la fila sale del historial
/// local, favoritos, descargas, listas propias y los mixes de la
/// cuenta; la voz es el TTS del teléfono y baja la música mientras
/// presenta (ducking), sin taparla. La reproducción usa la radio
/// infinita existente como relleno, así AutoMix sigue igual.
class DjAiScreen extends ConsumerStatefulWidget {
  const DjAiScreen({super.key});

  @override
  ConsumerState<DjAiScreen> createState() => _DjAiScreenState();
}

class _DjAiScreenState extends ConsumerState<DjAiScreen>
    with SingleTickerProviderStateMixin {
  DjQueue? _queue;
  String? _error;
  bool _loading = true;
  bool _voiceOn = true;
  bool _speaking = false;
  String _script = '';
  final Set<int> _announced = <int>{};
  double? _volumeBeforeDuck;
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _pulse.dispose();
    unawaited(_stopVoice(restoreVolume: true));
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final host = ref.read(hostChannelProvider);
      final candidates = <DjCandidate>[];

      // Historial y gustos del inicio (cuenta si hay sesión).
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

      // Favoritos y listas propias (biblioteca local).
      final library = ref.read(userLibraryProvider);
      for (final item in library.favorites) {
        candidates.add(DjCandidate(item, source: 'favoritos', weight: 6));
      }
      for (final playlist in library.playlists) {
        for (final item in playlist.tracks) {
          candidates.add(DjCandidate(item, source: 'listas', weight: 3));
        }
      }

      // Descargas completadas.
      final downloads = ref.read(downloadCatalogProvider);
      for (final entry in downloads.where((d) => d.status == 'COMPLETED')) {
        candidates.add(
          DjCandidate(entry.toMediaItem(), source: 'descargas', weight: 4),
        );
      }

      // Mixes de la cuenta: canciones reales de los primeros mixes.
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
        // Sin mixes (sin sesión/red) el DJ sigue con lo local.
      }

      final queue = buildDjQueue(candidates);
      if (!mounted) return;
      if (queue.isEmpty) {
        setState(() {
          _loading = false;
          _error =
              'Todavía no hay historial ni mixes para armar tu sesión. '
              'Escucha algunas canciones y vuelve.';
        });
        return;
      }
      setState(() {
        _queue = queue;
        _loading = false;
        _script = djIntroScript(queue);
      });
      _announced.add(0);
      await host.playStream(
        queue.tracks.first,
        isVideo: queue.tracks.first.isVideo,
        queue: queue.tracks,
        radio: true,
        radioTitle: 'DJ Pocoyin IA',
      );
      unawaited(_speak(_script));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'No se pudo armar la sesión: $error';
      });
    }
  }

  Future<void> _speak(String text) async {
    if (!_voiceOn || text.trim().isEmpty || _speaking) return;
    final host = ref.read(hostChannelProvider);
    final currentVolume = ref.read(playerStateProvider).volume;
    _volumeBeforeDuck = currentVolume;
    _speaking = true;
    try {
      // Ducking: la música baja mientras el DJ presenta, no se tapa.
      await host.setVolume((currentVolume * 0.25).clamp(0.05, 1.0));
      final spoken = await host.speakDj(text);
      if (!spoken && mounted) {
        setState(() {
          _script = '$text\n(La voz del teléfono no está disponible.)';
        });
      }
    } finally {
      _speaking = false;
      final restore = _volumeBeforeDuck;
      _volumeBeforeDuck = null;
      if (restore != null) await host.setVolume(restore);
    }
  }

  Future<void> _stopVoice({required bool restoreVolume}) async {
    final host = ref.read(hostChannelProvider);
    await host.stopDjVoice();
    _speaking = false;
    final restore = _volumeBeforeDuck;
    _volumeBeforeDuck = null;
    if (restoreVolume && restore != null) {
      await host.setVolume(restore);
    }
  }

  void _onPlayerChanged(PlayerState state) {
    final queue = _queue;
    if (queue == null || state.videoId.isEmpty) return;
    final index = queue.tracks.indexWhere((t) => t.id == state.videoId);
    if (index <= 0 || index % 4 != 0 || _announced.contains(index)) return;
    _announced.add(index);
    final script = djBlockScript(queue, index);
    if (mounted) setState(() => _script = script);
    unawaited(_speak(script));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playerStateProvider, (_, next) => _onPlayerChanged(next));
    final player = ref.watch(playerStateProvider);
    final queue = _queue;
    final currentIndex = queue == null
        ? -1
        : queue.tracks.indexWhere((t) => t.id == player.videoId);
    final upcoming = queue == null
        ? const <MediaItem>[]
        : queue.tracks.skip(currentIndex < 0 ? 1 : currentIndex + 1).take(5);

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xFF0B3D91), Color(0xFF06121F)],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    PocoyiPressable(
                      onTap: () {
                        unawaited(_stopVoice(restoreVolume: true));
                        Navigator.of(context).pop();
                      },
                      child: const Icon(
                        CupertinoIcons.chevron_down,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                    const Expanded(
                      child: Text(
                        'DJ Pocoyin IA',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    PocoyiPressable(
                      onTap: () {
                        setState(() => _voiceOn = !_voiceOn);
                        if (!_voiceOn) {
                          unawaited(_stopVoice(restoreVolume: true));
                        }
                      },
                      child: Icon(
                        _voiceOn
                            ? CupertinoIcons.speaker_2_fill
                            : CupertinoIcons.speaker_slash_fill,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                if (_loading) ...<Widget>[
                  const CupertinoActivityIndicator(
                    radius: 16,
                    color: Colors.white,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Armando tu sesión con tu historial y tus gustos…',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 15),
                  ),
                ] else if (_error != null) ...<Widget>[
                  const Icon(
                    CupertinoIcons.music_note_list,
                    color: Colors.white70,
                    size: 52,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                  ),
                  const SizedBox(height: 20),
                  CupertinoButton.filled(
                    onPressed: () => unawaited(_start()),
                    child: const Text('Reintentar'),
                  ),
                ] else ...<Widget>[
                  AnimatedBuilder(
                    animation: _pulse,
                    builder: (context, child) {
                      final scale = player.isPlaying
                          ? 1 + _pulse.value * 0.06
                          : 1.0;
                      return Transform.scale(scale: scale, child: child);
                    },
                    child: Container(
                      width: 190,
                      height: 190,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFF2EE66B),
                          width: 10,
                        ),
                      ),
                      child: ClipOval(
                        child: player.thumbnailUrl == null
                            ? const Icon(
                                CupertinoIcons.waveform,
                                color: Colors.white,
                                size: 64,
                              )
                            : CoverImage(
                                url: player.thumbnailUrl,
                                width: 190,
                                height: 190,
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    player.title ?? queue!.tracks.first.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    player.channel ?? '',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                  const SizedBox(height: 18),
                  MornyeGlassPanel.overlay(
                    radius: 24,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _script,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ),
                  if (upcoming.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 14),
                    Text(
                      'Sigue: ${upcoming.map((t) => t.title).join(' · ')}',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
                const Spacer(),
                if (!_loading && _error == null)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      PocoyiPressable(
                        onTap: () {
                          unawaited(_stopVoice(restoreVolume: true));
                          Navigator.of(context).pop();
                        },
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'Salir',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 28),
                      PocoyiPressable(
                        onTap: () => unawaited(
                          ref.read(hostChannelProvider).togglePlay(),
                        ),
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            player.isPlaying
                                ? CupertinoIcons.pause_fill
                                : CupertinoIcons.play_fill,
                            color: Colors.black,
                            size: 34,
                          ),
                        ),
                      ),
                      const SizedBox(width: 28),
                      PocoyiPressable(
                        onTap: () =>
                            unawaited(ref.read(hostChannelProvider).next()),
                        child: const Icon(
                          CupertinoIcons.forward_fill,
                          color: Colors.white,
                          size: 34,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Entrada visible del DJ Pocoyin IA (tarjeta de vidrio en Radio).
class DjAiEntryCard extends StatelessWidget {
  const DjAiEntryCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      child: PocoyiPressable(
        onTap: () => Navigator.of(context)
            .push(CupertinoPageRoute<void>(builder: (_) => const DjAiScreen())),
        child: MornyeGlassPanel.overlay(
          radius: 28,
          child: const Padding(
            padding: EdgeInsets.all(18),
            child: Row(
              children: <Widget>[
                Icon(CupertinoIcons.waveform, size: 36),
                SizedBox(width: 14),
                Expanded(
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
                Icon(CupertinoIcons.chevron_forward, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
