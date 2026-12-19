import 'dart:convert';

import 'package:flutter/services.dart';

/// Voces grabadas de DJ Pocoyin IA (+112): 10 frases generales en
/// español (Jorge) y 10 en inglés (Guy), generadas con ttsmp3.
/// La 1 es el hola y NO se repite; las demás rotan cada 3
/// canciones. Sin nombres de canciones: sirven para cualquier
/// sesión y la sesión no tiene fin ni cierre.
const List<String> djPhrasesEs = <String>[
  'Hola, soy DJ Pocoyin IA. Armé esta sesión con tus gustos.',
  'Empezamos con una de las que más has estado escuchando.',
  'Seguimos con algo de tus favoritos.',
  'Esta viene de tu historial.',
  'Ahora algo parecido a lo que te gusta.',
  'Cambio de bloque, pero sin bajar el ritmo.',
  'Esta es para seguir en el mismo ambiente.',
  'Te traigo una que seguro conoces.',
  'Ahora una para descubrir.',
  'Volvemos a tus gustos de siempre.',
];

const List<String> djPhrasesEn = <String>[
  'Hi, I am DJ Pocoyin IA. I built this session around your taste.',
  'We start with one you have been playing a lot.',
  'Next, something from your favorites.',
  'This one comes from your history.',
  'Now something close to what you like.',
  'New block, same energy.',
  'This keeps the same mood going.',
  'Here is one you probably know.',
  'Now something new to discover.',
  'Back to your all-time taste.',
];

class DjVoiceClip {
  const DjVoiceClip(this.asset, this.text, this.key);
  final String asset;
  final String text;

  /// es_01..es_10 / en_01..en_10, clave en envelopes.json.
  final String key;
}

/// Clip para el número de presentación [announcement] (0 = hola,
/// solo la primera vez; después rota 2..10 sin repetir el hola).
DjVoiceClip djVoiceClip(int announcement, String languageCode) {
  final english = languageCode == 'en';
  final phrases = english ? djPhrasesEn : djPhrasesEs;
  final index = announcement <= 0 ? 0 : 1 + (announcement - 1) % 9;
  final key =
      '${english ? 'en' : 'es'}_${(index + 1).toString().padLeft(2, '0')}';
  return DjVoiceClip('assets/dj/$key.mp3', phrases[index], key);
}

/// ¿Toca voz en esta canción? Hola al entrar (canción 1) y luego
/// una voz cada 3 canciones (4, 7, 10, ...), sin fin.
bool djVoiceDue(int playedCount) =>
    playedCount >= 1 && (playedCount - 1) % 3 == 0;

/// Envolvente de amplitud de cada clip (RMS cada 50 ms, 0..1),
/// precalculada del MP3 real: la bola verde pulsa según la voz.
class DjEnvelopes {
  DjEnvelopes(this._byKey);
  final Map<String, List<double>> _byKey;

  static Future<DjEnvelopes> load() async {
    final raw = await rootBundle.loadString('assets/dj/envelopes.json');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return DjEnvelopes(<String, List<double>>{
      for (final entry in decoded.entries)
        entry.key: <double>[
          for (final amp
              in (entry.value as Map<String, dynamic>)['amps'] as List)
            (amp as num).toDouble(),
        ],
    });
  }

  double amplitudeAt(String key, Duration elapsed) {
    final amps = _byKey[key];
    if (amps == null || amps.isEmpty) return 0;
    final index = elapsed.inMilliseconds ~/ 50;
    if (index < 0) return amps.first;
    if (index >= amps.length) return 0;
    return amps[index];
  }
}
