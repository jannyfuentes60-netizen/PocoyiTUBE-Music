import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/media.dart';
import '../providers/providers.dart';

/// Temporizador de apagado (1.0.13+126, prueba local).
///
/// Vive a nivel app, no dentro de la pantalla del reproductor: el
/// temporizador anterior era un `Timer` del State del reproductor y
/// se cancelaba al minimizarlo. Aquí el provider no es autoDispose,
/// así que cerrar el reproductor o cambiar de pestaña no lo mata.
///
/// Solo pausa al terminar (host `pausePlayback`): no detiene ni
/// limpia la cola y no toca la ruta de audio, AutoMix ni lossless.
enum SleepTimerMode { off, duration, endOfTrack }

/// Opciones de minutos que ofrece la hoja del reproductor.
const sleepTimerMinuteOptions = <int>[5, 10, 15, 30, 45, 60];

class SleepTimerState {
  const SleepTimerState({
    this.mode = SleepTimerMode.off,
    this.minutes,
    this.remaining,
  });

  final SleepTimerMode mode;

  /// Minutos elegidos cuando [mode] es duration (para marcar la
  /// opción en la hoja); null en los demás modos.
  final int? minutes;

  /// Tiempo que falta, actualizado cada segundo mientras está
  /// activo. Null apagado, o en «al terminar la canción» cuando la
  /// duración de la canción aún no se conoce.
  final Duration? remaining;

  bool get isActive => mode != SleepTimerMode.off;

  /// Segundos restantes redondeando hacia arriba: al activar
  /// 5 minutos se ve 5:00, no 4:59.
  int? get remainingSeconds {
    final value = remaining;
    if (value == null) return null;
    if (value <= Duration.zero) return 0;
    return (value.inMilliseconds + 999) ~/ 1000;
  }

  /// Cuenta regresiva m:ss (h:mm:ss si pasa de una hora).
  String? get remainingLabel {
    final seconds = remainingSeconds;
    if (seconds == null) return null;
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final rest = (seconds % 60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:$rest';
    }
    return '$minutes:$rest';
  }
}

/// Lógica pura del temporizador, sin Flutter ni reloj real: el
/// provider le pasa la hora y el estado del reproductor, y los
/// tests la ejercitan con un reloj falso.
class SleepTimerEngine {
  SleepTimerEngine({required this.now, required this.onFire});

  final DateTime Function() now;

  /// Se llama una sola vez cuando el temporizador llega a su fin.
  final void Function() onFire;

  SleepTimerMode _mode = SleepTimerMode.off;
  int? _minutes;
  DateTime? _endsAt;
  String? _targetTrack;
  Duration? _lastTrackRemaining;
  DateTime? _expectedTrackEndAt;
  PlayerState? _lastPlayer;

  SleepTimerState get state =>
      SleepTimerState(mode: _mode, minutes: _minutes, remaining: _remaining());

  bool get isActive => _mode != SleepTimerMode.off;

  Duration? _remaining() {
    switch (_mode) {
      case SleepTimerMode.off:
        return null;
      case SleepTimerMode.duration:
        final endsAt = _endsAt;
        if (endsAt == null) return null;
        final left = endsAt.difference(now());
        return left.isNegative ? Duration.zero : left;
      case SleepTimerMode.endOfTrack:
        final player = _lastPlayer;
        if (player == null) return _lastTrackRemaining;
        return _trackRemaining(player) ?? _lastTrackRemaining;
    }
  }

  /// Cuenta de reloj: corre aunque la música se pause a mano, como
  /// en cualquier temporizador de apagado.
  void armDuration(Duration duration, {int? minutes}) {
    _mode = SleepTimerMode.duration;
    _minutes = minutes;
    _endsAt = now().add(duration);
    _targetTrack = null;
    _lastTrackRemaining = null;
    _expectedTrackEndAt = null;
  }

  /// Pausa cuando termine la canción actual. Si la persona salta a
  /// otra canción antes del final, el temporizador se pasa a esa
  /// canción; si la canción termina sola (o se repite), pausa.
  void armEndOfTrack(PlayerState player) {
    _mode = SleepTimerMode.endOfTrack;
    _minutes = null;
    _endsAt = null;
    // Sin canción cargada todavía: se adopta la primera que suene.
    _targetTrack = player.hasTrack ? _trackIdentity(player) : null;
    _lastPlayer = player;
    _lastTrackRemaining = _trackRemaining(player);
    _expectedTrackEndAt = _expectedEnd(player);
  }

  void cancel() {
    _mode = SleepTimerMode.off;
    _minutes = null;
    _endsAt = null;
    _targetTrack = null;
    _lastTrackRemaining = null;
    _expectedTrackEndAt = null;
  }

  /// Revisión periódica (el provider la llama cada 500 ms mientras
  /// está activo).
  void tick() {
    switch (_mode) {
      case SleepTimerMode.off:
        return;
      case SleepTimerMode.duration:
        final endsAt = _endsAt;
        if (endsAt != null && !now().isBefore(endsAt)) _fire();
      case SleepTimerMode.endOfTrack:
        final expected = _expectedTrackEndAt;
        final player = _lastPlayer;
        if (expected == null || player == null) return;
        // En pausa o cargando la canción no está terminando: el
        // fin esperado se recalcula con cada estado nuevo y la
        // cuenta se queda quieta, no pausa de golpe al reanudar.
        if (!player.isPlaying || player.isBuffering) return;
        if (!now().isBefore(expected)) _fire();
    }
  }

