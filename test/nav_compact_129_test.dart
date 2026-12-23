// +129: el círculo izquierdo (Inicio) quedaba más arriba que el
// mini reproductor y Buscar durante el morph (capturas +128 en
// Android; mismo widget compartido en iOS). El Align con
// heightFactor centraba el desbordamiento del vidrio de pestañas.
// +128: al girar a horizontal, la barra de navegación queda más
// chiquita (máx. 600), centrada y pegada abajo, con el vidrio
// cubriendo todo su ancho y los iconos sobre sus etiquetas.
// Antes el vidrio conservaba el ancho vertical por la caché del
// morph y más de media barra quedaba sin vidrio.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:pocoyitube_music/widgets/mornye_bottom_bar.dart';
import 'package:pocoyitube_music/features/player/mini_player.dart';
import 'package:pocoyitube_music/widgets/mornye_chrome.dart';
import 'package:pocoyitube_music/widgets/pocoyi_icon.dart';

class _FakeHost extends HostChannel {
  @override
  Future<List<DownloadEntity>> getDownloads() async => const [];
  @override
  Stream<List<DownloadEntity>> get downloadsStream => const Stream.empty();
  @override
  Stream<PlayerState> get playerStateStream => Stream.value(
    const PlayerState(title: 'X', channel: 'Y', videoId: '1', durationMs: 1000),
  );
}

Widget _app({bool collapsed = false}) {
  return ProviderScope(
    overrides: [
      hostChannelProvider.overrideWithValue(_FakeHost()),
      glassModeProvider.overrideWith(() => GlassModeNotifier(GlassMode.off)),
    ],
    child: MaterialApp(
      locale: const Locale('es'),
      supportedLocales: const [Locale('es'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      theme: PocoyiTheme.dark,
      home: Scaffold(
        body: Stack(
          children: [
            Positioned(
              left: 20,
              right: 20,
              bottom: 0,
              child: MornyeBottomBar(
                collapsed: collapsed,
                destinations: const [
                  (
                    label: 'Inicio',
                    icon: CupertinoIcons.house,
                    activeIcon: CupertinoIcons.house_fill,
                  ),
                  (
                    label: 'Radio',
                    icon: CupertinoIcons.antenna_radiowaves_left_right,
                    activeIcon: CupertinoIcons.antenna_radiowaves_left_right,
                  ),
                  (
                    label: 'Biblioteca',
                    icon: CupertinoIcons.square_stack,
                    activeIcon: CupertinoIcons.square_stack,
                  ),
                  (
                    label: 'Buscar',
                    icon: CupertinoIcons.search,
                    activeIcon: CupertinoIcons.search,
                  ),
                ],
                selectedIndex: 3,
                onSelected: (_) {},
                onHome: () {},
                onSearch: () {},
                glassEnabled: false,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Rect del vidrio más ancho de la barra (el de las pestañas).
Rect _glassRect(WidgetTester tester) {
  final rects =
      tester
          .widgetList<MornyeGlass>(find.byType(MornyeGlass))
          .map((g) => tester.getRect(find.byWidget(g)))
          .toList()
        ..sort((a, b) => b.width.compareTo(a.width));
  return rects.first;
}

void main() {
  testWidgets('girar a horizontal: barra centrada abajo, vidrio completo '
      'e iconos alineados', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Vertical primero: llena la caché del morph con ancho 320.
    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpWidget(_app());
    await tester.pump();
    var bar = _glassRect(tester);
    expect(bar.width, 320);
    expect(bar.bottom, 800);

    // Girar sin desmontar la barra (el caso de la captura).
    tester.view.physicalSize = const Size(800, 360);
    await tester.pump();
    bar = _glassRect(tester);
    // Más chiquita que el ancho disponible (760), centrada, abajo.
    expect(bar.width, MornyeBarSizes.maxWidth);
    expect(bar.left, 100);
    expect(bar.right, 700);
    expect(bar.bottom, 360);

    // El vidrio de la barra cubre todo su ancho, no el vertical.
    final glassWidths = tester
        .widgetList<MornyeGlass>(find.byType(MornyeGlass))
        .map((g) => tester.getRect(find.byWidget(g)).width)
        .toList();
    expect(glassWidths, contains(MornyeBarSizes.maxWidth));

    // Cada icono visible queda sobre el centro de su etiqueta.
    final labels = ['Inicio', 'Radio', 'Biblioteca', 'Buscar'];
    final icons = [
      CupertinoIcons.house,
      CupertinoIcons.antenna_radiowaves_left_right,
      CupertinoIcons.square_stack,
      CupertinoIcons.search,
    ];
    for (var i = 0; i < labels.length; i++) {
      final labelCenter = tester.getCenter(find.text(labels[i]).last);
      final iconCenters = tester
          .widgetList<PocoyiIcon>(find.byType(PocoyiIcon))
          .where((w) => w.icon == icons[i])
          .map((w) => tester.getCenter(find.byWidget(w)))
          .toList();
      expect(iconCenters, isNotEmpty, reason: labels[i]);
      final aligned = iconCenters.any((c) => (c.dx - labelCenter.dx).abs() < 6);
      expect(
        aligned,
        isTrue,
        reason: '${labels[i]}: $iconCenters vs $labelCenter',
      );
    }

    // De vuelta a vertical: ancho completo otra vez.
    tester.view.physicalSize = const Size(360, 800);
    await tester.pump();
    bar = _glassRect(tester);
    expect(bar.width, 320);
    expect(bar.bottom, 800);
  });

  testWidgets('compacto vertical: círculos Inicio/Buscar de 52, '
      'alineados con el mini reproductor', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pump();
    await tester.pumpWidget(_app(collapsed: true));
    await tester.pump(const Duration(milliseconds: 420)); // +130 spring más suave
    final midPlayer = tester.getRect(find.byType(MiniPlayer));
    final midLead = tester.getRect(
      find.byKey(const ValueKey('mornye-compact-leading')),
    );
    expect((midLead.center.dy - midPlayer.center.dy).abs(), lessThan(6));
    final midGlasses = tester
        .widgetList<MornyeGlass>(find.byType(MornyeGlass))
        .map((g) => tester.getRect(find.byWidget(g)))
        .where((r) => r.left < 30)
        .toList();
    for (final r in midGlasses) {
      expect(
        (r.center.dy - midPlayer.center.dy).abs(),
        lessThan(4),
        reason: '$r vs $midPlayer',
      );
    }
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpWidget(_app(collapsed: true));
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpWidget(_app(collapsed: true));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final player = tester.getRect(find.byType(MiniPlayer));
    for (final key in ['mornye-compact-leading', 'mornye-compact-search']) {
      final circle = tester.getRect(find.byKey(ValueKey(key)));
      expect(circle.width, MornyeBarSizes.compactCircle, reason: key);
      expect(circle.height, MornyeBarSizes.compactCircle, reason: key);
      expect(circle.height, player.height, reason: key);
      expect(circle.center.dy, player.center.dy, reason: key);
      expect(circle.bottom, 800, reason: key);
    }
    final leading = tester.getRect(
      find.byKey(const ValueKey('mornye-compact-leading')),
    );
    final search = tester.getRect(
      find.byKey(const ValueKey('mornye-compact-search')),
    );
    expect(player.left - leading.right, 8);
    expect(search.left - player.right, 8);
  });
}
