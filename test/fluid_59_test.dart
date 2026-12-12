import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/widgets/cover_image.dart';
import 'package:pocoyitube_music/widgets/mornye_chrome.dart';
import 'package:pocoyitube_music/widgets/song_row.dart';

/// Fluidez como Mornye (5.9): portadas pedidas al tamaño mostrado
/// (antes toda tarjeta bajaba maxresdefault/1080) y botón de menú
/// de tarjeta sin pasada de blur propia.
void main() {
  test('ytimg: tamaño según cubeta, grande solo donde se ve grande', () {
    const url = 'https://i.ytimg.com/vi/abc123XYZ09/maxresdefault.jpg';
    expect(
      CoverImage.sizedCoverUrl(url, 128),
      'https://i.ytimg.com/vi/abc123XYZ09/mqdefault.jpg',
    );
    expect(
      CoverImage.sizedCoverUrl(url, 320),
      'https://i.ytimg.com/vi/abc123XYZ09/mqdefault.jpg',
    );
    expect(
      CoverImage.sizedCoverUrl(url, 512),
      'https://i.ytimg.com/vi/abc123XYZ09/hqdefault.jpg',
    );
    expect(CoverImage.sizedCoverUrl(url, 768), url);
  });

  test('google: =w/-h y =s se reescriben a la cubeta, sin agrandar', () {
    expect(
      CoverImage.sizedCoverUrl(
        'https://lh3.googleusercontent.com/abc=w1080-h1080-l90-rj',
        320,
      ),
      'https://lh3.googleusercontent.com/abc=w320-h320-l90-rj',
    );
    expect(
      CoverImage.sizedCoverUrl(
        'https://yt3.ggpht.com/abc=s176-c-k-c0x00ffffff-no-rj',
        128,
      ),
      'https://yt3.ggpht.com/abc=s128-c-k-c0x00ffffff-no-rj',
    );
    // Original más chico que la cubeta: se deja como está.
    expect(
      CoverImage.sizedCoverUrl(
        'https://lh3.googleusercontent.com/abc=w226-h226-l90-rj',
        512,
      ),
      'https://lh3.googleusercontent.com/abc=w226-h226-l90-rj',
    );
    // URL desconocida: intacta.
    expect(
      CoverImage.sizedCoverUrl('https://example.invalid/cover.jpg', 128),
      'https://example.invalid/cover.jpg',
    );
  });

  testWidgets('fila chica pide miniatura chica, no maxresdefault', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: CoverImage(
              url: 'https://i.ytimg.com/vi/abc123XYZ09/maxresdefault.jpg',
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
    expect(image.imageUrl, contains('/mqdefault.jpg'));
  });

  testWidgets('botón de menú de tarjeta: vidrio sin muestrear fondo', (
    tester,
  ) async {
    const item = MediaItem(
      id: 'abc123XYZ09',
      title: 'Rola',
      channel: 'Artista',
      thumbnailUrl: 'https://i.ytimg.com/vi/abc123XYZ09/hqdefault.jpg',
    );
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: SongMenuButton(item: item, glass: true)),
        ),
      ),
    );
    final glass = tester.widget<MornyeGlass>(find.byType(MornyeGlass));
    expect(glass.samplesBackdrop, isFalse);
  });
}
