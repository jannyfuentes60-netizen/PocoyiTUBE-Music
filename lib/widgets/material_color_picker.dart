import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/app_strings.dart';
import '../core/providers/providers.dart';

/// Selector de color Material: semillas que cambian el tema en vivo
/// en Android y iPhone, más color dinámico del sistema opcional.
class MaterialColorPicker extends ConsumerWidget {
  const MaterialColorPicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final en = s.languageCode == 'en';
    final seed = ref.watch(materialSeedProvider);
    final mode = ref.watch(materialColorModeProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: <Widget>[
            for (final option in materialSeedOptions)
              Semantics(
                button: true,
                selected: mode == MaterialColorMode.seed && seed == option,
                label: en ? 'Material color' : 'Color Material',
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
                    ref
                        .read(materialColorModeProvider.notifier)
                        .set(MaterialColorMode.seed);
                    ref.read(materialSeedProvider.notifier).set(option);
                  },
                  child: CircleAvatar(
                    radius: 24,
                    backgroundColor: Color(option),
                    child: mode == MaterialColorMode.seed && seed == option
                        ? const Icon(Icons.check, color: Colors.white)
                        : null,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            en ? 'Dynamic system color' : 'Color dinámico del sistema',
          ),
          subtitle: Text(
            en
                ? 'Android wallpaper colors; chosen color elsewhere'
                : 'Colores del fondo en Android; color elegido en el resto',
          ),
          value: mode == MaterialColorMode.dynamic,
          onChanged: (value) => ref
              .read(materialColorModeProvider.notifier)
              .set(value ? MaterialColorMode.dynamic : MaterialColorMode.seed),
        ),
      ],
    );
  }
}
