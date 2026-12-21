import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pocoyitube_music/main.dart' as app;
import 'package:shared_preferences/shared_preferences.dart';

/// Recorrido automático iOS (simulador GitHub Actions macOS).
/// Run #3: recorrió todo pero no encontró Cuenta (el tap de perfil
/// no abrió Ajustes, teclado de Buscar encima) y las capturas
/// simctl salieron del home. Ahora: teclado cerrado antes de
/// navegar, perfil por icono, verificación de Ajustes, scroll
/// hasta Cuenta, dump de textos visibles si algo falta, y
/// capturas DENTRO de la app (binding.takeScreenshot con timeout,
/// guardadas por el driver) además de simctl.
/// Buscar sin resultados en el runner NO es fallo ni se finge.
/// El simulador NO sustituye el iPhone real con AltStore.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  void mark(String step) => debugPrint('TOUR: $step');

  Future<void> settle(WidgetTester tester, [int seconds = 3]) async {
    for (var i = 0; i < seconds * 2; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  Future<void> shot(String name) async {
    try {
      await binding.takeScreenshot(name).timeout(const Duration(seconds: 15));
      mark('captura $name');
    } catch (e) {
      mark('captura $name falló: $e');
    }
  }

  void dumpTexts() {
    final texts = find
        .byType(Text)
        .evaluate()
        .map((e) => (e.widget as Text).data ?? '')
        .where((t) => t.isNotEmpty)
        .take(40)
        .join(' | ');
    mark('DUMP $texts');
  }

  testWidgets('recorrido iOS Material 3 Expressive', (tester) async {
    final failures = <String>[];

    // Verificación Material honesta por pantalla: NavigationBar
    // real con 4 destinos e iconos Material, superficie tonal del
    // tema (no vidrio) y sin BackdropFilter en la barra inferior.
    void checkMaterial(String step) {
      final nav = find.byType(NavigationBar);
      if (nav.evaluate().isEmpty) {
        failures.add('$step: sin NavigationBar Material');
        dumpTexts();
        return;
      }
      final bar = tester.widget<NavigationBar>(nav.first);
      if (bar.destinations.length != 4) {
        failures.add('$step: NavigationBar con ${bar.destinations.length} destinos');
      }
      final ctx = tester.element(nav.first);
      final theme = Theme.of(ctx);
      if (!theme.useMaterial3) failures.add('$step: tema sin Material 3');
      final icons = find
          .descendant(of: nav.first, matching: find.byType(Icon))
          .evaluate()
          .map((e) => (e.widget as Icon).icon)
          .toSet();
      final materialIcons = <IconData>{
        Icons.home, Icons.home_outlined, Icons.radio, Icons.radio_outlined,
        Icons.library_music, Icons.library_music_outlined, Icons.search,
      };
      if (icons.intersection(materialIcons).length < 4) {
        failures.add('$step: iconos de barra no Material: $icons');
      }
      if (find
          .descendant(of: nav.first, matching: find.byType(BackdropFilter))
          .evaluate()
          .isNotEmpty) {
        failures.add('$step: BackdropFilter de vidrio en la barra Material');
      }
      mark('$step Material OK destinos=${bar.destinations.length} '
          'superficie=${theme.colorScheme.surface} primario=${theme.colorScheme.primary}');
    }
    mark('inicio');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('initial_setup_completed_v1', true);
    await prefs.setString('app_language_v1', 'spanish');
    // Material 3 Expressive desde el arranque (no vidrio): diseño
    // guardado + semilla; en iPhone el color sale de la semilla.
    await prefs.setString('design_style_v1', 'materialExpressive');
    await prefs.setInt('material_seed_v1', 0xFF006A6A);
    await prefs.setString('material_color_mode_v1', 'seed');

    mark('arrancando app');
    unawaited(app.main());
    await settle(tester, 8);
    mark('01-inicio');
    checkMaterial('01-inicio');
    await shot('material-01-inicio');

    Future<bool> tapText(String text, {bool last = false}) async {
      final finder = find.text(text).hitTestable();
      if (finder.evaluate().isEmpty) {
        failures.add('No se encontró: $text');
        mark('FALTA $text');
        dumpTexts();
        return false;
      }
      await tester.tap(last ? finder.last : finder.first, warnIfMissed: false);
      await settle(tester, 3);
      return true;
    }

    await tapText('Radio', last: true);
    mark('02-radio');
    checkMaterial('02-radio');
    await shot('material-02-radio');

    // DJ Pocoyin IA: entrar desde la tarjeta en Radio y verificar
    // pantalla/controles. El audio y la voz NO se pueden comprobar
    // en el simulador: no se finge, solo pantalla y guion visible.
    final djCard = find.textContaining('DJ Pocoyin IA');
    if (djCard.evaluate().isNotEmpty) {
      await tester.ensureVisible(djCard.first);
      await settle(tester, 1);
      await tester.tap(djCard.first, warnIfMissed: false);
      await settle(tester, 8);
      mark('02b-dj-pocoyin');
      await shot('material-02b-dj-pocoyin');
      final enDj = find.textContaining('DJ Pocoyin IA').evaluate().isNotEmpty;
      final haySalir =
          find.textContaining('Salir').evaluate().isNotEmpty ||
          find.byIcon(Icons.close).hitTestable().evaluate().isNotEmpty;
      final sinHistorial = find
          .textContaining('historial')
          .evaluate()
          .isNotEmpty;
      if (!enDj || (!haySalir && !sinHistorial)) {
        failures.add('DJ Pocoyin IA no mostró pantalla ni controles');
        dumpTexts();
      } else {
        mark(
          haySalir
              ? 'DJ Pocoyin pantalla y controles visibles; voz/audio no verificables en simulador'
              : 'DJ Pocoyin sin historial en el runner, mensaje honesto visible',
        );
      }
      // DJ vive en el reproductor normal (+114): no hay Salir ni
      // X en móvil, solo tirador. Run #7: sin cerrar el reproductor
      // las pestañas quedan tapadas (hitTestable vacío) y todo el
      // resto del tour falla aunque los textos existan detrás.
      // Cerrar siempre: tap al tirador / arrastre hacia abajo,
      // hasta que Biblioteca vuelva a ser tocable.
      for (var intento = 0; intento < 4; intento++) {
        if (find.text('Biblioteca').hitTestable().evaluate().isNotEmpty) {
          break;
        }
        final salir = find.textContaining('Salir').hitTestable();
        final cerrar = find.byIcon(Icons.close).hitTestable();
        final size = tester.view.physicalSize / tester.view.devicePixelRatio;
        if (salir.evaluate().isNotEmpty) {
          await tester.tap(salir.first, warnIfMissed: false);
        } else if (cerrar.evaluate().isNotEmpty) {
          await tester.tap(cerrar.first, warnIfMissed: false);
        } else if (intento.isEven) {
          // Tap al tirador centrado arriba (minimiza).
          await tester.tapAt(Offset(size.width / 2, 84));
        } else {
          // Arrastre del tirador hacia abajo.
          await tester.dragFrom(
            Offset(size.width / 2, 84),
            const Offset(0, 520),
          );
        }
        await settle(tester, 2);
      }
      if (find.text('Biblioteca').hitTestable().evaluate().isEmpty) {
        failures.add('No se pudo cerrar el reproductor tras DJ Pocoyin');
        dumpTexts();
      } else {
        mark('02c-dj-salir reproductor cerrado, pestañas tocables');
      }
      checkMaterial('02c-dj-salir');
      await shot('material-02c-dj-salir');
    } else {
      failures.add('No se encontró tarjeta DJ Pocoyin IA en Radio');
      dumpTexts();
    }

    for (final (label, name) in <(String, String)>[
      ('Biblioteca', '03-biblioteca'),
      ('Buscar', '04-buscar'),
    ]) {
      await tapText(label, last: true);
      mark(name);
      checkMaterial(name);
      await shot('material-$name');
    }

    final field = find.byType(TextField);
    if (field.evaluate().isNotEmpty) {
      await tester.tap(field.first, warnIfMissed: false);
      await settle(tester, 1);
      await tester.enterText(field.first, 'Payaso de Rodeo');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle(tester, 10);
      mark('05-buscar-resultados');
      await shot('material-05-buscar');
      final hayResultado = find.textContaining('Payaso').evaluate().isNotEmpty;
      if (hayResultado) {
        mark('buscar con resultados reales');
      } else {
        // Runner sin red útil para InnerTube: honesto, no fallo.
        mark('sin resultados en el runner, no se finge reproducción');
        dumpTexts();
      }
    }
    // Cerrar teclado antes de navegar (run #3: tapaba el perfil).
    await tester.testTextInput.receiveAction(TextInputAction.done);
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(tester, 2);

    await tapText('Inicio', last: true);
    await settle(tester, 2);

    // Perfil/Ajustes por icono persona; respaldo: esquina superior.
    // hitTestable: las pestañas inactivas siguen montadas y su
    // personita oculta era la primera (run #5: tap a widget
    // tapado, nunca abrió Ajustes y el dump quedó en Radio).
    for (var intento = 0; intento < 3; intento++) {
      if (find
          .textContaining('Cuenta y integraciones')
          .hitTestable()
          .evaluate()
          .isNotEmpty) {
        break;
      }
      final person = find.byIcon(Icons.person_outline).hitTestable().evaluate().isNotEmpty ? find.byIcon(Icons.person_outline).hitTestable() : find.byIcon(CupertinoIcons.person).hitTestable();
      if (person.evaluate().isNotEmpty) {
        await tester.tap(person.first, warnIfMissed: false);
        await settle(tester, 3);
        if (find.textContaining('Ajustes').evaluate().isNotEmpty ||
            find.textContaining('Cuenta').evaluate().isNotEmpty) {
          break;
        }
      } else {
        break;
      }
    }
    final person = find.byIcon(Icons.person_outline).hitTestable().evaluate().isNotEmpty ? find.byIcon(Icons.person_outline).hitTestable() : find.byIcon(CupertinoIcons.person).hitTestable();
    if (person.evaluate().isEmpty &&
        find.textContaining('Ajustes').evaluate().isEmpty) {
      final size = tester.view.physicalSize / tester.view.devicePixelRatio;
      await tester.tapAt(Offset(size.width - 36, 64));
    }
    await settle(tester, 3);
    mark('07-ajustes');
    checkMaterial('07-ajustes');
    await shot('material-07-ajustes');
    if (find.textContaining('Ajustes').evaluate().isEmpty &&
        find.textContaining('Cuenta').evaluate().isEmpty) {
      failures.add('No abrió Ajustes');
      dumpTexts();
    }

    // Apariencia: diseño Material elegido y selector de color.
    final apariencia = find.textContaining('Apariencia').hitTestable();
    if (apariencia.evaluate().isNotEmpty) {
      await tester.ensureVisible(apariencia.first);
      await settle(tester, 1);
      await tester.tap(apariencia.first, warnIfMissed: false);
      await settle(tester, 3);
      mark('07b-apariencia');
      await shot('material-07b-apariencia');
      if (find.textContaining('Material 3').evaluate().isEmpty) {
        failures.add('Apariencia no muestra Material 3 Expressive');
        dumpTexts();
      }
      // Volver a Ajustes (flecha Material o esquina).
      final back = find.byIcon(Icons.arrow_back).hitTestable();
      if (back.evaluate().isNotEmpty) {
        await tester.tap(back.first, warnIfMissed: false);
      } else {
        await tester.tapAt(const Offset(36, 64));
      }
      await settle(tester, 3);
    } else {
      mark('Apariencia no visible sin scroll, se omite sin fingir');
    }

    // Cuenta está arriba en Ajustes; scroll por si el título
    // grande la empuja fuera de pantalla.
    final cuenta = find.textContaining('Cuenta y integraciones');
    if (cuenta.evaluate().isEmpty) {
      final scrollable = find.byType(Scrollable).hitTestable();
      if (scrollable.evaluate().isNotEmpty) {
        try {
          await tester.scrollUntilVisible(
            cuenta,
            200,
            scrollable: scrollable.first,
            maxScrolls: 10,
            duration: const Duration(milliseconds: 300),
          );
        } catch (_) {}
        await settle(tester, 1);
      }
    }
    if (cuenta.evaluate().isNotEmpty) {
      await tester.ensureVisible(cuenta.first);
      await settle(tester, 1);
      await tester.tap(cuenta.hitTestable().first, warnIfMissed: false);
      await settle(tester, 3);
    } else {
      failures.add('No se encontró: Cuenta y integraciones');
      mark('FALTA Cuenta y integraciones');
      dumpTexts();
    }
    mark('08-cuenta');
    await shot('material-08-cuenta');
    final hayYouTube = find.textContaining('YouTube').evaluate().isNotEmpty;
    final hayDiscord = find.textContaining('Discord').evaluate().isNotEmpty;
    if (!hayYouTube && !hayDiscord) {
      failures.add('Cuenta no muestra YouTube ni Discord');
      dumpTexts();
    }

    mark('fin fallos=${failures.length}');
    expect(failures, isEmpty, reason: failures.join(' · '));
  }, timeout: const Timeout(Duration(minutes: 4)));
}
// Redisparo iOS Simulator Tests 2026-12-21: solo comentario, sin cambios funcionales.
