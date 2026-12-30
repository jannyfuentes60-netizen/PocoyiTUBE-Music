import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channels/host_channel.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../core/theme/mornye_motion.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/pocoyi_pressable.dart';
import '../settings/settings_layout.dart';
import '../../widgets/pocoyi_icon.dart';

/// Pantalla Ecualizador (1.0.8+96), estructura de BitChord adaptada
/// a PocoyiTUBE: Dinámico con pad de tono y Manual con 7 bandas.
/// Vive como subpágina (Ajustes → Reproducción o menú ⋯ del
/// reproductor), así conserva reproductor/secciones y atrás por
/// niveles donde la navegación ya los trae.
Future<void> openEqualizerPage(BuildContext context) {
  HapticFeedback.selectionClick();
  return Navigator.of(context).push<void>(
    SteadyPageRoute<void>(
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (context, animation, secondaryAnimation) =>
          const EqualizerScreen(),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return MornyeSlideTransition(
          animation: animation,
          begin: const Offset(0.08, 0),
          child: ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: child,
          ),
        );
      },
    ),
  );
}

class EqualizerScreen extends ConsumerStatefulWidget {
  const EqualizerScreen({super.key});

  @override
  ConsumerState<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends ConsumerState<EqualizerScreen> {
  int? _draggingBand;

  /// 1.0.8+96: punteros apoyados en un control arrastrable (pad,
  /// bandas, sliders). Mientras haya uno, la página NO scrollea:
  /// el gesto se queda en el control 1:1. Antes el reconocedor de
  /// arrastre del control peleaba en la arena con el del
  /// CustomScrollView y al mover el punto/bandas se deslizaba
  /// toda la página. Se bloquea en pointer-down (antes de que
  /// nazca el arrastre) y se suelta en up/cancel; fuera del
  /// control la página scrollea normal.
  final Set<int> _controlPointers = <int>{};

  void _lockPageScroll(PointerDownEvent event) {
    if (_controlPointers.add(event.pointer) && mounted) setState(() {});
  }

  void _unlockPageScroll(PointerEvent event) {
    if (_controlPointers.remove(event.pointer) && mounted) setState(() {});
  }

  Widget _scrollLocked(Widget child) {
    return Listener(
      onPointerDown: _lockPageScroll,
      onPointerUp: _unlockPageScroll,
      onPointerCancel: _unlockPageScroll,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(audioProcessingProvider);
    final notifier = ref.read(audioProcessingProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      // 1.0.8+96: safe area propia. Desde Ajustes ya venía
      // consumida (sin doble hueco), pero desde los ⋯ del
      // reproductor/rola la ruta va a pantalla completa y el
      // botón regresar quedaba pegado sobre la hora/batería.
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: _controlPointers.isEmpty
              ? (isMaterialExpressive(context)
                    ? const AlwaysScrollableScrollPhysics()
                    : const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ))
              : const NeverScrollableScrollPhysics(),
          slivers: <Widget>[
            BitChordSettingsHeaderSliver(
              title: AppStrings.of(context).equalizer,
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              sliver: SliverList.list(
                children: <Widget>[
                  _GlassCard(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: <Widget>[
                          const PocoyiIcon(
                            CupertinoIcons.slider_horizontal_3,
                            size: 24,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              AppStrings.of(context).equalizer,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Ios27Switch(
                            value: settings.equalizerEnabled,
                            onChanged: (value) {
                              HapticFeedback.selectionClick();
                              notifier.setEqualizerEnabled(value);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
                    child: Text(
                      AppStrings.of(context).equalizerSubtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.3,
                      ),
                    ),
                  ),
                  _segmented(
                    context,
                    labels: <String>[
                      AppStrings.of(context).equalizerDynamic,
                      AppStrings.of(context).equalizerManual,
                    ],
                    selectedIndex: settings.mode == EqualizerMode.dynamic
                        ? 0
                        : 1,
                    onChanged: (index) {
                      HapticFeedback.selectionClick();
                      notifier.setMode(
                        index == 0
                            ? EqualizerMode.dynamic
                            : EqualizerMode.manual,
                      );
                    },
                  ),
                  AnimatedSwitcher(
                    duration: isMaterialExpressive(context)
                        ? (MaterialMotion.reduced(context)
                              ? Duration.zero
                              : MaterialMotion.fold)
                        : const Duration(milliseconds: 220),
                    switchInCurve: isMaterialExpressive(context)
                        ? MaterialMotion.foldCurve
                        : Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.015),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: settings.mode == EqualizerMode.dynamic
                        ? _dynamicSection(context, settings)
                        : _manualSection(context, settings),
                  ),
                  _sectionHeader(context, AppStrings.of(context).balance),
                  _GlassCard(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                      child: Column(
                        children: <Widget>[
                          _scrollLocked(
                            _HorizontalSlider(
                              key: const ValueKey<String>('eq-balance'),
                              value: settings.balance,
                              min: -1,
                              max: 1,
                              centerFill: true,
                              semanticLabel: AppStrings.of(context).balance,
                              onChanged: notifier.setBalance,
                              onChangeEnd: () => unawaited(notifier.commit()),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: <Widget>[
                              Text(
                                AppStrings.of(context).balanceLeft,
                                style: _smallStyle(context),
                              ),
                              Expanded(
                                child: Text(
                                  _balanceLabel(context, settings.balance),
                                  textAlign: TextAlign.center,
                                  style: _smallStyle(context).copyWith(
                                    color: scheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                AppStrings.of(context).balanceRight,
                                style: _smallStyle(context),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (settings.mode == EqualizerMode.manual) ...<Widget>[
                    _sectionHeader(context, AppStrings.of(context).preamp),
                    _GlassCard(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                        child: Column(
                          children: <Widget>[
                            _scrollLocked(
                              _HorizontalSlider(
                                value: settings.preampDb,
                                min: -12,
                                max: 6,
                                centerValue: 0,
                                centerFill: true,
                                semanticLabel: AppStrings.of(context).preamp,
                                onChanged: (value) =>
                                    notifier.setPreamp(_snapDb(value)),
                                onChangeEnd: () => unawaited(notifier.commit()),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: <Widget>[
                                Text('-12 dB', style: _smallStyle(context)),
                                Expanded(
                                  child: Text(
                                    '${_formatDb(settings.preampDb)} dB',
                                    textAlign: TextAlign.center,
                                    style: _smallStyle(context).copyWith(
                                      color: scheme.onSurface,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text('+6 dB', style: _smallStyle(context)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  _sectionHeader(
                    context,
                    AppStrings.of(context).audioEnhancement,
                  ),
                  _GlassCard(
                    child: Column(
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          child: Row(
                            children: <Widget>[
                              const PocoyiIcon(
                                CupertinoIcons.waveform,
                                size: 24,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  AppStrings.of(context).audioEnhancement,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Ios27Switch(
                                value: settings.enhancementEnabled,
                                onChanged: (value) {
                                  HapticFeedback.selectionClick();
                                  notifier.setEnhancementEnabled(value);
                                },
                              ),
                            ],
                          ),
                        ),
                        if (!isMaterialExpressive(context))
                          const SettingsRowDivider(indent: 16),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                          child: Column(
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      AppStrings.of(context)
                                          .enhancementIntensity,
                                      style: theme.textTheme.bodyLarge,
                                    ),
                                  ),
                                  Text(
                                    '${(settings.enhancementIntensity * 100).round()}%',
                                    style: _smallStyle(context).copyWith(
                                      color: scheme.onSurface,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              _scrollLocked(
                                _HorizontalSlider(
                                  value: settings.enhancementIntensity,
                                  min: 0,
                                  max: 1,
                                  semanticLabel: AppStrings.of(context)
                                      .enhancementIntensity,
                                  onChanged: notifier.setEnhancementIntensity,
                                  onChangeEnd: () =>
                                      unawaited(notifier.commit()),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  _sectionHeader(context, AppStrings.of(context).spatialAudio),
                  _GlassCard(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Builder(
                            builder: (context) {
                              // iPhone: solo propio o AirPods, sin
                              // modo Sistema ni aviso de no detectado.
                              final modes = Platform.isIOS
                                  ? const <SpatialAudioMode>[
                                      SpatialAudioMode.off,
                                      SpatialAudioMode.app,
                                      SpatialAudioMode.airpods,
                                    ]
                                  : const <SpatialAudioMode>[
                                      SpatialAudioMode.off,
                                      SpatialAudioMode.app,
                                      SpatialAudioMode.system,
                                    ];
                              final selected = modes.indexOf(
                                settings.spatialMode,
                              );
                              return _segmented(
                                context,
                                labels: <String>[
                                  AppStrings.of(context).spatialOff,
                                  AppStrings.of(context).spatialApp,
                                  Platform.isIOS
                                      ? AppStrings.of(context).spatialAirPods
                                      : AppStrings.of(context).spatialSystem,
                                ],
                                selectedIndex: selected < 0 ? 0 : selected,
                                onChanged: (index) {
                                  HapticFeedback.selectionClick();
                                  notifier.setSpatialMode(modes[index]);
                                },
                              );
                            },
                          ),
                          const SizedBox(height: 12),
                          FutureBuilder<DolbyAtmosStatus>(
                            future: ref
                                .read(hostChannelProvider)
                                .getDolbyAtmosStatus(),
                            builder: (context, snapshot) {
                              final status = snapshot.data;
                              final text = status == null
                                  ? ''
                                  : Platform.isIOS
                                  ? (status.airPodsSpatial
                                        ? AppStrings.of(context)
                                              .spatialAirPodsOn
                                        : AppStrings.of(context)
                                              .spatialAirPodsMissing)
                                  : !status.systemAtmos
                                  ? AppStrings.of(context).spatialSystemMissing
                                  : status.systemEnabled == true
                                  ? AppStrings.of(context).spatialSystemOn
                                  : status.systemEnabled == false
                                  ? AppStrings.of(context).spatialSystemOff
                                  : AppStrings.of(context)
                                        .spatialSystemDetected;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  if (text.isNotEmpty)
                                    Text(
                                      Platform.isIOS ||
                                              status!.manufacturer.isEmpty
                                          ? text
                                          : '$text (${status.manufacturer})',
                                      style: _smallStyle(context),
                                    ),
                                  if (settings.spatialMode ==
                                      SpatialAudioMode.system) ...<Widget>[
                                    const SizedBox(height: 10),
                                    if (isMaterialExpressive(context))
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: FilledButton.tonal(
                                          onPressed: () => ref
                                              .read(hostChannelProvider)
                                              .openSoundSettings(),
                                          child: Text(
                                            AppStrings.of(context)
                                                .openSoundSettings,
                                          ),
                                        ),
                                      )
                                    else
                                      TextButton(
                                        onPressed: () => ref
                                            .read(hostChannelProvider)
                                            .openSoundSettings(),
                                        child: Text(
                                          AppStrings.of(context)
                                              .openSoundSettings,
                                        ),
                                      ),
                                  ],
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                    child: Text(
                      Platform.isIOS
                          ? AppStrings.of(context).spatialAudioNoteIos
                          : AppStrings.of(context).spatialAudioNote,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.3,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                    child: Text(
                      '${AppStrings.of(context).audioEnhancementSubtitle} '
                      '${AppStrings.of(context).castProcessingNote}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
          ],
        ),
      ),
    );
  }

  Widget _manualSection(
    BuildContext context,
    AudioProcessingSettings settings,
  ) {
    final notifier = ref.read(audioProcessingProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      key: const ValueKey<String>('manual'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _GlassCard(
          child: PocoyiPressable(
            visualOnly: true,
            pressedScale: 0.99,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => _openPresets(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                child: Row(
                  children: <Widget>[
                    const PocoyiIcon(CupertinoIcons.waveform, size: 24),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        AppStrings.of(context).preset,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      AppStrings.of(context)
                          .equalizerPresetName(settings.presetId),
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 4),
                    PocoyiIcon(
                      CupertinoIcons.forward,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        _sectionHeader(context, AppStrings.of(context).bands),
        _GlassCard(
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
                child: SizedBox(
                  height: 252,
                  child: Row(
                    children: <Widget>[
                      for (var i = 0; i < 7; i++)
                        Expanded(
                          child: _scrollLocked(
                            _BandSlider(
                              key: ValueKey<String>('eq-band-$i'),
                              label: AudioProcessingSettings.bandLabels[i],
                              value: settings.bandsDb[i],
                              animate: _draggingBand != i,
                              onChanged: (value) {
                                if (_draggingBand != i) {
                                  setState(() => _draggingBand = i);
                                }
                                notifier.setBand(i, value);
                              },
                              onChangeEnd: () {
                                setState(() => _draggingBand = null);
                                unawaited(notifier.commit());
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (!isMaterialExpressive(context))
                const SettingsRowDivider(indent: 16),
              PocoyiPressable(
                visualOnly: true,
                pressedScale: 0.99,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(14),
                ),
                child: InkWell(
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(14),
                  ),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    notifier.resetBands();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: Text(
                        AppStrings.of(context).resetAllBands,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text(
            AppStrings.of(context).manualBandNote,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.3,
            ),
          ),
        ),
      ],
    );
  }

  Widget _dynamicSection(
    BuildContext context,
    AudioProcessingSettings settings,
  ) {
    final notifier = ref.read(audioProcessingProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      key: const ValueKey<String>('dynamic'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionHeader(context, AppStrings.of(context).tone),
        _GlassCard(
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: _scrollLocked(
                  _TonePad(
                    key: const ValueKey<String>('eq-tone-pad'),
                    x: settings.toneX,
                    y: settings.toneY,
                    onChanged: notifier.setTone,
                    onChangeEnd: () => unawaited(notifier.commit()),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    const PocoyiIcon(CupertinoIcons.waveform_path, size: 20),
                    const SizedBox(width: 6),
                    Text(
                      _signedTone(settings.toneX),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 28),
                    const PocoyiIcon(CupertinoIcons.chart_bar, size: 20),
                    const SizedBox(width: 6),
                    Text(
                      _signedTone(settings.toneY),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isMaterialExpressive(context))
                const SettingsRowDivider(indent: 16),
              _choiceRow(
                context,
                label: AppStrings.of(context).broad,
                selected: settings.width == EqualizerWidth.broad,
                onTap: () => notifier.setWidth(EqualizerWidth.broad),
              ),
              if (!isMaterialExpressive(context))
                const SettingsRowDivider(indent: 16),
              _choiceRow(
                context,
                label: AppStrings.of(context).focused,
                selected: settings.width == EqualizerWidth.focused,
                onTap: () => notifier.setWidth(EqualizerWidth.focused),
                last: true,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text(
            '${AppStrings.of(context).toneNote} '
            '${AppStrings.of(context).warmthBrightness}: ${_signedTone(settings.toneX)} · '
            '${AppStrings.of(context).mids}: ${_signedTone(settings.toneY)}.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.3,
            ),
          ),
        ),
      ],
    );
  }

  Widget _choiceRow(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool last = false,
  }) {
    if (isMaterialExpressive(context)) {
      final scheme = Theme.of(context).colorScheme;
      return Padding(
        padding: EdgeInsets.fromLTRB(8, 4, 8, last ? 8 : 4),
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: selected ? 1 : 0),
          duration: MaterialMotion.reduced(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) => Material(
            color: Color.lerp(Colors.transparent, scheme.secondaryContainer, t),
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                onTap();
              },
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        label,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: Color.lerp(
                            scheme.onSurface,
                            scheme.onSecondaryContainer,
                            t,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 28,
                      child: selected
                          ? MaterialGlyphSwap(
                              child: Icon(
                                Icons.check_circle,
                                key: const ValueKey<String>('eq-choice-on'),
                                size: 22,
                                color: scheme.onSecondaryContainer,
                              ),
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return PocoyiPressable(
      visualOnly: true,
      pressedScale: 0.99,
      borderRadius: last
          ? const BorderRadius.vertical(bottom: Radius.circular(14))
          : BorderRadius.zero,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontSize: 17, fontWeight: FontWeight.w500),
                ),
              ),
              SizedBox(
                width: 28,
                child: selected
                    ? const PocoyiIcon(CupertinoIcons.check_mark, size: 22)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openPresets(BuildContext context) {
    HapticFeedback.selectionClick();
    return Navigator.of(context).push<void>(
      SteadyPageRoute<void>(
        transitionDuration: const Duration(milliseconds: 300),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (context, animation, secondaryAnimation) =>
            const _EqualizerPresetsScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return MornyeSlideTransition(
            animation: animation,
            begin: const Offset(0.08, 0),
            child: ColoredBox(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: child,
            ),
          );
        },
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    final theme = Theme.of(context);
    if (isMaterialExpressive(context)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
        child: Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
      child: Text(
        title.toUpperCase(),
        style: theme.textTheme.labelLarge?.copyWith(
          fontSize: 11,
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
    );
  }

  /// Segmentado: en Material, grupo conectado Mornye 5.6
  /// (extremos redondos, esquinas internas cerradas, hueco de
  /// 2 dp, velo en reposo y contenedor primario al elegir, con
  /// el relleno tiñéndose); en vidrio, el segmentado de Mornye.
  Widget _segmented(
    BuildContext context, {
    required List<String> labels,
    required int selectedIndex,
    required ValueChanged<int> onChanged,
  }) {
    if (!isMaterialExpressive(context)) {
      return MornyeSegmentedControl(
        labels: labels,
        selectedIndex: selectedIndex,
        samplesBackdrop: false,
        onChanged: onChanged,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: <Widget>[
          for (var i = 0; i < labels.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 2),
            Expanded(
              child: Semantics(
                button: true,
                selected: i == selectedIndex,
                inMutuallyExclusiveGroup: true,
                label: labels[i],
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: i == selectedIndex ? 1 : 0),
                  duration: MaterialMotion.reduced(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  builder: (context, t, _) {
                    final radius = BorderRadius.horizontal(
                      left: Radius.circular(i == 0 ? 24 : 4),
                      right: Radius.circular(i == labels.length - 1 ? 24 : 4),
                    );
                    return Material(
                      color: Color.lerp(
                        scheme.surfaceContainerHigh,
                        scheme.primaryContainer,
                        t,
                      ),
                      borderRadius: radius,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => onChanged(i),
                        borderRadius: radius,
                        child: SizedBox(
                          height: 48,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Text(
                                labels[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelLarge
                                    ?.copyWith(
                                      fontWeight: i == selectedIndex
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: Color.lerp(
                                        scheme.onSurfaceVariant,
                                        scheme.onPrimaryContainer,
                                        t,
                                      ),
                                    ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  TextStyle _smallStyle(BuildContext context) => Theme.of(context)
      .textTheme
      .bodySmall!
      .copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 13,
      );

  String _balanceLabel(BuildContext context, double balance) {
    if (balance.abs() < 0.02) return AppStrings.of(context).balanceCenter;
    final percent = (balance.abs() * 100).round();
    return balance < 0
        ? '${AppStrings.of(context).balanceLeft} $percent%'
        : '${AppStrings.of(context).balanceRight} $percent%';
  }

  static String _signedTone(double value) {
    final rounded = (value * 4).round();
    return rounded > 0 ? '+$rounded' : '$rounded';
  }

  static double _snapDb(double value) {
    if (value.abs() < 0.35) return 0;
    return (value * 2).round() / 2;
  }

  static String _formatDb(double value) {
    if (value == 0) return '0';
    final sign = value > 0 ? '+' : '';
    return value == value.roundToDouble()
        ? '$sign${value.round()}'
        : '$sign${value.toStringAsFixed(1)}';
  }
}

class _EqualizerPresetsScreen extends ConsumerWidget {
  const _EqualizerPresetsScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(audioProcessingProvider);
    final notifier = ref.read(audioProcessingProvider.notifier);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: isMaterialExpressive(context)
              ? const AlwaysScrollableScrollPhysics()
              : const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
          slivers: <Widget>[
            BitChordSettingsHeaderSliver(title: AppStrings.of(context).preset),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              sliver: SliverList.list(
                children: <Widget>[
                  _GlassCard(
                    child: Column(
                      children: <Widget>[
                        for (
                          var i = 0;
                          i < AudioProcessingSettings.presets.length;
                          i++
                        ) ...<Widget>[
                          if (i > 0 && !isMaterialExpressive(context))
                            const SettingsRowDivider(indent: 16),
                          _presetRow(
                            context,
                            label: AppStrings.of(context).equalizerPresetName(
                              AudioProcessingSettings.presets[i].id,
                            ),
                            selected:
                                settings.presetId ==
                                AudioProcessingSettings.presets[i].id,
                            onTap: () {
                              notifier.applyPreset(
                                AudioProcessingSettings.presets[i].id,
                              );
                              Navigator.of(context).maybePop();
                            },
                          ),
                        ],
                        if (settings.presetId == 'custom') ...<Widget>[
                          if (!isMaterialExpressive(context))
                            const SettingsRowDivider(indent: 16),
                          _presetRow(
                            context,
                            label: AppStrings.of(context)
                                .equalizerPresetName('custom'),
                            selected: true,
                            onTap: () => Navigator.of(context).maybePop(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
          ],
        ),
      ),
    );
  }

  Widget _presetRow(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    if (isMaterialExpressive(context)) {
      final scheme = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: selected ? 1 : 0),
          duration: MaterialMotion.reduced(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) => Material(
            color: Color.lerp(Colors.transparent, scheme.secondaryContainer, t),
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                onTap();
              },
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        label,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: Color.lerp(
                            scheme.onSurface,
                            scheme.onSecondaryContainer,
                            t,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 28,
                      child: selected
                          ? Icon(
                              Icons.check_circle,
                              size: 22,
                              color: scheme.onSecondaryContainer,
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return PocoyiPressable(
      visualOnly: true,
      pressedScale: 0.99,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontSize: 17, fontWeight: FontWeight.w500),
                ),
              ),
              SizedBox(
                width: 28,
                child: selected
                    ? const PocoyiIcon(CupertinoIcons.check_mark, size: 22)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassCard extends StatelessWidget {
  const _GlassCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (isMaterialExpressive(context)) {
      // Tarjeta Material Mornye 5.6: superficie tranquila de
      // radio grande, sin borde ni sombra; el color se tiñe al
      // cambiar la semilla.
      return AnimatedContainer(
        duration: MaterialMotion.reduced(context)
            ? Duration.zero
            : MaterialMotion.fold,
        curve: MaterialMotion.foldCurve,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(24),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(type: MaterialType.transparency, child: child),
      );
    }
    return MornyeGlass.navigation(
      radius: 14,
      blurEnabled: true,
      samplesBackdrop: false,
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

class _BandSlider extends StatelessWidget {
  const _BandSlider({
    super.key,
    required this.label,
    required this.value,
    required this.animate,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final double value;
  final bool animate;
  final ValueChanged<double> onChanged;
  final VoidCallback onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final material = isMaterialExpressive(context);
    // +116: cada banda en su capa; animar un preset (10 bandas a
    // la vez) no repinta la tarjeta completa del ecualizador.
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: value),
        duration: animate ? const Duration(milliseconds: 240) : Duration.zero,
        curve: Curves.easeOutCubic,
        builder: (context, shown, child) {
          return Column(
            children: <Widget>[
              SizedBox(
                height: material ? 32 : 24,
                child: Center(
                  child: material
                      ? AnimatedContainer(
                          duration: MaterialMotion.reduced(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          constraints: const BoxConstraints(minHeight: 28),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: shown != 0
                                ? scheme.secondaryContainer
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _EqualizerScreenState._formatDb(shown),
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                    color: shown != 0
                                        ? scheme.onSecondaryContainer
                                        : scheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                        )
                      : Text(
                          _EqualizerScreenState._formatDb(shown),
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                        ),
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final height = constraints.maxHeight;
                    final thumbY = (1 - (shown + 12) / 24) * height;
                    void update(Offset local) {
                      final raw =
                          (1 - (local.dy / height).clamp(0.0, 1.0)) * 24 - 12;
                      final snapped = _EqualizerScreenState._snapDb(raw);
                      if ((snapped - value).abs() >= 0.5 || snapped == 0) {
                        if (snapped == 0 && value != 0) {
                          HapticFeedback.selectionClick();
                        }
                        onChanged(snapped);
                      }
                    }

                    return Semantics(
                      slider: true,
                      label: '$label Hz',
                      value: '${_EqualizerScreenState._formatDb(value)} dB',
                      increasedValue:
                          '${_EqualizerScreenState._formatDb(math.min(12, value + 0.5))} dB',
                      decreasedValue:
                          '${_EqualizerScreenState._formatDb(math.max(-12, value - 0.5))} dB',
                      onIncrease: () => onChanged(math.min(12, value + 0.5)),
                      onDecrease: () => onChanged(math.max(-12, value - 0.5)),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (details) => update(details.localPosition),
                        onTapUp: (_) => onChangeEnd(),
                        onVerticalDragStart: (details) =>
                            update(details.localPosition),
                        onVerticalDragUpdate: (details) =>
                            update(details.localPosition),
                        onVerticalDragEnd: (_) => onChangeEnd(),
                        onVerticalDragCancel: onChangeEnd,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            Container(
                              width: material
                                  ? (constraints.maxWidth * 0.4).clamp(
                                      12.0,
                                      24.0,
                                    )
                                  : 6,
                              height: height,
                              decoration: BoxDecoration(
                                color: material
                                    ? scheme.secondaryContainer
                                    : scheme.onSurface.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(
                                  material ? 999 : 3,
                                ),
                              ),
                            ),
                            Positioned(
                              top: height / 2 - 0.5,
                              width: material ? 28 : 18,
                              height: 1,
                              child: ColoredBox(
                                color: scheme.onSurface.withValues(
                                  alpha: material ? 0.35 : 0.28,
                                ),
                              ),
                            ),
                            Positioned(
                              top: math.min(
                                height / 2,
                                thumbY.clamp(0.0, height),
                              ),
                              width: material
                                  ? (constraints.maxWidth * 0.4).clamp(
                                      12.0,
                                      24.0,
                                    )
                                  : 6,
                              height: (thumbY - height / 2).abs(),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  borderRadius: BorderRadius.circular(
                                    material ? 999 : 3,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              top:
                                  thumbY.clamp(0.0, height) -
                                  (material ? 5 : 15),
                              child: material
                                  ? Container(
                                      width: (constraints.maxWidth * 0.75)
                                          .clamp(24.0, 44.0),
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: scheme.primary,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        border: Border.all(
                                          color: scheme.surfaceContainerLow,
                                          width: 2,
                                        ),
                                      ),
                                    )
                                  : Container(
                                      width: 30,
                                      height: 30,
                                      decoration: BoxDecoration(
                                        color: scheme.onSurface,
                                        shape: BoxShape.circle,
                                        boxShadow: <BoxShadow>[
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: 0.28,
                                            ),
                                            blurRadius: 8,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              SizedBox(
                height: 26,
                child: Center(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TonePad extends StatelessWidget {
  const _TonePad({
    super.key,
    required this.x,
    required this.y,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final double x;
  final double y;
  final void Function(double x, double y) onChanged;
  final VoidCallback onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final material = isMaterialExpressive(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = math.min(340.0, math.max(260.0, width * 0.92));
        void update(Offset local) {
          onChanged(
            (local.dx / width * 2 - 1).clamp(-1.0, 1.0),
            (1 - local.dy / height * 2).clamp(-1.0, 1.0),
          );
        }

        return Semantics(
          label:
              '${AppStrings.of(context).warmthBrightness} ${_EqualizerScreenState._signedTone(x)}, '
              '${AppStrings.of(context).mids} ${_EqualizerScreenState._signedTone(y)}',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => update(details.localPosition),
            onTapUp: (_) => onChangeEnd(),
            onPanStart: (details) => update(details.localPosition),
            onPanUpdate: (details) => update(details.localPosition),
            onPanEnd: (_) => onChangeEnd(),
            onPanCancel: onChangeEnd,
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  if (material)
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.all(material ? 18 : 0),
                      child: CustomPaint(
                        painter: _ToneDotsPainter(
                          color: material
                              ? scheme.onSurfaceVariant.withValues(alpha: 0.4)
                              : scheme.onSurface.withValues(alpha: 0.28),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: (x + 1) / 2 * width - 27,
                    top: (1 - (y + 1) / 2) * height - 27,
                    child: material
                        ? Container(
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              color: scheme.primaryContainer,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: scheme.primary,
                                width: 3,
                              ),
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: scheme.shadow.withValues(alpha: 0.25),
                                  blurRadius: 14,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Center(
                              child: Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          )
                        : Container(
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              color: scheme.onSurface,
                              shape: BoxShape.circle,
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.32),
                                  blurRadius: 14,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ToneDotsPainter extends CustomPainter {
  const _ToneDotsPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const columns = 11;
    const rows = 9;
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        canvas.drawCircle(
          Offset(
            size.width * column / (columns - 1),
            size.height * row / (rows - 1),
          ),
          2.2,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ToneDotsPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _HorizontalSlider extends StatelessWidget {
  const _HorizontalSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.semanticLabel,
    required this.onChanged,
    required this.onChangeEnd,
    this.centerFill = false,
    this.centerValue,
  });

  final double value;
  final double min;
  final double max;
  final String semanticLabel;
  final ValueChanged<double> onChanged;
  final VoidCallback onChangeEnd;
  final bool centerFill;
  final double? centerValue;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final material = isMaterialExpressive(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final fraction = ((value - min) / (max - min)).clamp(0.0, 1.0);
        final center = centerValue ?? (min + max) / 2;
        final centerFraction = ((center - min) / (max - min)).clamp(0.0, 1.0);
        void update(Offset local) {
          var next = min + (local.dx / width).clamp(0.0, 1.0) * (max - min);
          if (centerFill && (next - center).abs() < (max - min) * 0.025) {
            if (value != center) HapticFeedback.selectionClick();
            next = center;
          }
          onChanged(next);
        }

        return Semantics(
          slider: true,
          label: semanticLabel,
          value: value.toStringAsFixed(2),
          increasedValue: math
              .min(max, value + (max - min) / 20)
              .toStringAsFixed(2),
          decreasedValue: math
              .max(min, value - (max - min) / 20)
              .toStringAsFixed(2),
          onIncrease: () => onChanged(math.min(max, value + (max - min) / 20)),
          onDecrease: () => onChanged(math.max(min, value - (max - min) / 20)),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => update(details.localPosition),
            onTapUp: (_) => onChangeEnd(),
            onHorizontalDragStart: (details) => update(details.localPosition),
            onHorizontalDragUpdate: (details) => update(details.localPosition),
            onHorizontalDragEnd: (_) => onChangeEnd(),
            onHorizontalDragCancel: onChangeEnd,
            child: SizedBox(
              height: material ? 48 : 36,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: <Widget>[
                  Container(
                    height: material ? 16 : 6,
                    decoration: BoxDecoration(
                      color: material
                          ? scheme.secondaryContainer
                          : scheme.onSurface.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(material ? 999 : 3),
                    ),
                  ),
                  Positioned(
                    left: centerFill
                        ? math.min(centerFraction, fraction) * width
                        : 0,
                    width: centerFill
                        ? (fraction - centerFraction).abs() * width
                        : fraction * width,
                    height: material ? 16 : 6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(material ? 999 : 3),
                      ),
                    ),
                  ),
                  if (centerFill)
                    Positioned(
                      left: centerFraction * width - 0.5,
                      width: material ? 2 : 1,
                      height: material ? 24 : 18,
                      child: ColoredBox(
                        color: scheme.onSurface.withValues(alpha: 0.30),
                      ),
                    ),
                  Positioned(
                    left: fraction * width - (material ? 3 : 15),
                    child: material
                        ? Container(
                            width: 6,
                            height: 36,
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: scheme.surfaceContainerLow,
                                width: 1.5,
                              ),
                            ),
                          )
                        : Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: scheme.onSurface,
                              shape: BoxShape.circle,
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.28),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
