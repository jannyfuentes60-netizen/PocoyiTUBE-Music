import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/media.dart';
import '../../core/providers/providers.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/cover_image.dart';
import 'connections_screen.dart' show AccountAvatar;
import 'settings_layout.dart';
import '../../widgets/pocoyi_icon.dart';

/// Perfil (fase 3.4): nombre + estadísticas REALES.
///
/// Mornye (`lib/screens/settings/profile_settings_page.dart` +
/// `profile_sections.dart` + `providers/profile_overview_provider.dart`)
/// muestra tiempo de escucha, rolas, artistas, racha, gustos, décadas,
/// calidad, colección, hábitos (gráfica lun–dom), día favorito,
/// artistas destacados y top álbumes — TODO derivado del historial de
/// reproducción.
///
/// En Flutter NO hay historial (ni provider ni canal del host que lo
/// traiga; el host sí guarda `recently_played_v1` en DataStore pero sin
/// canal para leerlo), así que NINGUNA de esas secciones se muestra ni
/// se inventa. Lo que sí hay, y es lo que muestra esta pantalla:
/// - Nombre para mostrar (lo escribe el usuario, se guarda en el
///   dispositivo, `profileNameProvider`).
/// - Conteos de descargas reales (`downloadsProvider`): descargadas,
///   artistas distintos y en curso.
/// - Últimas descargas completadas (título, artista, portada; tocar
///   suena el archivo local, como en "Añadidos recientemente").
///
/// Pendiente (fase futura): exponer el historial del host (canal
/// `getRecentlyPlayed` + `getSearchHistory`) y entonces añadir tiempo
/// de escucha, hábitos, día favorito, top artistas y top álbumes. La
/// foto de perfil tampoco se puede cambiar todavía (no hay selector
/// de imágenes en la app).
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final TextEditingController _nameController = TextEditingController();
  final FocusNode _nameFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    // Al salir del campo se guarda el nombre.
    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus) {
        ref.read(profileNameProvider.notifier).set(_nameController.text);
      }
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = ref.watch(profileNameProvider);
    final account = ref.watch(youTubeAccountProvider);
    final accountName = account.connected ? (account.name?.trim() ?? '') : '';
    final displayName = accountName.isNotEmpty ? accountName : name;
    // Sincroniza el campo cuando llega el nombre guardado (o cambia
    // fuera); mientras se escribe no se toca.
    if (!_nameFocus.hasFocus && _nameController.text != name) {
      _nameController.text = name;
    }
    final accent = Theme.of(context).colorScheme.primary;
    final downloadsAsync = ref.watch(downloadsProvider);
    final downloads = downloadsAsync.value ?? const <DownloadEntity>[];
    final completed = downloads.where((d) => d.status == 'COMPLETED').toList();
    final inProgress = downloads
        .where((d) => d.status == 'DOWNLOADING' || d.status == 'QUEUED')
        .toList();
    final artists = completed.map((d) => d.channel).toSet().length;
    return Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          // Encabezado (fase 3.6): sin el cuadro del top — Mornye no
          // usa `SliverAppBar.large` en sus páginas de ajustes: la
          // página dentro de una hoja usa `MornyePageSheetHeader`
          // (botón redondo de vidrio + título centrado 17 w600).
          BitChordSettingsHeaderSliver(title: context.s.profile),
          // Aire entre el encabezado y el avatar (8, como en las
          // subpáginas de `_SubPage`).
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Row(
                children: <Widget>[
                  if (account.connected)
                    AccountAvatar(photoUrl: account.photoUrl, size: 72)
                  else
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const PocoyiIcon(
                        CupertinoIcons.person,
                        size: 36,
                        color: Colors.white,
                      ),
                    ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          displayName.isEmpty ? context.s.noName : displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          account.connected &&
                                  (account.handle?.trim().isNotEmpty ?? false)
                              ? account.handle!.trim()
                              : completed.isEmpty
                              ? context.s.noDownloadsProfile
                              : context.s.downloadedCount(completed.length),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!account.connected)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Material(
                  color: scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(
                    SettingsLayout.groupRadius,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: TextField(
                      controller: _nameController,
                      focusNode: _nameFocus,
                      textInputAction: TextInputAction.done,
                      textCapitalization: TextCapitalization.words,
                      onSubmitted: (_) {
                        ref
                            .read(profileNameProvider.notifier)
                            .set(_nameController.text);
                        _nameFocus.unfocus();
                      },
                      onTapOutside: (_) => _nameFocus.unfocus(),
                      decoration: InputDecoration(
                        labelText: context.s.profile,
                        hintText: context.s.yourName,
                        border: InputBorder.none,
                        suffixIcon: IconButton(
                          icon: const PocoyiIcon(CupertinoIcons.checkmark),
                          tooltip: context.s.save,
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            ref
                                .read(profileNameProvider.notifier)
                                .set(_nameController.text);
                            _nameFocus.unfocus();
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: SettingsSectionHeader(title: context.s.yourCollection),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Material(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(SettingsLayout.groupRadius),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Row(
                    children: <Widget>[
                      _StatCell(
                        value: '${completed.length}',
                        label: context.s.downloaded,
                      ),
                      _StatCell(value: '$artists', label: context.s.artists),
                      _StatCell(
                        value: '${inProgress.length}',
                        label: context.s.inProgress,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (completed.isNotEmpty) ...<Widget>[
            SliverToBoxAdapter(
              child: SettingsSectionHeader(title: context.s.recentDownloads),
            ),
            // Las descargas recientes van en tarjeta de grupo como
            // las demás filas (antes eran ListTiles sueltos a borde
            // de pantalla). El divisor usa indent 76 (16 de página
            // + portada 48 + gap 12): empieza donde empieza el
            // texto, no bajo la portada.
            SliverToBoxAdapter(
              child: SettingsGroupCard(
                dividerIndent: 76,
                children: <Widget>[
                  for (final item in completed.take(5))
                    _RecentDownloadRow(
                      download: item,
                      onTap: () => _playLocal(ref, item),
                    ),
                ],
              ),
            ),
          ],
          SliverToBoxAdapter(
            child: SettingsNote(
              text: account.connected
                  ? context.s.profileNoteConnected
                  : context.s.profileNote,
            ),
          ),
          const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
        ],
      ),
    );
  }

  void _playLocal(WidgetRef ref, DownloadEntity download) {
    final uri = download.fileUri ?? download.filePath;
    if (uri == null || uri.isEmpty) return;
    HapticFeedback.selectionClick();
    ref
        .read(hostChannelProvider)
        .playStream(
          MediaItem(
            id: 'local:${download.id}',
            title: download.title,
            channel: download.channel,
            thumbnailUrl: download.thumbnailUrl,
            webpageUrl: uri,
            isLocal: true,
          ),
        );
  }
}

/// Una cifra de la colección: número grande + etiqueta tenue.
class _StatCell extends StatelessWidget {
  const _StatCell({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Una descarga completada: portada 48 radio 8, título `bodyLarge`,
/// artista `bodySmall`. Es [SettingsRow] con la portada de leading
/// (el divisor del grupo usa indent 76 para ella).
class _RecentDownloadRow extends StatelessWidget {
  const _RecentDownloadRow({required this.download, required this.onTap});

  final DownloadEntity download;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SettingsRow(
      leading: RepaintBoundary(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 48,
            height: 48,
            color: theme.colorScheme.surfaceContainerHigh,
            child: CoverImage(
              url: download.thumbnailUrl,
              videoId: download.videoId,
              width: 48,
              height: 48,
            ),
          ),
        ),
      ),
      title: download.title,
      subtitle: download.channel,
      onTap: onTap,
    );
  }
}
