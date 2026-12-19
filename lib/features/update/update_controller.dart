import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../core/settings/app_settings.dart';
import 'whats_new.dart';

/// Actualización dentro de la app (sideload desde GitHub, NO Play Store).
///
/// Fuente de verdad: `update.json` en la raíz del repo (rama flutter-2.0),
/// leído de raw.githubusercontent (sin límite de API, sin auth).
///
/// REGLA DE VERSIONES: cada vez que sube el versionCode en `pubspec.yaml`,
/// hay que actualizar `update.json` EN EL MISMO PUSH (versionName,
/// versionCode y notes). Si no, la app vieja avisa de una versión cuyo APK
/// aún no existe (el chequeo HEAD lo ataja, pero el aviso llegaría tarde).
/// `minVersionCode` es el mecanismo para forzar: una instalada por debajo
/// de ese número ve la pantalla de actualización obligatoria, sin "Más
/// tarde". Para forzar una versión, súbelo en el mismo push que el release.
///
/// Flujo: al abrir la app se revisa como máximo 1 vez al día (la fecha
/// queda en SharedPreferences) + botón manual en Ajustes. Antes de avisar
/// se verifica con un HEAD que el apkUrl responde 200, así no se avisa en
/// la ventana en que update.json ya dice que hay versión nueva pero CI
/// aún no publicó el APK. Sin internet o si el chequeo falla, la app se
/// usa normal, sin bloquear nada.
///
/// Fase 4.0: el fallo de "Buscar actualizaciones" ya no se esconde
/// detrás del genérico "Revisa tu conexión": el motivo real (sin red /
/// tiempo agotado / respuesta inválida) va a la UI y al registro
/// (`action_plain.log`). El connectTimeout es de 30 s y el JSON se
/// decodifica a mano (raw.githubusercontent lo sirve como text/plain).
///
/// La descarga va con Dio (progreso) al caché de la app y la instalación
/// la abre el host nativo (`installApk` en MainActivity: FileProvider +
/// ACTION_VIEW). El paquete `in_app_update` NO sirve aquí: solo funciona
/// con Play Store, y esto es sideload desde GitHub.
///
/// 1.0 pública oficial:
/// - SOLO releases oficiales: update.json lleva `channel: "official"`
///   y solo se actualiza en la publicación oficial. Las versiones de
///   prueba (pre-release) NO llegan por el actualizador.
/// - Automática solo al entrar (Android); botón manual en
///   Ajustes en Android y PC que busca siempre y muestra el
///   resultado. En Windows el canal es el instalador .exe.
/// - "Ahora no" pospone UNA actualización; si sale una segunda y no
///   actualizaste, pantalla forzada sin forma de usar la app.
/// - APK por arquitectura: con --split-per-abi Flutter suma 1000
///   (armeabi-v7a) / 2000 (arm64-v8a) / 4000 (x86_64) al versionCode
///   base. Todo aquí trabaja en códigos BASE (normalizados con
///   % 1000) y se baja el APK de la arquitectura del equipo; el
///   universal es el respaldo.
/// - Tras actualizar, la primera entrada muestra las novedades de
///   la versión instalada con botón "Entendido".
class UpdateInfo {
  const UpdateInfo({
    required this.versionName,
    required this.versionCode,
    required this.minVersionCode,
    required this.apkUrl,
    required this.notes,
    this.channel = 'official',
    this.apkUrls = const <String, String>{},
    this.windowsVersionName = '',
    this.windowsVersionCode = 0,
    this.windowsUrl = '',
  });

  factory UpdateInfo.fromJson(Map<String, dynamic> json) => UpdateInfo(
    versionName: json['versionName'] as String? ?? '',
    versionCode: (json['versionCode'] as num?)?.toInt() ?? 0,
    minVersionCode: (json['minVersionCode'] as num?)?.toInt() ?? 0,
    apkUrl: json['apkUrl'] as String? ?? '',
    notes: json['notes'] as String? ?? '',
    channel: json['channel'] as String? ?? 'official',
    apkUrls: switch (json['apkUrls']) {
      final Map<dynamic, dynamic> map => map.map(
        (key, value) => MapEntry(key.toString(), value.toString()),
      ),
      _ => const <String, String>{},
    },
    windowsVersionName: json['windowsVersionName'] as String? ?? '',
    windowsVersionCode: (json['windowsVersionCode'] as num?)?.toInt() ?? 0,
    windowsUrl: json['windowsUrl'] as String? ?? '',
  );

