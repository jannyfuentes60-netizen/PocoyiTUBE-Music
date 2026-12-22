import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/player/sleep_timer.dart';
import '../../core/providers/providers.dart';
import '../../widgets/mornye_sheet.dart';
import '../../widgets/pocoyi_icon.dart';

/// Hoja del temporizador de apagado (1.0.13+126): se abre desde el
/// menú ⋯ del reproductor y desde el chip de cuenta regresiva.
/// Misma hoja Mornye/Material que el resto del reproductor
/// (showMornyeSheet cambia sola según el diseño elegido).
Future<void> showSleepTimerSheet(BuildContext context, WidgetRef ref) {
  return showMornyeSheet<void>(
    context,
    glassEnabled: ref.read(glassActuallyEnabledProvider),
    child: const SleepTimerSheet(),
  );
}

class SleepTimerSheet extends ConsumerWidget {
  const SleepTimerSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(sleepTimerProvider);
    final strings = context.s;
    final messenger = ScaffoldMessenger.of(context);

    void choose(VoidCallback apply, String message) {
      Navigator.of(context).pop();
      apply();
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }

    return ConstrainedBox(
      // Hoja con scroll propio: en pantallas bajas las 8 opciones
      // no recortan abajo.
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.72,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: <Widget>[
                  const PocoyiIcon(CupertinoIcons.moon_zzz, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      strings.sleepTimer,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (timer.isActive && timer.remainingLabel != null)
                    Text(
                      timer.remainingLabel!,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            MornyeMenuRow(
              icon: CupertinoIcons.moon,
              label: strings.timerOff,
              selected: !timer.isActive,
              onTap: () {
                if (!timer.isActive) {
                  Navigator.of(context).pop();
                  return;
                }
                choose(
                  () => ref.read(sleepTimerProvider.notifier).cancel(),
                  strings.timerCancelled,
                );
              },
            ),
            for (final minutes in sleepTimerMinuteOptions)
              MornyeMenuRow(
                icon: CupertinoIcons.moon_zzz,
                label: strings.minutes(minutes),
                subtitle:
                    timer.mode == SleepTimerMode.duration &&
                        timer.minutes == minutes
                    ? timer.remainingLabel
                    : null,
                selected:
                    timer.mode == SleepTimerMode.duration &&
                    timer.minutes == minutes,
                onTap: () => choose(
                  () =>
                      ref.read(sleepTimerProvider.notifier).setMinutes(minutes),
                  strings.timerSet(minutes),
                ),
              ),
            MornyeMenuRow(
              icon: CupertinoIcons.timer,
              label: strings.timerEndOfTrack,
              subtitle: timer.mode == SleepTimerMode.endOfTrack
                  ? timer.remainingLabel
                  : null,
              selected: timer.mode == SleepTimerMode.endOfTrack,
              onTap: () => choose(
                () => ref.read(sleepTimerProvider.notifier).setEndOfTrack(),
                strings.timerSetEndOfTrack,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Chip de cuenta regresiva: solo existe mientras el temporizador
/// está activo, sin letreros cuando está apagado. Tocarlo abre la
/// hoja para cambiarlo o cancelarlo.
///
/// [onPlayer] pinta sobre la portada del reproductor (texto blanco
/// en vidrio); en el mini reproductor sigue el tema. En Material 3
/// Expressive usa el contenedor secundario tonal en ambos sitios.
class SleepTimerChip extends ConsumerWidget {
  const SleepTimerChip({
    super.key,
    this.onPlayer = false,
    this.withLeadingGap = false,
  });

  final bool onPlayer;

  /// Hueco a la izquierda solo cuando el chip existe (fila de
  /// pastillas del reproductor, junto a formato/radio/tempo).
  final bool withLeadingGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(sleepTimerProvider);
    if (!timer.isActive) return const SizedBox.shrink();
    final material =
        ref.watch(designStyleProvider) == DesignStyle.materialExpressive;
    final theme = Theme.of(context);
    final Color background;
    final Color foreground;
    if (material) {
      background = theme.colorScheme.secondaryContainer;
      foreground = theme.colorScheme.onSecondaryContainer;
    } else if (onPlayer) {
      background = Colors.white.withValues(alpha: 0.16);
      foreground = Colors.white;
    } else {
      background = theme.colorScheme.onSurface.withValues(alpha: 0.08);
      foreground = theme.colorScheme.onSurface;
    }
    final label = timer.remainingLabel ?? context.s.timerEndOfTrack;
    final chip = Semantics(
      button: true,
      label: '${context.s.sleepTimer}: $label',
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showSleepTimerSheet(context, ref),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                PocoyiIcon(
                  CupertinoIcons.moon_zzz,
                  size: 15,
                  color: foreground,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!withLeadingGap) return chip;
    return Padding(padding: const EdgeInsets.only(left: 6), child: chip);
  }
}
