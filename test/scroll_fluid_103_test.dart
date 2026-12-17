import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/app.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/widgets/cover_image.dart';
import 'package:pocoyitube_music/widgets/song_row.dart';

/// Scroll fluido como Mornye de verdad (1.0.3), verificado contra
/// mornyeapp/Mornye (commit a5ee06b):
/// - Física: con el estilo Mornye (vidrio) es
///   `BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())`
///   tal cual (`_FluidScrollBehavior` en su `lib/app.dart`); su
///   `AndroidGlideScrollPhysics` es solo para el estilo Material.
///   Aquí había desaceleración `fast`: el fling se moría antes.
/// - Sin `scrollCacheExtent` inventado: Mornye no pone ninguno en
///   Inicio/Biblioteca/Buscar (default del viewport, 250 px). El
///   600 construía 20 filas al abrir vs 14 con el default
///   (viewport 360x640, medido).
/// - Decode exacto de portadas de lista (`_cacheExtentForLogicalSize`
///   en su `cached_cover_image.dart`): `round(lado * dpr)` acotado
///   64..512, no la cubeta siguiente (fila 52 dp a dpr 2: 104 px,
///   no 128; estantería 120: 240, no 320).
/// - Sin RepaintBoundary manuales duplicados: el delegate de cada
///   lista/grid ya envuelve cada hijo en uno; el manual de portada/
///   tarjeta duplicaba capa y memoria raster por ítem (42
///   boundaries al abrir la lista de prueba, ahora 16).
/// - Estanterías horizontales con extent fijo, como su Explore
///   (`ListView.builder(itemExtent: cardSize)`).
MediaItem _item(int i) => MediaItem(
  id: 'id$i',
  title: 'Rola numero $i',
  channel: 'Artista $i',
  thumbnailUrl: 'https://lh3.googleusercontent.com/abc$i=w1080-h1080-l90-rj',
);

void main() {
  testWidgets('física exacta de Mornye: bounce con desaceleración normal', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final physics = const PocoyiScrollBehavior().getScrollPhysics(
      tester.element(find.byType(Scaffold)),
    );
    expect(physics, isA<BouncingScrollPhysics>());
    final bouncing = physics as BouncingScrollPhysics;
    expect(bouncing.decelerationRate, ScrollDecelerationRate.normal);
    expect(bouncing.parent, isA<AlwaysScrollableScrollPhysics>());
  });

  testWidgets('decode exacto en fila y estantería, cubeta en la grande', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              CoverImage(
                url: 'https://lh3.googleusercontent.com/a=w1080-h1080-l90-rj',
                width: 52,
                height: 52,
              ),
              CoverImage(
                url: 'https://lh3.googleusercontent.com/b=w1080-h1080-l90-rj',
                width: 120,
                height: 120,
              ),
              SizedBox(
                width: 150,
                height: 150,
                child: CoverImage(
                  url: 'https://lh3.googleusercontent.com/c=w1080-h1080-l90-rj',
                  decodeLogicalSize: 150,
                ),
              ),
              CoverImage(
                url: 'https://lh3.googleusercontent.com/d=w1080-h1080-l90-rj',
                width: 320,
                height: 320,
              ),
            ],
          ),
        ),
      ),
    );
    final images = tester
        .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
        .toList();
    expect(images, hasLength(4));
    // Fila 52 dp a dpr 2: 104 exactos (antes cubeta 128).
    expect(images[0].memCacheWidth, 104);
    expect(images[0].imageUrl, contains('w104-h104'));
    expect(images[0].fadeInDuration, Duration.zero);
    // Estantería 120 dp: 240 exactos (antes cubeta 320).
    expect(images[1].memCacheWidth, 240);
    expect(images[1].imageUrl, contains('w240-h240'));
    // Celda de grid 150 dp por decodeLogicalSize: 300 exactos.
    expect(images[2].memCacheWidth, 300);
    // 1.0.8+92: umbral exacto hasta 320 dp con tamaño explícito
    // (Top Picks decodificaba cubeta 768 para 604 necesarios):
    // 320 dp a dpr 2 = 640 exactos, sin fade de tarjeta.
    expect(images[3].memCacheWidth, 640);
    expect(images[3].fadeInDuration, Duration.zero);
  });

  testWidgets('lista de filas: una boundary por fila, sin duplicadas', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverList.builder(
                  itemCount: 200,
                  itemBuilder: (context, i) =>
                      SongRow(item: _item(i), onTap: () {}),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final rows = find.byType(SongRow, skipOffstage: false).evaluate().length;
    final boundaries = find
        .byType(RepaintBoundary, skipOffstage: false)
        .evaluate()
        .length;
    // Viewport 640 de alto, fila 64: 10 visibles + cache default.
    // Antes (cache 600 + boundary de portada): 20 filas, 42
    // boundaries. Ahora: 14 filas y una boundary por fila (+2 del
    // framework), sin la de portada duplicada.
    expect(rows, lessThanOrEqualTo(16));
    expect(boundaries, lessThanOrEqualTo(rows + 2));
    // Fling fuerte: se asienta sin excepciones y sin construir la
    // lista entera (sigue perezosa).
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -400),
      3000,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.byType(SongRow, skipOffstage: false).evaluate().length,
      lessThanOrEqualTo(24),
    );
  });

  test('los tres menús sin cacheExtent inventado ni boundaries manuales', () {
    for (final path in [
      'lib/features/home/home_screen.dart',
      'lib/features/search/search_screen.dart',
      'lib/features/downloads/downloads_screen.dart',
      'lib/features/library/library_pages.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, isNot(contains('scrollCacheExtent:')), reason: path);
      expect(source, isNot(contains('ScrollCacheExtent')), reason: path);
    }
    // Estanterías de Inicio con extent fijo (Mornye Explore).
    final home = File('lib/features/home/home_screen.dart').readAsStringSync();
    expect(home, contains('itemExtent: cardWidth + 16'));
    expect(home, contains('itemExtent: coverSize + 16'));
    // Sin RepaintBoundary manual en Inicio/Buscar/fila: el delegate
    // ya pone el suyo. (Descargas conserva el de su fila activa:
    // aísla el anillo de progreso que se repinta por tick.)
    for (final path in [
      'lib/features/home/home_screen.dart',
      'lib/features/search/search_screen.dart',
      'lib/widgets/song_row.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, isNot(contains('RepaintBoundary(')), reason: path);
    }
  });
}
