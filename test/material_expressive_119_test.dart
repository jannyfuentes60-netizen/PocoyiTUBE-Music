import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/providers/providers.dart';
import 'package:pocoyitube_music/core/providers/runtime_profile_provider.dart';
import 'package:pocoyitube_music/core/theme/mornye_tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(<String, Object>{});
  test('vidrio default y Material apaga vidrio', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(designStyleProvider), DesignStyle.glass);
    container
        .read(designStyleProvider.notifier)
        .set(DesignStyle.materialExpressive);
    expect(container.read(mornyeGlassLevelProvider), MornyeGlassLevel.flat);
    expect(container.read(glassActuallyEnabledProvider), isFalse);
  });

  test('tema expressive usa scheme dinámico o semilla', () {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF006A6A),
      brightness: Brightness.dark,
    );
    final theme = PocoyiExpressiveTheme.expressive(scheme);
    expect(theme.colorScheme.primary, scheme.primary);
    expect(theme.scaffoldBackgroundColor, scheme.surface);
    expect(theme.useMaterial3, isTrue);
  });
}
