import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/core/settings/app_settings.dart';
import 'package:pocoyitube_music/widgets/material_color_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('+121 oficial y setup Material con elección final', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('version: 1.0.12+121'),
    );
    final setup = File('lib/features/onboarding/initial_setup_screen.dart')
        .readAsStringSync();
    expect(setup, contains('_totalSteps = 6'));
    expect(setup, contains('Elige tu diseño'));
    expect(setup, contains('Liquid Glass'));
    expect(setup, contains('MaterialColorPicker'));
    final app = File('lib/app.dart').readAsStringSync();
    expect(app, contains('effectiveMaterialProvider'));
    expect(app, contains('MaterialColorMode.dynamic'));
  });

  test('setup sin completar fuerza Material aunque diseño sea vidrio', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(designStyleProvider), DesignStyle.glass);
    expect(container.read(effectiveMaterialProvider), isTrue);
  });

  testWidgets('semilla cambia color y se guarda; dinámico opcional', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: MaterialColorPicker())),
      ),
    );
    // Tercera semilla (roja): el modo vuelve a semilla y cambia.
    await tester.tap(find.byType(CircleAvatar).at(2));
    await tester.pump();
    expect(container.read(materialSeedProvider), materialSeedOptions[2]);
    expect(container.read(materialColorModeProvider), MaterialColorMode.seed);
    final scheme = ColorScheme.fromSeed(
      seedColor: Color(container.read(materialSeedProvider)),
    );
    expect(scheme.primary, isNot(Color(materialSeedOptions[0])));
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(
      container.read(materialColorModeProvider),
      MaterialColorMode.dynamic,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getInt(MaterialSeedNotifier.preferenceKey),
      materialSeedOptions[2],
    );
    expect(prefs.getString(MaterialColorModeNotifier.preferenceKey), 'dynamic');
  });
}