  final String versionName;

  /// versionCode BASE (sin el +1000/+2000/+4000 de arquitectura).
  final int versionCode;

  /// Mínimo BASE para no caer en pantalla forzada.
  final int minVersionCode;

  /// APK universal (respaldo y link de la página).
  final String apkUrl;
  final String notes;

  /// Solo "official" se ofrece por el actualizador. Las versiones
  /// de prueba nunca escriben update.json; si algo lo escribiera
  /// con otro canal, aquí se ignora.
  final String channel;

  /// APK por arquitectura: arm64-v8a / armeabi-v7a / x86_64 /
  /// universal.
  final Map<String, String> apkUrls;

  /// Canal Windows (opcional en update.json): versión e instalador
  /// .exe propios. Sin estos campos se usa la versión oficial
  /// general y la página de releases; jamás el APK.
  final String windowsVersionName;
  final int windowsVersionCode;
  final String windowsUrl;

  int get effectiveWindowsVersionCode =>
      windowsVersionCode > 0 ? windowsVersionCode : versionCode;
  String get effectiveWindowsVersionName =>
      windowsVersionName.isNotEmpty ? windowsVersionName : versionName;
  String get effectiveWindowsUrl => windowsUrl.isNotEmpty
      ? windowsUrl
      : 'https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music/releases';

  bool get isOfficial => channel == 'official';

  /// URL del APK para este equipo: la primera arquitectura que
  /// coincida, o el universal.
  String apkUrlFor(List<String> deviceAbis) {
    for (final abi in deviceAbis) {
      final url = apkUrls[abi];
      if (url != null && url.isNotEmpty) return url;
    }
    return apkUrls['universal'] ?? apkUrl;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'versionName': versionName,
    'versionCode': versionCode,
    'minVersionCode': minVersionCode,
    'apkUrl': apkUrl,
    'notes': notes,
    'channel': channel,
    'apkUrls': apkUrls,
    'windowsVersionName': windowsVersionName,
    'windowsVersionCode': windowsVersionCode,
    'windowsUrl': windowsUrl,
  };
}

/// Normaliza un versionCode instalado a su código BASE: los split
/// por arquitectura llevan +1000/+2000/+4000 (Flutter
/// --split-per-abi) y el universal el base pelón.
int baseVersionCode(int installedCode) =>
    installedCode >= 1000 ? installedCode % 1000 : installedCode;

enum UpdateDecision { upToDate, optional, forced, dismissed }

/// Regla 1.0: "Ahora no" pospone una actualización; a la segunda
/// sin actualizar, forzada. También forzada bajo el mínimo.
UpdateDecision decideUpdate({
  required int installedBase,
  required int latestBase,
  required int minBase,
  required int dismissedBase,
  required bool manual,
}) {
  if (latestBase <= installedBase) return UpdateDecision.upToDate;
  if (installedBase < minBase) return UpdateDecision.forced;
  // Ya salió una segunda actualización sin que actualizaras.
  if (latestBase >= installedBase + 2) return UpdateDecision.forced;
  if (dismissedBase > installedBase && latestBase > dismissedBase) {
    return UpdateDecision.forced;
  }
  if (!manual && dismissedBase >= latestBase) {
    return UpdateDecision.dismissed;
  }
  return UpdateDecision.optional;
}

enum UpdateStatus {
  /// Nada pendiente (o revisión de hoy ya hecha sin novedad).
  idle,

  /// Revisando update.json.
  checking,

  /// Revisión manual: ya tienes la versión más reciente.
  upToDate,

  /// Hay versión nueva, pero se puede posponer.
  optional,

  /// Instalada < minVersionCode: bloquea la app hasta actualizar.
  forced,

  /// Descargando el APK.
  downloading,

  /// La descarga falló (reintentable desde la UI).
  downloadFailed,

  /// Falta el permiso "Instalar apps desconocidas" para esta app.
  permissionNeeded,

  /// La revisión manual falló (sin internet o update.json caído).
  checkFailed,
}

class UpdateState {
  const UpdateState({
    this.status = UpdateStatus.idle,
    this.info,
    this.installedVersionName,
    this.installedVersionCode,
    this.progress = 0,
    this.error,
    this.isForced = false,
    this.whatsNewNotes,
    this.whatsNewVersionName,
  });

