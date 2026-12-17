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
import '../../core/theme/mornye_motion.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/mornye_sheet.dart';
import '../player/audio_output_sheet.dart';
import '../update/update_controller.dart';
import 'appearance_screen.dart';
import 'connections_screen.dart';
import 'lossless_screen.dart';
import 'settings_controls.dart';
import 'settings_layout.dart';
import '../../widgets/pocoyi_pressable.dart';

/// Ajustes estilo Mornye (fase 3.5, frente 4).
///
/// Espejo de la lista de teléfono de Mornye (clon fresco 2026-12-09):
/// - Hoja: título "Ajustes" + botón X circular que cierra
///   (`mornye_page_sheet.dart:550`, `_SheetGlassButton` con
///   `Navigator.maybePop`).
/// - Filas como `SettingsItem` de Mornye (`settings_group.dart`):
///   icono PLANO 24 del color de la categoría (sin baldosa: la baldosa
///   `_CategoryIcon` 24×24 es solo de la lista de escritorio),
///   título `bodyLarge`, subtítulo `bodySmall`, chevron
///   `CupertinoIcons.forward`, divisor entre filas (indent 52 =
///   `rowIconDividerIndent` compacto, `app_tokens.dart:92`).
/// - Color del icono como `_iconColorFor` (`settings_tab.dart`):
///   tono 300 en oscuro, 800 en claro.
/// - Grupos como `SettingsGroup` (`settings_group.dart`):
///   `surfaceContainer`, radio 28; gap 16 entre grupos
///   (`settings_tab.dart`, `_buildCategoryList`: `mornye ? 16 : 12`).
/// - Tarjeta de perfil como `_buildList` (`settings_tab.dart`):
///   avatar 64, título `titleLarge`; sin nombre, "Configura tu perfil".
/// - Buscador que filtra destinos por título/subtítulo
///   (`_Destination.matches` en `settings_tab.dart`); sin resultados,
///   mensaje honesto.
///
/// ADAPTADO a lo que la app realmente tiene: lo que NO existe NO se
/// muestra como si existiera. Fuera: "Apoya el desarrollo" (Mornye
/// trae su meta de donación por remote config con 53,3%; aquí no hay
/// backend de donaciones), Podcasts and audiobooks, Librería local,
/// Almacenamiento en red, Mornye on your computer (Beta), Extensiones,
/// Archivos y carpetas, Metadatos, Aplicación, Teclado, Copia de
/// seguridad y Restauración.
///
/// Los ajustes ya NO son una pestaña de la barra inferior: se abren con
/// el icono de personita del encabezado del inicio, en una hoja
/// deslizante estilo Mornye (la misma hoja de "A continuación"). Las
/// subpáginas (Apariencia, Perfil, …) se abren con navegación local
/// ([_openSettingsPage], deslizamiento desde la derecha) dentro del
/// flujo de la hoja, sin agregar rutas en `app.dart`: al volver se ve
/// la hoja debajo.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Ruta muerta (nadie la abre: los ajustes viven en la hoja
    // `SettingsSheet`): sin `AppBar` de Material — el cuadro del top
    // que Mornye no tiene —, con el mismo encabezado de hoja que las
    // subpáginas (fase 3.6).
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            MornyeSheetPageHeader(title: context.s.settings),
            const Expanded(child: SettingsContent()),
          ],
        ),
      ),
    );
  }
}

/// Hoja de ajustes del icono de personita: el mismo contenido de
/// [SettingsContent] dentro de la hoja de vidrio de Mornye
/// (`showMornyeSheet`, entrada slow 500 ms / salida fast 250 ms), con
/// tirador, título "Ajustes" y botón X circular que cierra la hoja
/// (como el `_SheetGlassButton` de Mornye). El contenido es una lista
/// desplazable ([SettingsContent] es un `ListView` dentro del
/// `Expanded`), así que el arrastre hacia abajo de la hoja funciona.
class SettingsSheet extends ConsumerWidget {
  const SettingsSheet({super.key, this.fullScreen = false});

