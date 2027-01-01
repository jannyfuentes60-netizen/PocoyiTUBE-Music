import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/features/jam/jam_screen.dart';

void main() {
  test('+140 Jam: código sin anfitrión no es sala', () {
    expect(jamHasHost(const <JamMember>[], 'yo'), isFalse);
    expect(
      jamHasHost(
        const <JamMember>[
          JamMember(id: 'yo', name: 'Yo', isHost: false),
          JamMember(id: 'otro', name: 'Otro', isHost: false),
        ],
        'yo',
      ),
      isFalse,
    );
    // Uno mismo marcado anfitrión no valida su propio código.
    expect(
      jamHasHost(
        const <JamMember>[JamMember(id: 'yo', name: 'Yo', isHost: true)],
        'yo',
      ),
      isFalse,
    );
    expect(
      jamHasHost(
        const <JamMember>[
          JamMember(id: 'yo', name: 'Yo', isHost: false),
          JamMember(id: 'host', name: 'Ana', isHost: true),
        ],
        'yo',
      ),
      isTrue,
    );
    expect(jamRoomNotFoundError, contains('No existe una sala'));
    expect(jamHostWaitTimeout, const Duration(seconds: 5));
  });

  test('+140 Jam: invitado valida anfitrión antes de entrar', () {
    final source = File('lib/features/jam/jam_screen.dart').readAsStringSync();
    expect(source, contains('_hostFound!.future.timeout'));
    expect(source, contains('state = const JamState(error: jamRoomNotFoundError)'));
    expect(source, contains("busyLabel: 'Buscando la sala…'"));
    // Crear sigue entrando directo como anfitrión.
    expect(source, contains('JamState(role: role, code: code, busy: true)'));
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('version: 1.0.13+146'));
  });
}
