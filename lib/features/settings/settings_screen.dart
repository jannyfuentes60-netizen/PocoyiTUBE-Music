import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/addons/lossless_addon.dart';
import '../../core/addons/lossless_addons_provider.dart';
import '../../core/providers/providers.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../core/theme/mornye_motion.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/mornye_chrome.dart';
import '../jam/jam_screen.dart';
import '../player/audio_output_sheet.dart';
import '../player/equalizer_screen.dart';
import '../../widgets/desktop_platform.dart';
import '../update/update_controller.dart';
import 'appearance_screen.dart';
import 'connections_screen.dart';
import 'lossless_screen.dart';
import 'settings_controls.dart';
import 'settings_layout.dart';
import '../../widgets/pocoyi_pressable.dart';
import '../../widgets/pocoyi_icon.dart';

/// Ajustes: título grande, buscador, cuenta y grupos de opciones
/// reales. En Material los grupos van en cajas agrupadas radio 28
/// con vista previa en cada opción principal y las subpáginas
/// entran con la transición del tema; en vidrio se conserva el
/// deslizamiento de siempre. Lo que la app no tiene no se muestra
/// como si existiera. Las subpáginas se abren con navegación
/// local dentro del flujo de Ajustes, sin rutas nuevas: al volver
/// se ve la lista principal debajo.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _nestedNavigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        // 1.0.8+94: atrás del teléfono dentro de una subsección
        // regresa a Ajustes principales. Sin NavigatorPopHandler
        // el sistema iba directo al Navigator exterior y cerraba
        // todo Ajustes de golpe. En la principal, el handler deja
        // pasar el pop y se sale de Ajustes como antes.
        child: NavigatorPopHandler<void>(
          onPopWithResult: (_) {
            final nested = _nestedNavigatorKey.currentState;
            if (nested?.canPop() ?? false) {
              nested!.maybePop();
            } else {
              // Ya en principal: salir de Ajustes (el handler
              // puede seguir creyendo que el anidado maneja el
              // pop tras volver de una subpágina).
              Navigator.of(context).maybePop();
            }
          },
          child: Navigator(
            key: _nestedNavigatorKey,
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (routeContext) => SettingsContent(
                showTitle: true,
                onBack: () {
                  HapticFeedback.selectionClick();
                  // El contexto de SettingsPage está FUERA del
                  // Navigator anidado: este pop cierra Ajustes,
                  // no una subpágina.
                  Navigator.of(context).maybePop();
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Abre una subpágina de ajustes con navegación local (fase 3.9):
/// la página entra deslizando desde la derecha DENTRO de la hoja de
/// Ajustes (el Navigator anidado de `SettingsSheet` es el más
/// cercano), y al volver se ve la lista de opciones debajo. Sin
/// rutas en `app.dart` y sin salir de Ajustes.
void _openSettingsPage(BuildContext context, Widget page) {
  HapticFeedback.selectionClick();
  final material = isMaterialExpressive(context);
  unawaited(
    Navigator.of(context).push<void>(
      // En Material manda la transición del tema (fundido +
      // deslizamiento + escala suave); en vidrio, el deslizamiento
      // steady-start de siempre, sin fundido de página entera
      // (saveLayer sobre el vidrio cada frame).
      material
          ? MaterialPageRoute<void>(builder: (context) => page)
          : SteadyPageRoute<void>(
              transitionDuration: const Duration(milliseconds: 300),
              reverseTransitionDuration: const Duration(milliseconds: 260),
              pageBuilder: (context, animation, secondaryAnimation) => page,
              transitionsBuilder:
                  (context, animation, secondaryAnimation, child) {
                    return MornyeSlideTransition(
                      animation: animation,
                      begin: const Offset(0.08, 0),
                      child: ColoredBox(
                        color: Theme.of(context).scaffoldBackgroundColor,
                        child: child,
                      ),
                    );
                  },
            ),
    ),
  );
}

/// Una categoría de ajustes: icono + título + subtítulo +
/// la subpágina que abre. El color es un `MaterialColor` por
/// categoría; el tono se elige por brillo en
/// [_categoryIconColor].
class _Category {
  const _Category({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.page,
    this.statusColor,
  });

  final IconData icon;
  final MaterialColor color;
  final String title;
  final String subtitle;
  final Widget page;

  /// Punto de estado visible junto al chevron (Lossless:
  /// verde jalando, rojo no responde, gris apagado).
  final Color? statusColor;
}

/// Color del icono de categoría: tono vivo sólido.
Color _categoryIconColor(BuildContext context, MaterialColor color) {
  // Tono vivo sólido del cuadrito iOS (el icono va blanco encima);
  // el 300 pastel de antes se lavaba y el 800 se veía apagado.
  return color[500]!;
}

/// Contenido de ajustes reutilizable: lo envuelve la pantalla
/// [SettingsScreen] y la hoja [SettingsSheet].
///
/// Incluye el chequeo de actualizaciones ("Buscar actualizaciones"):
/// la hoja de versión nueva la muestra el shell cuando hay una, y aquí
/// se ve el estado (al día o error) con su SnackBar.
class SettingsContent extends ConsumerStatefulWidget {
  const SettingsContent({super.key, this.showTitle = false, this.onBack});

  final bool showTitle;
  final VoidCallback? onBack;

  @override
  ConsumerState<SettingsContent> createState() => _SettingsContentState();
}

class _SettingsContentState extends ConsumerState<SettingsContent> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      if (mounted) setState(() => _query = _searchController.text.trim());
    });
    // Al entrar a Ajustes se prueba PocoyiTUBE Lossless en vivo para
    // que su estado (Jalando / No responde / Apagado) se vea aquí
    // mismo, sin abrir subpantallas.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(losslessAddonsProvider.notifier).checkBuiltIn());
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  bool _matches(String title, String subtitle) {
    if (_query.isEmpty) return true;
    final query = _query.toLowerCase();
    return title.toLowerCase().contains(query) ||
        subtitle.toLowerCase().contains(query);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final updateState = ref.watch(updateControllerProvider);
    final profileName = ref.watch(profileNameProvider);
    final youTubeAccount = ref.watch(youTubeAccountProvider);
    final losslessBuiltIn = ref
        .watch(losslessAddonsProvider)
        .where((a) => a.baseUrl == builtInLosslessAddon.baseUrl)
        .firstOrNull;
    final losslessStatus = losslessBuiltIn == null
        ? context.s.addonRemoved
        : !losslessBuiltIn.enabled
        ? context.s.addonOff
        : losslessBuiltIn.lastHealth == 'ok'
        ? context.s.addonOk
        : losslessBuiltIn.lastHealth == 'error'
        ? context.s.addonDown
        : context.s.addonChecking;
    final language = ref.watch(appLanguageProvider);
    final completedCount = ref.watch(
      downloadsProvider.select(
        (async) =>
            async.value?.where((d) => d.status == 'COMPLETED').length ?? 0,
      ),
    );
    // La revisión es solo al entrar a la app (1.0.1): aquí no se
    // busca nada a mano; la hoja de actualización la muestra el
    // shell cuando hay versión nueva.
    ref.listen(updateControllerProvider, (previous, next) {
      if (next.status == UpdateStatus.upToDate) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.s.latestVersionInstalled)),
        );
      } else if (next.status == UpdateStatus.checkFailed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(next.error ?? context.s.updateCheckFailed)),
        );
      }
    });
    final installedLabel = updateState.installedVersionName == null
        ? context.s.checkForNewVersion
        : context.s.installedVersion(
            updateState.installedVersionName!,
            updateState.installedVersionCode ?? '?',
          );
    final languageLabel = switch (language) {
      AppLanguage.system => context.s.deviceLanguage,
      AppLanguage.spanish => context.s.spanish,
      AppLanguage.english => context.s.english,
    };
    // 5.6 diseño propio: tres secciones con título y aire entre
    // ellas (Personaliza / Tu música / La app), no una lista
    // amontonada. Solo ajustes reales.
    final groups = <({String title, List<_Category> categories})>[
      (
        title: context.s.connections,
        categories: <_Category>[
          _Category(
            icon: CupertinoIcons.waveform,
            color: Colors.teal,
            title: 'PocoyiTUBE Lossless',
            subtitle: losslessStatus,
            statusColor: losslessBuiltIn == null || !losslessBuiltIn.enabled
                ? Colors.grey
                : losslessBuiltIn.lastHealth == 'ok'
                ? const Color(0xFF30D158)
                : losslessBuiltIn.lastHealth == 'error'
                ? const Color(0xFFFF453A)
                : const Color(0xFFFF9F0A),
            page: const LosslessScreen(),
          ),
          _Category(
            icon: CupertinoIcons.person_2,
            color: Colors.pink,
            title: 'Jam',
            subtitle: 'Escucha con amigos en tiempo real',
            page: const JamScreen(),
          ),
        ],
      ),
      (
        title: context.s.settingsSectionPersonalize,
        categories: <_Category>[
          _Category(
            icon: CupertinoIcons.globe,
            color: Colors.blue,
            title: context.s.language,
            subtitle: languageLabel,
            page: const _LanguageSettingsPage(),
          ),
          _Category(
            icon: CupertinoIcons.paintbrush,
            color: Colors.purple,
            title: context.s.appearance,
            subtitle: context.s.appearanceSubtitle,
            page: const AppearanceScreen(),
          ),
        ],
      ),
      (
        title: context.s.settingsSectionYourMusic,
        categories: <_Category>[
          _Category(
            icon: CupertinoIcons.arrow_down_circle,
            color: Colors.green,
            title: context.s.downloads,
            subtitle: context.s.downloadSettingsSubtitle,
            page: const _DownloadSettingsPage(),
          ),
          _Category(
            icon: CupertinoIcons.play_circle,
            color: Colors.indigo,
            title: context.s.playback,
            subtitle: context.s.playbackSubtitle,
            page: const _PlaybackSettingsPage(),
          ),
          _Category(
            icon: CupertinoIcons.quote_bubble,
            color: Colors.cyan,
            title: context.s.lyrics,
            subtitle: context.s.lyricsSubtitle,
            page: const _LyricsSettingsPage(),
          ),
        ],
      ),
      (
        title: context.s.settingsSectionApp,
        categories: <_Category>[
          _Category(
            icon: CupertinoIcons.lock_shield,
            color: Colors.orange,
            title: context.s.permissions,
            subtitle: context.s.permissionsSubtitle,
            page: const _PermissionsSettingsPage(),
          ),
          _Category(
            icon: CupertinoIcons.archivebox,
            color: Colors.indigo,
            title: context.s.storageAndCache,
            subtitle: context.s.storageSubtitle,
            page: const _StorageSettingsPage(),
          ),
          _Category(
            icon: CupertinoIcons.doc_text,
            color: Colors.brown,
            title: context.s.logs,
            subtitle: context.s.logsSubtitle,
            page: const _LogsSettingsPage(),
          ),
          _Category(
            icon: CupertinoIcons.arrow_2_circlepath,
            color: Colors.teal,
            title: context.s.updates,
            subtitle: installedLabel,
            page: const _UpdatesSettingsPage(),
          ),
          _Category(
            icon: CupertinoIcons.info_circle,
            color: Colors.grey,
            title: context.s.about,
            subtitle: context.s.versionLabel(
              updateState.installedVersionName ?? '1.0.0',
            ),
            page: const _AboutSettingsPage(),
          ),
        ],
      ),
    ];
    final visibleGroups = groups
        .map(
          (group) => (
            title: group.title,
            categories: group.categories
                .where((c) => _matches(c.title, c.subtitle))
                .toList(),
          ),
        )
        .where((group) => group.categories.isNotEmpty)
        .toList();
    final material = isMaterialExpressive(context);
    final showProfile =
        _query.isEmpty ||
        'cuenta y integraciones'.contains(_query.toLowerCase()) ||
        'youtube discord perfil'.contains(_query.toLowerCase()) ||
        context.s.profile.toLowerCase().contains(_query.toLowerCase()) ||
        profileName.toLowerCase().contains(_query.toLowerCase());
    return CustomScrollView(
      slivers: <Widget>[
        if (widget.showTitle)
          BitChordSettingsHeaderSliver(
            title: context.s.settings,
            onBack: widget.onBack,
          ),
        SliverPadding(
          padding: EdgeInsets.zero,
          sliver: SliverList(
            delegate: SliverChildListDelegate(<Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                // Buscador liquid glass sin muestrear fondo al deslizar.
                child: MornyeGlass.navigation(
                  radius: material ? 999 : 18,
                  blurEnabled: true,
                  samplesBackdrop: false,
                  child: SizedBox(
                    height: 46,
                    child: TextField(
                      controller: _searchController,
                      focusNode: _searchFocus,
                      textInputAction: TextInputAction.search,
                      onTapOutside: (_) => _searchFocus.unfocus(),
                      decoration: InputDecoration(
                        hintText: context.s.searchSettings,
                        hintStyle: TextStyle(
                          fontSize: 16,
                          letterSpacing: 0.2,
                          color: scheme.onSurfaceVariant,
                        ),
                        prefixIcon: PocoyiIcon(
                          material ? Icons.search : CupertinoIcons.search,
                          size: 20,
                          color: scheme.onSurfaceVariant,
                        ),
                        prefixIconConstraints: const BoxConstraints.tightFor(
                          width: 44,
                          height: 46,
                        ),
                        suffixIcon: _searchController.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const PocoyiIcon(
                                  CupertinoIcons.clear_circled_solid,
                                ),
                                tooltip: context.s.clear,
                                onPressed: _searchController.clear,
                              ),
                        suffixIconConstraints: const BoxConstraints.tightFor(
                          width: 44,
                          height: 46,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            material ? 999 : 11,
                          ),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            material ? 999 : 11,
                          ),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            material ? 999 : 11,
                          ),
                          borderSide: BorderSide.none,
                        ),
                        filled: true,
                        fillColor: Colors.transparent,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 11,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (showProfile)
                // Tarjeta de perfil (radio 28, como los grupos): el
                // padding interno es 16h/16v, igual que las filas, para
                // que el nombre arranque donde arrancan los títulos de
                // las categorías (16 de página + 16 de fila = 32).
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SettingsLayout.pageMargin,
                  ),
                  child: MornyeGlass.navigation(
                    radius: material ? 28 : SettingsLayout.groupRadius,
                    blurEnabled: true,
                    samplesBackdrop: false,
                    child: Material(
                      type: MaterialType.transparency,
                      child: PocoyiPressable(
                        visualOnly: true,
                        pressedScale: 0.99,
                        highlightAlpha: 0.04,
                        borderRadius: BorderRadius.circular(11),
                        child: InkWell(
                          onTap: () => _openSettingsPage(
                            context,
                            const AccountIntegrationsScreen(),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Row(
                              children: <Widget>[
                                // Avatar de la cuenta conectada, o la
                                // personita si no hay foto que mostrar.
                                AccountAvatar(
                                  photoUrl: youTubeAccount.photoUrl,
                                  size: 52,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        'Cuenta y integraciones',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleLarge
                                            ?.copyWith(
                                              fontSize: 20,
                                              letterSpacing: -0.2,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                      Text(
                                        youTubeAccount.connected &&
                                                (youTubeAccount
                                                        .name
                                                        ?.isNotEmpty ??
                                                    false)
                                            ? youTubeAccount.name!
                                            : profileName.isNotEmpty
                                            ? profileName
                                            : completedCount > 0
                                            ? context.s.downloadedCount(
                                                completedCount,
                                              )
                                            : 'Perfil, YouTube y Discord',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              fontSize: 14,
                                              letterSpacing: -0.2,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                      ),
                                      if (material) ...<Widget>[
                                        const SizedBox(height: 8),
                                        const Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: <Widget>[
                                            _PreviewPill(
                                              label: 'Perfil',
                                              tone: 0,
                                            ),
                                            _PreviewPill(
                                              label: 'YouTube',
                                              tone: 1,
                                            ),
                                            _PreviewPill(
                                              label: 'Discord',
                                              tone: 2,
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                PocoyiIcon(
                                  CupertinoIcons.forward,
                                  size: SettingsLayout.chevronSize,
                                  color: scheme.onSurfaceVariant.withValues(
                                    alpha: 0.7,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (showProfile) const SizedBox(height: SettingsLayout.groupGap),
              for (var g = 0; g < visibleGroups.length; g++) ...<Widget>[
                if (g > 0) const SizedBox(height: SettingsLayout.groupGap),
                SettingsSectionHeader(title: visibleGroups[g].title),
                MaterialEntrance(
                  index: g + 1,
                  child: SettingsGroupCard(
                    children: <Widget>[
                      for (final category in visibleGroups[g].categories)
                        _CategoryRow(
                          category: category,
                          onTap: () =>
                              _openSettingsPage(context, category.page),
                        ),
                    ],
                  ),
                ),
              ],
              if (_query.isNotEmpty && visibleGroups.isEmpty && !showProfile)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    context.s.noSettingsResults(_query),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ]),
          ),
        ),
        // 1.0.8+94: reproductor + secciones visibles en Ajustes;
        // despeje completo para que la última fila suba entera.
        const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
      ],
    );
  }
}

/// Una categoría de la lista: icono del color de la
/// categoría (sin baldosa), título `bodyLarge`, subtítulo `bodySmall`
/// `onSurfaceVariant`, chevron `forward` 20. El divisor entre filas
/// lo pone la tarjeta ([SettingsGroupCard]), no la fila.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.category, required this.onTap});

  final _Category category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final material = isMaterialExpressive(context);
    final scheme = Theme.of(context).colorScheme;
    Widget chevron() => PocoyiIcon(
      material ? Icons.chevron_right : CupertinoIcons.forward,
      size: SettingsLayout.chevronSize,
      color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
    );
    return SettingsRow(
      icon: category.icon,
      iconColor: _categoryIconColor(context, category.color),
      title: category.title,
      subtitle: category.subtitle,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (material) ...<Widget>[
            _CategoryPreview(category: category),
            const SizedBox(width: 10),
          ],
          if (category.statusColor != null) ...<Widget>[
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: category.statusColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
          ],
          chevron(),
        ],
      ),
      onTap: onTap,
    );
  }
}

// ---- Subpáginas (navegación local, sin rutas en app.dart) ----

/// Página de ajustes: encabezado con botón de volver y título,
/// contenido en lista. El `SliverPadding` superior (8) es el aire entre el
/// encabezado y el primer grupo o encabezado de sección: todas las
/// subpáginas empiezan igual.
class _SubPage extends StatelessWidget {
  const _SubPage({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          BitChordSettingsHeaderSliver(title: title),
          SliverPadding(
            padding: const EdgeInsets.only(top: 8),
            sliver: SliverList(delegate: SliverChildListDelegate(children)),
          ),
          // 1.0.8+94: despeje completo bajo reproductor+secciones.
          const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
        ],
      ),
    );
  }
}

/// Fila informativa de subpágina (título + subtítulo; con `onTap` es
/// una acción, sin él es solo lectura). Es [SettingsRow] con el
/// icono en `onSurfaceVariant` (la convención de las subpáginas);
/// el divisor entre filas lo pone la tarjeta ([SettingsGroupCard]).
class _InfoTile extends StatelessWidget {
  const _InfoTile({
    this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData? icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      icon: icon,
      iconColor: Theme.of(context).colorScheme.onSurfaceVariant,
      title: title,
      subtitle: subtitle,
      onTap: onTap,
    );
  }
}

/// Idioma (5.4): del dispositivo o fijado, en vivo y persistente.
class _LanguageSettingsPage extends StatelessWidget {
  const _LanguageSettingsPage();

  @override
  Widget build(BuildContext context) {
    return _SubPage(
      title: context.s.language,
      children: <Widget>[
        const LanguageChoices(),
        SettingsNote(text: context.s.languageNote),
      ],
    );
  }
}

/// Permisos (5.4): multimedia y notificaciones, cada uno con su
/// estado y botón. También se piden en la configuración inicial.
class _PermissionsSettingsPage extends StatelessWidget {
  const _PermissionsSettingsPage();

  @override
  Widget build(BuildContext context) {
    return _SubPage(
      title: context.s.permissions,
      children: const <Widget>[PermissionsControls()],
    );
  }
}

/// Actualizaciones: chequeo real contra update.json de GitHub.
class _UpdatesSettingsPage extends ConsumerWidget {
  const _UpdatesSettingsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final updateState = ref.watch(updateControllerProvider);
    final checking = updateState.status == UpdateStatus.checking;
    final installedLabel = updateState.installedVersionName == null
        ? context.s.checkForNewVersion
        : context.s.installedVersion(
            updateState.installedVersionName!,
            updateState.installedVersionCode ?? '?',
          );
    final resultLabel = switch (updateState.status) {
      UpdateStatus.checking => context.s.checkingForUpdates,
      UpdateStatus.upToDate => context.s.latestVersionInstalled,
      UpdateStatus.optional || UpdateStatus.forced => context.s.versionReady(
        updateState.info?.versionName ?? '',
      ),
      UpdateStatus.checkFailed =>
        updateState.error ?? context.s.updateCheckFailed,
      _ => context.s.checkForNewVersion,
    };
    void check() {
      if (checking) return;
      unawaited(
        ref.read(updateControllerProvider.notifier).checkUpdate(manual: true),
      );
    }

    return _SubPage(
      title: context.s.updates,
      children: <Widget>[
        SettingsGroupCard(
          children: <Widget>[
            // Botón real (Android y PC): al tocar busca de verdad
            // y el resultado se ve aquí mismo, no silencio.
            SettingsRow(
              icon: CupertinoIcons.arrow_2_circlepath,
              title: context.s.checkForUpdates,
              subtitle: '$installedLabel\n$resultLabel',
              onTap: checking ? null : check,
              trailing: checking
                  ? SizedBox(
                      width: 24,
                      height: 24,
                      child: isMaterialExpressive(context)
                          ? const CircularProgressIndicator(strokeWidth: 3)
                          : const CupertinoActivityIndicator(radius: 9),
                    )
                  : const PocoyiIcon(CupertinoIcons.forward, size: 20),
            ),
          ],
        ),
      ],
    );
  }
}

/// Reproducción: AutoMix con interruptor claro, salida de audio
/// real y estado en vivo del reproductor.
class _PlaybackSettingsPage extends ConsumerWidget {
  const _PlaybackSettingsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(
      playerStateProvider.select(
        (state) => (
          hasTrack: state.hasTrack,
          repeatMode: state.repeatMode,
          shuffle: state.shuffle,
          playbackSpeed: state.playbackSpeed,
          volume: state.volume,
        ),
      ),
    );
    final autoMix = ref.watch(autoMixProvider);
    final audioProcessing = ref.watch(audioProcessingProvider);
    final repeat = switch (player.repeatMode) {
      1 => context.s.repeatAll,
      2 => context.s.repeatOne,
      _ => context.s.repeatOff,
    };
    return _SubPage(
      title: context.s.playback,
      children: <Widget>[
        SettingsGroupCard(
          children: <Widget>[
            _InfoTile(
              icon: CupertinoIcons.speaker_2,
              title: context.s.audioOutput,
              subtitle: context.s.audioOutputSubtitle,
              onTap: () => showAudioOutputSheet(context, ref),
            ),
            if (!isDesktopPlatform)
              _InfoTile(
                icon: CupertinoIcons.slider_horizontal_3,
                title: context.s.equalizer,
                subtitle: audioProcessing.equalizerEnabled
                    ? '${audioProcessing.mode == EqualizerMode.dynamic ? context.s.equalizerDynamic : context.s.equalizerPresetName(audioProcessing.presetId)} · ${audioProcessing.enhancementEnabled ? context.s.enhancementBadge : context.s.disabled}'
                    : context.s.disabled,
                onTap: () => openEqualizerPage(context),
              ),
          ],
        ),
        SettingsSectionHeader(title: context.s.autoMix),
        SettingsGroupCard(
          children: <Widget>[
            SettingsRow(
              icon: CupertinoIcons.waveform_path,
              title: context.s.autoMix,
              subtitle: context.s.autoMixSubtitle,
              subtitleMaxLines: null,
              trailing: Ios27Switch(
                value: autoMix.enabled,
                onChanged: (value) {
                  HapticFeedback.selectionClick();
                  unawaited(
                    ref.read(autoMixProvider.notifier).setEnabled(value),
                  );
                },
              ),
            ),
            if (autoMix.enabled) ...<Widget>[
              SettingsRow(
                icon: CupertinoIcons.timer,
                title: context.s.autoMixSmart,
                subtitle: context.s.autoMixSmartSubtitle,
                subtitleMaxLines: null,
              ),
              SettingsRow(
                icon: CupertinoIcons.music_note_2,
                title: context.s.autoMixHarmonic,
                subtitle: context.s.autoMixHarmonicSubtitle,
                subtitleMaxLines: null,
                trailing: Ios27Switch(
                  value: autoMix.harmonic,
                  onChanged: (value) {
                    HapticFeedback.selectionClick();
                    unawaited(
                      ref.read(autoMixProvider.notifier).setHarmonic(value),
                    );
                  },
                ),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            context.s.manualFade,
                            style: const TextStyle(
                              fontSize: 16,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                        Text(
                          '${autoMix.seconds} s',
                          style: TextStyle(
                            fontSize: 16,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.only(left: 36),
                      child: isMaterialExpressive(context)
                          ? Slider(
                              value: autoMix.seconds.toDouble(),
                              min: 0,
                              max: 16,
                              divisions: 16,
                              label: '${autoMix.seconds} s',
                              onChanged: (value) {
                                unawaited(
                                  ref
                                      .read(autoMixProvider.notifier)
                                      .setSeconds(value.round()),
                                );
                              },
                            )
                          : CupertinoSlider(
                              value: autoMix.seconds.toDouble(),
                              min: 0,
                              max: 16,
                              divisions: 16,
                              onChanged: (value) {
                                unawaited(
                                  ref
                                      .read(autoMixProvider.notifier)
                                      .setSeconds(value.round()),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        SettingsSectionHeader(title: context.s.currentState),
        SettingsGroupCard(
          children: <Widget>[
            if (!player.hasTrack)
              _InfoTile(
                title: context.s.nothingPlaying,
                subtitle: context.s.stateAppearsWhenPlaying,
              )
            else ...<Widget>[
              _InfoTile(title: context.s.repeat, subtitle: repeat),
              _InfoTile(
                title: context.s.shuffle,
                subtitle: player.shuffle
                    ? context.s.enabled
                    : context.s.disabled,
              ),
              _InfoTile(
                title: context.s.speed,
                subtitle: '${player.playbackSpeed.toStringAsFixed(1)}x',
              ),
              _InfoTile(
                title: context.s.volume,
                subtitle: '${(player.volume * 100).round()}%',
              ),
            ],
          ],
        ),
        SettingsNote(text: context.s.playbackNote),
      ],
    );
  }
}

/// Letra: proveedores reales del host. La letra se muestra como la
/// da el proveedor, sin acomodos de tiempo.
class _LyricsSettingsPage extends StatelessWidget {
  const _LyricsSettingsPage();

  @override
  Widget build(BuildContext context) {
    return _SubPage(
      title: context.s.lyrics,
      children: <Widget>[
        SettingsNote(text: context.s.lyricsNote),
        SettingsGroupCard(
          children: <Widget>[
            _InfoTile(title: 'lrc.red', subtitle: context.s.syncedLyrics),
            _InfoTile(title: 'LRCLIB', subtitle: context.s.syncedLyrics),
            _InfoTile(title: 'Unison', subtitle: context.s.syncedLyrics),
            _InfoTile(
              title: 'YouTube Music',
              subtitle: context.s.youtubeMusicLyrics,
            ),
            _InfoTile(title: 'InnerTubeX', subtitle: context.s.videoTranscript),
          ],
        ),
        SettingsNote(text: context.s.lyricsTimingNote),
      ],
    );
  }
}

/// Descargas (5.4): carpeta SAF elegible + formato/calidad por
/// defecto que la hoja preselecciona + conteos reales.
class _DownloadSettingsPage extends ConsumerWidget {
  const _DownloadSettingsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = ref.watch(
      downloadsProvider.select((async) {
        final downloads = async.value ?? const [];
        return (
          completed: downloads.where((d) => d.status == 'COMPLETED').length,
          inProgress: downloads
              .where((d) => d.status == 'DOWNLOADING' || d.status == 'QUEUED')
              .length,
          failed: downloads
              .where((d) => d.status == 'FAILED' || d.status == 'ERROR')
              .length,
        );
      }),
    );
    final completed = counts.completed;
    final inProgress = counts.inProgress;
    final failed = counts.failed;
    return _SubPage(
      title: context.s.downloads,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: MornyeGlass.navigation(
            radius: 28,
            blurEnabled: true,
            // +116: tarjeta grande sobre fondo sólido de Ajustes:
            // sin lente ni pasada de backdrop por frame de scroll
            // (mismo patrón que las tarjetas de grupo vecinas).
            refracts: false,
            samplesBackdrop: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const PocoyiIcon(CupertinoIcons.arrow_down_circle, size: 34),
                  const SizedBox(height: 12),
                  Text(
                    context.s.downloads,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      _DownloadStat(
                        label: context.s.completed,
                        value: completed,
                      ),
                      _DownloadStat(
                        label: context.s.inProgress,
                        value: inProgress,
                      ),
                      _DownloadStat(label: context.s.failed, value: failed),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        SettingsSectionHeader(title: context.s.downloadFolder),
        const DownloadFolderControl(),
        SettingsNote(text: context.s.folderNote),
        const DownloadDefaultsControls(),
        SettingsNote(text: context.s.defaultsNote),
      ],
    );
  }
}

/// Almacenamiento y caché: conteos reales + borrado real del caché
/// de imágenes en memoria.
class _StorageSettingsPage extends ConsumerWidget {
  const _StorageSettingsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = ref.watch(
      downloadsProvider.select((async) {
        final downloads = async.value ?? const [];
        return (
          completed: downloads.where((d) => d.status == 'COMPLETED').length,
          inProgress: downloads
              .where((d) => d.status == 'DOWNLOADING' || d.status == 'QUEUED')
              .length,
          failed: downloads
              .where((d) => d.status == 'FAILED' || d.status == 'ERROR')
              .length,
        );
      }),
    );
    final completed = counts.completed;
    final inProgress = counts.inProgress;
    final failed = counts.failed;
    return _SubPage(
      title: context.s.storageAndCache,
      children: <Widget>[
        SettingsSectionHeader(title: context.s.downloads),
        SettingsGroupCard(
          children: <Widget>[
            _InfoTile(title: context.s.completed, subtitle: '$completed'),
            _InfoTile(title: context.s.inProgress, subtitle: '$inProgress'),
            _InfoTile(title: context.s.failed, subtitle: '$failed'),
          ],
        ),
        SettingsSectionHeader(title: context.s.cache),
        SettingsGroupCard(
          children: <Widget>[
            _InfoTile(
              icon: CupertinoIcons.trash,
              title: context.s.clearImageCache,
              subtitle: context.s.clearImageCacheSubtitle,
              onTap: () {
                PaintingBinding.instance.imageCache.clear();
                PaintingBinding.instance.imageCache.clearLiveImages();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(context.s.imageCacheCleared)),
                );
              },
            ),
          ],
        ),
        SettingsNote(text: context.s.storageNote),
      ],
    );
  }
}

void _showLogMessage(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger != null) {
    messenger.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 5)),
    );
    return;
  }
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.s.ok),
        ),
      ],
    ),
  );
}

