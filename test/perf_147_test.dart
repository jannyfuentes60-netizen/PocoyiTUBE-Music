import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
void main() {
  test('+147 grupo hoisted, cuerpo fuera, barra se une', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: 1.0.13+147'));
    final app = File('lib/app.dart').readAsStringSync();
    expect(app, contains('GlassBackdropGroup.hoisted'));
    expect(app, contains('BackdropGroup('));
    expect(app, isNot(contains('child: GlassBackdropGroup(\n          child: Stack')));
    final bar = File('lib/widgets/mornye_bottom_bar.dart').readAsStringSync();
    expect(bar, contains('joinEnclosing: true'));
  });
}
