import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/channels/host_channel.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/mornye_motion.dart';
import '../../widgets/pocoyi_pressable.dart';
import 'settings_layout.dart';

/// Controles reales compartidos por la configuración inicial y
/// Ajustes (5.4): idioma, carpeta SAF, formato/calidad por defecto y
/// permisos. Una sola implementación para que lo elegido al primer
/// arranque sea exactamente lo editable después.

class LanguageChoices extends ConsumerWidget {
  const LanguageChoices({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final selected = ref.watch(appLanguageProvider);
    final options = <(AppLanguage, String)>[
      (AppLanguage.system, s.deviceLanguage),
      (AppLanguage.spanish, s.spanish),
      (AppLanguage.english, s.english),
    ];
    return SettingsGroupCard(
      children: <Widget>[
        for (final (language, label) in options)
          SettingsRow(
            icon: CupertinoIcons.globe,
            title: label,
            trailing: selected == language
                ? Icon(
                    CupertinoIcons.checkmark_circle_fill,
                    color: Theme.of(context).colorScheme.primary,
                    size: 24,
                  )
                : const SizedBox(width: 24),
            onTap: () {
              HapticFeedback.selectionClick();
              unawaited(ref.read(appLanguageProvider.notifier).set(language));
            },
          ),
      ],
    );
  }
}

class DownloadFolderControl extends ConsumerWidget {
  const DownloadFolderControl({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final folderAsync = ref.watch(downloadFolderProvider);
    final folder = folderAsync.value;
    final subtitle = switch (folder) {
      null => s.defaultFolderName,
      DownloadFolderSetting(isCustom: false) => s.defaultFolderName,
      DownloadFolderSetting(available: false) => s.folderUnavailable,
      DownloadFolderSetting(name: final name) => name ?? s.downloadFolder,
    };
    return SettingsGroupCard(
      children: <Widget>[
        SettingsRow(
          icon: CupertinoIcons.folder,
          title: s.downloadFolder,
          subtitle: subtitle,
          subtitleMaxLines: null,
          trailing: folderAsync.isLoading
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CupertinoActivityIndicator(radius: 9),
                )
              : null,
        ),
        SettingsRow(
          icon: CupertinoIcons.folder_open,
          title: folder?.isCustom == true ? s.changeFolder : s.chooseFolder,
          onTap: () => unawaited(_choose(context, ref)),
        ),
        if (folder?.isCustom == true)
          SettingsRow(
            icon: CupertinoIcons.arrow_counterclockwise,
            title: s.useDefaultFolder,
            onTap: () => unawaited(_useDefault(context, ref)),
          ),
      ],
    );
  }

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final s = context.s;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await ref.read(downloadFolderProvider.notifier).choose();
      if (saved) {
        messenger.showSnackBar(SnackBar(content: Text(s.folderSaved)));
      }
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Bad state: ', '')),
        ),
      );
    }
  }

  Future<void> _useDefault(BuildContext context, WidgetRef ref) async {
    final s = context.s;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(downloadFolderProvider.notifier).useDefault();
      messenger.showSnackBar(SnackBar(content: Text(s.defaultFolderRestored)));
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Bad state: ', '')),
        ),
      );
    }
  }
}

/// Chip de elección estilo iOS 27: pastilla, sin check de Material,
/// elegida en color primario con texto blanco.
class _IosChoiceChip extends StatelessWidget {
  const _IosChoiceChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      child: PocoyiPressable(
        pressedScale: 0.96,
        borderRadius: BorderRadius.circular(999),
        onTap: () {
          HapticFeedback.selectionClick();
          onSelected();
        },
        child: AnimatedContainer(
          duration: MornyeMotion.fastCurve.duration,
          curve: MornyeMotion.fastCurve,
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? scheme.primary : scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? Colors.transparent
                  : scheme.onSurface.withValues(alpha: 0.10),
            ),
          ),
          child: Center(
            widthFactor: 1,
            child: AnimatedDefaultTextStyle(
              duration: MornyeMotion.fastCurve.duration,
              curve: MornyeMotion.fastCurve,
              style: TextStyle(
                fontSize: 15.5,
                letterSpacing: -0.3,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? scheme.onPrimary : scheme.onSurface,
              ),
              child: Text(label),
            ),
          ),
        ),
      ),
    );
  }
}

class DownloadDefaultsControls extends ConsumerWidget {
  const DownloadDefaultsControls({super.key});