/// Registros: archivos reales + compartir/copiar el registro.
class _LogsSettingsPage extends ConsumerWidget {
  const _LogsSettingsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _SubPage(
      title: context.s.logs,
      children: <Widget>[
        SettingsSectionHeader(title: context.s.logFiles),
        SettingsGroupCard(
          children: <Widget>[
            const _InfoTile(
              title: 'last_action.log',
              subtitle: 'Descargas/PocoyiTUBE Music/last_action.log',
            ),
            const _InfoTile(
              title: 'crash.log',
              subtitle: 'Descargas/PocoyiTUBE Music/crash.log',
            ),
            const _InfoTile(
              title: 'action_plain.log',
              subtitle: 'Android/data/djfaraon.pocoyitube.music/files/action_plain.log',
            ),
            const _InfoTile(
              title: 'startup.log',
              subtitle:
                  'Android/data/djfaraon.pocoyitube.music/files/startup.log',
            ),
            _InfoTile(
              icon: CupertinoIcons.square_arrow_up,
              title: context.s.shareLog,
              subtitle: context.s.shareLogSubtitle,
              onTap: () async {
                final reason = await ref.read(hostChannelProvider).shareLog();
                if (!context.mounted) return;
                if (reason != null) {
                  _showLogMessage(context, context.s.couldNotShare(reason));
                }
              },
            ),
            _InfoTile(
              icon: CupertinoIcons.doc_on_clipboard,
              title: context.s.copyLog,
              subtitle: context.s.copyLogSubtitle,
              onTap: () async {
                final text = await ref.read(hostChannelProvider).getLogText();
                if (!context.mounted) return;
                if (text == null || text.isEmpty) {
                  _showLogMessage(context, context.s.noLogToCopy);
                  return;
                }
                await Clipboard.setData(ClipboardData(text: text));
                if (!context.mounted) return;
                _showLogMessage(context, context.s.copiedPasteInChat);
              },
            ),
          ],
        ),
        SettingsNote(text: context.s.logsNote),
      ],
    );
  }
}

