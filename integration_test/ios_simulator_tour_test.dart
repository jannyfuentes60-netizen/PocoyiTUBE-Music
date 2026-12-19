import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pocoyitube_music/main.dart' as app;
import 'package:shared_preferences/shared_preferences.dart';

/// Recorrido automático iOS (simulador en GitHub Actions macOS).
///
/// Instala/arranca la app real y visita Inicio, Radio, Biblioteca,
/// Buscar, Ajustes, Cuenta y reproductor, guardando una captura por
/// pantalla (el driver las escribe como PNG artefacto). No inicia
/// sesión ni toca cuentas reales: Cuenta solo se abre para verificar
/// que la pantalla de login dentro de la app existe y no truena.
///
/// El simulador NO sustituye el iPhone real con AltStore: no prueba
/// firma, Liquid Glass nativo de iOS 26 en hardware, audio de fondo
/// real ni AirPods. Eso lo sigue confirmando el amigo en su iPhone.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle(WidgetTester tester, [int seconds = 4]) async {
    // La app tiene animaciones/timers vivos (vidrio, red): pumpAndSettle
    // puede no asentarse nunca. Bombeo fijo y honesto.
    for (var i = 0; i < seconds * 2; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  Future<void> shot(String name) async {
    await binding.takeScreenshot(name);
  }

  Future<bool> tapText(WidgetTester tester, String text) async {
    final finder = find.text(text);
    if (finder.evaluate().isEmpty) return false;
    await tester.tap(finder.first, warnIfMissed: false);
    await settle(tester, 3);
    return true;
  }

  testWidgets('recorrido pantallas clave iOS', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('initial_setup_completed_v1', true);
    await prefs.setString('app_language_v1', 'spanish');

    await app.main();
    await settle(tester, 8);
    await shot('01-inicio');

    // Pestañas por etiqueta visible de la pastilla de secciones.
    for (final (label, name) in <(String, String)>[
      ('Radio', '02-radio'),
      ('Biblioteca', '03-biblioteca'),
      ('Buscar', '04-buscar'),
    ]) {
      final ok = await tapText(tester, label);
      expect(ok, isTrue, reason: 'No se encontró la pestaña $label');
      await shot(name);
    }

    // Buscar de verdad: escribir y esperar resultados/error honesto.
    final field = find.byType(TextField);
    if (field.evaluate().isNotEmpty) {
      await tester.tap(field.first, warnIfMissed: false);
      await settle(tester, 1);
      await tester.enterText(field.first, 'Payaso de Rodeo');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle(tester, 8);
      await shot('05-buscar-resultados');
    }

    // Reproductor: tocar la primera canción visible si hay resultados.
    // Si la red del runner no da resultados, se captura el estado y
    // no se finge reproducción.
    final rows = find.byType(ListTile);
    if (rows.evaluate().isNotEmpty) {
      await tester.tap(rows.first, warnIfMissed: false);
      await settle(tester, 6);
      await shot('06-reproductor-o-mini');
    }

    // Ajustes: botón de perfil flotante arriba a la derecha.
    await tapText(tester, 'Inicio');
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    await tester.tapAt(Offset(size.width - 36, 64));
    await settle(tester, 3);
    await shot('07-ajustes');

    // Cuenta y integraciones (solo abrir; sin iniciar sesión).
    final cuenta = await tapText(tester, 'Cuenta y integraciones');
    await shot('08-cuenta');
    expect(cuenta, isTrue, reason: 'No se encontró Cuenta y integraciones');

    // La pantalla de cuenta debe ofrecer conectar sin tronar.
    final hayYouTube = find.textContaining('YouTube').evaluate().isNotEmpty;
    final hayDiscord = find.textContaining('Discord').evaluate().isNotEmpty;
    expect(hayYouTube || hayDiscord, isTrue,
        reason: 'Cuenta no muestra YouTube ni Discord');
  }, timeout: const Timeout(Duration(minutes: 6)));
}
