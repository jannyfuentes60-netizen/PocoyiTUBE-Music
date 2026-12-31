// Copyright 2026 zarzet — SPDX-License-Identifier: LGPL-3.0-only
//
// +144: adaptado de Mornye (services/frame_boost.dart). Mornye se
// siente fluido a 120 Hz con el vidrio completo en el Meizu y
// nosotros no: una diferencia estructural es que Mornye pide
// velocidad de procesador con la sesión de hints de rendimiento
// de Android (ADPF, Android 13+) al empezar un movimiento. Sin
// eso, tras un reposo el gobernador corre lento y los primeros
// cuadros de un scroll o una página llegan tarde antes de que el
// sistema note la carga. Aquí se porta ese mecanismo: un dedo en
// pantalla anuncia la carga, los cuadros siguientes reportan su
// tiempo, y en reposo no se pide nada.
import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Sesión de hints de rendimiento de Android para los hilos que dibujan.
abstract interface class HintSession {
  void target(int nanos);
  void reset();
  void increase();
  void report(int nanos);
  void close();
}

/// Medio cuadro: el hilo raster trabaja después del de UI y
/// necesita el resto del presupuesto.
int uiWorkTarget(double refreshRate) {
  final rate = refreshRate.isFinite && refreshRate >= 1 ? refreshRate : 60.0;
  return (1e9 / rate / 2).round();
}

class FrameBoost {
  FrameBoost({
    required this.open,
    required this.refreshRate,
    int Function()? clock,
  }) : _clock = clock ?? _uptime();

  static int Function() _uptime() {
    final watch = Stopwatch()..start();
    return () => watch.elapsedMicroseconds;
  }

  /// Más que cualquier transición, corto para terminar con ella.
  static const tail = Duration(seconds: 1);
  static const openDelay = Duration(seconds: 2);
  static const closeDelay = Duration(seconds: 30);

  final Future<HintSession?> Function(int targetNanos) open;
  final double Function() refreshRate;
  final int Function() _clock;

  HintSession? _session;
  Timer? _wait;
  bool _shown = false;
  bool _asked = false;
  int _target = 0;
  int _until = 0;
  int? _frameStart;

  /// La app se muestra y el ahorro de batería está apagado
  /// (lo dice el lado Kotlin; sin aviso nunca se pide).
  void allow(bool allowed) {
    _shown = allowed;
    _until = 0;
    _wait?.cancel();
    _wait = allowed ? Timer(openDelay, _open) : Timer(closeDelay, _close);
  }

  Future<void> _open() async {
    if (_asked) return;
    _asked = true;
    final target = uiWorkTarget(refreshRate());
    final session = await open(target);
    if (session == null) return;
    _session = session;
    _target = target;
    if (!_shown && _wait?.isActive != true) _wait = Timer(closeDelay, _close);
  }

  void _close() {
    final session = _session;
    if (session == null) return;
    _session = null;
    _asked = false;
    session.close();
  }

  void touch() => _move(heavier: false);
  void act() => _move(heavier: true);

  /// Una lista sigue corriendo tras el dedo: el movimiento dura más.
  void keep() {
    final now = _clock();
    if (now < _until) _until = now + tail.inMicroseconds;
  }

  void _move({required bool heavier}) {
    final session = _session;
    if (session == null || !_shown) return;
    final now = _clock();
    final rested = now >= _until;
    _until = now + tail.inMicroseconds;
    if (rested) {
      final target = uiWorkTarget(refreshRate());
      if (target != _target) session.target(_target = target);
      session.reset();
    } else if (heavier) {
      session.increase();
    }
  }

  void frameStarted() {
    _frameStart = null;
    if (_session == null || !_shown) return;
    final now = _clock();
    if (now < _until) _frameStart = now;
  }

  void frameEnded() {
    final start = _frameStart;
    if (start == null) return;
    _frameStart = null;
    final spent = (_clock() - start) * 1000;
    // Una página que abre es ligera aquí y pesada para raster,
    // cuyo tiempo aún no se conoce. Menos que el objetivo
    // frenaría a ambos.
    _session?.report(spent < _target ? _target : spent);
  }
}

FrameBoost? _running;

/// Si este teléfono acepta hints (Android 13+ y sesión abierta).
final frameBoostSupported = ValueNotifier(false);

/// Avisa al boost de listas que siguen tras el dedo.
class FrameBoostScrolls extends StatefulWidget {
  const FrameBoostScrolls({super.key, this.boost, required this.child});

  @visibleForTesting
  final FrameBoost? boost;
  final Widget child;

  @override
  State<FrameBoostScrolls> createState() => _FrameBoostScrollsState();
}

class _FrameBoostScrollsState extends State<FrameBoostScrolls> {
  bool _byHand = false;

