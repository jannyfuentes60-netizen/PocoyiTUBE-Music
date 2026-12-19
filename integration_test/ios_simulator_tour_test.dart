import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pocoyitube_music/main.dart' as app;
import 'package:shared_preferences/shared_preferences.dart';

/// Recorrido automático iOS (simulador en GitHub Actions macOS).
///
/// Run #1 se colgó tras "Xcode build done" sin una sola línea del
/// test: el cuelgue estaba entre lanzar la app y la primera captura
/// del binding. Por eso aquí NO se usa binding.takeScreenshot (las
/// capturas las hace el workflow con simctl cada pocos segundos,
/// pase lo que pase) y cada paso imprime un marcador TOUR: para ver
/// en el log exactamente dónde se detuvo. Fallos de pestañas se
/// acumulan y se reportan al final, sin abortar el recorrido.
///
/// El simulador NO sustituye el iPhone real con AltStore.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  void mark(String step) => debugPrint('TOUR: $step');

  Future<void> settle(WidgetTester tester, [int seconds = 3]) async {
    for (var i = 0; i < seconds * 2; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  testWidgets('recorrido pantallas clave iOS', (tester) async {
    final failures = <String>[];
    mark('inicio');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('initial_setup_completed_v1', true);
    await prefs.setString('app_language_v1', 'spanish');

    mark('arrancando app');
    unawaited(app.main());
    await settle(tester, 8);
    mark('01-inicio');

    Future<bool> tapText(String text) async {
      final finder = find.text(text);
      if (finder.evaluate().isEmpty) {
        failures.add('No se encontró: $text');
        mark('FALTA $text');
        return false;
      }
      await tester.tap(finder.first, warnIfMissed: false);
      await settle(tester, 3);
      return true;
    }

    for (final (label, name) in <(String, String)>[
      ('Radio', '02-radio'),
      ('Biblioteca', '03-biblioteca'),
      ('Buscar', '04-buscar'),
    ]) {
      await tapText(label);
      mark(name);
    }

    final field = find.byType(TextField);
    if (field.evaluate().isNotEmpty) {
      await tester.tap(field.first, warnIfMissed: false);
      await settle(tester, 1);
      await tester.enterText(field.first, 'Payaso de Rodeo');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle(tester, 6);
      mark('05-buscar-resultados');
      final rows = find.byType(ListTile);
      if (rows.evaluate().isNotEmpty) {
        await tester.tap(rows.first, warnIfMissed: false);
        await settle(tester, 5);
        mark('06-reproductor-o-mini');
      } else {
        mark('sin resultados en el runner, no se finge reproducción');
      }
    }

    await tapText('Inicio');
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    await tester.tapAt(Offset(size.width - 36, 64));
    await settle(tester, 3);
    mark('07-ajustes');

    await tapText('Cuenta y integraciones');
    mark('08-cuenta');
    final hayYouTube = find.textContaining('YouTube').evaluate().isNotEmpty;
    final hayDiscord = find.textContaining('Discord').evaluate().isNotEmpty;
    if (!hayYouTube && !hayDiscord) {
      failures.add('Cuenta no muestra YouTube ni Discord');
    }

    mark('fin fallos=${failures.length}');
    expect(failures, isEmpty, reason: failures.join(' · '));
  }, timeout: const Timeout(Duration(minutes: 4)));
}
