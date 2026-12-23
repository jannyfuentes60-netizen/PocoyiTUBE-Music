import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:pocoyitube_music/features/settings/settings_layout.dart';
import 'package:pocoyitube_music/widgets/collection_chrome.dart';
import 'package:pocoyitube_music/widgets/collapsing_title.dart';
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

Future<int> _brightPixelsIn(WidgetTester tester, Key key, Rect rect) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  // El rect viene en coordenadas globales; la imagen, en locales.
  rect = rect.shift(-boundary.localToGlobal(Offset.zero));
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 1));
  final bytes = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
  );
  var bright = 0;
  for (var y = rect.top.floor(); y < rect.bottom.ceil(); y++) {
    for (var x = rect.left.floor(); x < rect.right.ceil(); x++) {
      if (x < 0 || y < 0 || x >= image!.width || y >= image.height) continue;
      final offset = (y * image.width + x) * 4;
      if (bytes!.getUint8(offset) > 180 &&
          bytes.getUint8(offset + 1) > 180 &&
          bytes.getUint8(offset + 2) > 180) {
        bright++;
      }
    }
  }
  return bright;
}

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

    // +130 plegando: fases solapadas, sin pausa a mitad. En 0.29
    // los iconos van a la mitad y la base ya empezó a moverse.
    var bar = mornyeBarMorphPhases(0.29, 1);
    expect(bar.icon, closeTo(0.5, 0.001));
    expect(bar.base, greaterThan(0));
    expect(bar.base, lessThan(0.1));
    // Expandiendo desde compacto: iconos vuelven primero y la base
    // sigue compacta hasta que terminan.
    bar = mornyeBarMorphPhases(0.79, 0);
    expect(bar.icon, closeTo(0.5, 0.001));
    expect(bar.base, 1);
    bar = mornyeBarMorphPhases(0.58, 0);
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
    // 1.0.8+92: en reposo ya no hay Transform (cada uno promovía
    // capa en cada fila del scroll); si existe, escala ~1.
    final transforms = tester.widgetList<Transform>(
      find.descendant(
        of: find.byType(PocoyiPressable),
        matching: find.byType(Transform),
      ),
    );
    if (transforms.isNotEmpty) {
      expect(transforms.first.transform.storage[0], closeTo(1, 0.01));
    }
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
      // 1.0.8+92: el colapso es por Transform.scale sobre el texto
      // layouteado una vez a 34 (sin re-layout por frame); el
      // tamaño efectivo sigue siendo 34 → 27 → 20 continuo.
      final title = tester.widget<Text>(find.text('Descargas'));
      expect(title.style?.fontSize, 34);
      final transforms = tester
          .widgetList<Transform>(
            find.descendant(
              of: find.byType(CollapsingLargeTitle),
              matching: find.byType(Transform),
            ),
          )
          .toList();
      // translate (escala 1) + scale del colapso.
      final scale = transforms
          .map((t) => t.transform.storage[0])
          .reduce((a, b) => a < b ? a : b);
      expect(34 * scale, closeTo(size, 0.01));
      expect(find.byType(MornyeGlass), findsOneWidget);
    }
  });

  testWidgets(
    'título Biblioteca visible y nunca detrás de regresar/+ al colapsar',
    (tester) async {
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 2;
      tester.view.padding = const FakeViewPadding(top: 48, bottom: 24);
      addTearDown(tester.view.reset);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      const boundaryKey = ValueKey<String>('detail-header-boundary');
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: PocoyiTheme.dark,
            home: Scaffold(
              body: RepaintBoundary(
                key: boundaryKey,
                child: CustomScrollView(
                  controller: controller,
                  slivers: <Widget>[
                    DetailTopBarSliver(
                      title: 'Mis listas',
                      action: GlassCircleButton(
                        icon: CupertinoIcons.add,
                        tooltip: 'Crear',
                        onPressed: () {},
                      ),
                    ),
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
                        child: Text('En tu cuenta de YouTube'),
                      ),
                    ),
                    SliverList.builder(
                      itemCount: 30,
                      itemBuilder: (_, index) =>
                          SizedBox(height: 72, child: Text('Lista $index')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      for (final offset in <double>[0, 15, 29, 44, 58, 90]) {
        controller.jumpTo(offset);
        await tester.pump();
        final titleRect = tester.getRect(find.text('Mis listas'));
        final buttons = find.byType(GlassCircleButton);
        expect(buttons, findsNWidgets(2));
        for (var i = 0; i < 2; i++) {
          final buttonRect = tester.getRect(buttons.at(i));
          expect(
            titleRect.overlaps(buttonRect),
            isFalse,
            reason: 'offset $offset: título $titleRect tras botón $buttonRect',
          );
        }
        expect(titleRect.top, greaterThanOrEqualTo(24));
        expect(titleRect.bottom, lessThan(180));
        // No basta la geometría: el texto tiene que pintarse de
        // verdad dentro de su rectángulo (sin clip de la capa).
        expect(
          await _brightPixelsIn(tester, boundaryKey, titleRect),
          greaterThan(100),
          reason: 'offset $offset: título recortado o invisible',
        );
        if (offset == 0) {
          final sectionRect = tester.getRect(
            find.text('En tu cuenta de YouTube'),
          );
          expect(titleRect.bottom, lessThan(sectionRect.top));
          expect(sectionRect.top - titleRect.bottom, lessThan(48));
        }
      }
    },
  );

  testWidgets('título Ajustes visible y nunca detrás de regresar al colapsar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 48, bottom: 24);
    addTearDown(tester.view.reset);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    const boundaryKey = ValueKey<String>('settings-header-boundary');
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: PocoyiTheme.dark,
          home: Scaffold(
            body: SafeArea(
              bottom: false,
              child: RepaintBoundary(
                key: boundaryKey,
                child: CustomScrollView(
                  controller: controller,
                  slivers: <Widget>[
                    const BitChordSettingsHeaderSliver(title: 'Descargas'),
                    SliverList.builder(
                      itemCount: 30,
                      itemBuilder: (_, index) =>
                          SizedBox(height: 72, child: Text('Fila $index')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    for (final offset in <double>[0, 18, 33, 50, 66, 100]) {
      controller.jumpTo(offset);
      await tester.pump();
      final titleRect = tester.getRect(find.text('Descargas'));
      final backRect = tester.getRect(find.byType(MornyeGlass).first);
      expect(
        titleRect.overlaps(backRect),
        isFalse,
        reason: 'offset $offset: título $titleRect tras botón $backRect',
      );
      expect(
        await _brightPixelsIn(tester, boundaryKey, titleRect),
        // Colapsado el título va a 20 sp: menos píxeles que el
        // grande, pero muy por encima de un título recortado.
        greaterThan(50),
        reason: 'offset $offset: título recortado o invisible',
      );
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
