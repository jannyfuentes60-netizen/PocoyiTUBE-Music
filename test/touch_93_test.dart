import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/widgets/mornye_menu.dart';
import 'package:pocoyitube_music/widgets/mornye_sheet.dart';
import 'package:pocoyitube_music/widgets/pocoyi_pressable.dart';
import 'package:pocoyitube_music/widgets/song_row.dart';

void main() {
  testWidgets('Cuenta y integraciones responde al primer toque', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PocoyiPressable(
            visualOnly: true,
            pressedScale: 0.99,
            highlightAlpha: 0.04,
            borderRadius: BorderRadius.circular(11),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => taps++,
                child: const SizedBox(
                  width: 320,
                  height: 76,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Cuenta y integraciones'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Cuenta y integraciones')),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('fila Inicio/Biblioteca/Buscar responde al primer toque', (
    tester,
  ) async {
    var taps = 0;
    const item = MediaItem(
      id: 'touch93',
      title: 'Rola primer toque',
      channel: 'Artista',
      durationMs: 180000,
      thumbnailUrl: '',
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SongRow(item: item, onTap: () => taps++),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Rola primer toque')),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('tarjeta PocoyiPressable responde al primer toque', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PocoyiPressable(
            onTap: () => taps++,
            child: const SizedBox(
              width: 180,
              height: 120,
              child: Center(child: Text('Tarjeta')),
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Tarjeta')),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('menú 3 puntos: scroll aislado y filas pre-construidas', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 264,
                height: 360,
                child: MornyeContextMenu(
                  groups: <List<MornyeMenuAction>>[
                    <MornyeMenuAction>[
                      for (var i = 0; i < 12; i++)
                        MornyeMenuAction(
                          icon: Icons.music_note,
                          label: 'Opción $i',
                          subtitle: i.isEven ? 'Subtítulo $i' : null,
                          onPressed: () {},
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byType(ListView), findsOneWidget);
    final list = tester.widget<ListView>(find.byType(ListView));
    expect(list.physics, isA<BouncingScrollPhysics>());
    // 1.0.8+94: filas pre-construidas (cache amplio + keep-alives);
    // con cache 0 cada fila entrante se construía en pleno scroll.
    expect(list.scrollCacheExtent, const ScrollCacheExtent.pixels(1200));
    expect(find.text('Opción 11', skipOffstage: false), findsOneWidget);
  });

  testWidgets('hoja se arrastra y cierra desde la barrita', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showMornyeSheet<void>(
                    context,
                    child: const SizedBox(
                      height: 320,
                      child: Center(child: Text('Contenido hoja')),
                    ),
                  ),
                  child: const Text('Abrir hoja'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir hoja'));
    await tester.pumpAndSettle();
    expect(find.text('Contenido hoja'), findsOneWidget);
    final handle = find.byType(MornyeSheetHandle);
    expect(handle, findsOneWidget);
    await tester.drag(handle, const Offset(0, 260));
    await tester.pumpAndSettle();
    expect(find.text('Contenido hoja'), findsNothing);
  });

  testWidgets('hoja: atrás y tocar fuera no dejan fantasma', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () => showMornyeSheet<void>(
                    context,
                    child: const SizedBox(
                      height: 280,
                      child: Center(child: Text('Hoja fantasma')),
                    ),
                  ),
                  child: const Text('Abrir'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Hoja fantasma'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Hoja fantasma'), findsNothing);
    expect(find.text('Abrir'), findsOneWidget);

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('Hoja fantasma'), findsNothing);
  });

  testWidgets('menú 3 puntos: atrás y fuera no dejan fantasma', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: IconButton(
                  icon: const Icon(Icons.more_horiz),
                  onPressed: () => showMornyeContextMenu<void>(
                    context,
                    anchor: const Offset(400, 300),
                    groups: <List<MornyeMenuAction>>[
                      <MornyeMenuAction>[
                        MornyeMenuAction(
                          icon: Icons.star,
                          label: 'Favorito fantasma',
                          onPressed: () {},
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    expect(find.text('Favorito fantasma'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Favorito fantasma'), findsNothing);

    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('Favorito fantasma'), findsNothing);
  });

  test('metadata Samsung: mediaId único y externos por PlayerManager', () {
    final manager = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/player/PlayerManager.kt',
    ).readAsStringSync();
    final service = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/player/PlaybackService.kt',
    ).readAsStringSync();
    expect(manager, contains(r'"$id|" + videoId.ifBlank'));
    expect(manager, contains("substringBefore('|')"));
    expect(manager, contains('sessionOnIncoming'));
    expect(service, isNot(contains('super.seekToNext')));
    expect(service, isNot(contains('super.pause()')));
    expect(service, contains('playerManager.next()'));
    expect(service, contains('deck.currentMediaItem?.mediaMetadata?.title'));
  });
}
