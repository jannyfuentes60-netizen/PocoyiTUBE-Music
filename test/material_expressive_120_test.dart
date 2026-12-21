import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/core/theme/material_expressive_theme.dart';
import 'package:pocoyitube_music/widgets/mornye_chrome.dart';
import 'package:pocoyitube_music/widgets/pocoyi_icon.dart';

void main() {
  test('+120 pubspec y navegación Material real', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('1.0.13+122'));
    final app = File('lib/app.dart').readAsStringSync();
    expect(app, contains('NavigationBar('));
    expect(app, contains('Icons.library_music'));
    expect(app, contains('MaterialExpressiveTheme.build'));
  });

  test('iconos Cupertino se mapean a Material', () {
    expect(materialIconFor(CupertinoIcons.house_fill), Icons.home);
    expect(materialIconFor(CupertinoIcons.ellipsis), Icons.more_vert);
    expect(materialIconFor(CupertinoIcons.play_fill), Icons.play_arrow);
    expect(materialIconFor(CupertinoIcons.square_stack),
        Icons.library_music_outlined);
  });

  testWidgets('render Material: barra, chip, switch, slider, botones',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF6750A4));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          designStyleProvider.overrideWith(
            () => _MaterialDesign(),
          ),
        ],
        child: MaterialApp(
          theme: MaterialExpressiveTheme.build(scheme),
          home: Scaffold(
            appBar: AppBar(title: const Text('Inicio')),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Card(
                  child: ListTile(
                    leading: PocoyiIcon(CupertinoIcons.music_note_list),
                    title: Text('Payaso de Rodeo'),
                    subtitle: Text('Caballo Dorado'),
                    trailing: PocoyiIcon(CupertinoIcons.ellipsis),
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(spacing: 8, children: [
                  FilterChip(
                    label: const Text('Todo'),
                    selected: true,
                    onSelected: (_) {},
                  ),
                  FilterChip(
                    label: const Text('Canciones'),
                    selected: false,
                    onSelected: (_) {},
                  ),
                ]),
                const SizedBox(height: 16),
                Ios27Switch(value: true, onChanged: (_) {}),
                Slider(value: 0.6, onChanged: (_) {}),
                FilledButton(onPressed: () {}, child: const Text('Reproducir')),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: () {},
                  child: const Text('Aleatorio'),
                ),
              ],
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: 0,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home),
                  label: 'Inicio',
                ),
                NavigationDestination(
                  icon: Icon(Icons.radio_outlined),
                  label: 'Radio',
                ),
                NavigationDestination(
                  icon: Icon(Icons.library_music_outlined),
                  label: 'Biblioteca',
                ),
                NavigationDestination(
                  icon: Icon(Icons.search),
                  label: 'Buscar',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(FilterChip), findsNWidgets(2));
    expect(find.byType(Switch), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    expect(find.byIcon(Icons.queue_music), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/material_expressive_120.png'),
    );
  });
}

class _MaterialDesign extends DesignStyleNotifier {
  @override
  DesignStyle build() => DesignStyle.materialExpressive;
}
