import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/features/update/whats_new.dart';

void main() {
  group('1.0.9+98 radio infinita', () {
    test('PlayerState trae estado de radio del host', () {
      final state = PlayerState.fromJson(<String, dynamic>{
        'title': 'Rola',
        'radioActive': true,
        'radioTitle': 'Radio de Rola',
        'radioLoading': true,
        'radioError': 'fallo real',
      });
      expect(state.radioActive, isTrue);
      expect(state.radioTitle, 'Radio de Rola');
      expect(state.radioLoading, isTrue);
      expect(state.radioError, 'fallo real');
      const empty = PlayerState();
      expect(empty.radioActive, isFalse);
      expect(empty.radioError, isNull);
    });

    test('menús y reproductor ofrecen iniciar/salir de radio', () {
      final actions = File('lib/widgets/song_actions.dart').readAsStringSync();
      expect(actions, contains('startRadio'));
      expect(actions, contains('radio: true'));
      final player = File('lib/features/player/player_screen.dart')
          .readAsStringSync();
      expect(player, contains('exitRadio'));
      expect(player, contains('stopRadio'));
      final upNext = File('lib/features/player/up_next_sheet.dart')
          .readAsStringSync();
      expect(upNext, contains('retryRadio'));
      expect(upNext, contains('loadMoreRadio'));
    });

    test('host nativo: umbral amplio, sin recientes, error real', () {
      final host = File(
        'android/app/src/main/kotlin/djfaraon/pocoyitube/music/'
        'host/PlayerHost.kt',
      ).readAsStringSync();
      expect(host, contains('val threshold = if (radioActive) 6 else 2'));
      expect(host, contains('radioRecentIds'));
      expect(host, contains('radioError = "La radio no pudo'));
      expect(host, contains('fun stopRadio()'));
      expect(host, contains('fun retryRadio()'));
      expect(host, contains('fun loadMoreRadio()'));
    });

    test('novedades 98 y update.json intacto en 1.0.8 oficial', () {
      expect(whatsNewNotes(98, 'es'), contains('Radio infinita'));
      final update = jsonDecode(
        File('update.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      expect(update['versionName'], '1.0.8');
      expect(update['versionCode'], 97);
    });
  });
}
