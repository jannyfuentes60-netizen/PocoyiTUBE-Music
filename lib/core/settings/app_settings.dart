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

/// Material efectivo: la configuración inicial siempre es Material 3
/// Expressive; al terminar manda el diseño elegido en su último paso.
final effectiveMaterialProvider = Provider<bool>(
  (ref) =>
      !ref.watch(initialSetupCompletedProvider) ||
      ref.watch(designStyleProvider) == DesignStyle.materialExpressive,
);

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

/// Ecualizador Dinámico/Manual + mejora DSP por rola (1.0.8+95).
///
/// El estado manual y el dinámico se guardan por separado, como en
/// BitChord: cambiar de modo no borra la curva del otro. La mejora
/// DSP es un interruptor aparte; con ecualizador y mejora apagados
/// (y balance al centro) el procesador nativo copia los bytes sin
/// tocarlos.
enum EqualizerMode { dynamic, manual }

enum EqualizerWidth { broad, focused }

/// Dolby Atmos / audio espacial (1.0.13+125), dos caminos reales:
/// - [app]: efecto propio de PocoyiTUBE (ensanchado mid/side +
///   cross-feed retardado y filtrado, como el SpatialAudioProcessor
///   de BitChord) dentro del procesador de cada deck / filtro mpv.
/// - [system]: sin efecto propio (nada doble); suena el Dolby
///   Atmos del celular (Samsung, Motorola u otro) si lo trae,
///   activado por el
///   usuario en Ajustes de sonido (ninguna app puede encenderlo).
enum SpatialAudioMode { off, app, system, airpods }

class EqualizerPreset {
  const EqualizerPreset(this.id, this.bandsDb, this.preampDb);

  final String id;
  final List<double> bandsDb;
  final double preampDb;
}

class AudioProcessingSettings {
  const AudioProcessingSettings({
    this.equalizerEnabled = true,
    this.mode = EqualizerMode.dynamic,
    this.presetId = 'flat',
    this.bandsDb = const <double>[0, 0, 0, 0, 0, 0, 0],
    this.preampDb = 0,
    this.toneX = 0.25,
    this.toneY = 0.25,
    this.width = EqualizerWidth.broad,
    this.balance = 0,
    this.enhancementEnabled = true,
    this.enhancementIntensity = 0.5,
    this.spatialMode = SpatialAudioMode.off,
  });

  static const List<int> bandFrequenciesHz = <int>[
    60,
    150,
    400,
    1000,
    2500,
    6000,
    14000,
  ];
  static const List<String> bandLabels = <String>[
    '60',
    '150',
    '400',
    '1k',
    '2.5k',
    '6k',
    '14k',
  ];

  /// Presets manuales calibrados para las 7 bandas de la captura:
  /// el preamp negativo compensa los boosts para no saturar.
  static const List<EqualizerPreset> presets = <EqualizerPreset>[
    EqualizerPreset('flat', <double>[0, 0, 0, 0, 0, 0, 0], 0),
    EqualizerPreset('bass', <double>[6, 4.5, 2, 0, 0, 1, 1.5], -3.5),
    EqualizerPreset('treble', <double>[0, 0, 0, 0.5, 2, 4, 6], -3.5),
    EqualizerPreset('vocal', <double>[-2, -1, 1.5, 4, 3.5, 1.5, 0], -2.5),
    EqualizerPreset('pop', <double>[3, 2, 0.5, 1, 2, 2.5, 3], -3),
    EqualizerPreset('rock', <double>[5, 3.5, 1, -1, 2, 3.5, 5], -4),
    EqualizerPreset('electronic', <double>[6, 4, 1, -1, 1.5, 4, 5.5], -4.5),
    EqualizerPreset('reggaeton', <double>[6.5, 4.5, 1.5, 0, 2, 3.5, 4.5], -4.5),
    EqualizerPreset('regional', <double>[3.5, 3, 2, 1.5, 2.5, 3, 2.5], -3.5),
    EqualizerPreset('headphones', <double>[3, 2, 0, 1, 2.5, 3.5, 4], -3.5),
  ];

