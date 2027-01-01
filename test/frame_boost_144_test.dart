import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/perf/frame_boost.dart';

class _FakeSession implements HintSession {
  final calls = <String>[];

  @override
  void target(int nanos) => calls.add('target:$nanos');

  @override
  void reset() => calls.add('reset');

  @override
  void increase() => calls.add('increase');

  @override
  void report(int nanos) => calls.add('report:$nanos');

  @override
  void close() => calls.add('close');
}

void main() {
  test('+144 objetivo de trabajo es medio cuadro', () {
    expect(uiWorkTarget(120), 4166667);
    expect(uiWorkTarget(144), 3472222);
    expect(uiWorkTarget(60), 8333333);
    expect(uiWorkTarget(0), 8333333);
  });

  test('+144 paquete de vidrio como Mornye y versión', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('version: 1.0.13+147'));
    // Mornye corre liquid_glass_widgets 1.32.1; nosotros 1.23.0.
    expect(pubspec, contains('liquid_glass_widgets: 1.32.1'));
    expect(pubspec, contains('ffi:'));
  });

  test('+144 sin aviso de Kotlin nunca pide velocidad', () async {
    var opened = false;
    final boost = FrameBoost(
      refreshRate: () => 120,
      open: (target) async {
        opened = true;
        return _FakeSession();
      },
    );
    boost.touch();
    boost.act();
    await Future<void>.delayed(Duration.zero);
    expect(opened, isFalse);
  });

  test('+144 toque tras reposo resetea y reporta el cuadro', () async {
    final session = _FakeSession();
    var now = 0;
    final boost = FrameBoost(
      refreshRate: () => 120,
      clock: () => now,
      open: (target) async => session,
    );
    boost.allow(true);
    // openDelay real: se espera a que abra la sesión.
    await Future<void>.delayed(const Duration(seconds: 2, milliseconds: 100));
    boost.touch();
    expect(session.calls, contains('reset'));
    boost.frameStarted();
    now += 3000; // 3 ms de trabajo UI
    boost.frameEnded();
    // Menos que el objetivo reporta el objetivo, no frena raster.
    expect(session.calls, contains('report:4166667'));
    boost.act();
    expect(session.calls, contains('increase'));
  });
}
