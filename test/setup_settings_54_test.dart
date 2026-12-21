import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/l10n/app_strings.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/core/settings/app_settings.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:pocoyitube_music/features/downloads/download_sheet.dart';
import 'package:pocoyitube_music/features/onboarding/initial_setup_screen.dart';
import 'package:pocoyitube_music/features/settings/settings_controls.dart';
import 'package:pocoyitube_music/features/settings/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeHost extends HostChannel {
  InitialPermissions permissions = const InitialPermissions();
  DownloadFolderSetting folder = const DownloadFolderSetting();
  DownloadFolderSetting? chooseResult;
  int mediaRequests = 0;
  int notificationRequests = 0;

  @override
  Future<InitialPermissions> getInitialPermissions() async => permissions;

  @override
  Future<bool> requestMediaPermission() async {
    mediaRequests++;
    return permissions.mediaGranted;
  }

  @override
  Future<bool> requestNotificationPermission() async {
    notificationRequests++;
    return permissions.notificationsGranted;
  }

  @override
  Future<DownloadFolderSetting> getDownloadFolder() async => folder;

  @override
  Future<DownloadFolderSetting?> chooseDownloadFolder() async {
    final result = chooseResult;
    if (result != null) folder = result;
    return result;
  }

  @override
  Future<DownloadFolderSetting> clearDownloadFolder() async {
    folder = const DownloadFolderSetting();
    return folder;
  }

  @override
  Future<List<DownloadEntity>> getDownloads() async => const <DownloadEntity>[];

  @override
  Stream<List<DownloadEntity>> get downloadsStream =>
      const Stream<List<DownloadEntity>>.empty();

  @override
  Stream<PlayerState> get playerStateStream =>
      const Stream<PlayerState>.empty();
}

