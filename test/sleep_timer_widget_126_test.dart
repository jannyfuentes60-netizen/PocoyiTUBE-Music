import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/player/sleep_timer.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/features/player/sleep_timer_sheet.dart';

PlayerState _player({
  String videoId = 'abc',
  int index = 0,
  int durationMs = 180000,
  int positionMs = 0,
  bool isPlaying = true,
  bool isBuffering = false,
  double speed = 1.0,
}) => PlayerState(
  title: 'Canción $videoId',
  channel: 'Artista',
  videoId: videoId,
  currentIndex: index,
  durationMs: durationMs,
  positionMs: positionMs,
  isPlaying: isPlaying,
  isBuffering: isBuffering,
  playbackSpeed: speed,
);

class _FakeHost extends HostChannel {
  int pauseCount = 0;
  int stopCount = 0;
  int toggleCount = 0;

  @override
  Stream<PlayerState> get playerStateStream =>
      const Stream<PlayerState>.empty();

  @override
  Future<void> pausePlayback() async => pauseCount++;

  @override
  Future<void> stopPlayback() async => stopCount++;

  @override
  Future<void> togglePlay() async => toggleCount++;
}

class _FakePlayerNotifier extends PlayerStateNotifier {
  _FakePlayerNotifier(this.initial);
  final PlayerState initial;

