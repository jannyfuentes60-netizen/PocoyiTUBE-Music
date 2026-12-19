import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// 1.0.9+108: Discord iOS en blanco mudo (captura del amigo) y
// SF Pro nativa en iPhone.
void main() {
  test('login iOS: cargando, error real y Reintentar, nunca blanco', () {
    final swift = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(swift, contains('WKUIDelegate'));
    expect(swift, contains('createWebViewWith'));
    expect(swift, contains('didFailProvisionalNavigation'));
    expect(swift, contains('webViewWebContentProcessDidTerminate'));
    expect(swift, contains('allowsContentJavaScript = true'));
    expect(swift, contains('Cargando Discord'));
    expect(swift, contains('Reintentar'));
    expect(swift, contains('cargó en blanco'));
    // UA Safari de escritorio para Discord, no móvil "abre la app".
    expect(swift, contains('Macintosh; Intel Mac OS X'));
    expect(swift, isNot(contains('CPU iPhone OS 18_0')));
    // YouTube mismo patrón de overlay/error.
    expect(swift, contains('Cargando YouTube'));
    // Token sigue en Keychain, Rich Presence fijo intacto.
    expect(swift, contains('kSecClassGenericPassword'));
    final discord = File(
      'lib/core/discord/discord_presence.dart',
    ).readAsStringSync();
    expect(discord, contains("kDiscordApplicationId = '1582563521475121296'"));
  });

  test('iPhone SF Pro nativa del sistema, sin archivo Apple', () {
    final font = File('lib/core/theme/pocoyi_font.dart').readAsStringSync();
    expect(font, contains("Platform.isIOS ? 'CupertinoSystemText'"));
    expect(font, contains("Platform.isIOS ? 'CupertinoSystemDisplay'"));
    // En iOS no se decodifica ni registra Inter.
    expect(font, contains('if (Platform.isIOS) return;'));
    // Android/Windows siguen Inter.
    expect(font, contains("'PocoyiInter'"));
    final theme = File(
      'lib/core/theme/mornye_tokens.dart',
    ).readAsStringSync();
    expect(theme, contains('fontFamily: PocoyiFont.displayFamily'));
    expect(theme, contains('fontFamily: PocoyiFont.family'));
    // Ningún archivo SF Pro bundlado en el repo.
    final ios = Directory('ios').listSync(recursive: true);
    expect(
      ios.where(
        (e) => e.path.toLowerCase().contains('sfpro') ||
            e.path.toLowerCase().contains('sf-pro'),
      ),
      isEmpty,
    );
  });

  test('versión +108 y update.json sigue oficial 1.0.8', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('1.0.9+108'));
    final update = File('update.json').readAsStringSync();
    expect(update, contains('"version": "1.0.8"'));
    expect(update, contains('"versionCode": 97'));
  });
}
