import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('receptor Cast propio con portada letra y controles', () {
    final html = File('cast-receiver/index.html').readAsStringSync();
    expect(html, contains('cast_receiver_framework.js'));
    expect(html, contains('id="cover"'));
    expect(html, contains('urn:x-cast:djfaraon.pocoyitube.lyrics'));
    expect(html, contains('PocoyiTUBE Music'));
  });

  test('sender usa ID propio guardado o receptor generico', () {
    final kt = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/audio/AudioOutputManager.kt',
    ).readAsStringSync();
    expect(kt, contains('castReceiverApplicationId(context)'));
    expect(kt, contains('DEFAULT_MEDIA_RECEIVER_APPLICATION_ID'));
    expect(kt, contains('setArtworkUri'));
  });

  test('version 127 conserva temporizador y widget 126', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('1.0.13+127'));
    expect(File('lib/core/player/sleep_timer.dart').existsSync(), isTrue);
    expect(
      File('android/app/src/main/kotlin/djfaraon/pocoyitube/music/widget/PocoyiWidgetProvider.kt')
          .existsSync(),
      isTrue,
    );
  });
}
