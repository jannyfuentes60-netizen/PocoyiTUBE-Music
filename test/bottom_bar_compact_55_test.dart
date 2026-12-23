import 'dart:async';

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
import 'package:pocoyitube_music/widgets/pocoyi_icon.dart';

class _FakeHost extends HostChannel {
  @override
  Future<List<DownloadEntity>> getDownloads() async => const <DownloadEntity>[
    DownloadEntity(
      id: 'x',
      title: 'DURA!',
      channel: 'Emi Blue',
      status: 'DOWNLOADING',
      progress: 10,
    ),
  ];

  @override
  Stream<List<DownloadEntity>> get downloadsStream =>
      const Stream<List<DownloadEntity>>.empty();

  @override
  Stream<PlayerState> get playerStateStream =>
      const Stream<PlayerState>.empty();
}

void main() {
  Widget bar({
    required int selectedIndex,
    required void Function(String action) onAction,
  }) {
    return ProviderScope(
      overrides: [
        hostChannelProvider.overrideWithValue(_FakeHost()),
        glassModeProvider.overrideWith(() => GlassModeNotifier(GlassMode.off)),
      ],
      child: MaterialApp(
        locale: const Locale('es'),
        supportedLocales: const <Locale>[Locale('es'), Locale('en')],
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        theme: PocoyiTheme.dark,
        home: Scaffold(
          bottomNavigationBar: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: MornyeBottomBar(
              collapsed: true,
              destinations:
                  const <({String label, IconData icon, IconData activeIcon})>[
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
              selectedIndex: selectedIndex,
              onSelected: (index) => onAction('select:$index'),
              onHome: () => onAction('home'),
              onSearch: () => onAction('search'),
              onExpand: () => onAction('expand'),
              glassEnabled: false,
            ),
          ),
        ),
      ),
    );
  }

  bool hasSelectedIcon(WidgetTester tester, IconData icon) {
    // El color seleccionado (rojo Mornye) va en el IconButton de la
    // bolita; el Icon lo hereda.
    for (final button in tester.widgetList<IconButton>(
      find.byType(IconButton),
    )) {
      if (button.color != MornyeRed.redDark) continue;
      final icons = find.descendant(
        of: find.byWidget(button),
        matching: find.byWidgetPredicate(
          (w) => w is PocoyiIcon && w.icon == icon,
        ),
      );
      if (icons.evaluate().isNotEmpty) return true;
    }
    return false;
  }

  testWidgets('compacto en Biblioteca: Biblioteca seleccionada, '
      'insignia visible y tap expande sin cambiar de sección', (tester) async {
    final actions = <String>[];
    await tester.pumpWidget(bar(selectedIndex: 2, onAction: actions.add));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(hasSelectedIcon(tester, CupertinoIcons.square_stack), isTrue);
    // Insignia de descargas activas también en la bolita compacta.
    expect(find.text('1'), findsWidgets);

    await tester.tap(
      find.byKey(const ValueKey('mornye-compact-leading')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(actions, <String>['expand']);
  });

  testWidgets('compacto en Buscar: izquierda Inicio, derecha Buscar '
      'seleccionada; tap en Buscar expande y en Inicio navega', (tester) async {
    final actions = <String>[];
    await tester.pumpWidget(bar(selectedIndex: 3, onAction: actions.add));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      find.byWidgetPredicate(
        (w) => w is PocoyiIcon && w.icon == CupertinoIcons.house,
      ),
      findsWidgets,
    );
    expect(hasSelectedIcon(tester, CupertinoIcons.search), isTrue);
    expect(hasSelectedIcon(tester, CupertinoIcons.house), isFalse);

    await tester.tap(
      find.byKey(const ValueKey('mornye-compact-search')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(actions, <String>['expand']);

    await tester.tap(
      find.byKey(const ValueKey('mornye-compact-leading')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(actions, <String>['expand', 'home']);
  });

  testWidgets('compacto en Inicio: Inicio seleccionado y tap expande', (
    tester,
  ) async {
    final actions = <String>[];
    await tester.pumpWidget(bar(selectedIndex: 0, onAction: actions.add));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(hasSelectedIcon(tester, CupertinoIcons.house_fill), isTrue);
    await tester.tap(
      find.byKey(const ValueKey('mornye-compact-leading')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(actions, <String>['expand']);
  });
}
