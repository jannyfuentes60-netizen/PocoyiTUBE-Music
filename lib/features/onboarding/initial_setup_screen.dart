import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../core/settings/app_settings.dart';
import '../../widgets/material_color_picker.dart';
import '../settings/settings_controls.dart';
import '../settings/settings_layout.dart';
import '../../widgets/pocoyi_icon.dart';

/// Configuración inicial de una sola vez (5.4).
///
/// Aparece al instalar por primera vez y, para quien actualiza sin
/// la bandera, una sola vez al actualizar. Pasos: bienvenida +
/// idioma, permiso de multimedia, permiso de notificaciones y
/// descargas (carpeta + formato/calidad por defecto) y bienvenida
/// final vacilona. Ningún paso
/// bloquea: se puede continuar sin dar un permiso y sin elegir
/// carpeta. Al terminar se guarda la bandera y no vuelve; todo
/// queda editable en Ajustes.
class InitialSetupScreen extends ConsumerStatefulWidget {
  const InitialSetupScreen({super.key});

  @override
  ConsumerState<InitialSetupScreen> createState() => _InitialSetupScreenState();
}

class _InitialSetupScreenState extends ConsumerState<InitialSetupScreen> {
  static const _totalSteps = 6;
  int _step = 0;
  bool _finishing = false;
  bool _designPreselected = false;

  Future<void> _useDefaults() async {
    if (_finishing) return;
    setState(() => _finishing = true);
    await ref.read(appLanguageProvider.notifier).set(AppLanguage.system);
    await ref.read(downloadDefaultsProvider.notifier).reset();
    try {
      await ref.read(downloadFolderProvider.notifier).useDefault();
    } catch (_) {
      // Ni volver a la predeterminada puede atrapar al usuario en
      // esta pantalla: sigue a la bienvenida y se ajusta en Ajustes.
    }
    if (!mounted) return;
    _preselectMaterial();
    setState(() {
      _finishing = false;
      _step = _totalSteps - 2; // valores por defecto, pero el diseño se elige
    });
  }

  Future<void> _finish() async {
    if (_finishing) return;
    setState(() => _finishing = true);
    await ref.read(initialSetupCompletedProvider.notifier).complete();
  }

  void _preselectMaterial() {
    if (_designPreselected) return;
    _designPreselected = true;
    ref.read(designStyleProvider.notifier).set(DesignStyle.materialExpressive);
  }

  void _next() {
    if (_step == _totalSteps - 3) _preselectMaterial();
    if (_step >= _totalSteps - 1) {
      unawaited(_finish());
    } else {
      setState(() => _step++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Row(
                    children: <Widget>[
                      if (_step > 0)
                        IconButton(
                          tooltip: s.back,
                          onPressed: _finishing
                              ? null
                              : () => setState(() => _step--),
                          icon: const PocoyiIcon(CupertinoIcons.back),
                        )
                      else
                        const SizedBox(width: 48),
                      Expanded(
                        child: Text(
                          s.stepOf(_step + 1, _totalSteps),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: LinearProgressIndicator(
                    value: (_step + 1) / _totalSteps,
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: SingleChildScrollView(
                      key: ValueKey<int>(_step),
                      padding: const EdgeInsets.only(top: 24, bottom: 24),
                      child: _stepContent(context),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: FilledButton(
                    onPressed: _finishing ? null : _next,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: Text(
                      _step >= _totalSteps - 1 ? s.enterApp : s.continueLabel,
                    ),
                  ),
                ),
                if (_step < _totalSteps - 1)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    child: TextButton(
                      onPressed: _finishing
                          ? null
                          : () => unawaited(_useDefaults()),
                      child: Text(s.useDefaultsAndContinue),
                    ),
                  )
                else
                  const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _stepContent(BuildContext context) {
    final s = context.s;
    final theme = Theme.of(context);
    switch (_step) {
      case 0:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SettingsLayout.pageMargin,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  PocoyiIcon(
                    CupertinoIcons.music_note,
                    size: 44,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(s.welcome, style: theme.textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Text(
                    s.welcomeHint,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            SettingsSectionHeader(title: s.language),
            const LanguageChoices(),
            SettingsNote(text: s.languageNote),
          ],
        );
      case 1:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _StepTitle(
              icon: CupertinoIcons.music_note_list,
              title: s.mediaPermissionTitle,
              hint: s.mediaPermissionHint,
            ),
            const SizedBox(height: 16),
            const PermissionsControls(mediaOnly: true, showTitles: false),
          ],
        );
      case 2:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _StepTitle(
              icon: CupertinoIcons.bell,
              title: s.notificationsPermissionTitle,
              hint: s.notificationsPermissionHint,
            ),
            const SizedBox(height: 16),
            const PermissionsControls(
              notificationsOnly: true,
              showTitles: false,
            ),
          ],
        );
      case 3:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _StepTitle(
              icon: CupertinoIcons.arrow_down_circle,
              title: s.downloadsSetupTitle,
              hint: s.downloadsSetupHint,
            ),
            const SizedBox(height: 16),
            const DownloadFolderControl(),
            SettingsNote(text: s.folderNote),
            const DownloadDefaultsControls(),
            SettingsNote(text: s.defaultsNote),
          ],
        );
      case 4:
        return _DesignChoiceStep();
      default:
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SettingsLayout.pageMargin,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const SizedBox(height: 28),
              PocoyiIcon(
                CupertinoIcons.sparkles,
                size: 56,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 22),
              Text(
                s.finalWelcomeTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                s.finalWelcomeMessage,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                s.finalWelcomeHint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
    }
  }
}

class _StepTitle extends StatelessWidget {
  const _StepTitle({
    required this.icon,
    required this.title,
    required this.hint,
  });

  final IconData icon;
  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SettingsLayout.pageMargin,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          PocoyiIcon(icon, size: 40, color: theme.colorScheme.primary),
          const SizedBox(height: 14),
          Text(title, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            hint,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Último paso real: elegir diseño. La configuración inicial vino en
/// Material 3; aquí se guarda Material 3 o Liquid Glass, y si es
/// Material, su color. Editable después en Ajustes → Apariencia.
class _DesignChoiceStep extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final en = s.languageCode == 'en';
    final theme = Theme.of(context);
    final design = ref.watch(designStyleProvider);
    Widget option(DesignStyle style, IconData icon, String title, String sub) {
      final selected = design == style;
      return Card(
        color: selected
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 8,
          ),
          leading: Icon(icon, size: 32),
          title: Text(title, style: theme.textTheme.titleLarge),
          subtitle: Text(sub),
          trailing: selected ? const Icon(Icons.check_circle) : null,
          onTap: () => ref.read(designStyleProvider.notifier).set(style),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SettingsLayout.pageMargin,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            en ? 'Choose your design' : 'Elige tu diseño',
            style: theme.textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          Text(
            en
                ? 'You can change it later in Settings → Appearance.'
                : 'Puedes cambiarlo después en Ajustes → Apariencia.',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          option(
            DesignStyle.materialExpressive,
            Icons.palette_outlined,
            'Material 3 Expressive',
            en
                ? 'Chosen color, tonal surfaces'
                : 'Color elegible, superficies tonales',
          ),
          const SizedBox(height: 12),
          option(
            DesignStyle.glass,
            Icons.water_drop_outlined,
            'Liquid Glass',
            en ? 'Glass design' : 'Diseño de vidrio',
          ),
          if (design == DesignStyle.materialExpressive) ...<Widget>[
            const SizedBox(height: 20),
            Text(
              en ? 'Material color' : 'Color Material',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            const MaterialColorPicker(),
          ],
        ],
      ),
    );
  }
}