  static EqualizerPreset? presetById(String id) {
    for (final preset in presets) {
      if (preset.id == id) return preset;
    }
    return null;
  }

  final bool equalizerEnabled;
  final EqualizerMode mode;
  final String presetId;
  final List<double> bandsDb;
  final double preampDb;

  /// Pad dinámico: X -1 cálido … +1 brillante; Y -1 medios atrás …
  /// +1 medios al frente.
  final double toneX;
  final double toneY;
  final EqualizerWidth width;

  /// -1 izquierda … +1 derecha.
  final double balance;
  final bool enhancementEnabled;

  /// 0…1; 0.5 es el punto prudente por defecto.
  final double enhancementIntensity;
  final SpatialAudioMode spatialMode;

  bool get isBypass =>
      !equalizerEnabled &&
      !enhancementEnabled &&
      balance == 0 &&
      spatialMode != SpatialAudioMode.app;

  AudioProcessingSettings copyWith({
    bool? equalizerEnabled,
    EqualizerMode? mode,
    String? presetId,
    List<double>? bandsDb,
    double? preampDb,
    double? toneX,
    double? toneY,
    EqualizerWidth? width,
    double? balance,
    bool? enhancementEnabled,
    double? enhancementIntensity,
    SpatialAudioMode? spatialMode,
  }) => AudioProcessingSettings(
    equalizerEnabled: equalizerEnabled ?? this.equalizerEnabled,
    mode: mode ?? this.mode,
    presetId: presetId ?? this.presetId,
    bandsDb: bandsDb ?? this.bandsDb,
    preampDb: preampDb ?? this.preampDb,
    toneX: toneX ?? this.toneX,
    toneY: toneY ?? this.toneY,
    width: width ?? this.width,
    balance: balance ?? this.balance,
    enhancementEnabled: enhancementEnabled ?? this.enhancementEnabled,
    enhancementIntensity: enhancementIntensity ?? this.enhancementIntensity,
    spatialMode: spatialMode ?? this.spatialMode,
  );

  Map<String, dynamic> toHostMap() => <String, dynamic>{
    'equalizerEnabled': equalizerEnabled,
    'mode': mode.name,
    'bandsDb': bandsDb,
    'preampDb': preampDb,
    'toneX': toneX,
    'toneY': toneY,
    'width': width.name,
    'balance': balance,
    'enhancementEnabled': enhancementEnabled,
    'enhancementIntensity': enhancementIntensity,
    'spatialMode': spatialMode.name,
  };

