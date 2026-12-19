import 'dart:convert';
import 'dart:io' show Platform;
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
  /// 1.0.9+108: en iPhone, SF Pro NATIVA del sistema (pedido de
  /// Linejaque). Flutter mapea `CupertinoSystemText`/
  /// `CupertinoSystemDisplay` a SF Pro Text/Display de iOS sin
  /// copiar ni bundlear ningún archivo de Apple: la fuente la pone
  /// el sistema, con todos sus pesos reales. Android/Windows
  /// siguen con Inter, intactos.
  static String get family =>
      Platform.isIOS ? 'CupertinoSystemText' : 'PocoyiInter';

  /// SF Pro Display para títulos grandes en iPhone; en el resto,
  /// la misma Inter de siempre.
  static String get displayFamily =>
      Platform.isIOS ? 'CupertinoSystemDisplay' : 'PocoyiInter';

  static List<String> get fallback => Platform.isIOS
      ? const <String>['CupertinoSystemText']
      : const <String>['Roboto', 'sans-serif'];

  static bool _loaded = false;

  /// Registra los cinco pesos. Se espera ANTES del primer frame
  /// (en paralelo con SharedPreferences): decodificar ~520 KB de
  /// base64 y registrar cuesta milisegundos y evita el parpadeo de
  /// fuente (texto que nace en Roboto y salta a Inter) y el
  /// re-layout de toda la primera pantalla.
  static Future<void> load() async {
    // iPhone: SF Pro la pone iOS; no se decodifica Inter ni se
    // registra nada (arranque más ligero, cero archivos Apple).
    if (Platform.isIOS) return;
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