/// Acerca de: versión real y licencia.
class _AboutSettingsPage extends ConsumerWidget {
  const _AboutSettingsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final updateState = ref.watch(updateControllerProvider);
    final version =
        '${updateState.installedVersionName ?? '1.0.0'} '
        '(build ${updateState.installedVersionCode ?? '?'})';
    return _SubPage(
      title: context.s.about,
      children: <Widget>[
        SettingsGroupCard(
          children: <Widget>[
            _InfoTile(title: context.s.version, subtitle: version),
            const _InfoTile(
              title: 'App ID',
              subtitle: 'djfaraon.pocoyitube.music',
            ),
            _InfoTile(title: context.s.license, subtitle: 'GPL-3.0'),
          ],
        ),
        SettingsNote(text: context.s.aboutNote),
      ],
    );
  }
}

class _DownloadStat extends StatelessWidget {
  const _DownloadStat({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final material = isMaterialExpressive(context);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '$value',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: material ? scheme.onPrimaryContainer : null,
          ),
        ),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            color: material
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    return Expanded(
      child: material
          ? Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: content,
            )
          : content,
    );
  }
}

/// Vista previa miniatura de una opción principal de Ajustes:
/// caja tonal con el icono de la categoría y dos líneas, en una
/// forma expresiva que rota según la categoría.
class _CategoryPreview extends StatelessWidget {
  const _CategoryPreview({required this.category});