  void onPlayerState(PlayerState player) {
    if (_mode != SleepTimerMode.endOfTrack) {
      _lastPlayer = player;
      return;
    }
    final previousRemaining = _lastTrackRemaining;
    _lastPlayer = player;
    if (!player.hasTrack) {
      // La cola se detuvo/limpió: ya no hay canción que esperar.
      // Si aún no se adoptaba ninguna, se sigue esperando.
      if (_targetTrack != null) _fire();
      return;
    }
    if (_targetTrack == null) {
      _targetTrack = _trackIdentity(player);
      _lastTrackRemaining = _trackRemaining(player);
      _expectedTrackEndAt = _expectedEnd(player);
      return;
    }
    final identity = _trackIdentity(player);
    if (identity != _targetTrack) {
      // Cambio de canción lejos del final = salto manual: el
      // temporizador se pasa a la canción nueva. Cambio pegado al
      // final = la canción terminó sola: pausa.
      if (previousRemaining != null &&
          previousRemaining > const Duration(seconds: 3)) {
        _targetTrack = identity;
        _lastTrackRemaining = _trackRemaining(player);
        _expectedTrackEndAt = _expectedEnd(player);
      } else {
        _fire();
      }
      return;
    }
    final remaining = _trackRemaining(player);
    if (remaining != null &&
        previousRemaining != null &&
        previousRemaining <= const Duration(seconds: 3) &&
        remaining > previousRemaining + const Duration(seconds: 5)) {
      // Misma canción y la posición regresó al inicio pegado al
      // final: repetición de una canción. Pausa en vez de dejarla
      // sonar otra vuelta completa.
      _fire();
      return;
    }
    _lastTrackRemaining = remaining ?? _lastTrackRemaining;
    _expectedTrackEndAt = _expectedEnd(player);
  }

  void _fire() {
    if (!isActive) return;
    cancel();
    onFire();
  }

  /// Identidad de la canción actual. Los archivos locales pueden no
  /// traer videoId: ahí mandan el índice de la cola y el título.
  static String _trackIdentity(PlayerState player) {
    if (player.videoId.isNotEmpty) {
      return '${player.currentIndex}:${player.videoId}';
    }
    return '${player.currentIndex}:${player.title ?? ''}';
  }

  /// Lo que falta de la canción en tiempo real, según el tempo.
  static Duration? _trackRemaining(PlayerState player) {
    if (player.durationMs <= 0) return null;
    final leftMs = player.durationMs - player.positionMs;
    if (leftMs <= 0) return Duration.zero;
    final speed = player.playbackSpeed > 0 ? player.playbackSpeed : 1.0;
    return Duration(milliseconds: (leftMs / speed).round());
  }

  DateTime? _expectedEnd(PlayerState player) {
    if (!player.isPlaying || player.isBuffering) return null;
    final remaining = _trackRemaining(player);
    if (remaining == null) return null;
    return now().add(remaining);
  }
}

final sleepTimerProvider =
    NotifierProvider<SleepTimerNotifier, SleepTimerState>(
      SleepTimerNotifier.new,
    );

class SleepTimerNotifier extends Notifier<SleepTimerState> {
  SleepTimerNotifier({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  late final SleepTimerEngine _engine = SleepTimerEngine(
    now: _clock,
    onFire: _pausePlayback,
  );
  Timer? _ticker;

  @override
  SleepTimerState build() {
    ref.listen<PlayerState>(playerStateProvider, (_, next) {
      _engine.onPlayerState(next);
      _publish();
    });
    ref.onDispose(() => _ticker?.cancel());
    return const SleepTimerState();
  }

  void setMinutes(int minutes) {
    _engine.armDuration(Duration(minutes: minutes), minutes: minutes);
    _startTicker();
    _publish();
  }

  void setEndOfTrack() {
    _engine.armEndOfTrack(ref.read(playerStateProvider));
    _startTicker();
    _publish();
  }

  void cancel() {
    _engine.cancel();
    _ticker?.cancel();
    _ticker = null;
    _publish();
  }

  void _pausePlayback() {
    _ticker?.cancel();
    _ticker = null;
    // Pausa explícita, nunca toggle: si la música ya estaba en
    // pausa, el temporizador no la vuelve a sonar.
    unawaited(ref.read(hostChannelProvider).pausePlayback());
    _publish();
  }

  void _startTicker() {
    _ticker?.cancel();
    // 500 ms: la cuenta se ve al segundo y «al terminar la
    // canción» pausa pegado al final, sin despertar la app de más.
    _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      _engine.tick();
      _publish();
    });
  }

  void _publish() {
    final next = _engine.state;
    if (next.mode == state.mode &&
        next.minutes == state.minutes &&
        next.remainingSeconds == state.remainingSeconds) {
      return;
    }
    state = next;
  }
}