  /// Fase 3.8: a pantalla completa (como Mornye) la hoja ocupa toda
  /// la altura disponible; en 0.78 se dejaría un hueco del 22% abajo.
  final bool fullScreen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      height: fullScreen
          ? double.infinity
          : MediaQuery.sizeOf(context).height * 0.78,
      // Fase 3.9: las secciones se dibujan DENTRO del mismo menú
      // (orden del usuario 2026-12-09): un Navigator anidado cuya
      // ruta inicial es la lista de opciones; `_openSettingsPage`
      // empuja la sección en este Navigator (el más cercano), así
      // que la sección se dibuja dentro de la hoja, con su botón de
      // volver a la lista, sin salir de Ajustes ni abrir otra
      // pantalla. La X cierra la hoja entera (rootNavigator: la ruta
      // inicial del Navigator anidado no se puede sacar con maybePop).
      child: Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (routeContext) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // Barrita de minimizar con aire: nunca pegada al
              // borde superior de la hoja.
              const Padding(
                padding: EdgeInsets.only(top: 14, bottom: 10),
                child: MornyeSheetHandle(),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        context.s.settings,
                        // 5.6 diseño propio: título grande con aire,
                        // jerarquía PocoyiTUBE (no la hoja de Mornye).
                        style: Theme.of(routeContext).textTheme.headlineMedium
                            ?.copyWith(
                              fontSize: 34,
                              height: 1.1,
                              letterSpacing: -0.8,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    Material(
                      color: Theme.of(routeContext).colorScheme.onSurface
                          .withValues(alpha: 0.08),
                      shape: CircleBorder(
                        side: BorderSide(
                          color: Theme.of(routeContext).colorScheme.onSurface
                              .withValues(alpha: 0.08),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: PocoyiPressable(
                        visualOnly: true,
                        pressedScale: 0.99,
                        highlightAlpha: 0.04,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            Navigator.of(
                              routeContext,
                              rootNavigator: true,
                            ).maybePop();
                          },
                          child: Tooltip(
                            message: routeContext.s.close,
                            child: SizedBox.square(
                              dimension: 36,
                              child: Icon(CupertinoIcons.xmark, size: 17),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const Expanded(child: SettingsContent()),
            ],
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
  unawaited(
    Navigator.of(context).push<void>(
      SteadyPageRoute<void>(
        transitionDuration: MornyeMotion.standardCurve.duration,
        reverseTransitionDuration: MornyeMotion.fastCurve.duration,
        pageBuilder: (context, animation, secondaryAnimation) => page,
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: MornyeMotion.standardCurve,
            reverseCurve: MornyeMotion.fastCurve,
          );
          // Entrada tipo BitChord/iOS: desplazamiento corto con
          // fade, no una página entera cruzando la pantalla; la
          // página de abajo se retira un poco (parallax) cuando
          // otra subpágina entra encima.
          return SlideTransition(
            position:
                Tween<Offset>(
                  begin: Offset.zero,
                  end: const Offset(-0.03, 0),
                ).animate(
                  CurvedAnimation(
                    parent: secondaryAnimation,
                    curve: MornyeMotion.standardCurve,
                    reverseCurve: MornyeMotion.fastCurve,
                  ),
                ),
            child: FadeTransition(
              opacity: Tween<double>(begin: 0.55, end: 1).animate(curved),
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0.08, 0),
                  end: Offset.zero,
                ).animate(curved),
                child: child,
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// Una categoría de ajustes: icono + título + subtítulo +
/// la subpágina que abre. El color es el `MaterialColor` de Mornye
/// (`settings_tab.dart`, `_groups`); el tono se elige por brillo en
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

/// Color del icono de categoría como en Mornye (`settings_tab.dart`,
/// `_iconColorFor`): tono 300 en oscuro, 800 en claro.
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
  const SettingsContent({super.key});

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
    // amontonada copiada de Mornye. Solo ajustes reales.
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
    final showProfile =
        _query.isEmpty ||
        'cuenta y integraciones'.contains(_query.toLowerCase()) ||
        'youtube discord perfil'.contains(_query.toLowerCase()) ||
        context.s.profile.toLowerCase().contains(_query.toLowerCase()) ||
        profileName.toLowerCase().contains(_query.toLowerCase());
    return ListView(
      // Fase 3.11: margen de página 16 en todos los lados (nada
      // pegado al borde: la 3.6 lo dejó a 0 y el usuario pidió aire).
      // El buscador, la tarjeta de perfil y los grupos heredan este
      // margen: ninguno trae su propio padding horizontal.
      padding: const EdgeInsets.fromLTRB(
        0,
        12,
        0,
        // 4.2: 96 (antes 32) para que la deslizada se extienda hasta
        // abajo y la última fila ("Buscar actualizaciones") pueda
        // subir hasta verse completa: en la 4.1 quedaba justo fuera
        // de alcance y abajo solo quedaba hueco negro.
        96,
      ),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SettingsLayout.pageMargin,
            0,
            SettingsLayout.pageMargin,
            20,
          ),
          // Buscador plano tipo BitChord: cero vidrio/blur dentro de
          // Ajustes, la lista no paga backdrop al deslizar.
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
            ),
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
                    fontSize: 17,
                    letterSpacing: -0.4,
                    color: scheme.onSurfaceVariant,
                  ),
                  prefixIcon: Icon(
                    CupertinoIcons.search,
                    size: 17,
                    color: scheme.onSurfaceVariant,
                  ),
                  prefixIconConstraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 46,
                  ),
                  suffixIcon: _searchController.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(CupertinoIcons.clear_circled_solid),
                          tooltip: context.s.clear,
                          onPressed: _searchController.clear,
                        ),
                  suffixIconConstraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 46,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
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
            child: Material(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(SettingsLayout.groupRadius),
              clipBehavior: Clip.antiAlias,
              child: PocoyiPressable(
                visualOnly: true,
                pressedScale: 0.99,
                highlightAlpha: 0.04,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  onTap: () => _openSettingsPage(
                    context,
                    const AccountIntegrationsScreen(),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: <Widget>[
                        // Como en la captura del Mornye original: círculo
                        // oscuro con la personita en rojo. Sin foto real
                        // que mostrar (no hay selector de foto en la app).
                        AccountAvatar(
                          photoUrl: youTubeAccount.photoUrl,
                          size: 56,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'Cuenta y integraciones',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontSize: 20,
                                  letterSpacing: -0.4,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                youTubeAccount.connected &&
                                        (youTubeAccount.name?.isNotEmpty ??
                                            false)
                                    ? youTubeAccount.name!
                                    : profileName.isNotEmpty
                                    ? profileName
                                    : completedCount > 0
                                    ? context.s.downloadedCount(completedCount)
                                    : 'Perfil, YouTube y Discord',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 14,
                                  letterSpacing: -0.2,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          CupertinoIcons.forward,
                          size: SettingsLayout.chevronSize,
                          color: scheme.onSurfaceVariant.withValues(
                            alpha: 0.45,
                          ),
                        ),
                      ],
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
          SettingsGroupCard(
            children: <Widget>[
              for (final category in visibleGroups[g].categories)
                _CategoryRow(
                  category: category,
                  onTap: () => _openSettingsPage(context, category.page),
                ),
            ],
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
      ],
    );
  }
}

/// Una categoría de la lista, como el `SettingsItem` de Mornye en su
/// tema (`settings_group.dart`): icono plano 24 del color de la
/// categoría (sin baldosa), título `bodyLarge`, subtítulo `bodySmall`
/// `onSurfaceVariant`, chevron `forward` 20. El divisor entre filas
/// lo pone la tarjeta ([SettingsGroupCard]), no la fila.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.category, required this.onTap});

  final _Category category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      icon: category.icon,
      iconColor: _categoryIconColor(context, category.color),
      title: category.title,
      subtitle: category.subtitle,
      trailing: category.statusColor == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: category.statusColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  CupertinoIcons.forward,
                  size: SettingsLayout.chevronSize,
                  color: Theme.of(context).colorScheme.onSurfaceVariant
                      .withValues(alpha: 0.45),
                ),
              ],
            ),
      onTap: onTap,
    );
  }
}

