import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('+116 sheets/sliders/switches sin patron caro', () {
    final sheet = File('lib/widgets/mornye_sheet.dart').readAsStringSync();
    expect(sheet, contains('refracts: false'));
    // Contenido de la hoja en su propia capa dentro del vidrio.
    expect(
      sheet,
      contains('child: RepaintBoundary(\n              child: Material('),
    );
    for (final path in [
      'lib/features/settings/settings_screen.dart',
      'lib/features/settings/settings_controls.dart',
      'lib/features/update/update_ui.dart',
    ]) {
      final s = File(path).readAsStringSync();
      expect(s, contains('refracts: false'), reason: path);
      expect(s, contains('samplesBackdrop: false'), reason: path);
    }
    expect(
      File('lib/widgets/mornye_chrome.dart').readAsStringSync(),
      contains('RepaintBoundary(child: track)'),
    );
    expect(
      File('lib/features/player/thin_slider.dart').readAsStringSync(),
      contains('RepaintBoundary('),
    );
    expect(File('pubspec.yaml').readAsStringSync(), contains('1.0.11+116'));
    // La prueba no anuncia oficial: update.json no trae la 1.0.11.
    expect(File('update.json').readAsStringSync(), isNot(contains('1.0.11')));
  });
}
