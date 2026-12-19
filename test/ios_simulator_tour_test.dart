import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('recorrido iOS simulador existe y cubre pantallas clave', () {
    final tour =
        File('integration_test/ios_simulator_tour_test.dart').readAsStringSync();
    for (final label in <String>[
      'Radio',
      'Biblioteca',
      'Buscar',
      'Cuenta y integraciones',
      'takeScreenshot',
    ]) {
      expect(tour, contains(label), reason: label);
    }
    final driver = File('test_driver/integration_test.dart').readAsStringSync();
    expect(driver, contains('ios-simulator-screenshots'));
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('integration_test:'));
    // No tocar el actualizador oficial desde el harness de pruebas.
    final update = File('update.json').readAsStringSync();
    expect(update, contains('1.0.8'));
  });
}
