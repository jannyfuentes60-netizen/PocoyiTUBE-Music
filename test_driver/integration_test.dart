import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// Driver del recorrido iOS: escribe cada captura como PNG en
/// build/ios-simulator-screenshots/ para subirlas como artefacto
/// revisable desde el Galaxy A07.
Future<void> main() async {
  await integrationDriver(
    onScreenshot: (String name, List<int> bytes, [Map<String, Object?>? args]) async {
      final dir = Directory('build/ios-simulator-screenshots');
      await dir.create(recursive: true);
      final file = File('${dir.path}/$name.png');
      await file.writeAsBytes(bytes);
      return true;
    },
  );
}
