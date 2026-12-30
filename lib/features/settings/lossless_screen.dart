import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/addons/lossless_addon.dart';
import '../../core/addons/lossless_addons_provider.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/material_shapes.dart';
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
    final material = isMaterialExpressive(context);
    final en = Localizations.localeOf(context).languageCode == 'en';
    final active = addons.where((addon) => addon.enabled).length;
    final working = addons
        .where((addon) => addon.enabled && addon.lastHealth == 'ok')
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (material) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: _LosslessHeader(
              stats: <({IconData icon, String value, String label})>[
                (
                  icon: Icons.graphic_eq,
                  value: '${addons.length}',
                  label: s.losslessSources,
                ),
                (
                  icon: Icons.power_settings_new,
                  value: '$active',
                  label: en ? 'Active' : 'Activas',
                ),
                (
                  icon: Icons.verified_outlined,
                  value: '$working',
                  label: en ? 'Working' : 'Funcionando',
                ),
              ],
            ),
          ),
        ],
        SettingsSectionHeader(title: s.losslessSources),
        MaterialEntrance(
          index: 1,
          id: 'lossless-sources',
          child: SettingsGroupCard(
            children: <Widget>[
              for (final addon in addons) _AddonRow(addon: addon),
              if (material)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    child: MaterialPillButton(
                      icon: Icons.add,
                      label: s.addAddon,
                      onPressed: () => unawaited(_add(context, ref)),
                    ),
                  ),
                )
              else
                SettingsRow(
                  icon: CupertinoIcons.plus_circle,
                  title: s.addAddon,
                  onTap: () => unawaited(_add(context, ref)),
                ),
            ],
          ),
        ),
        MaterialEntrance(
          index: 2,
          id: 'lossless-note',
          child: SettingsNote(text: s.losslessSourcesHint),
        ),
      ],
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final s = context.s;
    final controller = TextEditingController();
    final material = isMaterialExpressive(context);
    final url = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: material
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(28))
            : null,
        title: Text(s.addAddon),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(
            hintText: s.addonUrlHint,
            border: material ? null : const OutlineInputBorder(),
          ),
        ),
        actions: material
            ? <Widget>[
                FilledButton.tonal(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    shape: const StadiumBorder(),
                  ),
                  child: Text(s.close),
                ),
                FilledButton(
                  onPressed: () =>
                      Navigator.of(dialogContext).pop(controller.text.trim()),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    shape: const StadiumBorder(),
                  ),
                  child: Text(s.done),
                ),
              ]
            : <Widget>[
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
    final material = isMaterialExpressive(context);
    if (material) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.graphic_eq,
                    size: 22,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        addon.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        Uri.parse(addon.baseUrl).host,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: addon.enabled,
                  onChanged: (value) => unawaited(
                    ref
                        .read(losslessAddonsProvider.notifier)
                        .setEnabled(addon, value),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: _StatusPill(
                ok: addon.enabled && addon.lastHealth == 'ok',
                error: addon.enabled && addon.lastHealth == 'error',
                label: <String>[
                  status,
                  if (!addon.allowDownloads) s.addonStreamingOnly,
                ].join(' · '),
              ),
            ),
            if (addon.qualityOptions.length > 1) ...<Widget>[
              const SizedBox(height: 14),
              Text(
                s.addonQuality,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final option in addon.qualityOptions)
                    ChoiceChip(
                      label: Text(option.label),
                      selected: addon.quality == option.value,
                      showCheckmark: true,
                      shape: const StadiumBorder(),
                      onSelected: (_) => unawaited(
                        ref
                            .read(losslessAddonsProvider.notifier)
                            .setQuality(addon, option.value),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: MaterialPillButton(
                    tonal: true,
                    icon: Icons.network_check_outlined,
                    label: s.addonCheck,
                    onPressed: () => unawaited(_check(context, ref)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => unawaited(
                      ref.read(losslessAddonsProvider.notifier).remove(addon),
                    ),
                    icon: const Icon(Icons.delete_outline, size: 20),
                    label: Text(
                      s.addonRemove,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      shape: const StadiumBorder(),
                      backgroundColor: theme.colorScheme.errorContainer,
                      foregroundColor: theme.colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }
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

/// Cabecera Material de Lossless (+139, Mornye 5.6.1): caja
/// tranquila radio 28, una forma tonal suave por esquina y las
/// estadísticas como fact tiles. Solo se usa en Material.
class _LosslessHeader extends StatelessWidget {
  const _LosslessHeader({required this.stats});

  final List<({IconData icon, String value, String label})> stats;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MaterialEntrance(
      index: 0,
      id: 'lossless-header',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: DecoratedBox(
          decoration: BoxDecoration(color: scheme.surfaceContainerLow),
          child: Stack(
            children: <Widget>[
              Positioned(
                top: -52,
                right: -36,
                child: MaterialShape(
                  kind: MaterialShapeKind.blob,
                  color: scheme.primaryContainer.withValues(alpha: 0.45),
                  size: 148,
                  rotation: 0.4,
                ),
              ),
              Positioned(
                bottom: -60,
                left: -42,
                child: MaterialShape(
                  kind: MaterialShapeKind.scallop,
                  color: scheme.tertiaryContainer.withValues(alpha: 0.35),
                  size: 156,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: <Widget>[
                    for (var i = 0; i < stats.length; i++)
                      _FactStat(
                        icon: stats[i].icon,
                        value: stats[i].value,
                        label: stats[i].label,
                        first: i == 0,
                        last: i == stats.length - 1,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pastilla de estado de una fuente: tonal tranquila, error solo
/// en su contenedor, sin saturar la fila.
class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.ok,
    required this.error,
    required this.label,
  });

  final bool ok;
  final bool error;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final background = error
        ? scheme.errorContainer
        : ok
        ? scheme.secondaryContainer
        : scheme.surfaceContainerHigh;
    final foreground = error
        ? scheme.onErrorContainer
        : ok
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: error
                  ? scheme.error
                  : ok
                  ? scheme.primary
                  : scheme.onSurfaceVariant,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fact tile tranquilo (Mornye 5.6.1): surfaceContainerHigh,
/// valor 16.5 w600, etiqueta 13, esquinas conectadas 26/6.
class _FactStat extends StatelessWidget {
  const _FactStat({
    required this.icon,
    required this.value,
    required this.label,
    this.first = false,
    this.last = false,
  });

  final IconData icon;
  final String value;
  final String label;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const outer = Radius.circular(26);
    const inner = Radius.circular(6);
    return Expanded(
      child: Container(
        margin: EdgeInsets.only(left: first ? 0 : 3),
        constraints: const BoxConstraints(minHeight: 70),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.only(
            topLeft: first ? outer : inner,
            bottomLeft: first ? outer : inner,
            topRight: last ? outer : inner,
            bottomRight: last ? outer : inner,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(icon, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16.5,
                height: 22 / 16.5,
                letterSpacing: -0.1,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 18 / 13,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
