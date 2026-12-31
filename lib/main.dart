import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/providers/providers.dart';
import 'core/session/session_restore.dart';
import 'core/perf/adaptive_perf.dart';
import 'core/perf/frame_boost.dart';
import 'core/providers/runtime_profile_provider.dart';
import 'core/settings/app_settings.dart';
import 'core/theme/pocoyi_font.dart';

/// Punto de entrada de PocoyiTUBE Music (Flutter).
///
/// La UI es 100% Flutter/Dart. El motor (yt-dlp, InnerTubeX, ExoPlayer,
/// MediaSession, servicios, Room, Cast/DLNA/FCast) vive en el host nativo
/// Android (Kotlin) y se expone por platform channels
/// (ver `lib/core/channels/host_channel.dart`).
///
/// Perfil de runtime como Mornye (mornyeapp/Mornye, main.dart
/// `_resolveRuntimeProfile`, commit a5ee06b): el vidrio se configura
/// por gama del dispositivo, no igual para todos:
///   - RAM >= ~6 GB (high): vidrio líquido premium, caché de imágenes
///     256 / 64 MB.
///   - RAM estándar (standard): nivel frosted (blur simple compartido
///     + lente Mornye al interactuar, 5.7), caché 160 / 32 MB. Es el
///     caso del Galaxy A07 de 4 GB.
///   - RAM <= ~3.2 GB (low, "cualquier papa", 5.8): el MISMO liquid
///     glass frosted de Mornye —antes arrancaba en OFF y la gama baja
///     perdía el vidrio—, con caché chico 80 / 16 MB para no competir
///     por RAM con el resto de la app. El usuario puede apagarlo en
///     Ajustes si su equipo no da; el default ya no se lo quita.
/// El usuario puede forzar FULL/FROST/OFF en Ajustes; esto solo fija
/// el arranque. Sin tope de fps: vsync manda (90/120/144 Hz).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // +144: hint de rendimiento ADPF como Mornye, antes de runApp.
  startFrameBoost();
  // 1.0.6+61 arranque: el nivel por RAM se lee SÍNCRONO (un archivo
  // chico de /proc, microsegundos) y la única espera antes del
  // primer frame es SharedPreferences. Antes tier y prefs eran dos
  // futuros y el primer frame esperaba la cadena completa.
  final tier = _resolveTierSync();
  // 1.0.8+92: la fuente (Inter, gemela legal de SF Pro) se registra
  // en paralelo con las prefs y se espera antes del primer frame:
  // sin parpadeo Roboto→Inter ni re-layout de la primera pantalla.
  final prefsFuture = SharedPreferences.getInstance();
  // 5.4: idioma, bandera de configuración inicial, vidrio elegido y
  // formato/calidad por defecto se precargan para que el primer
  // frame ya salga como el usuario lo dejó (sin parpadeo de idioma
  // ni de onboarding en quien ya lo completó).
  final prefs = await prefsFuture;
  // 1.0.9+99: foto de sesión para reabrir donde quedó.
  SessionStore.loadFromPrefs(prefs);
  // 1.0.9+102: la fuente ni se espera ni compite: decodificar
  // ~520 KB en un isolate durante los primeros frames robaba CPU
  // al arranque en el A07. Entra tras el primer frame con una
  // espera corta; la UI nace viva (fallback Roboto unos
  // instantes, sin frame muerto), como Mornye.
  final language = AppLanguage.fromName(
    prefs.getString(AppLanguageNotifier.preferenceKey),
  );
  final setupCompleted =
      prefs.getBool(InitialSetupNotifier.preferenceKey) ?? false;
  final savedGlass = GlassMode.values.firstWhere(
    (mode) => mode.name == prefs.getString(GlassModeNotifier.preferenceKey),
    orElse: () => tier.initialGlassMode,
  );
  final savedDesign = DesignStyle.values.firstWhere(
    (style) => style.name == prefs.getString(DesignStyleNotifier.preferenceKey),
    orElse: () => DesignStyle.glass,
  );
  final savedSeed =
      prefs.getInt(MaterialSeedNotifier.preferenceKey) ?? 0xFF6750A4;
  final savedColorMode = MaterialColorMode.values.firstWhere(
    (m) => m.name == prefs.getString(MaterialColorModeNotifier.preferenceKey),
    orElse: () => MaterialColorMode.seed,
  );
  final savedFormat = prefs.getString('download_default_format_v1');
  final savedBitrate = prefs.getString('download_default_bitrate_v1');
  final savedDepth = prefs.getInt('download_default_flac_depth_v1');
  final savedHeight = prefs.getInt('download_default_video_height_v1');
  final downloadDefaults = DownloadDefaults(
    format: DownloadDefaults.formats.contains(savedFormat)
        ? savedFormat!
        : 'MP3',
    audioBitrate: DownloadDefaults.audioBitrates.contains(savedBitrate)
        ? savedBitrate!
        : '320',
    flacBitDepth: DownloadDefaults.flacBitDepths.contains(savedDepth)
        ? savedDepth!
        : 16,
    videoHeight: savedHeight == null || savedHeight < 0 ? null : savedHeight,
  );
  final audioProcessing = AudioProcessingSettings.fromPrefs(prefs);
  final imageCache = PaintingBinding.instance.imageCache;
  imageCache.maximumSize = tier.imageCacheMaximumSize;
  imageCache.maximumSizeBytes = tier.imageCacheMaximumSizeBytes;
  // Precalentar shaders de liquid glass en idle, como Mornye: no
  // bloquea el primer frame y la primera animación no paga la
  // compilación. Sin monitor de rendimiento.
  SchedulerBinding.instance.scheduleTask(
    () => LiquidGlassWidgets.initialize(enablePerformanceMonitor: false),
    Priority.idle,
  );
  final container = ProviderContainer(
    overrides: [
      lowEndDeviceProvider.overrideWithValue(tier.lowEnd),
      deviceSupportsBackdropBlurProvider.overrideWithValue(
        tier.enableBackdropBlur,
      ),
      deviceSupportsLiquidGlassProvider.overrideWithValue(
        tier.enableBackdropBlur,
      ),
      glassModeProvider.overrideWith(() => GlassModeNotifier(savedGlass)),
      designStyleProvider.overrideWith(() => DesignStyleNotifier(savedDesign)),
      materialSeedProvider.overrideWith(() => MaterialSeedNotifier(savedSeed)),
      materialColorModeProvider.overrideWith(
        () => MaterialColorModeNotifier(savedColorMode),
      ),
      appLanguageProvider.overrideWith(() => AppLanguageNotifier(language)),
      initialSetupCompletedProvider.overrideWith(
        () => InitialSetupNotifier(setupCompleted),
      ),
      downloadDefaultsProvider.overrideWith(
        () => DownloadDefaultsNotifier(downloadDefaults),
      ),
      audioProcessingProvider.overrideWith(
        () => AudioProcessingNotifier(audioProcessing),
      ),
    ],
  );
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const PocoyiTubeApp(),
    ),
  );
  // +143: medir frames reales tras el primer frame y ajustar el
  // costo del vidrio al presupuesto del panel (144 Hz = 6.9 ms).
  WidgetsBinding.instance.addPostFrameCallback((_) {
    container.read(adaptivePerfProvider.notifier).start();
  });
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 700), PocoyiFont.load),
    );
  });
}

