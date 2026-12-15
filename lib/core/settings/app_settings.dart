import 'dart:async';
import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../channels/host_channel.dart';
import '../providers/providers.dart';

/// Idioma elegido en Ajustes (5.4): seguir el dispositivo o fijar
/// uno de los idiomas completos de la app.
enum AppLanguage {
  system,
  spanish,
  english;

  Locale? get locale => switch (this) {
    AppLanguage.system => null,
    AppLanguage.spanish => const Locale('es'),
    AppLanguage.english => const Locale('en'),
  };

  static AppLanguage fromName(String? name) => AppLanguage.values.firstWhere(
    (value) => value.name == name,
    orElse: () => AppLanguage.system,
  );
}

class AppLanguageNotifier extends Notifier<AppLanguage> {
  AppLanguageNotifier([this.initial = AppLanguage.system]);

  static const preferenceKey = 'app_language_v1';
  final AppLanguage initial;

  @override
  AppLanguage build() => initial;

  Future<void> set(AppLanguage language) async {
    state = language;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(preferenceKey, language.name);
  }
}

final appLanguageProvider = NotifierProvider<AppLanguageNotifier, AppLanguage>(
  AppLanguageNotifier.new,
);

/// Formato y calidad que la hoja de descarga preselecciona (5.4).
///
/// Se guarda una calidad por familia para que cambiar de MP3 a FLAC
/// y volver no pierda el kbps elegido. `videoHeight == null` es
/// “Mejor calidad”.
class DownloadDefaults {
  const DownloadDefaults({
    this.format = 'MP3',
    this.audioBitrate = '320',
    this.flacBitDepth = 16,
    this.videoHeight,
  });

  static const formats = <String>['MP3', 'M4A', 'OPUS', 'FLAC', 'MP4'];
  static const audioBitrates = <String>['320', '256', '192', '128'];
  static const flacBitDepths = <int>[16, 24, 32];
  static const videoHeights = <int?>[null, 1080, 720, 480, 360];

  final String format;
  final String audioBitrate;
  final int flacBitDepth;
  final int? videoHeight;

  bool get isVideo => format == 'MP4';

  DownloadDefaults copyWith({
    String? format,
    String? audioBitrate,
    int? flacBitDepth,
    int? videoHeight,
    bool clearVideoHeight = false,
  }) => DownloadDefaults(
    format: format ?? this.format,
    audioBitrate: audioBitrate ?? this.audioBitrate,
    flacBitDepth: flacBitDepth ?? this.flacBitDepth,
    videoHeight: clearVideoHeight ? null : videoHeight ?? this.videoHeight,
  );

  @override
  bool operator ==(Object other) =>
      other is DownloadDefaults &&
      other.format == format &&
      other.audioBitrate == audioBitrate &&
      other.flacBitDepth == flacBitDepth &&
      other.videoHeight == videoHeight;

  @override
  int get hashCode =>
      Object.hash(format, audioBitrate, flacBitDepth, videoHeight);
}

class DownloadDefaultsNotifier extends Notifier<DownloadDefaults> {
  DownloadDefaultsNotifier([this.initial = const DownloadDefaults()]);

  final DownloadDefaults initial;
  static const _formatKey = 'download_default_format_v1';
  static const _bitrateKey = 'download_default_bitrate_v1';
  static const _flacDepthKey = 'download_default_flac_depth_v1';
  static const _videoHeightKey = 'download_default_video_height_v1';
  bool _disposed = false;

  @override
  DownloadDefaults build() {
    ref.onDispose(() => _disposed = true);
    unawaited(_load());
    return initial;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (_disposed) return;
    final format = prefs.getString(_formatKey);
    final bitrate = prefs.getString(_bitrateKey);
    final depth = prefs.getInt(_flacDepthKey);
    final height = prefs.getInt(_videoHeightKey);
    state = DownloadDefaults(
      format: DownloadDefaults.formats.contains(format) ? format! : 'MP3',
      audioBitrate: DownloadDefaults.audioBitrates.contains(bitrate)
          ? bitrate!
          : '320',
      flacBitDepth: DownloadDefaults.flacBitDepths.contains(depth)
          ? depth!
          : 16,
      videoHeight: height == null || height < 0 ? null : height,
    );
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_formatKey, state.format);
    await prefs.setString(_bitrateKey, state.audioBitrate);
    await prefs.setInt(_flacDepthKey, state.flacBitDepth);
    await prefs.setInt(_videoHeightKey, state.videoHeight ?? -1);
  }

  Future<void> setFormat(String format) async {
    if (!DownloadDefaults.formats.contains(format)) return;
    state = state.copyWith(format: format);
    await _save();
  }

  Future<void> setAudioBitrate(String bitrate) async {
    if (!DownloadDefaults.audioBitrates.contains(bitrate)) return;
    state = state.copyWith(audioBitrate: bitrate);
    await _save();
  }

  Future<void> setFlacBitDepth(int depth) async {
    if (!DownloadDefaults.flacBitDepths.contains(depth)) return;
    state = state.copyWith(flacBitDepth: depth);
    await _save();
  }

  Future<void> reset() async {
    state = const DownloadDefaults();
    await _save();
  }

  Future<void> setVideoHeight(int? height) async {
    state = height == null
        ? state.copyWith(clearVideoHeight: true)
        : state.copyWith(videoHeight: height);
    await _save();
  }
}

final downloadDefaultsProvider =
    NotifierProvider<DownloadDefaultsNotifier, DownloadDefaults>(
      DownloadDefaultsNotifier.new,
    );

