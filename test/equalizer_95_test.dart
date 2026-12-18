import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/core/settings/app_settings.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:pocoyitube_music/features/player/equalizer_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeHost extends HostChannel {
  final List<Map<String, dynamic>> pushes = <Map<String, dynamic>>[];

  @override
  Future<void> setAudioProcessing(Map<String, dynamic> settings) async {
    pushes.add(Map<String, dynamic>.of(settings));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('+95 defaults: Dinámico + mejora DSP prudente', () {
    const settings = AudioProcessingSettings();
    expect(settings.equalizerEnabled, isTrue);
    expect(settings.mode, EqualizerMode.dynamic);
    expect(settings.enhancementEnabled, isTrue);
    expect(settings.enhancementIntensity, 0.5);
    expect(settings.isBypass, isFalse);
    expect(AudioProcessingSettings.bandLabels, <String>[
      '60',
      '150',
      '400',
      '1k',
      '2.5k',
      '6k',
      '14k',
    ]);
  });

  test('+95 presets: 7 bandas y preamp que compensa boosts', () {
    expect(AudioProcessingSettings.presets.length, greaterThanOrEqualTo(10));
    for (final preset in AudioProcessingSettings.presets) {
      expect(preset.bandsDb, hasLength(7), reason: preset.id);
      expect(
        preset.bandsDb.every((db) => db >= -12 && db <= 12),
        isTrue,
        reason: preset.id,
      );
      if (preset.id != 'flat') {
        expect(preset.preampDb, lessThan(0), reason: preset.id);
      }
    }
    final flat = AudioProcessingSettings.presetById('flat')!;
    expect(flat.bandsDb.every((db) => db == 0), isTrue);
    expect(flat.preampDb, 0);
  });

  test('+95 bypass solo con EQ y mejora apagados y balance centro', () {
    const off = AudioProcessingSettings(
      equalizerEnabled: false,
      enhancementEnabled: false,
    );
    expect(off.isBypass, isTrue);
    expect(off.copyWith(balance: 0.2).isBypass, isFalse);
    expect(off.copyWith(enhancementEnabled: true).isBypass, isFalse);
    expect(off.copyWith(equalizerEnabled: true).isBypass, isFalse);
  });

  test('+95 Manual y Dinámico guardan estado por separado', () async {
    final host = _FakeHost();
    final container = ProviderContainer(
      overrides: [hostChannelProvider.overrideWithValue(host)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(audioProcessingProvider.notifier);

    notifier.applyPreset('reggaeton');
    var state = container.read(audioProcessingProvider);
    expect(state.mode, EqualizerMode.manual);
    expect(state.presetId, 'reggaeton');
    expect(state.bandsDb.first, 6.5);

    notifier.setBand(0, 99);
    state = container.read(audioProcessingProvider);
    expect(state.presetId, 'custom');
    expect(state.bandsDb.first, 12);

    notifier.setTone(-2, 2);
    state = container.read(audioProcessingProvider);
    expect(state.mode, EqualizerMode.dynamic);
    expect(state.toneX, -1);
    expect(state.toneY, 1);
    // La curva manual no se borra al pasar a Dinámico.
    expect(state.bandsDb.first, 12);
    expect(state.presetId, 'custom');

    notifier.setMode(EqualizerMode.manual);
    notifier.resetBands();
    state = container.read(audioProcessingProvider);
    expect(state.presetId, 'flat');
    expect(state.bandsDb.every((db) => db == 0), isTrue);
    expect(state.preampDb, 0);
    // El pad dinámico tampoco se borra.
    expect(state.toneX, -1);
    expect(state.toneY, 1);

    notifier.setBalance(-3);
    notifier.setEnhancementIntensity(4);
    await notifier.commit();
    state = container.read(audioProcessingProvider);
    expect(state.balance, -1);
    expect(state.enhancementIntensity, 1);
    expect(host.pushes, isNotEmpty);
    expect(host.pushes.last['mode'], 'manual');
    expect(host.pushes.last['balance'], -1);

    final prefs = await SharedPreferences.getInstance();
    final restored = AudioProcessingSettings.fromPrefs(prefs);
    expect(restored.mode, EqualizerMode.manual);
    expect(restored.presetId, 'flat');
    expect(restored.toneX, -1);
    expect(restored.balance, -1);
    expect(restored.enhancementIntensity, 1);
  });

  testWidgets('+95 pantalla: Dinámico/Manual al primer toque', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final host = _FakeHost();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostChannelProvider.overrideWithValue(host),
          appLanguageProvider.overrideWith(
            () => AppLanguageNotifier(AppLanguage.spanish),
          ),
          glassModeProvider.overrideWith(
            () => GlassModeNotifier(GlassMode.off),
          ),
        ],
        child: MaterialApp(
          theme: PocoyiTheme.dark,
          locale: const Locale('es'),
          supportedLocales: const <Locale>[Locale('es'), Locale('en')],
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          home: const EqualizerScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Ecualizador'), findsWidgets);
    expect(find.text('Dinámico'), findsOneWidget);
    expect(find.text('Manual'), findsOneWidget);
    expect(find.text('TONO'), findsOneWidget);
    expect(find.text('Amplio'), findsOneWidget);
    expect(find.text('Enfocado'), findsOneWidget);

    await tester.tap(find.text('Manual'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Preset'), findsOneWidget);
    expect(find.text('Plano'), findsOneWidget);
    expect(find.text('BANDAS'), findsOneWidget);
    for (final label in AudioProcessingSettings.bandLabels) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Restablecer todas las bandas'), findsOneWidget);
  });
}