class RuntimeTier {
  const RuntimeTier({
    required this.lowEnd,
    required this.enableBackdropBlur,
    required this.initialGlassMode,
    required this.imageCacheMaximumSize,
    required this.imageCacheMaximumSizeBytes,
  });

  final bool lowEnd;
  final bool enableBackdropBlur;
  final GlassMode initialGlassMode;
  final int imageCacheMaximumSize;
  final int imageCacheMaximumSizeBytes;

  static const low = RuntimeTier(
    lowEnd: true,
    enableBackdropBlur: false,
    // 5.8: frost, no off — liquid glass también en gama baja.
    initialGlassMode: GlassMode.frost,
    imageCacheMaximumSize: 500,
    imageCacheMaximumSizeBytes: 24 << 20,
  );
  static const standard = RuntimeTier(
    lowEnd: false,
    enableBackdropBlur: false,
    initialGlassMode: GlassMode.frost,
    // +145 caché como Mornye (runtime_profile: 500/24, 800/60,
    // 1000/80): el límite es bytes, no conteo; 256 entradas en
    // gama alta expulsaban portadas y al volver se re-decodificaban
    // en pleno scroll. 5.10: 160 entradas expulsaban portadas ya vistas al deslizar
    // Inicio (cada sección trae ~10 y hay muchas secciones): al
    // volver, la portada se re-decodificaba como si cargara otra
    // vez, el trabón en el medio de la lista. 320 entradas / 48 MB
    // retienen el recorrido completo de Inicio en un A07 (4 GB)
    // sin competir con el resto de la app.
    imageCacheMaximumSize: 800,
    imageCacheMaximumSizeBytes: 60 << 20,
  );
  static const high = RuntimeTier(
    lowEnd: false,
    enableBackdropBlur: true,
    initialGlassMode: GlassMode.full,
    imageCacheMaximumSize: 1000,
    imageCacheMaximumSizeBytes: 80 << 20,
  );

  /// Nivel por RAM total (5.8). Puro y testeable: <=3.2 GB gama baja
  /// (con vidrio frosted), >=6 GB alta, en medio estándar. Sin dato
  /// (0) estándar, el default seguro.
  @visibleForTesting
  static RuntimeTier forRamMb(int totalMb) {
    if (totalMb <= 0) return standard;
    if (totalMb <= 3200) return low;
    if (totalMb >= 6000) return high;
    return standard;
  }
}

/// RAM total desde /proc/meminfo (sin plugin nuevo), síncrono: es
/// un archivo chico y así el arranque no espera un futuro más antes
/// del primer frame (1.0.6+61). Si no se puede leer, estándar (el
/// default seguro de Mornye).
RuntimeTier _resolveTierSync() {
  // iPhone: gama alta (vidrio completo); /proc no existe en iOS.
  if (Platform.isIOS) return RuntimeTier.high;
  try {
    final meminfo = File('/proc/meminfo').readAsStringSync();
    final match = RegExp(r'MemTotal:\s+(\d+)\s+kB').firstMatch(meminfo);
    final totalMb = (int.tryParse(match?.group(1) ?? '') ?? 0) ~/ 1024;
    return RuntimeTier.forRamMb(totalMb);
  } catch (_) {
    return RuntimeTier.standard;
  }
}
