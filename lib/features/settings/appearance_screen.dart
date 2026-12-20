import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../widgets/bottom_clearance.dart';
import 'settings_layout.dart';
import '../../widgets/pocoyi_icon.dart';

/// Apariencia (5.4): solo ajustes reales.
///
/// Quedan fuera el alternador de temas (cancelado por el usuario),
/// Material You, acentos, claridad, contornos y fuente: se guardaban
/// pero no se aplicaban a toda la app. Lo que sí funciona y se
/// guarda es el modo de vidrio FULL/FROST/OFF, con el arranque por
/// gama de Mornye como valor inicial.
class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final glassMode = ref.watch(glassModeProvider);
    final designStyle = ref.watch(designStyleProvider);
    final materialSeed = ref.watch(materialSeedProvider);
    final options = <(GlassMode, String, String, Color)>[
      (GlassMode.full, 'FULL', s.glassFullSubtitle, Colors.purple),
      (GlassMode.frost, 'FROST', s.glassFrostSubtitle, Colors.cyan),
      (GlassMode.off, 'OFF', s.glassOffSubtitle, Colors.grey),
    ];
    return Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          BitChordSettingsHeaderSliver(title: s.appearance),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          SliverToBoxAdapter(
            child: SettingsSectionHeader(
              title: s.languageCode == 'en' ? 'Design' : 'Diseño',
            ),
          ),
          SliverToBoxAdapter(
            child: SettingsGroupCard(
              children: <Widget>[
                SettingsRow(
                  icon: CupertinoIcons.sparkles,
                  iconColor: Colors.purple,
                  title: s.languageCode == 'en'
                      ? 'Liquid glass'
                      : 'Vidrio líquido',
                  subtitle: s.languageCode == 'en'
                      ? 'Current design'
                      : 'Diseño actual',
                  trailing: designStyle == DesignStyle.glass
                      ? PocoyiIcon(
                          CupertinoIcons.checkmark,
                          color: Theme.of(context).colorScheme.primary,
                          size: 20,
                        )
                      : const SizedBox(width: 20),
                  onTap: () => ref
                      .read(designStyleProvider.notifier)
                      .set(DesignStyle.glass),
                ),
                SettingsRow(
                  icon: CupertinoIcons.paintbrush,
                  iconColor: Theme.of(context).colorScheme.primary,
                  title: 'Material 3 Expressive',
                  subtitle: s.languageCode == 'en'
                      ? 'Dynamic color on Android; chosen color on iPhone'
                      : 'Color dinámico en Android; color elegido en iPhone',
                  trailing: designStyle == DesignStyle.materialExpressive
                      ? PocoyiIcon(
                          CupertinoIcons.checkmark,
                          color: Theme.of(context).colorScheme.primary,
                          size: 20,
                        )
                      : const SizedBox(width: 20),
                  onTap: () => ref
                      .read(designStyleProvider.notifier)
                      .set(DesignStyle.materialExpressive),
                ),
                if (designStyle == DesignStyle.materialExpressive)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    child: Wrap(
                      spacing: 12,
                      children: <Widget>[
                        for (final seed in <int>[
                          0xFF6750A4,
                          0xFF006A6A,
                          0xFFB3261E,
                          0xFF386A20,
                          0xFF8E4EC6,
                          0xFF005AC1,
                        ])
                          GestureDetector(
                            onTap: () => ref
                                .read(materialSeedProvider.notifier)
                                .set(seed),
                            child: CircleAvatar(
                              radius: 22,
                              backgroundColor: Color(seed),
                              child: materialSeed == seed
                                  ? const PocoyiIcon(
                                      CupertinoIcons.checkmark,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (designStyle == DesignStyle.glass) ...<Widget>[
            SliverToBoxAdapter(
              child: SettingsSectionHeader(title: s.glassMode),
            ),
            SliverToBoxAdapter(
              child: SettingsGroupCard(
                children: <Widget>[
                  for (final (mode, title, subtitle, color) in options)
                    SettingsRow(
                      icon: CupertinoIcons.sparkles,
                      iconColor: color,
                      title: title,
                      subtitle: subtitle,
                      trailing: glassMode == mode
                          ? PocoyiIcon(
                              CupertinoIcons.checkmark,
                              color: Theme.of(context).colorScheme.primary,
                              size: 20,
                            )
                          : const SizedBox(width: 20),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        ref.read(glassModeProvider.notifier).set(mode);
                      },
                    ),
                ],
              ),
            ),
            SliverToBoxAdapter(child: SettingsNote(text: s.glassNote)),
          ],
          const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
        ],
      ),
    );
  }
}