// ---- Subpáginas (navegación local, sin rutas en app.dart) ----

/// Página de ajustes (Mornye `MornyePageSheetHeader`): botón redondo
/// de vidrio + título centrado 17 w600, contenido en lista. El
/// `SliverAppBar.large` era el cuadro del top que Mornye no tiene
/// (fase 3.6). El `SliverPadding` superior (8) es el aire entre el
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
          MornyeSheetPageHeaderSliver(title: title),
          SliverPadding(
            // 4.2: 96 abajo (antes 32): la deslizada de cada subpágina
            // (como Descargar) se extiende hasta el final para que la
            // última fila se pueda ver completa, sin recortar nada.
            padding: const EdgeInsets.only(top: 8, bottom: 96),
            sliver: SliverList(delegate: SliverChildListDelegate(children)),
          ),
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
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CupertinoActivityIndicator(radius: 9),
                    )
                  : const Icon(CupertinoIcons.forward, size: 20),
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
              SettingsRow(
                icon: CupertinoIcons.timer,
                title: context.s.manualFade,
                subtitle:
                    '${context.s.manualFadeSubtitle} · ${autoMix.seconds} s',
                subtitleMaxLines: null,
                trailing: SizedBox(
                  width: 150,
                  child: CupertinoSlider(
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
        SettingsSectionHeader(title: context.s.downloadFolder),
        const DownloadFolderControl(),
        SettingsNote(text: context.s.folderNote),
        const DownloadDefaultsControls(),
        SettingsNote(text: context.s.defaultsNote),
        SettingsSectionHeader(title: context.s.downloads),
        SettingsGroupCard(
          children: <Widget>[
            _InfoTile(title: context.s.completed, subtitle: '$completed'),
            _InfoTile(title: context.s.inProgress, subtitle: '$inProgress'),
            _InfoTile(title: context.s.failed, subtitle: '$failed'),
          ],
        ),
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

/// Acerca de: versión real + atribución Mornye LGPL-3.0-only.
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
