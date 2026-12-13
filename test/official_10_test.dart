import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocoyitube_music/features/update/update_controller.dart';
import 'package:pocoyitube_music/features/update/whats_new.dart';

void main() {
  group('1.0 actualizador oficial', () {
    test('normaliza versionCode por arquitectura a base', () {
      expect(baseVersionCode(30), 30); // universal 5.10
      expect(baseVersionCode(31), 31); // universal 1.0
      expect(baseVersionCode(1031), 31); // armeabi-v7a
      expect(baseVersionCode(2031), 31); // arm64-v8a
      expect(baseVersionCode(4031), 31); // x86_64
    });

    test('primera actualización: opcional con Ahora no', () {
      expect(
        decideUpdate(
          installedBase: 31,
          latestBase: 32,
          minBase: 1,
          dismissedBase: 0,
          manual: false,
        ),
        UpdateDecision.optional,
      );
    });

    test('Ahora no pospone esa versión y no insiste', () {
      expect(
        decideUpdate(
          installedBase: 31,
          latestBase: 32,
          minBase: 1,
          dismissedBase: 32,
          manual: false,
        ),
        UpdateDecision.dismissed,
      );
    });

    test('segunda actualización sin actualizar: forzada', () {
      // Pospuesta la 32, sale la 33 y sigue en la 31.
      expect(
        decideUpdate(
          installedBase: 31,
          latestBase: 33,
          minBase: 1,
          dismissedBase: 32,
          manual: false,
        ),
        UpdateDecision.forced,
      );
      // Aunque nunca la haya visto (sin conexión): dos atrás, forzada.
      expect(
        decideUpdate(
          installedBase: 31,
          latestBase: 33,
          minBase: 1,
          dismissedBase: 0,
          manual: false,
        ),
        UpdateDecision.forced,
      );
    });

    test('bajo el mínimo: forzada; al día: upToDate', () {
      expect(
        decideUpdate(
          installedBase: 31,
          latestBase: 32,
          minBase: 32,
          dismissedBase: 0,
          manual: false,
        ),
        UpdateDecision.forced,
      );
      expect(
        decideUpdate(
          installedBase: 32,
          latestBase: 32,
          minBase: 1,
          dismissedBase: 0,
          manual: false,
        ),
        UpdateDecision.upToDate,
      );
    });

    test('solo canal oficial y APK por arquitectura', () {
      final info = UpdateInfo.fromJson(<String, dynamic>{
        'versionName': '1.0.0',
        'versionCode': 31,
        'minVersionCode': 1,
        'channel': 'official',
        'apkUrl': 'https://example.test/pocoyitube_v1.0.apk',
        'apkUrls': <String, String>{
          'arm64-v8a': 'https://example.test/pocoyitube_v1.0-arm64-v8a.apk',
          'universal': 'https://example.test/pocoyitube_v1.0.apk',
        },
        'notes': 'novedades',
      });
      expect(info.isOfficial, isTrue);
      expect(
        info.apkUrlFor(const <String>['arm64-v8a', 'armeabi-v7a']),
        'https://example.test/pocoyitube_v1.0-arm64-v8a.apk',
      );
      expect(
        info.apkUrlFor(const <String>['x86']),
        'https://example.test/pocoyitube_v1.0.apk',
      );
      final prueba = UpdateInfo.fromJson(<String, dynamic>{
        'versionName': '1.0.1',
        'versionCode': 32,
        'channel': 'prueba',
        'apkUrl': 'https://example.test/prueba.apk',
      });
      expect(prueba.isOfficial, isFalse);
    });

    test('tras actualizar se borra el APK descargado', () {
      final controller = File(
        'lib/features/update/update_controller.dart',
      ).readAsStringSync();
      expect(controller, contains('_deleteDownloadedUpdateApk'));
      expect(controller, contains('await file.delete()'));
    });

    test('novedades 1.0 incrustadas en español e inglés', () {
      expect(whatsNewNotes(31, 'es'), contains('1.0 oficial'));
      expect(whatsNewNotes(31, 'en'), contains('1.0'));
      // Oficial final base 32: quien instaló la de prueba (31)
      // recibe la oficial como actualización y ve sus novedades.
      expect(whatsNewNotes(32, 'es'), contains('audífonos y '));
      expect(whatsNewNotes(32, 'en'), contains('headphone'));
      expect(whatsNewNotes(999, 'es'), isNull);
    });
  });

  group('1.0 colección en orden (código nativo)', () {
    // La cola vive en Kotlin; aquí se fija el contrato en el código:
    // en colección no se pide lo similar al empezar y el refill
    // apenda la colección en orden antes que lo similar.
    final playerHost = File(
      'android/app/src/main/kotlin/djfaraon/pocoyitube/music/host/PlayerHost.kt',
    ).readAsStringSync();

    test('playStream ordenado no pide autoplay al empezar', () {
      expect(playerHost, contains('orderedCollectionActive'));
      expect(
        playerHost,
        contains('if (orderedCollectionActive) emptyList()'),
      );
      expect(
        playerHost,
        contains('resolveAndAppendTail(queueItems.drop(1).take(5), isVideo)'),
      );
    });

    test('refill apenda colección en orden antes que similar', () {
      final refill = playerHost.substring(
        playerHost.indexOf('private suspend fun refillAutoplayOnce'),
      );
      final collectionAt = refill.indexOf('colección terminada');
      final autoplayAt = refill.indexOf('repo.fetchAutoplay(seedVideoId, 15)');
      expect(collectionAt, greaterThan(0));
      expect(autoplayAt, greaterThan(collectionAt));
    });

    test('álbum, playlist y artista piden orden desde Dart', () {
      for (final path in <String>[
        'lib/features/album/album_page.dart',
        'lib/features/artist/artist_page.dart',
      ]) {
        expect(File(path).readAsStringSync(), contains('orderedCollection: true'));
      }
    });
  });

  group('1.0 instalador con motivo real', () {
    test('el canal ya no traga el error del instalador', () {
      final host = File(
        'lib/core/channels/host_channel.dart',
      ).readAsStringSync();
      expect(host, contains('Future<({bool ok, String? error})> installApk'));
      expect(host, contains('on PlatformException catch (e)'));
      final controller = File(
        'lib/features/update/update_controller.dart',
      ).readAsStringSync();
      expect(controller, contains('launched.error'));
      expect(controller, isNot(contains('error: _strings.installerOpenFailed,')));
    });

    test('el host valida el APK antes de abrir el instalador', () {
      final main = File(
        'android/app/src/main/kotlin/djfaraon/pocoyitube/music/MainActivity.kt',
      ).readAsStringSync();
      expect(main, contains('getPackageArchiveInfo'));
      expect(main, contains('APK_INCOMPLETE'));
      expect(main, contains('grantUriPermission'));
      expect(main, contains('ClipData.newRawUri'));
    });
  });

  group('1.0 controles externos', () {
    test('receptor de botones y sesión exportada en el manifiesto', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android.media.session.MediaButtonReceiver'));
      expect(manifest, contains('androidx.media3.session.MediaSessionService'));
    });

    test('pausa al desconectar y salto externo de 10 s', () {
      final manager = File(
        'android/app/src/main/kotlin/djfaraon/pocoyitube/music/player/PlayerManager.kt',
      ).readAsStringSync();
      expect(manager, contains('setHandleAudioBecomingNoisy(true)'));
      expect(manager, contains('setSeekBackIncrementMs(10_000)'));
      expect(manager, contains('setSeekForwardIncrementMs(10_000)'));
      expect(manager, contains('HeartRating(isLiked(this))'));
    });

    test('controles externos mandan sobre el Cast, no el teléfono', () {
      final service = File(
        'android/app/src/main/kotlin/djfaraon/pocoyitube/music/player/PlaybackService.kt',
      ).readAsStringSync();
      expect(service, contains('ExternalControlsPlayer(this, playerManager)'));
      expect(service, contains('ForwardingPlayer(playerManager.player)'));
      expect(service, contains('playerManager.playExternal()'));
      expect(service, contains('playerManager.next()'));
      expect(service, contains('playerManager.previous()'));
    });
  });

  group('1.0.1 pausa externa no cierra la app', () {
    test('stop externo es pausa y comandos externos protegidos', () {
      final service = File(
        'android/app/src/main/kotlin/djfaraon/pocoyitube/music/player/PlaybackService.kt',
      ).readAsStringSync();
      expect(service, contains('externo: stop -> pausa'));
      expect(service, isNot(contains('else super.stop()')));
      expect(service, contains('externo: pause'));
      expect(service, contains('runCatching'));
    });

    test('pausado con rola cargada el servicio sigue vivo', () {
      final service = File(
        'android/app/src/main/kotlin/djfaraon/pocoyitube/music/player/PlaybackService.kt',
      ).readAsStringSync();
      expect(service, contains('override fun onTaskRemoved'));
      expect(service, contains('override fun onUpdateNotification'));
      expect(
        service,
        contains('startInForegroundRequired || hasCurrent'),
      );
    });
  });

  group('1.0.1 actualizador solo al entrar', () {
    test('una sola búsqueda por entrada y sin botón manual', () {
      final controller = File(
        'lib/features/update/update_controller.dart',
      ).readAsStringSync();
      expect(controller, contains('_entryCheckDone'));
      expect(controller, contains('if (_entryCheckDone) return;'));
      final settings = File(
        'lib/features/settings/settings_screen.dart',
      ).readAsStringSync();
      expect(settings, isNot(contains('checkUpdate(manual: true)')));
      expect(settings, contains('updatesOnlyOnEntry'));
    });

    test('versión 1.0.1 base 33 en pubspec, update.json y novedades', () {
      expect(
        File('pubspec.yaml').readAsStringSync(),
        contains('version: 1.0.1+33'),
      );
      final update = File('update.json').readAsStringSync();
      expect(update, contains('"versionCode": 33'));
      expect(update, contains('/v1.0.1/pocoyitube.apk'));
      expect(whatsNewNotes(33, 'es'), contains('1.0.1'));
      expect(whatsNewNotes(33, 'en'), contains('headphones'));
    });
  });

  group('URLs del actualizador contra nombres del workflow', () {
    test('workflow extrae la versión completa de pubspec', () {
      final workflow = File('.github/workflows/build.yml').readAsStringSync();
      // Regex completa: 1.0.1, no recortada a 1.0.
      expect(workflow, contains(r'([0-9]+(\.[0-9]+)+)'));
      expect(workflow, isNot(contains(r'([0-9]+\.[0-9]+).*')));
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final version = RegExp(
        r'^version: *([0-9]+(?:\.[0-9]+)+)',
        multiLine: true,
      ).firstMatch(pubspec)!.group(1);
      expect(version, '1.0.1');
    });

    test('update.json apunta a copias fijas que el workflow sí crea', () {
      final workflow = File('.github/workflows/build.yml').readAsStringSync();
      // Nombres fijos que el workflow siempre publica.
      expect(workflow, contains('"dist/pocoyitube.apk"'));
      expect(workflow, contains('"dist/pocoyitube-\${abi}.apk"'));
      final update =
          jsonDecode(File('update.json').readAsStringSync())
              as Map<String, dynamic>;
      final tag = 'v${update['version']}';
      final urls = <String>[
        update['apkUrl'] as String,
        ...(update['apkUrls'] as Map<String, dynamic>).values.cast<String>(),
      ];
      for (final url in urls) {
        expect(url, contains('/releases/download/$tag/pocoyitube'));
        expect(url, isNot(contains('pocoyitube_v')));
      }
      final apkUrls = update['apkUrls'] as Map<String, dynamic>;
      expect(apkUrls['arm64-v8a'], endsWith('pocoyitube-arm64-v8a.apk'));
      expect(apkUrls['armeabi-v7a'], endsWith('pocoyitube-armeabi-v7a.apk'));
      expect(apkUrls['x86_64'], endsWith('pocoyitube-x86_64.apk'));
      expect(apkUrls['universal'], endsWith('/pocoyitube.apk'));
    });
  });
}
