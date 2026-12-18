import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/addons/lossless_addon.dart';
import '../../core/addons/lossless_addons_provider.dart';
import '../../core/l10n/app_strings.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/mornye_chrome.dart';
import 'settings_layout.dart';

/// PocoyiTUBE Lossless: su propia pantalla en Ajustes (estado de la
/// integrada + addons). Antes el botón mandaba a Conexiones, donde
/// salía lo de YouTube y los addons mezclados.
class LosslessScreen extends StatelessWidget {
  const LosslessScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          const BitChordSettingsHeaderSliver(title: 'PocoyiTUBE Lossless'),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 0),
            sliver: SliverList.list(
              children: const <Widget>[_LosslessSourcesSection()],
            ),
          ),
          const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
        ],
      ),
    );
  }
}

/// Fuentes lossless: la integrada de PocoyiTUBE precargada, más
/// addons del usuario por URL. Si una fuente resuelve la
/// rola en FLAC real verificado suena eso; si no, YouTube normal.
class _LosslessSourcesSection extends ConsumerWidget {
  const _LosslessSourcesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final addons = ref.watch(losslessAddonsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SettingsSectionHeader(title: s.losslessSources),
        SettingsGroupCard(
          children: <Widget>[
            for (final addon in addons) _AddonRow(addon: addon),
            SettingsRow(
              icon: CupertinoIcons.plus_circle,
              title: s.addAddon,
              onTap: () => unawaited(_add(context, ref)),
            ),
          ],
        ),
        SettingsNote(text: s.losslessSourcesHint),
      ],
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final s = context.s;
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.addAddon),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(
            hintText: s.addonUrlHint,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(s.close),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: Text(s.done),
          ),
        ],
      ),
    );
    controller.dispose();
    if (url == null || url.isEmpty || !context.mounted) return;
    try {
      final addon = await ref.read(losslessAddonsProvider.notifier).add(url);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${addon.name}: ${s.addonOk}')));
    } on AddonException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

class _AddonRow extends ConsumerWidget {
  const _AddonRow({required this.addon});

  final LosslessAddon addon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final theme = Theme.of(context);
    final status = !addon.enabled
        ? s.addonOff
        : addon.bitchordAuth
        ? s.addonBitchordOnly
        : addon.lastHealth == 'ok'
        ? s.addonOk
        : addon.lastHealth == 'error'
        ? '${s.addonDown}${addon.lastError == null ? '' : ': ${addon.lastError}'}'
        : s.addonUntested;
    final subtitle = <String>[
      Uri.parse(addon.baseUrl).host,
      status,
      if (!addon.allowDownloads) s.addonStreamingOnly,
    ].join(' · ');
    return Column(
      children: <Widget>[
        SettingsRow(
          icon: CupertinoIcons.waveform,
          title: addon.name,
          subtitle: subtitle,
          subtitleMaxLines: 2,
          trailing: Ios27Switch(
            value: addon.enabled,
            onChanged: (value) => unawaited(
              ref
                  .read(losslessAddonsProvider.notifier)
                  .setEnabled(addon, value),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: Row(
            children: <Widget>[
              if (addon.qualityOptions.length > 1) ...<Widget>[
                Text(
                  s.addonQuality,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: addon.quality,
                    items: addon.qualityOptions
                        .map(
                          (option) => DropdownMenuItem<String>(
                            value: option.value,
                            child: Text(
                              option.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value == null) return;
                      unawaited(
                        ref
                            .read(losslessAddonsProvider.notifier)
                            .setQuality(addon, value),
                      );
                    },
                  ),
                ),
              ] else
                const Spacer(),
              TextButton(
                onPressed: () => unawaited(_check(context, ref)),
                child: Text(s.addonCheck),
              ),
              TextButton(
                onPressed: () => unawaited(
                  ref.read(losslessAddonsProvider.notifier).remove(addon),
                ),
                child: Text(s.addonRemove),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _check(BuildContext context, WidgetRef ref) async {
    final error = await ref
        .read(losslessAddonsProvider.notifier)
        .checkHealth(addon);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error ?? '${addon.name}: ${context.s.addonOk}')),
    );
  }
}
