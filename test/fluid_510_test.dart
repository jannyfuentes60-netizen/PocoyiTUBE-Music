import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/features/home/edit_home_screen.dart';
import 'package:pocoyitube_music/widgets/mornye_sheet.dart';
import 'package:pocoyitube_music/widgets/cover_image.dart';
import 'package:pocoyitube_music/widgets/mornye_chrome.dart';

class _FakeHost extends HostChannel {
  @override
  Future<List<({String id, bool visible})>> getHomeLayout() async =>
      const <({String id, bool visible})>[];
}

/// 5.10: el trabón en el medio de la lista. En el rebote de los
/// extremos no entra nada nuevo y va fluido; en el medio cada
/// elemento que entra costaba construir/pintar como si cargara
/// otra vez.
void main() {
  testWidgets('portada chica sin fade-in, grande con crossfade', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              CoverImage(
                url: 'https://i.ytimg.com/vi/abc123XYZ09/maxresdefault.jpg',
                width: 52,
                height: 52,
              ),
              CoverImage(
                url: 'https://i.ytimg.com/vi/abc123XYZ09/maxresdefault.jpg',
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
    expect(images, hasLength(2));
    // Fila/tarjeta: sin animación de opacidad por portada al entrar
    // al scroll.
    expect(images.first.fadeInDuration, Duration.zero);
    // Reproductor: crossfade anti-parpadeo de la 5.5 intacto.
    expect(images.last.fadeInDuration, const Duration(milliseconds: 180));
  });

  testWidgets('vidrio que no muestrea fondo no se reconstruye al deslizar', (
    tester,
  ) async {
    late WidgetRef capturedRef;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return const MornyeGlass.navigation(
                  radius: 22,
                  blurEnabled: true,
                  samplesBackdrop: false,
                  child: SizedBox.square(dimension: 44),
                );
              },
            ),
          ),
        ),
      ),
    );
    CustomPainter? painterOf() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.foregroundPainter)
        .whereType<CustomPainter>()
        .firstOrNull;
    final before = painterOf();
    expect(before, isNotNull);
    // Empieza el scroll: antes esto reconstruía el botón de cada
    // tarjeta visible y en caché, en el frame del gesto.
    capturedRef.read(scrollingProvider.notifier).set(true);
    await tester.pump();
    expect(identical(painterOf(), before), isTrue);
    // Y al parar tampoco.
    capturedRef.read(scrollingProvider.notifier).set(false);
    await tester.pump();
    expect(identical(painterOf(), before), isTrue);
  });

  testWidgets('Editar Inicio respeta el área segura superior', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostChannelProvider.overrideWithValue(_FakeHost()),
        ],
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(padding: EdgeInsets.only(top: 48)),
            child: EditHomeScreen(),
          ),
        ),
      ),
    );
    await tester.pump();
    // El encabezado empieza debajo de la barra de notificaciones
    // (48), no pegado al borde superior.
    final headerTop = tester.getTopLeft(find.byType(MornyeSheetPageHeader)).dy;
    expect(headerTop, greaterThanOrEqualTo(48));
  });
}
