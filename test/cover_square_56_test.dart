import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/app.dart';
import 'package:pocoyitube_music/widgets/cover_image.dart';

/// Portada cuadrada sin estrechar (5.6): la decodificación usa UNA
/// sola dimensión. Pasar ancho y alto a la vez deformaba el aspecto
/// (ResizeImagePolicy.exact, como BoxFit.fill) y la portada se veía
/// apretada en filas, mini-reproductor y header compacto.
void main() {
  testWidgets('red: solo memCacheWidth, fit cover y cuadrado exacto', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: CoverImage(
              url: 'https://example.invalid/cover.jpg',
              width: 52,
              height: 52,
            ),
          ),
        ),
      ),
    );
    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.memCacheWidth, isNotNull);
    expect(image.memCacheHeight, isNull);
    expect(image.fit, BoxFit.cover);
    expect(tester.getSize(find.byType(CoverImage)), const Size(52, 52));
  });

  testWidgets('archivo local: solo cacheWidth, sin deformar', (tester) async {
    final dir = Directory.systemTemp.createTempSync('cover_square');
    addTearDown(() => dir.delete(recursive: true));
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
    );
    final file = File('${dir.path}/a.png')..writeAsBytesSync(png);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: CoverImage(url: file.path, width: 72, height: 72),
          ),
        ),
      ),
    );
    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image;
    expect(provider, isA<ResizeImage>());
    expect((provider as ResizeImage).width, isNotNull);
    expect(provider.height, isNull);
    expect(image.fit, BoxFit.cover);
    expect(tester.getSize(find.byType(CoverImage)), const Size(72, 72));
  });

  testWidgets('scroll global: física elástica tipo iOS, sin glow', (
    tester,
  ) async {
    late ScrollPhysics physics;
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const PocoyiScrollBehavior(),
        home: Builder(
          builder: (context) {
            physics = const PocoyiScrollBehavior().getScrollPhysics(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(physics, isA<BouncingScrollPhysics>());
    expect(
      (physics as BouncingScrollPhysics).decelerationRate,
      ScrollDecelerationRate.fast,
    );
  });
}