  static AudioProcessingSettings fromPrefs(SharedPreferences prefs) {
    List<double> bands() {
      final raw = prefs.getStringList(AudioProcessingNotifier._bandsKey);
      if (raw == null || raw.length != 7) {
        return const <double>[0, 0, 0, 0, 0, 0, 0];
      }
      final parsed = raw.map(double.tryParse).toList();
      if (parsed.any((value) => value == null)) {
        return const <double>[0, 0, 0, 0, 0, 0, 0];
      }
      return parsed
          .map((value) => value!.clamp(-12.0, 12.0).toDouble())
          .toList(growable: false);
    }

    return AudioProcessingSettings(
      equalizerEnabled:
          prefs.getBool(AudioProcessingNotifier._eqEnabledKey) ?? true,
      mode: prefs.getString(AudioProcessingNotifier._modeKey) == 'manual'
          ? EqualizerMode.manual
          : EqualizerMode.dynamic,
      presetId: prefs.getString(AudioProcessingNotifier._presetKey) ?? 'flat',
      bandsDb: bands(),
      preampDb: (prefs.getDouble(AudioProcessingNotifier._preampKey) ?? 0)
          .clamp(-12.0, 6.0)
          .toDouble(),
      toneX: (prefs.getDouble(AudioProcessingNotifier._toneXKey) ?? 0.25)
          .clamp(-1.0, 1.0)
          .toDouble(),
      toneY: (prefs.getDouble(AudioProcessingNotifier._toneYKey) ?? 0.25)
          .clamp(-1.0, 1.0)
          .toDouble(),
      width: prefs.getString(AudioProcessingNotifier._widthKey) == 'focused'
          ? EqualizerWidth.focused
          : EqualizerWidth.broad,
      balance: (prefs.getDouble(AudioProcessingNotifier._balanceKey) ?? 0)
          .clamp(-1.0, 1.0)
          .toDouble(),
      enhancementEnabled:
          prefs.getBool(AudioProcessingNotifier._enhancementKey) ?? true,
      enhancementIntensity:
          (prefs.getDouble(AudioProcessingNotifier._intensityKey) ?? 0.5)
              .clamp(0.0, 1.0)
              .toDouble(),
      spatialMode: switch (prefs.getString(
        AudioProcessingNotifier._spatialModeKey,
      )) {
        'app' => SpatialAudioMode.app,
        'samsung' || 'system' => SpatialAudioMode.system,
        'airpods' => SpatialAudioMode.airpods,
        _ => SpatialAudioMode.off,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AudioProcessingSettings &&
      other.equalizerEnabled == equalizerEnabled &&
      other.mode == mode &&
      other.presetId == presetId &&
      other.preampDb == preampDb &&
      other.toneX == toneX &&
      other.toneY == toneY &&
      other.width == width &&
      other.balance == balance &&
      other.enhancementEnabled == enhancementEnabled &&
      other.enhancementIntensity == enhancementIntensity &&
      other.spatialMode == spatialMode &&
      _listEquals(other.bandsDb, bandsDb);

  static bool _listEquals(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    equalizerEnabled,
    mode,
    presetId,
    Object.hashAll(bandsDb),
    preampDb,
    toneX,
    toneY,
    width,
    balance,
    enhancementEnabled,
    enhancementIntensity,
    spatialMode,
  );
}

class AudioProcessingNotifier extends Notifier<AudioProcessingSettings> {
  AudioProcessingNotifier([this.initial = const AudioProcessingSettings()]);

  static const _eqEnabledKey = 'equalizer_enabled_v1';
  static const _modeKey = 'equalizer_mode_v1';
  static const _presetKey = 'equalizer_preset_v1';
  static const _bandsKey = 'equalizer_bands_db_v1';
  static const _preampKey = 'equalizer_preamp_db_v1';
  static const _toneXKey = 'equalizer_tone_x_v1';
  static const _toneYKey = 'equalizer_tone_y_v1';
  static const _widthKey = 'equalizer_width_v1';
  static const _balanceKey = 'equalizer_balance_v1';
  static const _enhancementKey = 'audio_enhancement_enabled_v1';
  static const _intensityKey = 'audio_enhancement_intensity_v1';
  static const _spatialModeKey = 'spatial_audio_mode_v1';

  final AudioProcessingSettings initial;
  Timer? _saveTimer;
  Timer? _pushTimer;
  bool _disposed = false;

  @override
  AudioProcessingSettings build() {
    ref.onDispose(() {
      _disposed = true;
      _saveTimer?.cancel();
      _pushTimer?.cancel();
    });
    // Empuje inicial tras el primer frame (lo despierta app.dart):
    // el DSP guardado suena sin abrir la pantalla del ecualizador.
    scheduleMicrotask(() {
      if (!_disposed) unawaited(_push());
    });
    return initial;
  }

  Future<void> _push() async {
    try {
      await ref.read(hostChannelProvider).setAudioProcessing(state.toHostMap());
    } catch (_) {
      // Windows: el ajuste se guarda; el DSP nativo es de Android.
    }
  }

  void _pushSoon() {
    _pushTimer?.cancel();
    _pushTimer = Timer(const Duration(milliseconds: 32), () {
      if (!_disposed) unawaited(_push());
    });
  }

  void _saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 250), () {
      if (!_disposed) unawaited(_save());
    });
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_eqEnabledKey, state.equalizerEnabled);
    await prefs.setString(_modeKey, state.mode.name);
    await prefs.setString(_presetKey, state.presetId);
    await prefs.setStringList(
      _bandsKey,
      state.bandsDb.map((value) => value.toString()).toList(),
    );
    await prefs.setDouble(_preampKey, state.preampDb);
    await prefs.setDouble(_toneXKey, state.toneX);
    await prefs.setDouble(_toneYKey, state.toneY);
    await prefs.setString(_widthKey, state.width.name);
    await prefs.setDouble(_balanceKey, state.balance);
    await prefs.setBool(_enhancementKey, state.enhancementEnabled);
    await prefs.setDouble(_intensityKey, state.enhancementIntensity);
    await prefs.setString(_spatialModeKey, state.spatialMode.name);
  }

  void _update(AudioProcessingSettings next, {bool immediate = false}) {
    if (next == state) return;
    state = next;
    if (immediate) {
      _pushTimer?.cancel();
      unawaited(_push());
      _saveSoon();
    } else {
      _pushSoon();
      _saveSoon();
    }
  }

  /// Al soltar un control: empuje y guardado finales, sin debounce.
  Future<void> commit() async {
    _pushTimer?.cancel();
    _saveTimer?.cancel();
    await _push();
    await _save();
  }

  void setEqualizerEnabled(bool enabled) =>
      _update(state.copyWith(equalizerEnabled: enabled), immediate: true);

  void setMode(EqualizerMode mode) => _update(
    state.copyWith(mode: mode, equalizerEnabled: true),
    immediate: true,
  );

  void setWidth(EqualizerWidth width) => _update(
    state.copyWith(width: width, equalizerEnabled: true),
    immediate: true,
  );

  void applyPreset(String presetId) {
    final preset = AudioProcessingSettings.presetById(presetId);
    if (preset == null) return;
    _update(
      state.copyWith(
        equalizerEnabled: true,
        mode: EqualizerMode.manual,
        presetId: preset.id,
        bandsDb: List<double>.of(preset.bandsDb),
        preampDb: preset.preampDb,
      ),
      immediate: true,
    );
  }

  void setBand(int index, double db) {
    if (index < 0 || index >= 7) return;
    final bands = List<double>.of(state.bandsDb);
    bands[index] = db.clamp(-12.0, 12.0).toDouble();
    _update(
      state.copyWith(
        equalizerEnabled: true,
        mode: EqualizerMode.manual,
        presetId: 'custom',
        bandsDb: bands,
      ),
    );
  }

  void resetBands() => _update(
    state.copyWith(
      equalizerEnabled: true,
      mode: EqualizerMode.manual,
      presetId: 'flat',
      bandsDb: const <double>[0, 0, 0, 0, 0, 0, 0],
      preampDb: 0,
    ),
    immediate: true,
  );

  void setPreamp(double db) => _update(
    state.copyWith(
      equalizerEnabled: true,
      mode: EqualizerMode.manual,
      presetId: 'custom',
      preampDb: db.clamp(-12.0, 6.0).toDouble(),
    ),
  );

  void setTone(double x, double y) => _update(
    state.copyWith(
      equalizerEnabled: true,
      mode: EqualizerMode.dynamic,
      toneX: x.clamp(-1.0, 1.0).toDouble(),
      toneY: y.clamp(-1.0, 1.0).toDouble(),
    ),
  );

  void setBalance(double balance) => _update(
    state.copyWith(
      equalizerEnabled: true,
      balance: balance.clamp(-1.0, 1.0).toDouble(),
    ),
  );

  void setEnhancementEnabled(bool enabled) =>
      _update(state.copyWith(enhancementEnabled: enabled), immediate: true);

  void setSpatialMode(SpatialAudioMode mode) =>
      _update(state.copyWith(spatialMode: mode), immediate: true);

  void setEnhancementIntensity(double intensity) => _update(
    state.copyWith(
      enhancementEnabled: true,
      enhancementIntensity: intensity.clamp(0.0, 1.0).toDouble(),
    ),
  );
}

final audioProcessingProvider =
    NotifierProvider<AudioProcessingNotifier, AudioProcessingSettings>(
      AudioProcessingNotifier.new,
    );