  @override
  PlayerState build() => initial;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('+126 prueba: pubspec y update.json oficial intacto', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('version: 1.0.13+127'),
    );
    expect(File('update.json').readAsStringSync(), isNot(contains('1.0.13')));
  });

  test('opciones del temporizador: 5/10/15/30/45/60', () {
    expect(sleepTimerMinuteOptions, <int>[5, 10, 15, 30, 45, 60]);
  });

  test('cuenta de minutos: restante visible y pausa al llegar a cero', () {
    var now = DateTime(2026, 12, 22, 22);
    var fired = 0;
    final engine = SleepTimerEngine(now: () => now, onFire: () => fired++);
    engine.armDuration(const Duration(minutes: 5), minutes: 5);
    expect(engine.state.remainingLabel, '5:00');
    now = now.add(const Duration(seconds: 61));
    engine.tick();
    expect(fired, 0);
    expect(engine.state.remainingLabel, '3:59');
    now = now.add(const Duration(minutes: 4));
    engine.tick();
    expect(fired, 1);
    expect(engine.state.isActive, isFalse);
    engine.tick();
    expect(fired, 1, reason: 'solo dispara una vez');
  });

  test('cancelar: no dispara aunque pase el tiempo', () {
    var now = DateTime(2026, 12, 22, 22);
    var fired = 0;
    final engine = SleepTimerEngine(now: () => now, onFire: () => fired++);
    engine.armDuration(const Duration(minutes: 15), minutes: 15);
    engine.cancel();
    now = now.add(const Duration(hours: 1));
    engine.tick();
    expect(fired, 0);
    expect(engine.state.mode, SleepTimerMode.off);
  });

  test('al terminar la canción: pausa pegado al final', () {
    var now = DateTime(2026, 12, 22, 22);
    var fired = 0;
    final engine = SleepTimerEngine(now: () => now, onFire: () => fired++);
    engine.armEndOfTrack(_player(positionMs: 170000));
    expect(engine.state.remainingLabel, '0:10');
    now = now.add(const Duration(seconds: 9));
    engine.onPlayerState(_player(positionMs: 179000));
    engine.tick();
    expect(fired, 0);
    now = now.add(const Duration(seconds: 2));
    engine.tick();
    expect(fired, 1);
  });

  test('al terminar la canción: salto manual se pasa a la nueva', () {
    var now = DateTime(2026, 12, 22, 22);
    var fired = 0;
    final engine = SleepTimerEngine(now: () => now, onFire: () => fired++);
    engine.armEndOfTrack(_player(positionMs: 10000));
    engine.onPlayerState(_player(videoId: 'xyz', index: 1));
    expect(fired, 0);
    expect(engine.state.isActive, isTrue);
    expect(engine.state.remainingLabel, '3:00');
    now = now.add(const Duration(minutes: 3, seconds: 1));
    engine.tick();
    expect(fired, 1);
  });

  test('al terminar la canción: avance natural pausa la siguiente', () {
    final now = DateTime(2026, 12, 22, 22);
    var fired = 0;
    final engine = SleepTimerEngine(now: () => now, onFire: () => fired++);
    engine.armEndOfTrack(_player(positionMs: 179000));
    engine.onPlayerState(_player(videoId: 'xyz', index: 1));
    expect(fired, 1);
  });

  test('al terminar la canción: repetición de una pausa al dar la vuelta', () {
    final now = DateTime(2026, 12, 22, 22);
    var fired = 0;
    final engine = SleepTimerEngine(now: () => now, onFire: () => fired++);
    engine.armEndOfTrack(_player(positionMs: 179000));
    engine.onPlayerState(_player(positionMs: 1000));
    expect(fired, 1);
  });

  test('al terminar la canción: en pausa o cargando no dispara', () {
    var now = DateTime(2026, 12, 22, 22);
    var fired = 0;
    final engine = SleepTimerEngine(now: () => now, onFire: () => fired++);
    engine.armEndOfTrack(_player(positionMs: 170000, isPlaying: false));
    now = now.add(const Duration(minutes: 5));
    engine.tick();
    expect(fired, 0, reason: 'en pausa la canción no termina');
    engine.onPlayerState(_player(positionMs: 179000, isBuffering: true));
    now = now.add(const Duration(seconds: 30));
    engine.tick();
    expect(fired, 0, reason: 'cargando tampoco');
    engine.onPlayerState(_player(positionMs: 179500));
    now = now.add(const Duration(seconds: 1));
    engine.tick();
    expect(fired, 1);
  });

  test('al terminar la canción: el tempo acorta la espera real', () {
    final now = DateTime(2026, 12, 22, 22);
    final engine = SleepTimerEngine(now: () => now, onFire: () {});
    engine.armEndOfTrack(_player(positionMs: 120000, speed: 2.0));
    expect(engine.state.remainingLabel, '0:30');
  });

  test(
    'provider: al terminar pausa con pausePlayback, sin stop ni toggle',
    () async {
      final host = _FakeHost();
      final container = ProviderContainer(
        overrides: [
          hostChannelProvider.overrideWithValue(host),
          playerStateProvider.overrideWith(
            () => _FakePlayerNotifier(_player(positionMs: 179000)),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(sleepTimerProvider.notifier).setEndOfTrack();
      expect(container.read(sleepTimerProvider).isActive, isTrue);
      container
          .read(playerStateProvider.notifier)
          .setState(_player(videoId: 'xyz', index: 1));
      await Future<void>.delayed(Duration.zero);
      expect(host.pauseCount, 1);
      expect(host.stopCount, 0);
      expect(host.toggleCount, 0);
      expect(container.read(sleepTimerProvider).isActive, isFalse);
    },
  );

  test('provider: minutos, cuenta visible y cancelar', () {
    final host = _FakeHost();
    final container = ProviderContainer(
      overrides: [
        hostChannelProvider.overrideWithValue(host),
        playerStateProvider.overrideWith(() => _FakePlayerNotifier(_player())),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(sleepTimerProvider.notifier);
    notifier.setMinutes(10);
    final active = container.read(sleepTimerProvider);
    expect(active.mode, SleepTimerMode.duration);
    expect(active.minutes, 10);
    expect(active.remainingLabel, '10:00');
    notifier.cancel();
    expect(container.read(sleepTimerProvider).isActive, isFalse);
    expect(host.pauseCount, 0);
  });

  test('host: pausePlayback manda el método pausePlayback al nativo', () async {
    const channel = MethodChannel(HostChannel.hostChannelName);
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    await HostChannel().pausePlayback();
    expect(calls, <String>['pausePlayback']);
  });

  test('Android: pausa explícita sin limpiar la cola', () {
    final manager = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/player/'
      'PlayerManager.kt',
    ).readAsStringSync();
    expect(manager, contains('fun pausePlayback()'));
    expect(manager, contains('cancelAutoMix(restoreVolume = true)'));
    final main = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/'
      'MainActivity.kt',
    ).readAsStringSync();
    expect(main, contains('"pausePlayback"'));
    final windows = File('lib/core/windows/windows_host.dart')
        .readAsStringSync();
    expect(windows, contains('Future<void> pausePlayback()'));
  });

  test('widget Android: provider, layout, manifest y sincronización', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    expect(manifest, contains('.widget.PocoyiWidgetProvider'));
    expect(manifest, contains('android.appwidget.action.APPWIDGET_UPDATE'));
    expect(manifest, contains('@xml/widget_pocoyi_info'));

    final layout = File('android/app/src/main/res/layout/widget_pocoyi.xml')
        .readAsStringSync();
    for (final id in <String>[
      'widget_root',
      'widget_artwork',
      'widget_title',
      'widget_artist',
      'widget_toggle',
      'widget_next',
    ]) {
      expect(layout, contains(id), reason: id);
    }

    final info = File('android/app/src/main/res/xml/widget_pocoyi_info.xml')
        .readAsStringSync();
    expect(info, contains('@layout/widget_pocoyi'));
    expect(info, contains('android:updatePeriodMillis="0"'));

    final provider = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/widget/'
      'PocoyiWidgetProvider.kt',
    ).readAsStringSync();
    expect(provider, contains('class PocoyiWidgetProvider'));
    expect(provider, contains('manager.togglePlay()'));
    expect(provider, contains('manager.next()'));
    expect(provider, contains('object PocoyiWidgetSync'));

    final service = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/player/'
      'PlaybackService.kt',
    ).readAsStringSync();
    expect(service, contains('PocoyiWidgetSync.update'));
  });

  testWidgets('hoja: opciones completas y elegir 15 activa el temporizador', (
    tester,
  ) async {
    final host = _FakeHost();
    final container = ProviderContainer(
      overrides: [
        hostChannelProvider.overrideWithValue(host),
        playerStateProvider.overrideWith(() => _FakePlayerNotifier(_player())),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('es'),
          supportedLocales: const <Locale>[Locale('es'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const Dialog(child: SleepTimerSheet()),
                  ),
                  child: const Text('abrir'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    for (final label in <String>[
      'Apagado',
      '5 minutos',
      '10 minutos',
      '15 minutos',
      '30 minutos',
      '45 minutos',
      '60 minutos',
      'Al terminar la canción',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await tester.tap(find.text('15 minutos'));
    await tester.pumpAndSettle();
    final state = container.read(sleepTimerProvider);
    expect(state.mode, SleepTimerMode.duration);
    expect(state.minutes, 15);
    container.read(sleepTimerProvider.notifier).cancel();
  });

  testWidgets('chip: apagado no se ve, activo muestra la cuenta (vidrio y '
      'Material)', (tester) async {
    for (final style in DesignStyle.values) {
      final host = _FakeHost();
      final container = ProviderContainer(
        overrides: [
          hostChannelProvider.overrideWithValue(host),
          playerStateProvider.overrideWith(
            () => _FakePlayerNotifier(_player()),
          ),
          designStyleProvider.overrideWith(() => DesignStyleNotifier(style)),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('es'),
            supportedLocales: <Locale>[Locale('es'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(body: Center(child: SleepTimerChip())),
          ),
        ),
      );
      expect(find.text('10:00'), findsNothing, reason: '$style apagado');
      container.read(sleepTimerProvider.notifier).setMinutes(10);
      await tester.pump();
      expect(find.text('10:00'), findsOneWidget, reason: '$style activo');
      container.read(sleepTimerProvider.notifier).cancel();
      await tester.pump();
      expect(find.text('10:00'), findsNothing, reason: '$style cancelado');
      container.dispose();
    }
  });
}