/// Carpeta de descargas elegida con SAF (5.4).
///
/// El ajuste vive en nativo (DataStore + permiso persistente del
/// árbol), porque es el host quien publica los archivos. Dart solo
/// muestra el estado y pide elegir/cambiar/volver a la
/// predeterminada. Sin carpeta elegida, `isCustom` es false y el
/// host usa Music/Movies PocoyiTUBE Music como siempre.
class DownloadFolderNotifier
    extends Notifier<AsyncValue<DownloadFolderSetting>> {
  bool _disposed = false;

  @override
  AsyncValue<DownloadFolderSetting> build() {
    ref.onDispose(() => _disposed = true);
    unawaited(refresh());
    return const AsyncLoading<DownloadFolderSetting>();
  }

  Future<void> refresh() async {
    try {
      final folder = await ref.read(hostChannelProvider).getDownloadFolder();
      if (!_disposed) state = AsyncData<DownloadFolderSetting>(folder);
    } catch (error, stackTrace) {
      if (!_disposed) {
        state = AsyncError<DownloadFolderSetting>(error, stackTrace);
      }
    }
  }

  /// Abre el selector del sistema. Devuelve true si se guardó una
  /// carpeta, false si el usuario canceló. Lanza [StateError] con el
  /// motivo si el selector o el permiso fallan.
  Future<bool> choose() async {
    final folder = await ref.read(hostChannelProvider).chooseDownloadFolder();
    if (folder == null) return false;
    if (!_disposed) state = AsyncData<DownloadFolderSetting>(folder);
    return true;
  }

  Future<void> useDefault() async {
    final folder = await ref.read(hostChannelProvider).clearDownloadFolder();
    if (!_disposed) state = AsyncData<DownloadFolderSetting>(folder);
  }
}

final downloadFolderProvider =
    NotifierProvider<DownloadFolderNotifier, AsyncValue<DownloadFolderSetting>>(
      DownloadFolderNotifier.new,
    );

/// Bandera de configuración inicial (5.4).
///
/// Solo aparece en el primer arranque o al actualizar a una versión
/// con esta pantalla si la bandera aún no existe. Al terminar se
/// guarda y nunca vuelve; las opciones quedan en Ajustes.
class InitialSetupNotifier extends Notifier<bool> {
  InitialSetupNotifier([this.initialCompleted = false]);

  static const preferenceKey = 'initial_setup_completed_v1';
  final bool initialCompleted;

  @override
  bool build() => initialCompleted;

  Future<void> complete() async {
    state = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(preferenceKey, true);
  }
}

final initialSetupCompletedProvider =
    NotifierProvider<InitialSetupNotifier, bool>(InitialSetupNotifier.new);

/// AutoMix (1.0.6), dos modos:
/// - Encendido: mezcla tipo DJ con duración INTELIGENTE según la
///   rola (BPM, tonalidad y outro analizados en el teléfono).
/// - Apagado: fundido cruzado MANUAL con la duración en segundos
///   que pone el usuario, sin análisis (0 = sin fundido).
class AutoMixSettings {
  const AutoMixSettings({
    this.enabled = false,
    this.seconds = 6,
    this.harmonic = true,
  });


  final bool enabled;
  final int seconds;
  final bool harmonic;

  AutoMixSettings copyWith({bool? enabled, int? seconds, bool? harmonic}) =>
      AutoMixSettings(
        enabled: enabled ?? this.enabled,
        seconds: seconds ?? this.seconds,
        harmonic: harmonic ?? this.harmonic,
      );

  @override
  bool operator ==(Object other) =>
      other is AutoMixSettings &&
      other.enabled == enabled &&
      other.seconds == seconds &&
      other.harmonic == harmonic;

  @override
  int get hashCode => Object.hash(enabled, seconds, harmonic);
}

class AutoMixNotifier extends Notifier<AutoMixSettings> {
  static const _enabledKey = 'automix_enabled_v1';
  static const _secondsKey = 'automix_seconds_v1';
  static const _harmonicKey = 'automix_harmonic_v1';
  bool _disposed = false;

  @override
  AutoMixSettings build() {
    ref.onDispose(() => _disposed = true);
    unawaited(_load());
    return const AutoMixSettings();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (_disposed) return;
    final seconds = prefs.getInt(_secondsKey) ?? 6;
    state = AutoMixSettings(
      enabled: prefs.getBool(_enabledKey) ?? false,
      seconds: seconds.clamp(0, 16),
      harmonic: prefs.getBool(_harmonicKey) ?? true,
    );
    await _push();
  }

  Future<void> _push() async {
    try {
      await ref
          .read(hostChannelProvider)
          .setAutoMix(
            enabled: state.enabled,
            seconds: state.seconds,
            harmonic: state.harmonic,
          );
    } catch (_) {
      // Windows/escritorio sin motor AutoMix: el ajuste se guarda
      // igual y Android lo aplica al arrancar.
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, state.enabled);
    await prefs.setInt(_secondsKey, state.seconds);
    await prefs.setBool(_harmonicKey, state.harmonic);
    await _push();
  }

  Future<void> setEnabled(bool enabled) async {
    state = state.copyWith(enabled: enabled);
    await _save();
  }

  Future<void> setSeconds(int seconds) async {
    state = state.copyWith(seconds: seconds.clamp(0, 16));
    await _save();
  }

  Future<void> setHarmonic(bool harmonic) async {
    state = state.copyWith(harmonic: harmonic);
    await _save();
  }
}

final autoMixProvider = NotifierProvider<AutoMixNotifier, AutoMixSettings>(
  AutoMixNotifier.new,
);