  final UpdateStatus status;
  final UpdateInfo? info;
  final String? installedVersionName;
  final int? installedVersionCode;

  /// Progreso de descarga 0..1.
  final double progress;
  final String? error;

  /// True mientras el flujo es el forzado (pantalla de bloqueo): se
  /// mantiene en downloading/downloadFailed/permissionNeeded para que la
  /// pantalla de bloqueo no se quite a media descarga.
  final bool isForced;

  /// Novedades de la versión recién instalada, para mostrar una
  /// vez con botón "Entendido". Null si no hay nada que mostrar.
  final String? whatsNewNotes;
  final String? whatsNewVersionName;

  UpdateState copyWith({
    UpdateStatus? status,
    UpdateInfo? info,
    String? installedVersionName,
    int? installedVersionCode,
    double? progress,
    String? error,
    bool? isForced,
    String? whatsNewNotes,
    String? whatsNewVersionName,
    bool clearWhatsNew = false,
  }) => UpdateState(
    status: status ?? this.status,
    info: info ?? this.info,
    installedVersionName: installedVersionName ?? this.installedVersionName,
    installedVersionCode: installedVersionCode ?? this.installedVersionCode,
    progress: progress ?? this.progress,
    error: error,
    isForced: isForced ?? this.isForced,
    whatsNewNotes: clearWhatsNew ? null : whatsNewNotes ?? this.whatsNewNotes,
    whatsNewVersionName: clearWhatsNew
        ? null
        : whatsNewVersionName ?? this.whatsNewVersionName,
  );
}

class UpdateController extends Notifier<UpdateState> {
  static const String updateJsonUrl =
      'https://raw.githubusercontent.com/jannyfuentes60-netizen/'
      'PocoyiTUBE-Music/flutter-2.0/update.json';

  /// 1.0.1: la revisión automática corre una sola vez por
  /// entrada a la app. Cualquier llamada posterior en la misma
  /// sesión (reanudar, navegar, Ajustes) no vuelve a buscar.
  bool _entryCheckDone = false;

  static const String _kLastInfo = 'update_last_info_json';
  static const String _kDismissedVersion = 'update_dismissed_version_code';
  static const String _kLastSeenVersion = 'update_last_seen_version_code';

  late final Dio _dio = Dio(
    BaseOptions(
      // Fase 4.0: 30 s de conexión (la red del teléfono ha medido
      // hasta 5-7 s de primer byte en los streams; 10 s era corto).
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  String get _languageCode {
    final selected = ref.read(appLanguageProvider);
    return switch (selected) {
      AppLanguage.spanish => 'es',
      AppLanguage.english => 'en',
      AppLanguage.system =>
        PlatformDispatcher.instance.locale.languageCode == 'en' ? 'en' : 'es',
    };
  }

  AppStrings get _strings => AppStrings(_languageCode);

  /// Novedades tras actualizar: si la instalada es más nueva que la
  /// última vista, se muestran una vez. Instalación nueva (sin
  /// configuración inicial completada) no muestra novedades: marca
  /// la versión como vista en silencio.
  Future<void> _checkWhatsNew(
    SharedPreferences prefs, {
    required int installedBase,
    required String installedVersionName,
  }) async {
    final lastSeen = prefs.getInt(_kLastSeenVersion) ?? 0;
    if (lastSeen >= installedBase) return;
    final setupDone =
        prefs.getBool(InitialSetupNotifier.preferenceKey) ?? false;
    if (setupDone) {
      // Ya corre la versión nueva: el APK de la actualización se
      // borra justo ahora, en este primer arranque.
      await _deleteDownloadedUpdateApk();
    }
    if (lastSeen == 0 && !setupDone) {
      await prefs.setInt(_kLastSeenVersion, installedBase);
      return;
    }
    final notes = whatsNewNotes(installedBase, _languageCode);
    if (notes == null) {
      await prefs.setInt(_kLastSeenVersion, installedBase);
      return;
    }
    state = state.copyWith(
      whatsNewNotes: notes,
      whatsNewVersionName: installedVersionName,
    );
  }

  /// Prevención: tras actualizar con éxito, el APK descargado se
  /// borra en el primer arranque de la versión nueva para que no
  /// ocupe espacio ni se reinstale por error. Se limpia la ruta
  /// del host y la vieja de systemTemp (actualizaciones anteriores
  /// a la 1.0 descargaban ahí).
  Future<void> _deleteDownloadedUpdateApk() async {
    final host = ref.read(hostChannelProvider);
    final paths = <String?>[
      await host.updateApkPath(),
      '${Directory.systemTemp.path}/pocoyitube-update.apk',
    ];
    for (final path in paths) {
      if (path == null) continue;
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Si no se puede borrar ahora, se reintenta al siguiente
        // arranque: nunca bloquea la entrada a la app.
      }
    }
  }

  /// Botón "Entendido" de las novedades: no vuelven a salir.
  Future<void> acknowledgeWhatsNew() async {
    final installed = state.installedVersionCode;
    if (installed != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kLastSeenVersion, installed);
    }
    state = state.copyWith(clearWhatsNew: true);
  }

