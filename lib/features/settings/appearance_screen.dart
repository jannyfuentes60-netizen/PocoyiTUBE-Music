import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/perf/adaptive_perf.dart';
import '../../core/perf/frame_boost.dart';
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
/// gama del equipo como valor inicial.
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
                  trailing: _OptionTrailing(
                    preview: designStyle == DesignStyle.materialExpressive
                        ? const _DesignPreview(material: false)
                        : null,
                    selected: designStyle == DesignStyle.glass,
                  ),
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
                  trailing: _OptionTrailing(
                    preview: designStyle == DesignStyle.materialExpressive
                        ? const _DesignPreview(material: true)
                        : null,
                    selected: designStyle == DesignStyle.materialExpressive,
                  ),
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
                      trailing: _OptionTrailing(
                        preview: null,
                        selected: glassMode == mode,
                      ),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        ref.read(glassModeProvider.notifier).set(mode);
                      },
                    ),
                ],
              ),
            ),
            SliverToBoxAdapter(child: SettingsNote(text: s.glassNote)),
            // +143: diagnóstico real del gobernador de frames.
            SliverToBoxAdapter(
              child: SettingsNote(
                text:
                    '${ref.watch(adaptivePerfProvider).diagnostic} · '
                    'hint ${frameBoostSupported.value ? 'activo' : 'sin sesión'}',
              ),
            ),
          ],
          const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
        ],
      ),
    );
  }
}

/// Vista previa + marca de elegido a la derecha de cada opción
/// principal de Apariencia.
class _OptionTrailing extends StatelessWidget {
  const _OptionTrailing({required this.preview, required this.selected});

  /// Vista previa solo en Material; en vidrio la fila va como
  /// siempre, solo con la marca de elegido.
  final Widget? preview;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (preview != null) ...<Widget>[preview!, const SizedBox(width: 10)],
        SizedBox(
          width: 20,
          child: selected
              ? MaterialGlyphSwap(
                  child: PocoyiIcon(
                    CupertinoIcons.checkmark,
                    color: Theme.of(context).colorScheme.primary,
                    size: 20,
                  ),
                )
              : null,
        ),
      ],
    );
  }
}

/// Miniatura del diseño: vidrio translúcido con brillo, o caja
/// agrupada Material con filas tonales y pastilla de navegación.
class _DesignPreview extends StatelessWidget {
  const _DesignPreview({required this.material});

  final bool material;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (!material) {
      return Container(
        width: 54,
        height: 40,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              Colors.purple.withValues(alpha: 0.55),
              Colors.cyan.withValues(alpha: 0.35),
            ],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.onSurface.withValues(alpha: 0.18)),
        ),
        child: Center(
          child: Container(
            width: 34,
            height: 14,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      );
    }
    return Container(
      width: 54,
      height: 40,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              const SizedBox(width: 5),
              Container(
                width: 20,
                height: 6,
                decoration: BoxDecoration(
                  color: scheme.onSurface.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ],
          ),
          const Spacer(),
          Container(
            height: 10,
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ],
      ),
    );
  }
}
