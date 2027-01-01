import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/models/media.dart';
import 'package:pocoyitube_music/features/jam/jam_screen.dart';

void main() {
  const personal = PlayerTrack(
    title: 'Mía',
    channel: 'Artista',
    videoId: 'personal1',
  );
  const other = PlayerTrack(
    title: 'De la sala',
    channel: 'Otro',
    videoId: 'jam123456',
  );

  test('+142 la cola personal se guarda aparte y se restaura', () {
    final snapshot = jamSnapshotFromPlayer(
      const PlayerState(
        videoId: 'personal1',
        positionMs: 42000,
        isPlaying: true,
        currentIndex: 0,
        queue: <PlayerTrack>[personal, other],
      ),
    );
    expect(snapshot.queue.length, 2);
    expect(snapshot.current?.videoId, 'personal1');
    expect(snapshot.positionMs, 42000);
    expect(snapshot.isPlaying, isTrue);
    // La cola Jam crece sin tocar la personal guardada.
    final jamQueue = jamQueueAfterAdd(const <PlayerTrack>[other], personal);
    expect(jamQueue.length, 2);
    expect(snapshot.queue.first.videoId, 'personal1');
  });

  test('+142 permisos: todos, seleccionados y solo anfitrión', () {
    expect(
      jamCanAdd(
        permission: JamAddPermission.everyone,
        isHost: false,
        memberId: 'a',
        selectedIds: const <String>{},
      ),
      isTrue,
    );
    expect(
      jamCanAdd(
        permission: JamAddPermission.selected,
        isHost: false,
        memberId: 'a',
        selectedIds: const <String>{'a'},
      ),
      isTrue,
    );
    expect(
      jamCanAdd(
        permission: JamAddPermission.selected,
        isHost: false,
        memberId: 'b',
        selectedIds: const <String>{'a'},
      ),
      isFalse,
    );
    expect(
      jamCanAdd(
        permission: JamAddPermission.hostOnly,
        isHost: false,
        memberId: 'a',
        selectedIds: const <String>{'a'},
      ),
      isFalse,
    );
    expect(
      jamCanAdd(
        permission: JamAddPermission.hostOnly,
        isHost: true,
        memberId: 'host',
        selectedIds: const <String>{},
      ),
      isTrue,
    );
    expect(
      JamAddPermissionLabel.fromWire('selected'),
      JamAddPermission.selected,
    );
    expect(
      JamAddPermissionLabel.fromWire('basura'),
      JamAddPermission.everyone,
    );
  });

  test('+142 versión y sincronía de permisos en el código', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('version: 1.0.13+147'));
    final jam = File('lib/features/jam/jam_screen.dart').readAsStringSync();
    expect(jam, contains("'addPermission': _addPermission.wire"));
    expect(jam, contains("'queue_add'"));
    expect(jam, contains('Cola de la sala'));
    expect(jam, contains('Quién puede agregar canciones'));
    expect(jam, contains('_restorePersonal'));
  });
}
