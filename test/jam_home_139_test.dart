import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('+139 Jam vive como tarjeta en Inicio, no en Ajustes', () {
    final home = File('lib/features/home/home_screen.dart').readAsStringSync();
    final settings = File(
      'lib/features/settings/settings_screen.dart',
    ).readAsStringSync();
    final app = File('lib/app.dart').readAsStringSync();
    final pubspec = File('pubspec.yaml').readAsStringSync();

    expect(home, contains('class JamHomeCard'));
    expect(home, contains('const SliverToBoxAdapter(child: JamHomeCard())'));
    expect(home, contains("context.push('/jam')"));
    expect(home, contains('MaterialGroupedBox'));
    expect(home, contains('MornyeGlassPanel'));
    expect(home, contains('Escucha con amigos en tiempo real'));
    expect(settings, isNot(contains('JamScreen')));
    expect(settings, isNot(contains("title: 'Jam'")));
    expect(app, contains("path: '/jam'"));
    expect(pubspec, contains('version: 1.0.13+141'));
  });
}