  final _Category category;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final background = dark
        ? category.color[900]!.withValues(alpha: 0.55)
        : category.color[100]!;
    final foreground = dark ? category.color[100]! : category.color[800]!;
    final variant = category.icon.codePoint % 3;
    final radius = switch (variant) {
      1 => const BorderRadius.only(
        topLeft: Radius.circular(16),
        topRight: Radius.circular(16),
        bottomLeft: Radius.circular(16),
        bottomRight: Radius.circular(6),
      ),
      2 => BorderRadius.circular(999),
      _ => BorderRadius.circular(14),
    };
    return ExcludeSemantics(
      child: AnimatedContainer(
        duration: MaterialMotion.reduced(context)
            ? Duration.zero
            : MaterialMotion.fold,
        width: 54,
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: background, borderRadius: radius),
        child: Row(
          children: <Widget>[
            PocoyiIcon(category.icon, size: 16, color: foreground),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 18,
                    height: 5,
                    decoration: BoxDecoration(
                      color: foreground.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: 12,
                    height: 5,
                    decoration: BoxDecoration(
                      color: foreground.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pastilla de vista previa en la tarjeta de cuenta.
class _PreviewPill extends StatelessWidget {
  const _PreviewPill({required this.label, required this.tone});

  final String label;
  final int tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (tone % 3) {
      1 => (scheme.secondaryContainer, scheme.onSecondaryContainer),
      2 => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      _ => (scheme.primaryContainer, scheme.onPrimaryContainer),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: foreground),
      ),
    );
  }
}
