import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../widgets/bottom_clearance.dart';
import 'settings_layout.dart';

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
          SliverToBoxAdapter(child: SettingsSectionHeader(title: s.glassMode)),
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
                        ? Icon(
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
          const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
        ],
      ),
    );
  }
}