  bool _onScroll(ScrollNotification notification) {
    if (notification is UserScrollNotification) {
      _byHand = notification.direction != ScrollDirection.idle;
    } else if (_byHand && notification is ScrollUpdateNotification) {
      (widget.boost ?? _running)?.keep();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: widget.child,
      );
}

/// Sigue la actividad desde ahora. Llamar una vez, antes de
/// runApp, para ver el botón atrás antes que la app.
void startFrameBoost() {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  final dispatcher = PlatformDispatcher.instance;
  var hooked = false;
  late final FrameBoost boost;
  boost = FrameBoost(
    refreshRate: () => dispatcher.views.firstOrNull?.display.refreshRate ?? 60,
    open: (target) async {
      final session = await _openHintSession(target);
      if (session != null && !hooked) {
        hooked = true;
        _hook(dispatcher, boost);
      }
      frameBoostSupported.value = session != null;
      return session;
    },
  );
  _running = boost;
  const MethodChannel('djfaraon.pocoyitube.music/frame_boost')
      .setMethodCallHandler((call) async {
        if (call.method != 'allow') return;
        boost.allow(call.arguments == true);
      });
  WidgetsBinding.instance.addObserver(_BackPress(boost));
}

void _hook(PlatformDispatcher dispatcher, FrameBoost boost) {
  final pointer = dispatcher.onPointerDataPacket;
  final begin = dispatcher.onBeginFrame;
  final draw = dispatcher.onDrawFrame;
  if (pointer == null || begin == null || draw == null) return;
  dispatcher
    ..onPointerDataPacket = (packet) {
      for (final data in packet.data) {
        if (data.change == PointerChange.up) {
          boost.act();
        } else if (data.change == PointerChange.down ||
            data.change == PointerChange.move) {
          boost.touch();
        }
      }
      pointer(packet);
    }
    ..onBeginFrame = (time) {
      boost.frameStarted();
      begin(time);
    }
    ..onDrawFrame = () {
      draw();
      boost.frameEnded();
    };
}

class _BackPress with WidgetsBindingObserver {
  _BackPress(this._boost);

  final FrameBoost _boost;

  @override
  Future<bool> didPopRoute() {
    _boost.act();
    return SynchronousFuture(false);
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    _boost.act();
    return false;
  }
}

Future<HintSession?> _openHintSession(int target) async {
  try {
    final ui = DynamicLibrary.process()
        .lookupFunction<Int32 Function(), int Function()>('gettid')();
    final address = await Isolate.run(() => _createSession(ui, target));
    return address == 0 ? null : _NativeSession(Pointer.fromAddress(address));
  } on Object {
    return null;
  }
}

int _createSession(int uiThread, int target) {
  final android = DynamicLibrary.open('libandroid.so');
  if (!android.providesSymbol('APerformanceHint_createSession')) return 0;
  final manager = android
      .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        'APerformanceHint_getManager',
      )();
  if (manager == nullptr) return 0;
  final updateRate = android
      .lookupFunction<
        Int64 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('APerformanceHint_getPreferredUpdateRateNanos')(manager);
  if (updateRate <= 0) return 0;
  final raster = _rasterThreads();
  if (raster.isEmpty) return 0;
  final threads = [uiThread, ...raster];
  return using((arena) {
    final ids = arena<Int32>(threads.length);
    ids.asTypedList(threads.length).setAll(0, threads);
    return android
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Int32>, UintPtr, Int64),
          Pointer<Void> Function(Pointer<Void>, Pointer<Int32>, int, int)
        >('APerformanceHint_createSession')(
          manager,
          ids,
          threads.length,
          target,
        )
        .address;
  });
}

/// El motor los nombra "1.raster", "2.raster", etc.
List<int> _rasterThreads() {
  final threads = <int>[];
  for (final thread in Directory('/proc/self/task').listSync()) {
    try {
      final name = File('${thread.path}/comm').readAsStringSync().trim();
      if (name.endsWith('.raster')) {
        threads.add(int.parse(thread.path.split('/').last));
      }
    } on FileSystemException {
      // El hilo terminó entretanto.
    }
  }
  return threads;
}

typedef _SetNanos = int Function(Pointer<Void>, int);
typedef _NativeSetNanos = Int Function(Pointer<Void>, Int64);
typedef _Notify = int Function(Pointer<Void>, bool, bool, Pointer<Utf8>);
typedef _NativeNotify = Int Function(Pointer<Void>, Bool, Bool, Pointer<Utf8>);

class _NativeSession implements HintSession {
  _NativeSession(this._session);

  final Pointer<Void> _session;
  final Pointer<Utf8> _name = 'movement'.toNativeUtf8();

  static final _android = DynamicLibrary.open('libandroid.so');
  static final _SetNanos _target = _android
      .lookupFunction<_NativeSetNanos, _SetNanos>(
        'APerformanceHint_updateTargetWorkDuration',
      );
  static final _SetNanos _report = _android
      .lookupFunction<_NativeSetNanos, _SetNanos>(
        'APerformanceHint_reportActualWorkDuration',
      );
  static final _Notify? _reset = _notify(
    'APerformanceHint_notifyWorkloadReset',
  );
  static final _Notify? _increase = _notify(
    'APerformanceHint_notifyWorkloadIncrease',
  );

  static _Notify? _notify(String symbol) => _android.providesSymbol(symbol)
      ? _android.lookupFunction<_NativeNotify, _Notify>(symbol)
      : null;

  @override
  void target(int nanos) => _target(_session, nanos);

  @override
  void reset() => _reset?.call(_session, true, false, _name);

  @override
  void increase() => _increase?.call(_session, true, false, _name);

  @override
  void report(int nanos) => _report(_session, nanos);

  @override
  void close() {
    _android.lookupFunction<
      Void Function(Pointer<Void>),
      void Function(Pointer<Void>)
    >('APerformanceHint_closeSession')(_session);
    malloc.free(_name);
  }
}
