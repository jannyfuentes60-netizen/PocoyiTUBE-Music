import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../widgets/mornye_chrome.dart';
import '../../core/l10n/app_strings.dart';
import 'update_controller.dart';
import '../../widgets/pocoyi_icon.dart';

/// UI de actualización dentro de la app: hoja opcional + pantalla forzada.
///
/// Vidrio Mornye (`MornyeGlassPanel.overlay`) y botones pastilla estilo
/// iOS 27 (52 de alto, radio completo, semibold 17). Nada de diálogos
/// Material genéricos: la hoja usa `showMornyeSheet` como el resto de la
/// app y la pantalla forzada es a pantalla completa, sin forma de
/// cerrarla (PopScope canPop: false).

/// Botón primario estilo iOS 27: pastilla rellena con el acento del tema.
class _UpdatePrimaryButton extends StatelessWidget {
  const _UpdatePrimaryButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: theme.colorScheme.primary,
          foregroundColor: theme.colorScheme.onPrimary,
          disabledBackgroundColor: theme.colorScheme.primary.withValues(
            alpha: 0.4,
          ),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        child: Text(label),
      ),
    );
  }
}

/// Botón secundario estilo iOS: texto con el acento, sin relleno.
class _UpdateGhostButton extends StatelessWidget {
  const _UpdateGhostButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.primary,
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        child: Text(label),
      ),
    );
  }
}

/// Contenido de la hoja de actualización opcional (la hoja de vidrio la
/// pone `showMornyeSheet`). Muestra progreso mientras descarga y
/// reintento si la descarga falla.
class UpdateAvailableSheet extends ConsumerWidget {
  const UpdateAvailableSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateControllerProvider);
    final notifier = ref.read(updateControllerProvider.notifier);
    final theme = Theme.of(context);
    final info = state.info;
    final downloading = state.status == UpdateStatus.downloading;
    final failed = state.status == UpdateStatus.downloadFailed;
    final permissionNeeded = state.status == UpdateStatus.permissionNeeded;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            PocoyiIcon(
              CupertinoIcons.arrow_down_circle_fill,
              size: 28,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                context.s.updateAvailable,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (info != null)
          Text(
            context.s.versionReady(info.versionName),
            style: theme.textTheme.bodyLarge,
          ),
        if (info != null && info.notes.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            info.notes,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (downloading) ...<Widget>[
          LinearProgressIndicator(
            value: state.progress > 0 ? state.progress : null,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 8),
          Text(
            context.s.downloadingUpdatePercent((state.progress * 100).round()),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ] else if (failed) ...<Widget>[
          Text(
            state.error ?? context.s.updateDownloadFailed,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          const SizedBox(height: 12),
          _UpdatePrimaryButton(
            label: context.s.retry,
            onPressed: notifier.startDownload,
          ),
          const SizedBox(height: 4),
          _UpdateGhostButton(
            label: context.s.later,
            onPressed: () {
              unawaited(notifier.dismissOptional());
              Navigator.of(context).pop();
            },
          ),
        ] else if (permissionNeeded) ...<Widget>[
          Text(
            context.s.unknownAppsPermission,
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          _UpdatePrimaryButton(
            label: context.s.openSettings,
            onPressed: notifier.openInstallSettings,
          ),
          const SizedBox(height: 4),
          _UpdateGhostButton(
            label: context.s.updateNow,
            onPressed: notifier.startDownload,
          ),
        ] else ...<Widget>[
          _UpdatePrimaryButton(
            label: context.s.updateNow,
            onPressed: notifier.startDownload,
          ),
          const SizedBox(height: 4),
          _UpdateGhostButton(
            label: context.s.later,
            onPressed: () {
              unawaited(notifier.dismissOptional());
              Navigator.of(context).pop();
            },
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Novedades tras actualizar: se muestra una vez, con "Entendido".
class WhatsNewSheet extends ConsumerWidget {
  const WhatsNewSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateControllerProvider);
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            PocoyiIcon(
              CupertinoIcons.sparkles,
              size: 28,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                context.s.whatsNew,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        if (state.whatsNewVersionName != null) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            context.s.versionLabel(state.whatsNewVersionName!),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 12),
        Flexible(
          child: SingleChildScrollView(
            child: Text(
              state.whatsNewNotes ?? '',
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ),
        const SizedBox(height: 16),
        _UpdatePrimaryButton(
          label: context.s.understood,
          onPressed: () {
            unawaited(
              ref.read(updateControllerProvider.notifier).acknowledgeWhatsNew(),
            );
            Navigator.of(context).pop();
          },
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Pantalla de bloqueo de actualización obligatoria: a pantalla completa,
/// sin forma de cerrarla ni usar la app, solo Actualizar (con progreso y
/// reintento). Se muestra encima de todo desde `PocoyiTubeApp` cuando el
/// estado de actualización es forzado.
class ForcedUpdateScreen extends ConsumerWidget {
  const ForcedUpdateScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateControllerProvider);
    final notifier = ref.read(updateControllerProvider.notifier);
    final theme = Theme.of(context);
    final info = state.info;
    final downloading = state.status == UpdateStatus.downloading;
    final failed = state.status == UpdateStatus.downloadFailed;
    final permissionNeeded = state.status == UpdateStatus.permissionNeeded;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Container(
          color: theme.scaffoldBackgroundColor,
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: MornyeGlassPanel.overlay(
                  radius: 32,
                  // +116: panel grande sobre fondo sólido, con barra
                  // de progreso repintando dentro: sin lente premium
                  // por píxel ni pasada de backdrop (blur agrupado
                  // Mornye, tinte/velo/borde/sombra iguales).
                  refracts: false,
                  samplesBackdrop: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        PocoyiIcon(
                          CupertinoIcons.arrow_down_circle_fill,
                          size: 56,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          context.s.forcedUpdate,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.s.forcedUpdateHint,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (info != null) ...<Widget>[
                          const SizedBox(height: 16),
                          Text(
                            context.s.versionLabel(info.versionName),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (info.notes.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 8),
                            Text(
                              info.notes,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                        const SizedBox(height: 24),
                        if (downloading) ...<Widget>[
                          LinearProgressIndicator(
                            value: state.progress > 0 ? state.progress : null,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            context.s.downloadingUpdatePercent(
                              (state.progress * 100).round(),
                            ),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ] else if (failed) ...<Widget>[
                          Text(
                            state.error ?? context.s.updateDownloadFailed,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                          const SizedBox(height: 16),
                          _UpdatePrimaryButton(
                            label: context.s.retry,
                            onPressed: notifier.startDownload,
                          ),
                        ] else if (permissionNeeded) ...<Widget>[
                          Text(
                            context.s.unknownAppsPermission,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 16),
                          _UpdatePrimaryButton(
                            label: context.s.openSettings,
                            onPressed: notifier.openInstallSettings,
                          ),
                          const SizedBox(height: 8),
                          _UpdatePrimaryButton(
                            label: context.s.updateNow,
                            onPressed: notifier.startDownload,
                          ),
                        ] else ...<Widget>[
                          _UpdatePrimaryButton(
                            label: context.s.updateNow,
                            onPressed: notifier.startDownload,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
