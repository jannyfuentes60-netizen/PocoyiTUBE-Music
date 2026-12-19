import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/media.dart';
import '../../core/providers/providers.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/pocoyi_pressable.dart';
import 'dj_ai.dart';
import 'dj_voices.dart';

/// Pantalla DJ Pocoyin IA (1.0.11+112, prueba): reproductor completo
/// fuera del shell (sin pastillas ni mini-reproductor), tipo Spotify AI DJ pero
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

class _DjAiScreenState extends ConsumerState<DjAiScreen> {
  DjQueue? _queue;
  String? _error;
  bool _loading = true;
  bool _voiceOn = true;
  bool _speaking = false;
  String _script = '';
  final Set<int> _announced = <int>{};
  // +112 sesión SIN FIN: contador de canciones y relleno continuo.
  int _playedCount = 0;
  String _lastVideoId = '';
  bool _refilling = false;
  double? _volumeBeforeDuck;
  // +112 voces grabadas: hola solo primera, luego cada 3 rolas.
  int _announcement = 0;
  DjEnvelopes? _envelopes;
  Timer? _ampTimer;
  final Stopwatch _voiceClock = Stopwatch();
  double _amp = 0;
  String _voiceKey = '';

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _ampTimer?.cancel();
    unawaited(_stopVoice(restoreVolume: true));
    super.dispose();
  }

  String get _language =>
      WidgetsBinding.instance.platformDispatcher.locale.languageCode;

  Future<void> _start() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final host = ref.read(hostChannelProvider);
      final candidates = await _loadCandidates();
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
        _script = djVoiceClip(0, _language).text;
      });
      _announced.add(1);
      _playedCount = 1;
      _announcement = 0;
      await host.playStream(
        queue.tracks.first,
        isVideo: queue.tracks.first.isVideo,
        queue: queue.tracks,
        radio: true,
        radioTitle: 'DJ Pocoyin IA',
      );
      unawaited(_speakClip(0));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'No se pudo armar la sesión: $error';
      });
    }
  }

  /// Candidatas de todas las fuentes (historial, favoritos,
  /// descargas, listas y mixes). Se reusa en el relleno sin fin.
  Future<List<DjCandidate>> _loadCandidates() async {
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

    return candidates;
  }

  /// +112 sesión infinita: cuando quedan pocas en la fila local se
  /// arma otro bloque con candidatas frescas (sin repetir títulos
  /// ya en la sesión) y se agrega; la radio infinita nativa además
  /// rellena la reproducción, así nunca hay último bloque ni cierre.
  Future<void> _refill() async {
    final queue = _queue;
    if (queue == null || _refilling) return;
    _refilling = true;
    try {
      final fresh = buildDjQueue(await _loadCandidates());
      if (!mounted || fresh.isEmpty) return;
      final known = queue.tracks.map((t) => djTitleKey(t.title)).toSet();
      final extra = fresh.tracks
          .where((t) => known.add(djTitleKey(t.title)))
          .toList();
      if (extra.isEmpty) return;
      setState(() {
        _queue = DjQueue(
          <MediaItem>[...queue.tracks, ...extra],
          <String, String>{...queue.reasons, ...fresh.reasons},
          queue.topArtists,
        );
      });
    } catch (_) {
      // Sin red el relleno reintenta en la siguiente canción; la
      // radio nativa sigue sonando, la sesión no se cierra.
    } finally {
      _refilling = false;
    }
  }

  Future<void> _speakClip(int announcement) async {
    if (!_voiceOn || _speaking) return;
    final host = ref.read(hostChannelProvider);
    final clip = djVoiceClip(announcement, _language);
    if (mounted) setState(() => _script = clip.text);
    final currentVolume = ref.read(playerStateProvider).volume;
    _volumeBeforeDuck = currentVolume;
    _speaking = true;
    _voiceKey = clip.key;
    _envelopes ??= await DjEnvelopes.load().catchError((_) => DjEnvelopes({}));
    _voiceClock
      ..reset()
      ..start();
    _ampTimer?.cancel();
    _ampTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted) return;
      setState(() {
        _amp = _envelopes?.amplitudeAt(_voiceKey, _voiceClock.elapsed) ?? 0;
      });
    });
    try {
      await host.setVolume((currentVolume * 0.25).clamp(0.05, 1.0));
      var spoken = await host.playDjVoice(clip.asset);
      if (!spoken) spoken = await host.speakDj(clip.text);
      if (!spoken && mounted) {
        setState(() {
          _script = '${clip.text}\n(La voz no está disponible.)';
        });
      }
    } finally {
      _ampTimer?.cancel();
      _voiceClock.stop();
      _speaking = false;
      if (mounted) setState(() => _amp = 0);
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
    if (state.videoId == _lastVideoId) return;
    _lastVideoId = state.videoId;
    _playedCount++;
    final index = queue.tracks.indexWhere((t) => t.id == state.videoId);
    // Relleno continuo: a 8 del final local (o si la radio nativa
    // ya puso una fuera de la fila) se arma el siguiente bloque.
    if (index < 0 || queue.tracks.length - index <= 8) {
      unawaited(_refill());
    }
    // Voz cada 3 canciones (4, 7, 10...), hola no se repite,
    // sin último bloque ni cierre: sesión infinita.
    if (!djVoiceDue(_playedCount)) return;
    if (!_announced.add(_playedCount)) return;
    _announcement++;
    unawaited(_speakClip(_announcement));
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
        : djUpcoming(queue, currentIndex);

    // +112: reproductor completo. Fondo = portada difuminada a
    // pantalla completa con velo oscuro, como un reproductor de
    // verdad; nada de pastillas del shell (ruta /dj raíz).
    return Scaffold(
      backgroundColor: const Color(0xFF06121F),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (player.thumbnailUrl != null)
            ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 48, sigmaY: 48),
              child: CoverImage(
                url: player.thumbnailUrl,
                width: double.infinity,
                height: double.infinity,
              ),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  Color(0x6606121F),
                  Color(0xB306121F),
                  Color(0xF206121F),
                ],
              ),
            ),
          ),
          SafeArea(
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
                    // Bola verde Pocoyin: grande/chiquita según la
                    // amplitud real de la voz grabada; al terminar,
                    // la portada en el mismo reproductor normal.
                    SizedBox(
                      width: 252,
                      height: 252,
                      child: Center(
                        child: _speaking
                            ? Container(
                                width: 150 + _amp * 90,
                                height: 150 + _amp * 90,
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
                                      color: const Color(0xFF00E676)
                                          .withValues(alpha: 0.35 + _amp * 0.4),
                                      blurRadius: 30 + _amp * 50,
                                      spreadRadius: _amp * 18,
                                    ),
                                  ],
                                ),
                              )
                            : ClipRRect(
                                borderRadius: BorderRadius.circular(32),
                                child: player.thumbnailUrl == null
                                    ? const ColoredBox(
                                        color: Color(0xFF12325E),
                                        child: Icon(
                                          CupertinoIcons.waveform,
                                          color: Colors.white,
                                          size: 72,
                                        ),
                                      )
                                    : CoverImage(
                                        url: player.thumbnailUrl,
                                        width: 252,
                                        height: 252,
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
                      djCleanArtist(player.channel),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 16,
                      ),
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
                  if (!_loading && _error == null) ...<Widget>[
                    _DjSeekBar(player: player),
                    const SizedBox(height: 8),
                  ],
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
        ],
      ),
    );
  }
}

/// Barra de progreso del reproductor DJ (tocar para buscar).
class _DjSeekBar extends ConsumerWidget {
  const _DjSeekBar({required this.player});
  final PlayerState player;

  static String _fmt(int ms) {
    final total = ms ~/ 1000;
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final duration = player.durationMs;
    final fraction = duration <= 0
        ? 0.0
        : (player.positionMs / duration).clamp(0.0, 1.0);
    return Column(
      children: <Widget>[
        LayoutBuilder(
          builder: (context, constraints) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) {
              if (duration <= 0) return;
              final ratio = (details.localPosition.dx / constraints.maxWidth)
                  .clamp(0.0, 1.0);
              unawaited(
                ref
                    .read(hostChannelProvider)
                    .seekTo((duration * ratio).round()),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: fraction,
                  minHeight: 5,
                  backgroundColor: Colors.white24,
                  valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              ),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              _fmt(player.positionMs),
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
            Text(
              _fmt(duration),
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
          ],
        ),
      ],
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
        // +112: ruta raíz /dj fuera del shell, como /player.
        onTap: () => context.push('/dj'),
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
