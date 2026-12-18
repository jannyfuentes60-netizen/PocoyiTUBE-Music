import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/features/update/whats_new.dart';

void main() {
  group('1.0.8 oficial base 97', () {
    test('pubspec instala encima de la oficial 1.0.8+97', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('version: 1.0.9+98'));
    });

    test('novedades 97 reales en español e inglés, sin karaoke', () {
      final es = whatsNewNotes(97, 'es')!;
      final en = whatsNewNotes(97, 'en')!;
      expect(es, contains('PocoyiTUBE Music 1.0.8'));
      expect(es, contains('Solo suena el modo seleccionado'));
      expect(es, contains('Mejora DSP'));
      expect(es, contains('lossless buscando'));
      expect(es, contains('Ajustes como BitChord'));
      expect(es.toLowerCase(), isNot(contains('karaoke')));
      expect(en, contains('Only the selected mode'));
      expect(en.toLowerCase(), isNot(contains('karaoke')));
    });

    test('update.json sigue anunciando la 1.0.8 oficial', () {
      final update = jsonDecode(
        File('update.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(update['versionName'], '1.0.8');
      expect(update['versionCode'], 97);
      expect(update['windowsVersionName'], '1.0.2');
      expect(update['windowsVersionCode'], 34);
    });
  });
}
