import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show ByteData, FontLoader;

import 'pocoyi_font_data.dart';

/// Familia tipográfica de toda la app (1.0.8+92).
///
/// Inter 4.1 (OFL 1.1), la gemela legal de SF Pro: el archivo
/// oficial de Apple no puede redistribuirse en un repo público.
/// Pesos reales 400/500/600/700/800 registrados desde el subset
/// latin que viaja en `pocoyi_font_data.dart`; el motor lee el
/// peso de cada archivo (OS/2) y casa con `FontWeight` igual que
/// con una fuente de assets. Glifos fuera del subset (emoji, CJK
/// en nombres de artistas) caen a la fuente del sistema por el
/// fallback del motor, sin cuadritos.
abstract final class PocoyiFont {
  static const String family = 'PocoyiInter';

  static const List<String> fallback = <String>['Roboto', 'sans-serif'];

  static bool _loaded = false;

  /// Registra los cinco pesos. Se espera ANTES del primer frame
  /// (en paralelo con SharedPreferences): decodificar ~520 KB de
  /// base64 y registrar cuesta milisegundos y evita el parpadeo de
  /// fuente (texto que nace en Roboto y salta a Inter) y el
  /// re-layout de toda la primera pantalla.
  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    // 1.0.9+101: decodificar ~520 KB de base64 en el hilo
    // principal antes del primer frame lo dejaba pegado; se
    // decodifica en un isolate y main ya no espera la fuente.
    final decoded = await Isolate.run(
      () => const <String>[
        kInterRegularBase64,
        kInterMediumBase64,
        kInterSemiBoldBase64,
        kInterBoldBase64,
        kInterExtraBoldBase64,
      ].map(base64Decode).toList(),
    );
    final loader = FontLoader(family);
    for (final bytes in decoded) {
      loader.addFont(
        Future<ByteData>.value(
          ByteData.view(Uint8List.fromList(bytes).buffer),
        ),
      );
    }
    await loader.load();
  }
}
