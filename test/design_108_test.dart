import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:pocoyitube_music/features/settings/settings_layout.dart';
import 'package:pocoyitube_music/widgets/mornye_bottom_bar.dart';
import 'package:pocoyitube_music/widgets/mornye_chrome.dart';
import 'package:pocoyitube_music/widgets/pocoyi_pressable.dart';
import 'package:pocoyitube_music/widgets/profile_glass_button.dart';
import 'package:pocoyitube_music/widgets/song_row.dart';

class _FakeHost extends HostChannel {
  final downloads = StreamController<List<DownloadEntity>>.broadcast();

  @override
  Future<List<DownloadEntity>> getDownloads() async => const <DownloadEntity>[];

  @override
  Stream<List<DownloadEntity>> get downloadsStream => downloads.stream;

  @override
  Stream<PlayerState> get playerStateStream =>
      const Stream<PlayerState>.empty();
}

DownloadEntity _download({int progress = 0, String title = 'Rola'}) =>
    DownloadEntity(
      id: '1',
      title: title,
      channel: 'Artista',
      status: 'DOWNLOADING',
      progress: progress,
    );

void main() {
  test('morph: iconos convierten antes que la base, en ambos sentidos', () {
    var phases = topProfileMorphPhases(0.18);
    expect(phases.icon, closeTo(0.5, 0.001));
    expect(phases.base, 0);
    phases = topProfileMorphPhases(0.36);
    expect(phases.icon, 1);
    expect(phases.base, 0);
    phases = topProfileMorphPhases(0.68);
    expect(phases.icon, 1);
    expect(phases.base, closeTo(0.5, 0.001));

    // Plegando: iconos viajan primero, base quieta.
    var bar = mornyeBarMorphPhases(0.18, 1);
    expect(bar.icon, closeTo(0.5, 0.001));
    expect(bar.base, 0);
    // Expandiendo desde compacto: iconos vuelven primero y la base
    // sigue compacta hasta que terminan.
    bar = mornyeBarMorphPhases(0.82, 0);
    expect(bar.icon, closeTo(0.5, 0.001));
    expect(bar.base, 1);
    bar = mornyeBarMorphPhases(0.64, 0);
    expect(bar.icon, 0);
    expect(bar.base, 1);
  });

  testWidgets('pressable contesta al bajar el dedo y el scroll lo retira', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: PocoyiTheme.dark,
        home: Scaffold(
          body: Center(
            child: PocoyiPressable(
              onTap: () => taps++,
              pressedScale: 0.9,
              child: const SizedBox(
                width: 200,
                height: 80,
                child: ColoredBox(color: Colors.blue),
              ),
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PocoyiPressable)),
    );
    await tester.pumpAndSettle();
    final pressed = tester.widget<Transform>(
      find.descendant(
        of: find.byType(PocoyiPressable),
        matching: find.byType(Transform),
      ),
    );
    expect(pressed.transform.storage[0], lessThan(0.99));
    expect(taps, 0);

    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final withdrawn = tester.widget<Transform>(
      find.descendant(
        of: find.byType(PocoyiPressable),
        matching: find.byType(Transform),
      ),
    );
    expect(withdrawn.transform.storage[0], closeTo(1, 0.01));
    await gesture.up();
    await tester.pump();
    expect(taps, 0);

    await tester.tap(find.byType(PocoyiPressable));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('switch iOS 27 se arrastra y decide al soltar', (tester) async {
    bool? changed;
    await tester.pumpWidget(
      MaterialApp(
        theme: PocoyiTheme.dark,
        home: Scaffold(
          body: Center(
            child: Ios27Switch(
              value: false,
              onChanged: (value) => changed = value,
            ),
          ),
        ),
      ),
    );
    await tester.drag(find.byType(Ios27Switch), const Offset(40, 0));
    await tester.pump();
    expect(changed, isTrue);
  });

  testWidgets('fila de ajustes BitChord: icono plano monocromo y tap', (
    tester,
  ) async {
    var taps = 0;
    for (final theme in <ThemeData>[PocoyiTheme.dark, PocoyiTheme.light]) {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SettingsGroupCard(
                children: <Widget>[
                  SettingsRow(
                    icon: CupertinoIcons.globe,
                    iconColor: Colors.white,
                    title: 'Idioma',
                    subtitle: 'Español',
                    onTap: () => taps++,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.byType(MornyeGlass), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      final icon = tester.widget<Icon>(find.byIcon(CupertinoIcons.globe));
      expect(icon.size, 22);
      expect(
        icon.color,
        theme.brightness == Brightness.dark ? Colors.white : Colors.black,
      );
      await tester.tap(find.text('Idioma'));
      await tester.pump();
    }
    expect(taps, 2);
    expect(PocoyiTheme.dark.iconTheme.color, Colors.white);
    expect(PocoyiTheme.light.iconTheme.color, Colors.black);
  });

  testWidgets('título Ajustes colapsa continuo de 34 a 20', (tester) async {
    for (final (compact, size) in <(double, double)>[
      (0, 34),
      (0.5, 27),
      (1, 20),
    ]) {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: PocoyiTheme.dark,
            home: Scaffold(
              body: BitChordSettingsHeader(
                title: 'Descargas',
                compact: compact,
              ),
            ),
          ),
        ),
      );
      final title = tester.widget<Text>(find.text('Descargas'));
      expect(title.style?.fontSize, size);
      expect(find.byType(MornyeGlass), findsOneWidget);
    }
  });

  testWidgets('fila: solo tres puntos, sin botón de descarga', (tester) async {
    const item = MediaItem(
      id: 'abc12345678',
      title: 'Rola',
      channel: 'Artista',
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: PocoyiTheme.dark,
          home: Scaffold(
            body: SongRow(item: item, onTap: () {}, onDownload: (_) {}),
          ),
        ),
      ),
    );
    expect(find.byIcon(CupertinoIcons.ellipsis), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.arrow_down_circle), findsNothing);
  });

  test('catálogo de descargas ignora ticks de progreso', () async {
    final host = _FakeHost();
    final container = ProviderContainer(
      overrides: [hostChannelProvider.overrideWithValue(host)],
    );
    addTearDown(container.dispose);
    addTearDown(host.downloads.close);

    expect(container.read(downloadCatalogProvider), isEmpty);
    final first = <DownloadEntity>[_download(progress: 10)];
    host.downloads.add(first);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(downloadCatalogProvider), same(first));

    host.downloads.add(<DownloadEntity>[_download(progress: 80)]);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(downloadCatalogProvider), same(first));

    final renamed = <DownloadEntity>[_download(progress: 80, title: 'Otra')];
    host.downloads.add(renamed);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(downloadCatalogProvider), same(renamed));
  });
}
