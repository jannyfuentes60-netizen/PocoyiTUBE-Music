import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/discord/discord_presence.dart';
import 'package:pocoyitube_music/core/models/media.dart';

void main() {
  test('presencia fija: app, rola, portada, logo chiquito y tiempo', () {
    final activity = buildDiscordActivity(
      applicationId: '123',
      player: const PlayerState(
        title: 'Payaso de Rodeo',
        channel: 'Caballo Dorado',
        albumTitle: 'Payaso de Rodeo',
        durationMs: 180000,
        positionMs: 30000,
        isPlaying: true,
      ),
      nowMs: 1000000,
      largeImage: 'mp:external/abc',
    );
    expect(activity['name'], 'PocoyiTUBE Music');
    expect(activity['type'], 2);
    expect(activity['details'], 'Payaso de Rodeo');
    expect(activity['state'], 'Caballo Dorado');
    final assets = activity['assets'] as Map<String, dynamic>;
    expect(assets['large_image'], 'mp:external/abc');
    expect(assets['small_image'], 'pocoyitube');
    expect(assets['small_text'], 'PocoyiTUBE Music');
    final timestamps = activity['timestamps'] as Map<String, dynamic>;
    expect(timestamps['start'], 970000);
    expect(timestamps['end'], 1150000);
  });

  test('pausado: sin temporizador', () {
    final activity = buildDiscordActivity(
      applicationId: '123',
      player: const PlayerState(
        title: 'Rola',
        channel: 'Artista',
        durationMs: 180000,
        positionMs: 30000,
      ),
      nowMs: 1000000,
    );
    expect(activity['state'], 'Pausado · Artista');
    expect(activity.containsKey('timestamps'), isFalse);
  });
}
