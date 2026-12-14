import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/core/channels/host_channel.dart';

void main() {
  test('cuenta de YouTube conectada trae nombre y foto', () {
    final account = YouTubeAccount.fromJson(const <String, dynamic>{
      'connected': true,
      'name': 'DJ Faraón',
      'photoUrl': 'https://example.com/foto.jpg',
      'handle': '@djfaraon',
    });
    expect(account.connected, isTrue);
    expect(account.name, 'DJ Faraón');
    expect(account.photoUrl, contains('foto.jpg'));
  });

  test('sin sesión queda desconectada y sin foto', () {
    final account = YouTubeAccount.fromJson(const <String, dynamic>{
      'connected': false,
    });
    expect(account.connected, isFalse);
    expect(account.photoUrl, isNull);
  });
}
