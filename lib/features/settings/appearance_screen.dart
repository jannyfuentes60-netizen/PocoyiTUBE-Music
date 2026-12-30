import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../widgets/bottom_clearance.dart';
import 'settings_layout.dart';
import '../../widgets/material_color_picker.dart';
import '../../widgets/material_refresh.dart';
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
          if (designStyle == DesignStyle.materialExpressive)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: MaterialEntrance(
                  index: 0,
                  child: MaterialDesignPreview(),
                ),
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
                      ? MaterialGlyphSwap(child: PocoyiIcon(
                          CupertinoIcons.checkmark,
                          color: Theme.of(context).colorScheme.primary,
                          size: 20,
                        ))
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
                      ? 'Chosen color on Android and iPhone'
                      : 'Color elegible en Android y iPhone',
                  trailing: designStyle == DesignStyle.materialExpressive
                      ? MaterialGlyphSwap(child: PocoyiIcon(
                          CupertinoIcons.checkmark,
                          color: Theme.of(context).colorScheme.primary,
                          size: 20,
                        ))
                      : const SizedBox(width: 20),
                  onTap: () => ref
                      .read(designStyleProvider.notifier)
                      .set(DesignStyle.materialExpressive),
                ),
                AnimatedSize(
                  duration: MaterialMotion.reduced(context)
                      ? Duration.zero
                      : MaterialMotion.fold,
                  curve: MaterialMotion.foldCurve,
                  alignment: Alignment.topCenter,
                  child: designStyle == DesignStyle.materialExpressive
                      ? const Padding(
                          padding: EdgeInsets.fromLTRB(20, 12, 20, 16),
                          child: MaterialColorPicker(),
                        )
                      : const SizedBox.shrink(),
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
