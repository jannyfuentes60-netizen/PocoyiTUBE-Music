import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/features/update/update_controller.dart';

void main() {
  group('1.0.2 personita, Ajustes PC y botón de actualizaciones', () {
    test('personita solo en móvil, no en PC', () {
      final home = File('lib/features/home/home_screen.dart')
          .readAsStringSync();
      expect(home, contains('if (!isDesktopPlatform)'));
      expect(home, contains('CupertinoIcons.person'));
    });

    test('Ajustes de PC abre aunque la rama siga en Inicio', () {
      final shell = File('lib/features/desktop/desktop_shell.dart')
          .readAsStringSync();
      expect(
        shell,
        contains(
          '_destination == DesktopDestination.settings\n        ? _destination',
        ),
      );
    });

    test('botón manual busca siempre y Windows no ofrece APK', () {
      final controller = File('lib/features/update/update_controller.dart')
          .readAsStringSync();
      expect(controller, contains('if (!manual && _entryCheckDone)'));
      expect(controller, contains('effectiveWindowsUrl'));
      final settings = File('lib/features/settings/settings_screen.dart')
          .readAsStringSync();
      expect(settings, contains('checkUpdate(manual: true)'));
      expect(settings, contains('onTap: checking ? null : check'));
    });

    test('canal Windows de update.json con respaldo sin APK', () {
      final info = UpdateInfo.fromJson(<String, dynamic>{
        'versionName': '1.0.2',
        'versionCode': 34,
        'apkUrl': 'https://example.com/pocoyitube.apk',
        'windowsVersionName': '1.0.2',
        'windowsVersionCode': 34,
        'windowsUrl': 'https://example.com/pocoyitube-windows-setup.exe',
      });
      expect(info.effectiveWindowsVersionCode, 34);
      expect(info.effectiveWindowsUrl, endsWith('.exe'));
      final bare = UpdateInfo.fromJson(<String, dynamic>{
        'versionName': '1.0.2',
        'versionCode': 34,
      });
      expect(bare.effectiveWindowsUrl, contains('/releases'));
      expect(bare.effectiveWindowsUrl, isNot(contains('.apk')));
    });
  });
}
