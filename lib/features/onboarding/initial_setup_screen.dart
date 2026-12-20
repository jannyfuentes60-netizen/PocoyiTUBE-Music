import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/settings/app_settings.dart';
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
  static const _totalSteps = 5;
  int _step = 0;
  bool _finishing = false;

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
    setState(() {
      _finishing = false;
      _step = _totalSteps - 1;
    });
  }

  Future<void> _finish() async {
    if (_finishing) return;
    setState(() => _finishing = true);
    await ref.read(initialSetupCompletedProvider.notifier).complete();
  }

  void _next() {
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