  @override
  UpdateState build() {
    // Sin red: la última info guardada ya decide si hay una forzada,
    // para que la pantalla de bloqueo aparezca al instante al abrir.
    unawaited(_loadCached());
    return const UpdateState();
  }

  Future<void> _loadCached() async {
    final prefs = await SharedPreferences.getInstance();
    final packageInfo = await PackageInfo.fromPlatform();
    final installed = baseVersionCode(
      int.tryParse(packageInfo.buildNumber) ?? 0,
    );
    await _checkWhatsNew(
      prefs,
      installedBase: installed,
      installedVersionName: packageInfo.version,
    );
    final raw = prefs.getString(_kLastInfo);
    if (raw == null) {
      state = state.copyWith(
        installedVersionName: packageInfo.version,
        installedVersionCode: installed,
      );
      return;
    }
    final info = UpdateInfo.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    if (!info.isOfficial) {
      state = state.copyWith(
        installedVersionName: packageInfo.version,
        installedVersionCode: installed,
      );
      return;
    }
    _apply(
      info,
      installed: installed,
      installedVersionName: packageInfo.version,
      dismissedVersion: prefs.getInt(_kDismissedVersion) ?? 0,
      manual: false,
    );
  }

  /// Automática: solo al entrar, una vez por sesión (Android).
  /// Manual (botón de Ajustes, Android y PC): busca siempre y
  /// deja resultado visible. En Windows nunca se ofrece el APK:
  /// se compara contra el canal Windows de update.json y el
  /// botón abre el instalador/release.
  Future<void> checkUpdate({bool manual = false}) async {
    if (!manual && _entryCheckDone) return;
    _entryCheckDone = true;
    if (!manual && !Platform.isAndroid) return;
    if (state.status == UpdateStatus.checking ||
        state.status == UpdateStatus.downloading) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    state = state.copyWith(status: UpdateStatus.checking);
    try {
      // Fase 4.0: raw.githubusercontent sirve el JSON con
      // Content-Type text/plain, así que Dio lo devuelve como String:
      // se decodifica a mano en vez de asumir Map.
      final response = await _dio.get<String>(
        updateJsonUrl,
        options: Options(responseType: ResponseType.plain),
      );
      final body = response.data;
      if (response.statusCode != 200 || body == null) {
        throw DioException(
          requestOptions: response.requestOptions,
          response: response,
          type: DioExceptionType.badResponse,
        );
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('update.json no es un objeto JSON');
      }
      final info = UpdateInfo.fromJson(decoded);
      if (info.versionCode <= 0 ||
          (Platform.isAndroid && info.apkUrl.isEmpty)) {
        throw const FormatException('update.json inválido');
      }
      if (!info.isOfficial) {
        // Solo releases oficiales por el actualizador: una versión
        // de prueba jamás se ofrece al público.
        state = state.copyWith(
          status: manual ? UpdateStatus.upToDate : UpdateStatus.idle,
          isForced: false,
        );
        return;
      }
      await prefs.setString(_kLastInfo, jsonEncode(info.toJson()));
      final packageInfo = await PackageInfo.fromPlatform();
      final installed = baseVersionCode(
        int.tryParse(packageInfo.buildNumber) ?? 0,
      );
      await _checkWhatsNew(
        prefs,
        installedBase: installed,
        installedVersionName: packageInfo.version,
      );
      await _evaluate(
        info,
        installed: installed,
        installedVersionName: packageInfo.version,
        dismissedVersion: prefs.getInt(_kDismissedVersion) ?? 0,
        manual: manual,
      );
    } catch (e) {
      // Fase 4.0: el motivo real, no el genérico "Revisa tu
      // conexión": la UI lo muestra y el registro lo guarda.
      final reason = _checkFailureReason(e, _strings);
      unawaited(
        ref
            .read(hostChannelProvider)
            .logLine('actualizador: fallo al revisar ($reason)'),
      );
      state = state.copyWith(
        status: manual ? UpdateStatus.checkFailed : UpdateStatus.idle,
        error: manual ? reason : null,
      );
    }
  }

