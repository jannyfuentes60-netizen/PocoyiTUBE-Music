import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('iPhone: motor Dart, AltStore y liquid glass nativo', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('media_kit_libs_ios_audio'));
    expect(pubspec, contains('version: 1.0.9+105'));

    final providers = File(
      'lib/core/providers/providers.dart',
    ).readAsStringSync();
    expect(providers, contains('Platform.isWindows || Platform.isIOS'));

    final host = File('lib/core/windows/windows_host.dart').readAsStringSync();
    expect(host, contains('_runDownloadIosDirect'));
    expect(host, contains("request.headers.set('Range'"));
    expect(host, contains('ios-remote'));

    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('PocoyiTUBE Music'));
    expect(plist, contains('<string>audio</string>'));

    final delegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(delegate, contains('UIGlassEffect'));
    expect(delegate, contains('#available(iOS 26.0'));
    expect(delegate, contains('MPRemoteCommandCenter'));
    expect(delegate, contains('AVAudioSession'));

    final pbx = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    expect(pbx, contains('PRODUCT_BUNDLE_IDENTIFIER = djfaraon.pocoyitube.music;'));

    final workflow = File('.github/workflows/build-ios.yml').readAsStringSync();
    expect(workflow, contains('macos-latest'));
    expect(workflow, contains('--no-codesign'));
    expect(workflow, contains('ios-prueba'));
    expect(workflow, contains('pocoyitube-ios-altstore.ipa'));

    // Oficial Android intacta.
    final update = File('update.json').readAsStringSync();
    expect(update, contains('1.0.8'));
  });
}
