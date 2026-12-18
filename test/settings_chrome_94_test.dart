import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/core/settings/app_settings.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:pocoyitube_music/features/settings/settings_screen.dart';
import 'package:pocoyitube_music/widgets/bottom_clearance.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeHost extends HostChannel {
  @override
  Future<List<DownloadEntity>> getDownloads() async => const <DownloadEntity>[];

  @override
  Stream<List<DownloadEntity>> get downloadsStream =>
      const Stream<List<DownloadEntity>>.empty();

  @override
  Stream<PlayerState> get playerStateStream =>
      const Stream<PlayerState>.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PackageInfo.setMockInitialValues(
      appName: 'PocoyiTUBE Music',
      packageName: 'djfaraon.pocoyitube.music',
      version: '1.0.8',
      buildNumber: '94',
      buildSignature: '',
    );
  });

  testWidgets(
    '+94 Ajustes en la rama: pastillas visibles y atrás por niveles',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            hostChannelProvider.overrideWithValue(_FakeHost()),
            appLanguageProvider.overrideWith(
              () => AppLanguageNotifier(AppLanguage.spanish),
            ),
            glassModeProvider.overrideWith(
              () => GlassModeNotifier(GlassMode.off),
            ),
          ],
          child: MaterialApp.router(
            theme: PocoyiTheme.dark,
            locale: const Locale('es'),
            supportedLocales: const <Locale>[Locale('es'), Locale('en')],
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            // Shell simulado como el real: rama go_router con
            // /settings dentro y pastillas overlay fuera.
            routerConfig: GoRouter(
              initialLocation: '/home',
              routes: <RouteBase>[
                StatefulShellRoute.indexedStack(
                  builder: (context, state, shell) => Scaffold(
                    extendBody: true,
                    body: Stack(
                      children: <Widget>[
                        shell,
                        const Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 126,
                          child: Center(child: Text('PASTILLAS')),
                        ),
                      ],
                    ),
                  ),
                  branches: <StatefulShellBranch>[
                    StatefulShellBranch(
                      routes: <RouteBase>[
                        GoRoute(
                          path: '/home',
                          builder: (context, state) => Scaffold(
                            body: Center(
                              child: ElevatedButton(
                                onPressed: () => context.push('/settings'),
                                child: const Text('Abrir ajustes'),
                              ),
                            ),
                          ),
                        ),
                        GoRoute(
                          path: '/settings',
                          builder: (context, state) => const SettingsPage(),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Abrir ajustes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));

      // Principal: Ajustes + pastillas visibles, despeje presente.
      expect(find.text('Cuenta y integraciones'), findsOneWidget);
      expect(find.text('PASTILLAS'), findsOneWidget);
      expect(
        find.byType(BottomClearanceSpace, skipOffstage: false),
        findsWidgets,
      );

      // Subsección al primer toque; pastillas siguen.
      await tester.ensureVisible(find.text('Descargas').last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Descargas').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('PASTILLAS'), findsOneWidget);
      expect(find.text('Completadas'), findsOneWidget);

      // Atrás del teléfono: a Ajustes principales, no fuera.
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('Cuenta y integraciones'), findsOneWidget);
      expect(find.text('PASTILLAS'), findsOneWidget);

      // Atrás otra vez: sale de Ajustes a la pestaña.
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text('Abrir ajustes'), findsOneWidget);
      expect(find.text('Cuenta y integraciones'), findsNothing);
    },
  );

  testWidgets('+94 despeje inferior constante bajo extendBody', (tester) async {
    // La barra animada cambia padding.bottom del body; el despeje
    // lee viewPadding y su altura no se mueve durante el morph.
    var barHeight = 126.0;
    late StateSetter setBar;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setBar = setState;
            return Scaffold(
              extendBody: true,
              bottomNavigationBar: SizedBox(height: barHeight),
              body: const CustomScrollView(
                slivers: <Widget>[
                  SliverToBoxAdapter(child: SizedBox(height: 500)),
                  SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
                ],
              ),
            );
          },
        ),
      ),
    );
    final before = tester
        .getSize(find.byType(BottomClearanceSpace, skipOffstage: false))
        .height;
    setBar(() => barHeight = 54);
    await tester.pump();
    final after = tester
        .getSize(find.byType(BottomClearanceSpace, skipOffstage: false))
        .height;
    expect(after, before);
    expect(before, greaterThan(126));
  });
}