  /// Motivo real de un fallo de revisión, para la UI y el registro.
  static String _checkFailureReason(Object e, AppStrings strings) {
    if (e is DioException) {
      return switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => strings.updateCheckTimeout,
        DioExceptionType.connectionError => strings.updateCheckConnection,
        DioExceptionType.badResponse => strings.updateCheckHttp(
          e.response?.statusCode ?? '?',
        ),
        DioExceptionType.cancel => strings.updateCheckCancelled,
        _ => strings.updateCheckNetwork(e.message ?? strings.networkError),
      };
    }
    if (e is FormatException) {
      return strings.updateJsonInvalid;
    }
    return strings.updateCheckFailed;
  }

  Future<void> _evaluate(
    UpdateInfo info, {
    required int installed,
    required String installedVersionName,
    required int dismissedVersion,
    required bool manual,
  }) async {
    if (Platform.isIOS) {
      // iPhone AltStore: se actualiza reinstalando la IPA nueva con
      // AltStore; nada de APK ni instalador Windows aquí.
      state = state.copyWith(
        status: manual ? UpdateStatus.upToDate : UpdateStatus.idle,
        info: info,
        installedVersionName: installedVersionName,
        installedVersionCode: installed,
        isForced: false,
      );
      return;
    }
    if (!Platform.isAndroid) {
      final latest = info.effectiveWindowsVersionCode;
      state = state.copyWith(
        status: latest > installed
            ? UpdateStatus.optional
            : manual
            ? UpdateStatus.upToDate
            : UpdateStatus.idle,
        info: info,
        installedVersionName: installedVersionName,
        installedVersionCode: installed,
        isForced: false,
      );
      return;
    }
    if (info.versionCode <= installed) {
      state = state.copyWith(
        status: manual ? UpdateStatus.upToDate : UpdateStatus.idle,
        info: info,
        installedVersionName: installedVersionName,
        installedVersionCode: installed,
        isForced: false,
      );
      return;
    }
    // Hay versión nueva: ANTES de avisar, el APK de ESTE equipo
    // tiene que existir (CI puede tardar minutos en publicarlo).
    final abis = await ref.read(hostChannelProvider).deviceAbis();
    final apkReady = await _apkAvailable(info.apkUrlFor(abis));
    if (apkReady == null) {
      // Error de red en el HEAD, no "aún no está lista": no se inventa
      // el motivo (fase 4.0).
      state = state.copyWith(
        status: manual ? UpdateStatus.checkFailed : UpdateStatus.idle,
        info: info,
        installedVersionName: installedVersionName,
        installedVersionCode: installed,
        error: manual ? _strings.updateReadyCheckFailed : null,
      );
      return;
    }
    if (!apkReady) {
      state = state.copyWith(
        status: manual ? UpdateStatus.checkFailed : UpdateStatus.idle,
        info: info,
        installedVersionName: installedVersionName,
        installedVersionCode: installed,
        error: manual ? _strings.updateNotReady : null,
      );
      return;
    }
    _apply(
      info,
      installed: installed,
      installedVersionName: installedVersionName,
      dismissedVersion: dismissedVersion,
      manual: manual,
    );
  }

  void _apply(
    UpdateInfo info, {
    required int installed,
    required String installedVersionName,
    required int dismissedVersion,
    required bool manual,
  }) {
    final decision = decideUpdate(
      installedBase: installed,
      latestBase: info.versionCode,
      minBase: info.minVersionCode,
      dismissedBase: dismissedVersion,
      manual: manual,
    );
    state = state.copyWith(
      status: switch (decision) {
        UpdateDecision.upToDate =>
          manual ? UpdateStatus.upToDate : UpdateStatus.idle,
        UpdateDecision.forced => UpdateStatus.forced,
        UpdateDecision.optional => UpdateStatus.optional,
        UpdateDecision.dismissed => UpdateStatus.idle,
      },
      info: info,
      installedVersionName: installedVersionName,
      installedVersionCode: installed,
      isForced: decision == UpdateDecision.forced,
    );
  }

  /// El APK del release ya está publicado (HEAD 200). Devuelve null
  /// si el HEAD falló por red (distinto de "aún no publicado").
  Future<bool?> _apkAvailable(String url) async {
    try {
      final response = await _dio.head(url);
      return response.statusCode == 200;
    } on DioException catch (e) {
      unawaited(
        ref
            .read(hostChannelProvider)
            .logLine(
              'actualizador: HEAD del APK falló (${e.type}: ${e.message})',
            ),
      );
      return null;
    }
  }

  /// "Ahora no": pospone ESTA actualización. Si sale una segunda
  /// sin haber actualizado, la siguiente entrada es forzada
  /// (decideUpdate).
  Future<void> dismissOptional() async {
    final versionCode = state.info?.versionCode;
    if (versionCode != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kDismissedVersion, versionCode);
    }
    state = state.copyWith(status: UpdateStatus.idle, isForced: false);
  }

  /// Descarga el APK al caché de la app y abre el instalador del sistema.
  /// Si falta el permiso de "Instalar apps desconocidas", el estado pasa
  /// a permissionNeeded y la UI guía a Ajustes del sistema.
  Future<void> startDownload() async {
    final info = state.info;
    if (info == null) return;
    if (!Platform.isAndroid) {
      // Windows: abrir el instalador/release en el navegador.
      // Nunca descargar ni instalar un APK.
      try {
        await Process.start('rundll32', <String>[
          'url.dll,FileProtocolHandler',
          info.effectiveWindowsUrl,
        ]);
        state = state.copyWith(status: UpdateStatus.idle, isForced: false);
      } catch (e) {
        state = state.copyWith(
          status: UpdateStatus.downloadFailed,
          error: _strings.updateDownloadFailedReason('$e'),
        );
      }
      return;
    }
    final host = ref.read(hostChannelProvider);
    final canInstall = await host.canInstallPackages();
    if (!canInstall) {
      state = state.copyWith(status: UpdateStatus.permissionNeeded);
      return;
    }
    state = state.copyWith(status: UpdateStatus.downloading, progress: 0);
    // 1.0: el APK de la arquitectura de este equipo, descargado a la
    // ruta del caché interno que da el host (cacheDir real, el que
    // sirve el FileProvider). Directory.systemTemp no garantiza ese
    // directorio en todos los equipos: de ahí parte del "no se pudo
    // abrir el instalador".
    final abis = await host.deviceAbis();
    final apkUrl = info.apkUrlFor(abis);
    final hostPath = await host.updateApkPath();
    final file = File(
      hostPath ?? '${Directory.systemTemp.path}/pocoyitube-update.apk',
    );
    try {
      await file.parent.create(recursive: true);
      await _dio.download(
        apkUrl,
        file.path,
        options: Options(receiveTimeout: const Duration(minutes: 10)),
        onReceiveProgress: (received, total) {
          if (total > 0) {
            state = state.copyWith(
              status: UpdateStatus.downloading,
              progress: received / total,
            );
          }
        },
        deleteOnError: true,
      );
      final launched = await host.installApk(file.path);
      if (!launched.ok) {
        // Motivo real del host (archivo incompleto, permiso, sin
        // instalador…), nunca el genérico de antes.
        final reason = launched.error ?? _strings.installerOpenFailed;
        unawaited(host.logLine('actualizador: instalador no abrió ($reason)'));
        state = state.copyWith(
          status: UpdateStatus.downloadFailed,
          error: reason,
        );
      }
      // Si el instalador abrió, la app pasa a segundo plano; al volver,
      // la versión nueva ya está instalada (o el usuario canceló).
    } on DioException catch (e) {
      state = state.copyWith(
        status: UpdateStatus.downloadFailed,
        error: _strings.updateDownloadFailedReason(
          e.message ?? _strings.networkError,
        ),
      );
    }
  }

  /// Abre Ajustes del sistema en "Instalar apps desconocidas" para esta
  /// app. Al volver, el usuario toca Actualizar de nuevo.
  Future<void> openInstallSettings() async {
    await ref.read(hostChannelProvider).openUnknownSourcesSettings();
  }
}

final updateControllerProvider =
    NotifierProvider<UpdateController, UpdateState>(UpdateController.new);