  static String formatLabel(String format) => switch (format) {
    'M4A' => 'M4A-AAC',
    'OPUS' => 'Opus',
    _ => format,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final defaults = ref.watch(downloadDefaultsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SettingsSectionHeader(title: s.defaultFormat),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SettingsLayout.pageMargin,
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final format in DownloadDefaults.formats)
                _IosChoiceChip(
                  label: formatLabel(format),
                  selected: defaults.format == format,
                  onSelected: () => unawaited(
                    ref
                        .read(downloadDefaultsProvider.notifier)
                        .setFormat(format),
                  ),
                ),
            ],
          ),
        ),
        SettingsSectionHeader(title: s.defaultQuality),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SettingsLayout.pageMargin,
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _qualityChips(context, ref, defaults),
          ),
        ),
      ],
    );
  }

  List<Widget> _qualityChips(
    BuildContext context,
    WidgetRef ref,
    DownloadDefaults defaults,
  ) {
    final s = context.s;
    if (defaults.format == 'FLAC') {
      return <Widget>[
        for (final depth in DownloadDefaults.flacBitDepths)
          _IosChoiceChip(
            label: 'FLAC · $depth-bit',
            selected: defaults.flacBitDepth == depth,
            onSelected: () => unawaited(
              ref
                  .read(downloadDefaultsProvider.notifier)
                  .setFlacBitDepth(depth),
            ),
          ),
      ];
    }
    if (defaults.isVideo) {
      return <Widget>[
        for (final height in DownloadDefaults.videoHeights)
          _IosChoiceChip(
            label: height == null
                ? 'MP4 · ${s.bestQuality}'
                : 'MP4 · ${height}p',
            selected: defaults.videoHeight == height,
            onSelected: () => unawaited(
              ref
                  .read(downloadDefaultsProvider.notifier)
                  .setVideoHeight(height),
            ),
          ),
      ];
    }
    return <Widget>[
      for (final bitrate in DownloadDefaults.audioBitrates)
        _IosChoiceChip(
          label: '${formatLabel(defaults.format)} · $bitrate kbps',
          selected: defaults.audioBitrate == bitrate,
          onSelected: () => unawaited(
            ref
                .read(downloadDefaultsProvider.notifier)
                .setAudioBitrate(bitrate),
          ),
        ),
    ];
  }
}

/// Un permiso en su propio bloque: explicación, estado visible y
/// botón del sistema. Nunca bloquea continuar.
class PermissionControl extends StatelessWidget {
  const PermissionControl({
    super.key,
    required this.icon,
    required this.title,
    required this.hint,
    required this.deniedHint,
    required this.granted,
    required this.buttonLabel,
    required this.onRequest,
    this.showTitle = true,
  });

  final IconData icon;
  final String title;
  final String hint;
  final String deniedHint;
  final bool granted;
  final String buttonLabel;
  final Future<void> Function() onRequest;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final theme = Theme.of(context);
    return SettingsGroupCard(
      children: <Widget>[
        SettingsRow(
          icon: icon,
          title: showTitle ? title : hint,
          subtitle: showTitle ? hint : null,
          subtitleMaxLines: null,
          trailing: Icon(
            granted
                ? CupertinoIcons.checkmark_circle_fill
                : CupertinoIcons.exclamationmark_circle,
            color: granted ? Colors.green : theme.colorScheme.onSurfaceVariant,
            size: 24,
          ),
        ),
        SettingsRow(
          title: granted ? s.permissionGranted : s.permissionNotGranted,
          subtitle: granted ? null : deniedHint,
          subtitleMaxLines: null,
        ),
        if (!granted)
          SettingsRow(
            icon: CupertinoIcons.lock_open,
            title: buttonLabel,
            onTap: () => unawaited(onRequest()),
          ),
      ],
    );
  }
}

/// Estado de permisos para Ajustes y configuración inicial.
class PermissionsControls extends ConsumerStatefulWidget {
  const PermissionsControls({
    super.key,
    this.mediaOnly = false,
    this.notificationsOnly = false,
    this.showTitles = true,
  });

  final bool mediaOnly;
  final bool notificationsOnly;
  final bool showTitles;

  @override
  ConsumerState<PermissionsControls> createState() =>
      _PermissionsControlsState();
}

class _PermissionsControlsState extends ConsumerState<PermissionsControls> {
  InitialPermissions _permissions = const InitialPermissions();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final next = await ref.read(hostChannelProvider).getInitialPermissions();
    if (!mounted) return;
    setState(() {
      _permissions = next;
      _loading = false;
    });
  }

  Future<void> _request(bool media) async {
    final host = ref.read(hostChannelProvider);
    if (media) {
      await host.requestMediaPermission();
    } else {
      await host.requestNotificationPermission();
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CupertinoActivityIndicator(radius: 13)),
      );
    }
    return Column(
      children: <Widget>[
        if (!widget.notificationsOnly)
          PermissionControl(
            icon: CupertinoIcons.music_note_list,
            title: s.mediaPermissionTitle,
            hint: s.mediaPermissionHint,
            deniedHint: s.mediaPermissionDeniedHint,
            granted: _permissions.mediaGranted,
            buttonLabel: s.grantMediaPermission,
            onRequest: () => _request(true),
            showTitle: widget.showTitles,
          ),
        if (!widget.mediaOnly && !widget.notificationsOnly)
          const SizedBox(height: SettingsLayout.groupGap),
        if (!widget.mediaOnly)
          PermissionControl(
            icon: CupertinoIcons.bell,
            title: s.notificationsPermissionTitle,
            hint: s.notificationsPermissionHint,
            deniedHint: s.notificationsPermissionDeniedHint,
            granted: _permissions.notificationsGranted,
            buttonLabel: s.grantNotificationsPermission,
            onRequest: () => _request(false),
            showTitle: widget.showTitles,
          ),
      ],
    );
  }
}