ProviderContainer _container(
  _FakeHost host, {
  AppLanguage language = AppLanguage.spanish,
  DownloadDefaults defaults = const DownloadDefaults(),
  bool setupCompleted = false,
}) {
  final container = ProviderContainer(
    overrides: [
      hostChannelProvider.overrideWithValue(host),
      appLanguageProvider.overrideWith(() => AppLanguageNotifier(language)),
      downloadDefaultsProvider.overrideWith(
        () => DownloadDefaultsNotifier(defaults),
      ),
      initialSetupCompletedProvider.overrideWith(
        () => InitialSetupNotifier(setupCompleted),
      ),
      glassModeProvider.overrideWith(() => GlassModeNotifier(GlassMode.off)),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _pumpLocalized(
  WidgetTester tester,
  ProviderContainer container,
  Widget home,
) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, _) {
          final language = ref.watch(appLanguageProvider);
          return MaterialApp(
            theme: PocoyiTheme.dark,
            locale: language.locale,
            supportedLocales: const <Locale>[Locale('es'), Locale('en')],
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            localeResolutionCallback: (locale, supported) =>
                locale?.languageCode == 'en'
                ? const Locale('en')
                : const Locale('es'),
            home: home,
          );
        },
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PackageInfo.setMockInitialValues(
      appName: 'PocoyiTUBE Music',
      packageName: 'djfaraon.pocoyitube.music',
      version: '5.4',
      buildNumber: '24',
      buildSignature: '',
    );
  });

  testWidgets(
    '5.4 idioma del dispositivo y elegido aplican en vivo y persisten',
    (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
      tester.platformDispatcher.localesTestValue = const <Locale>[
        Locale('en', 'US'),
      ];
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);

      final host = _FakeHost();
      final container = _container(host, language: AppLanguage.system);
      await _pumpLocalized(tester, container, const InitialSetupScreen());

      expect(find.text('Welcome to PocoyiTUBE Music'), findsOneWidget);
      expect(find.text('Step 1 of 6'), findsOneWidget);

      await _tapText(tester, 'Spanish');
      expect(find.text('Bienvenido a PocoyiTUBE Music'), findsOneWidget);
      expect(container.read(appLanguageProvider), AppLanguage.spanish);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppLanguageNotifier.preferenceKey), 'spanish');

      await _tapText(tester, 'Inglés');
      expect(find.text('Welcome to PocoyiTUBE Music'), findsOneWidget);
      expect(prefs.getString(AppLanguageNotifier.preferenceKey), 'english');
    },
  );

  testWidgets(
    '5.4 configuración inicial: permisos separados, denegados no bloquean '
    'y termina en bienvenida vacilona',
    (tester) async {
      // 5.6: filas de ajustes con más aire; se prueba en una
      // pantalla alta tipo teléfono (360x800), no en la corta
      // por defecto del test.
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final host = _FakeHost();
      final container = _container(host);
      await _pumpLocalized(tester, container, const InitialSetupScreen());

      expect(find.text('Paso 1 de 6'), findsOneWidget);
      await _tapText(tester, 'Continuar');

      expect(find.text('Paso 2 de 6'), findsOneWidget);
      expect(find.text('Permiso de multimedia'), findsOneWidget);
      expect(find.text('Dar permiso de multimedia'), findsOneWidget);
      expect(find.text('Permiso de notificaciones'), findsNothing);
      await _tapText(tester, 'Dar permiso de multimedia');
      expect(host.mediaRequests, 1);
      expect(find.text('Permiso no dado'), findsOneWidget);
      await _tapText(tester, 'Continuar');

      expect(find.text('Paso 3 de 6'), findsOneWidget);
      expect(find.text('Permiso de notificaciones'), findsOneWidget);
      expect(find.text('Dar permiso de notificaciones'), findsOneWidget);
      expect(find.text('Permiso de multimedia'), findsNothing);
      await _tapText(tester, 'Dar permiso de notificaciones');
      expect(host.notificationRequests, 1);
      expect(find.text('Permiso no dado'), findsOneWidget);
      await _tapText(tester, 'Continuar');

      expect(find.text('Paso 4 de 6'), findsOneWidget);
      expect(find.text('Carpeta de descargas'), findsOneWidget);
      // 5.6: encabezados de sección en mayúsculas pequeñas.
      expect(find.text('FORMATO POR DEFECTO'), findsOneWidget);
      await _tapText(tester, 'Continuar');

      expect(find.text('Paso 5 de 6'), findsOneWidget);
      expect(find.text('Elige tu diseño'), findsOneWidget);
      expect(find.text('Material 3 Expressive'), findsOneWidget);
      expect(find.text('Liquid Glass'), findsOneWidget);
      expect(
        container.read(designStyleProvider),
        DesignStyle.materialExpressive,
      );
      await _tapText(tester, 'Liquid Glass');
      expect(container.read(designStyleProvider), DesignStyle.glass);
      await _tapText(tester, 'Continuar');

      expect(find.text('Paso 6 de 6'), findsOneWidget);
      expect(find.text('¡Ya quedó!'), findsOneWidget);
      expect(find.textContaining('faraón'), findsNothing);
      expect(find.textContaining('Tu música, tus reglas'), findsOneWidget);
      expect(container.read(initialSetupCompletedProvider), isFalse);

      await _tapText(tester, 'Entrar y a darle play');
      expect(container.read(initialSetupCompletedProvider), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(InitialSetupNotifier.preferenceKey), isTrue);
    },
  );

  testWidgets('5.4 permisos ya dados se muestran listos en cada paso', (
    tester,
  ) async {
    final host = _FakeHost()
      ..permissions = const InitialPermissions(
        mediaGranted: true,
        notificationsGranted: true,
      );
    final container = _container(host, language: AppLanguage.english);
    await _pumpLocalized(tester, container, const InitialSetupScreen());

    await _tapText(tester, 'Continue');
    expect(find.text('Media permission'), findsOneWidget);
    expect(find.text('Permission ready'), findsOneWidget);
    await _tapText(tester, 'Continue');
    expect(find.text('Notifications permission'), findsOneWidget);
    expect(find.text('Permission ready'), findsOneWidget);
    await _tapText(tester, 'Continue');
    await _tapText(tester, 'Continue');
    expect(find.text('Choose your design'), findsOneWidget);
    await _tapText(tester, 'Continue');
    expect(find.text('You’re all set!'), findsOneWidget);
    expect(find.textContaining('Pharaoh'), findsNothing);
    expect(find.textContaining('Volume up'), findsOneWidget);
    expect(find.text('Enter and hit play'), findsOneWidget);
  });

  testWidgets(
    '5.4 carpeta: predeterminada, elegida, no disponible y vuelta atrás',
    (tester) async {
      final host = _FakeHost()
        ..chooseResult = const DownloadFolderSetting(
          uri: 'content://tree/music',
          name: 'Mi música',
          isCustom: true,
        );
      final container = _container(host);
      await _pumpLocalized(
        tester,
        container,
        const Scaffold(body: DownloadFolderControl()),
      );

      expect(
        find.textContaining('Predeterminada: Music/PocoyiTUBE Music'),
        findsOneWidget,
      );
      await _tapText(tester, 'Elegir carpeta');
      expect(find.text('Mi música'), findsOneWidget);
      expect(find.text('Cambiar carpeta'), findsOneWidget);
      expect(find.text('Usar carpeta predeterminada'), findsOneWidget);
      expect(container.read(downloadFolderProvider).value?.isCustom, isTrue);

      await _tapText(tester, 'Usar carpeta predeterminada');
      expect(
        find.textContaining('Predeterminada: Music/PocoyiTUBE Music'),
        findsOneWidget,
      );
      expect(container.read(downloadFolderProvider).value?.isCustom, isFalse);

      host.folder = const DownloadFolderSetting(
        uri: 'content://tree/gone',
        name: 'Borrada',
        isCustom: true,
        available: false,
      );
      await container.read(downloadFolderProvider.notifier).refresh();
      await tester.pump();
      expect(find.textContaining('ya no está disponible'), findsOneWidget);
    },
  );

  testWidgets(
    '5.4 formato/calidad por defecto persisten y la hoja los preselecciona',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'download_default_format_v1': 'FLAC',
        'download_default_bitrate_v1': '192',
        'download_default_flac_depth_v1': 24,
        'download_default_video_height_v1': 720,
      });
      final host = _FakeHost();
      final container = _container(
        host,
        defaults: const DownloadDefaults(
          format: 'FLAC',
          audioBitrate: '192',
          flacBitDepth: 24,
          videoHeight: 720,
        ),
      );
      await _pumpLocalized(
        tester,
        container,
        Scaffold(
          body: Consumer(
            builder: (context, ref, _) => Center(
              child: FilledButton(
                onPressed: () => showDownloadSheet(
                  context,
                  ref,
                  track: const MediaItem(
                    id: 'rola',
                    title: 'Rola de prueba',
                    channel: 'Artista',
                    durationMs: 180000,
                  ),
                ),
                child: const Text('Abrir descarga'),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      await _tapText(tester, 'Abrir descarga');
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('FLAC'), findsOneWidget);
      expect(find.text('FLAC · 24-bit'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);

      await container.read(downloadDefaultsProvider.notifier).setFormat('MP4');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('download_default_format_v1'), 'MP4');
      expect(prefs.getInt('download_default_video_height_v1'), 720);
    },
  );

  testWidgets('5.4 Ajustes muestra idioma, descargas, vidrio y permisos', (
    tester,
  ) async {
    final host = _FakeHost();
    final container = _container(host, setupCompleted: true);
    await _pumpLocalized(
      tester,
      container,
      const Scaffold(body: SettingsContent()),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Idioma'), findsOneWidget);
    expect(find.text('Descargas'), findsOneWidget);
    expect(find.text('Apariencia'), findsOneWidget);
    expect(find.text('Permisos'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Actualizaciones'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Actualizaciones'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Acerca de'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Acerca de'), findsOneWidget);
    expect(find.textContaining('Apoya el desarrollo'), findsNothing);
    expect(find.text('Podcasts'), findsNothing);
  });

  test(
    '5.5 bienvenida neutra y bandera estable entre actualizaciones',
    () async {
      const spanish = AppStrings('es');
      const english = AppStrings('en');
      expect(spanish.finalWelcomeTitle, '¡Ya quedó!');
      expect(
        spanish.finalWelcomeMessage,
        'Tu música, tus reglas. Sube el volumen y a darle play.',
      );
      expect(english.finalWelcomeTitle, 'You’re all set!');
      expect(
        english.finalWelcomeMessage,
        'Your music, your rules. Volume up—now hit play.',
      );
      expect(
        '${spanish.finalWelcomeTitle} ${spanish.finalWelcomeMessage}'
            .toLowerCase(),
        isNot(contains('faraón')),
      );
      expect(
        '${english.finalWelcomeTitle} ${english.finalWelcomeMessage}'
            .toLowerCase(),
        isNot(contains('pharaoh')),
      );

      // La clave es parte del contrato entre versiones: si cambiara,
      // quien ya configuró volvería a ver la pantalla al actualizar.
      expect(InitialSetupNotifier.preferenceKey, 'initial_setup_completed_v1');
      SharedPreferences.setMockInitialValues(<String, Object>{
        InitialSetupNotifier.preferenceKey: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final restored =
          prefs.getBool(InitialSetupNotifier.preferenceKey) ?? false;
      final container = _container(_FakeHost(), setupCompleted: restored);
      expect(container.read(initialSetupCompletedProvider), isTrue);
    },
  );
}
