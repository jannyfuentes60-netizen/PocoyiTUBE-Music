import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/media.dart';
import '../../core/models/navigation_args.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/collection_chrome.dart';
import '../../widgets/cover_hero.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/list_filter.dart';
import '../../widgets/profile_glass_button.dart';
import '../../widgets/song_actions.dart';
import '../../widgets/song_row.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/pocoyi_icon.dart';

/// +137 Biblioteca Material agrupada: en Material cada fila de
/// lista va dentro de la tarjeta agrupada de radio grande
/// (primera/última redondean, divisor con sangría); en vidrio la
/// fila va tal cual, sin caja. La lista sigue perezosa.
Widget _maybeGrouped(
  BuildContext context, {
  required int index,
  required int count,
  required Widget child,
}) => isMaterialExpressive(context)
    ? MaterialGroupedRow(index: index, count: count, child: child)
    : child;

class _LibraryPageScaffold extends StatelessWidget {
  const _LibraryPageScaffold({
    required this.title,
    required this.children,
    this.action,
    this.onFilter,
    this.filterActive = false,
    this.filterSliver,
  });

  final String title;
  final List<Widget> children;
  final Widget? action;

  /// Lupa de filtrar (1.0.9+103) y su campo, en todas las listas
  /// de Biblioteca.
  final VoidCallback? onFilter;
  final bool filterActive;
  final Widget? filterSliver;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // 1.0.3: sin scrollCacheExtent inventado, como Mornye.
      // Regresar + acción (el + de Mis listas) pegados arriba
      // acompañando el scroll y convirtiéndose desde la personita,
      // igual que playlist/álbum/artista.
      body: CustomScrollView(
        slivers: <Widget>[
          DetailTopBarSliver(
            title: title,
            action: action,
            onFilter: onFilter,
            filterActive: filterActive,
          ),
          ?filterSliver,
          // +137 Material: aire antes de la primera tarjeta
          // agrupada; en vidrio la lista va pegada como siempre.
          if (isMaterialExpressive(context))
            const SliverToBoxAdapter(child: SizedBox(height: 10)),
          ...children,
          const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
        ],
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({required this.title, required this.hint});

  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final material = isMaterialExpressive(context);
    final content = Column(
      children: <Widget>[
        if (material)
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(36),
                topRight: Radius.circular(16),
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(36),
              ),
            ),
            child: Icon(
              Icons.library_music,
              size: 36,
              color: scheme.onPrimaryContainer,
            ),
          )
        else
          PocoyiIcon(
            CupertinoIcons.music_note_list,
            size: 52,
            color: scheme.onSurfaceVariant,
          ),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: material ? 22 : 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          hint,
          textAlign: TextAlign.center,
          style: material
              ? TextStyle(color: scheme.onSurfaceVariant, height: 1.4)
              : null,
        ),
      ],
    );
    // +137 Material: vacío dentro de tarjeta agrupada grande.
    if (material) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: MaterialGroupedBox(
          radius: 32,
          padding: const EdgeInsets.all(28),
          child: content,
        ),
      );
    }
    return Padding(padding: const EdgeInsets.all(28), child: content);
  }
}

/// Biblioteca > Playlists: las de tu cuenta de YouTube (crear ahí
/// mismo, llenar con recomendadas) y las locales de la app. Sobre
/// cualquiera trabaja el creador de transiciones (botón Mix).
class UserPlaylistsPage extends ConsumerStatefulWidget {
  const UserPlaylistsPage({super.key});

  @override
  ConsumerState<UserPlaylistsPage> createState() => _UserPlaylistsPageState();
}

class _UserPlaylistsPageState extends ConsumerState<UserPlaylistsPage>
    with ListFilterMixin<UserPlaylistsPage> {
  List<MediaItem>? _accountPlaylists;
  String? _accountError;
  bool _loadingAccount = true;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _loadAccount();
  }

  Future<void> _loadAccount() async {
    setState(() {
      _loadingAccount = true;
      _accountError = null;
    });
    final host = ref.read(hostChannelProvider);
    final playlists = await host.getAccountPlaylists();
    if (!mounted) return;
    setState(() {
      _loadingAccount = false;
      _accountPlaylists = playlists;
      _accountError = playlists == null
          ? (host.lastError ?? context.s.noPlaylistsHint)
          : null;
    });
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// Crear en la cuenta: nombre, y elegir si se llena con las
  /// recomendadas de la app (de Inicio, con tu cuenta) o vacía.
  Future<void> _createInAccount() async {
    if (_creating) return;
    final name = await promptPlaylistName(context);
    if (name == null || !mounted) return;
    final host = ref.read(hostChannelProvider);
    final sections = await ref
        .read(homeSectionsProvider.future)
        .catchError((_) => <HomeSection>[]);
    final recommended = <MediaItem>[];
    final seen = <String>{};
    for (final section in sections) {
      for (final item in section.items) {
        if (item.kind == 'song' && seen.add(item.id)) {
          recommended.add(item);
        }
        if (recommended.length >= 30) break;
      }
      if (recommended.length >= 30) break;
    }
    if (!mounted) return;
    List<MediaItem>? chosen;
    if (recommended.isNotEmpty) {
      chosen = await showModalBottomSheet<List<MediaItem>>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        builder: (sheetContext) =>
            _RecommendedPicker(songs: recommended, playlistName: name),
      );
      if (!mounted || chosen == null) return;
    }
    setState(() => _creating = true);
    final created = await host.createAccountPlaylist(
      name,
      videoIds: (chosen ?? const <MediaItem>[]).map((e) => e.id).toList(),
    );
    if (!mounted) return;
    setState(() => _creating = false);
    if (created == null) {
      _snack(host.lastError ?? context.s.noPlaylistsHint);
      return;
    }
    _snack(context.s.playlistCreated);
    await _loadAccount();
  }

  Widget _sectionHeader(String title) => Builder(
    builder: (context) {
      final material = isMaterialExpressive(context);
      return Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          material ? 22 : 18,
          20,
          material ? 12 : 6,
        ),
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              fontSize: material ? 21 : 18,
              fontWeight: FontWeight.w700,
              letterSpacing: material ? -0.2 : 0,
            ),
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(userLibraryProvider);
    final visibleAccount = filterMediaItems(
      _accountPlaylists ?? const <MediaItem>[],
      filterQuery,
    );
    final visibleLocal = filtering
        ? library.playlists
              .where(
                (playlist) =>
                    foldFilterText(playlist.name)
                        .contains(foldFilterText(filterQuery)),
              )
              .toList()
        : library.playlists;
    final material = isMaterialExpressive(context);
    return _LibraryPageScaffold(
      title: context.s.myPlaylists,
      onFilter: toggleListFilter,
      filterActive: filterOpen,
      filterSliver: listFilterSliver(),
      action: MorphingTopActionsFace(
        icons: const <IconData>[CupertinoIcons.add],
        child: GlassCircleButton(
          icon: CupertinoIcons.add,
          tooltip: context.s.createPlaylist,
          onPressed: _creating ? null : _createInAccount,
        ),
      ),
      children: <Widget>[
        SliverToBoxAdapter(child: _sectionHeader(context.s.playlistsInAccount)),
        if (_loadingAccount)
          SliverToBoxAdapter(
            child: material
                ? MaterialGroupedBox(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: <Widget>[
                        const SizedBox.square(
                          dimension: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                        const SizedBox(width: 14),
                        Text(context.s.loadingPlaylists),
                      ],
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: <Widget>[
                        const CupertinoActivityIndicator(),
                        const SizedBox(width: 12),
                        Text(context.s.loadingPlaylists),
                      ],
                    ),
                  ),
          )
        else if (_accountError != null)
          SliverToBoxAdapter(
            child: material
                ? MaterialGroupedBox(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(_accountError!),
                        const SizedBox(height: 14),
                        MaterialPillButton(
                          tonal: true,
                          icon: Icons.refresh,
                          label: context.s.retry,
                          onPressed: _loadAccount,
                        ),
                      ],
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(_accountError!),
                        TextButton(
                          onPressed: _loadAccount,
                          child: Text(context.s.retry),
                        ),
                      ],
                    ),
                  ),
          )
        else
          SliverFixedExtentList.builder(
            itemExtent: SongRow.height,
            addAutomaticKeepAlives: false,
            itemCount: visibleAccount.length,
            itemBuilder: (context, index) {
              final playlist = visibleAccount[index];
              return _maybeGrouped(
                context,
                index: index,
                count: visibleAccount.length,
                child: ListTile(
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: material ? 16 : 20,
                    vertical: 7,
                  ),
                  leading: CoverImage.forItem(
                    playlist,
                    width: 56,
                    height: 56,
                    borderRadius: BorderRadius.circular(material ? 18 : 10),
                  ),
                  title: Text(
                    playlist.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    playlist.channel.isEmpty ? 'YouTube' : playlist.channel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Builder(
                    builder: (buttonContext) => IconButton(
                      icon: PocoyiIcon(
                        material ? Icons.more_vert : CupertinoIcons.ellipsis,
                      ),
                      tooltip: context.s.moreOptions,
                      onPressed: () {
                        final box = buttonContext.findRenderObject();
                        final anchor = box is RenderBox
                            ? box.localToGlobal(box.size.center(Offset.zero))
                            : const Offset(320, 200);
                        showCollectionContextMenu(
                          context,
                          ref,
                          playlist,
                          anchor: anchor,
                        );
                      },
                    ),
                  ),
                  onTap: () => context.push(
                    '/collection',
                    extra: CollectionPageArgs(item: playlist),
                  ),
                ),
              );
            },
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, material ? 16 : 8, 20, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: material
                  ? MaterialPillButton(
                      icon: Icons.add,
                      label: context.s.createPlaylistInAccount,
                      onPressed: _creating ? null : _createInAccount,
                    )
                  : FilledButton.icon(
                      onPressed: _creating ? null : _createInAccount,
                      icon: const PocoyiIcon(CupertinoIcons.add),
                      label: Text(context.s.createPlaylistInAccount),
                    ),
            ),
          ),
        ),
        SliverToBoxAdapter(child: _sectionHeader(context.s.playlistsLocal)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: material
                  ? MaterialPillButton(
                      tonal: true,
                      icon: Icons.add,
                      label: context.s.createPlaylist,
                      onPressed: () async {
                        final name = await promptPlaylistName(context);
                        if (name == null || !context.mounted) return;
                        ref
                            .read(userLibraryProvider.notifier)
                            .createPlaylist(name);
                      },
                    )
                  : OutlinedButton.icon(
                      onPressed: () async {
                        final name = await promptPlaylistName(context);
                        if (name == null || !context.mounted) return;
                        ref
                            .read(userLibraryProvider.notifier)
                            .createPlaylist(name);
                      },
                      icon: const PocoyiIcon(CupertinoIcons.add),
                      label: Text(context.s.createPlaylist),
                    ),
            ),
          ),
        ),
        if (filtering && visibleAccount.isEmpty && visibleLocal.isEmpty)
          SliverToBoxAdapter(
            child: ListFilterEmpty(
              query: filterQuery,
              onClear: clearListFilter,
            ),
          )
        else if (visibleLocal.isEmpty && !filtering)
          SliverToBoxAdapter(
            child: _EmptyLibrary(
              title: context.s.noPlaylistsYet,
              hint: context.s.noPlaylistsHint,
            ),
          )
        else
          SliverFixedExtentList.builder(
            itemExtent: SongRow.height,
            addAutomaticKeepAlives: false,
            itemCount: visibleLocal.length,
            itemBuilder: (context, index) {
              final playlist = visibleLocal[index];
              final item = MediaItem(
                id: playlist.id,
                title: playlist.name,
                channel: context.s.myPlaylists,
                thumbnailUrl: playlist.coverTrack?.thumbnailUrl,
                kind: 'playlist',
              );
              return _maybeGrouped(
                context,
                index: index,
                count: visibleLocal.length,
                child: ListTile(
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: material ? 16 : 20,
                    vertical: 7,
                  ),
                  leading: playlist.coverTrack == null
                      ? Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: material
                                ? Theme.of(context).colorScheme.primaryContainer
                                : Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(
                              material ? 18 : 10,
                            ),
                          ),
                          child: PocoyiIcon(
                            material
                                ? Icons.library_music
                                : CupertinoIcons.music_note_list,
                            color: material
                                ? Theme.of(context)
                                      .colorScheme
                                      .onPrimaryContainer
                                : null,
                          ),
                        )
                      : CoverHero(
                          tag: coverHeroTag('library-playlists:$index', item),
                          radius: material ? 18 : 10,
                          otherRadius: 18,
                          imageUrl: playlist.coverTrack!.thumbnailUrl,
                          child: CoverImage.forItem(
                            playlist.coverTrack!,
                            width: 56,
                            height: 56,
                            borderRadius: BorderRadius.circular(
                              material ? 18 : 10,
                            ),
                          ),
                        ),
                  title: Text(
                    playlist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(context.s.songCount(playlist.tracks.length)),
                  trailing: Builder(
                    builder: (buttonContext) => IconButton(
                      icon: PocoyiIcon(
                        material ? Icons.more_vert : CupertinoIcons.ellipsis,
                      ),
                      tooltip: context.s.moreOptions,
                      onPressed: () {
                        final box = buttonContext.findRenderObject();
                        final anchor = box is RenderBox
                            ? box.localToGlobal(box.size.center(Offset.zero))
                            : const Offset(320, 200);
                        showCollectionContextMenu(
                          context,
                          ref,
                          item,
                          anchor: anchor,
                          tracks: playlist.tracks,
                          extraActions: <SongMenuExtraAction>[
                            SongMenuExtraAction(
                              icon: CupertinoIcons.pencil,
                              label: context.s.renamePlaylist,
                              onPressed: () async {
                                final name = await promptPlaylistName(
                                  context,
                                  initial: playlist.name,
                                  rename: true,
                                );
                                if (name == null) return;
                                ref
                                    .read(userLibraryProvider.notifier)
                                    .renamePlaylist(playlist.id, name);
                              },
                            ),
                            SongMenuExtraAction(
                              icon: CupertinoIcons.trash,
                              label: context.s.deletePlaylist,
                              destructive: true,
                              onPressed: () => ref
                                  .read(userLibraryProvider.notifier)
                                  .deletePlaylist(playlist.id),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  onTap: () => context.push(
                    '/collection',
                    extra: CollectionPageArgs(
                      item: item,
                      tracks: playlist.tracks,
                      userPlaylistId: playlist.id,
                      heroTag: playlist.coverTrack == null
                          ? null
                          : coverHeroTag('library-playlists:$index', item),
                      heroFromRadius: material ? 18 : 8,
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

/// Elegir recomendadas para llenar la playlist nueva de la cuenta.
class _RecommendedPicker extends StatefulWidget {
  const _RecommendedPicker({required this.songs, required this.playlistName});

  final List<MediaItem> songs;
  final String playlistName;

  @override
  State<_RecommendedPicker> createState() => _RecommendedPickerState();
}

class _RecommendedPickerState extends State<_RecommendedPicker> {
  late final Set<String> _selected = widget.songs
      .take(10)
      .map((e) => e.id)
      .toSet();

  @override
  Widget build(BuildContext context) {
    final material = isMaterialExpressive(context);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  context.s.fillWithRecommended,
                  style: TextStyle(
                    fontSize: material ? 23 : 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${context.s.recommendedSongs} • ${widget.playlistName}',
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                addAutomaticKeepAlives: false,
                padding: EdgeInsets.only(
                  top: material ? 4 : 0,
                  bottom: material ? 12 : 0,
                ),
                itemExtent: 72,
                itemCount: widget.songs.length,
                itemBuilder: (context, index) {
                  final song = widget.songs[index];
                  final checked = _selected.contains(song.id);
                  return _maybeGrouped(
                    context,
                    index: index,
                    count: widget.songs.length,
                    child: CheckboxListTile(
                      value: checked,
                      onChanged: (_) => setState(() {
                        if (checked) {
                          _selected.remove(song.id);
                        } else {
                          _selected.add(song.id);
                        }
                      }),
                      secondary: CoverImage.forItem(
                        song,
                        width: 44,
                        height: 44,
                        borderRadius: BorderRadius.circular(material ? 14 : 6),
                      ),
                      title: Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        song.channel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: material
                        ? MaterialPillButton(
                            tonal: true,
                            label: context.s.createEmpty,
                            onPressed: () =>
                                Navigator.of(context).pop(<MediaItem>[]),
                          )
                        : OutlinedButton(
                            onPressed: () =>
                                Navigator.of(context).pop(<MediaItem>[]),
                            child: Text(context.s.createEmpty),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: material
                        ? MaterialPillButton(
                            label:
                                '${context.s.createPlaylist} (${_selected.length})',
                            onPressed: () => Navigator.of(context).pop(
                              widget.songs
                                  .where((e) => _selected.contains(e.id))
                                  .toList(),
                            ),
                          )
                        : FilledButton(
                            onPressed: () => Navigator.of(context).pop(
                              widget.songs
                                  .where((e) => _selected.contains(e.id))
                                  .toList(),
                            ),
                            child: Text(
                              '${context.s.createPlaylist} (${_selected.length})',
                            ),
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

/// Favoritos o lista de deseos guardados.
class SavedItemsPage extends ConsumerStatefulWidget {
  const SavedItemsPage({super.key, required this.wishlist});

  final bool wishlist;

  @override
  ConsumerState<SavedItemsPage> createState() => _SavedItemsPageState();
}

class _SavedItemsPageState extends ConsumerState<SavedItemsPage>
    with ListFilterMixin<SavedItemsPage> {
  @override
  Widget build(BuildContext context) {
    final wishlist = widget.wishlist;
    final library = ref.watch(userLibraryProvider);
    final items = wishlist ? library.wishlist : library.favorites;
    final visible = filterMediaItems(items, filterQuery);
    // 1.0.8+92: la cola se calcula UNA vez; antes cada fila visible
    // hacía where+toList sobre toda la lista (O(n²) al deslizar).
    final songQueue = items.where((e) => e.browseId == null).toList();
    return _LibraryPageScaffold(
      title: wishlist ? context.s.wishlist : context.s.favorites,
      onFilter: toggleListFilter,
      filterActive: filterOpen,
      filterSliver: listFilterSliver(),
      children: <Widget>[
        if (filtering && visible.isEmpty)
          SliverToBoxAdapter(
            child: ListFilterEmpty(
              query: filterQuery,
              onClear: clearListFilter,
            ),
          )
        else if (items.isEmpty)
          SliverToBoxAdapter(
            child: _EmptyLibrary(
              title: context.s.nothingHereYet,
              hint: context.s.noPlaylistsHint,
            ),
          )
        else
          SliverFixedExtentList.builder(
            itemExtent: SongRow.height,
            addAutomaticKeepAlives: false,
            itemCount: visible.length,
            itemBuilder: (context, index) {
              final item = visible[index];
              final heroTag = coverHeroTag(
                'library-saved-${wishlist ? 'wishlist' : 'favorites'}:$index',
                item,
              );
              return _maybeGrouped(
                context,
                index: index,
                count: visible.length,
                child: SongRow(
                  key: ValueKey(
                    'saved-${wishlist ? 'w' : 'f'}-${item.browseId ?? item.id}-$index',
                  ),
                  item: item,
                  heroTag: item.browseId == null ? null : heroTag,
                  queue: songQueue,
                  subtitle: item.isArtist
                      ? context.s.artist
                      : item.isAlbum
                      ? (item.year == null
                            ? item.channel
                            : '${item.channel} • ${item.year}')
                      : item.channel,
                  onTap: () => openMediaItem(
                    context,
                    ref,
                    item,
                    queue: items,
                    heroTag: heroTag,
                    heroFromRadius: item.isArtist ? 26 : 8,
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

/// Artistas de la biblioteca: favoritos/deseos + artistas de las
/// descargas. Al tocar uno sin browseId se resuelve el artista
/// registrado por nombre exacto.
class LibraryArtistsPage extends ConsumerStatefulWidget {
  const LibraryArtistsPage({super.key});

  @override
  ConsumerState<LibraryArtistsPage> createState() => _LibraryArtistsPageState();
}

class _LibraryArtistsPageState extends ConsumerState<LibraryArtistsPage>
    with ListFilterMixin<LibraryArtistsPage> {
  @override
  Widget build(BuildContext context) {
    final library = ref.watch(userLibraryProvider);
    final downloads = ref.watch(downloadCatalogProvider);
    final byName = <String, MediaItem>{};
    for (final item in <MediaItem>[...library.favorites, ...library.wishlist]) {
      if (item.isArtist) byName[item.title.toLowerCase()] = item;
    }
    for (final download in downloads) {
      final name = download.channel.trim();
      if (name.isEmpty) continue;
      byName.putIfAbsent(
        name.toLowerCase(),
        () => MediaItem(
          id: download.artistBrowseId ?? 'artist:$name',
          title: name,
          channel: context.s.artist,
          thumbnailUrl: download.thumbnailUrl,
          browseId: download.artistBrowseId,
          kind: 'artist',
          pageType: download.artistBrowseId == null
              ? null
              : 'MUSIC_PAGE_TYPE_ARTIST',
        ),
      );
    }
    final artists = byName.values.toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final visible = filterMediaItems(artists, filterQuery);
    return _LibraryPageScaffold(
      title: context.s.artists,
      onFilter: toggleListFilter,
      filterActive: filterOpen,
      filterSliver: listFilterSliver(),
      children: <Widget>[
        if (filtering && visible.isEmpty)
          SliverToBoxAdapter(
            child: ListFilterEmpty(
              query: filterQuery,
              onClear: clearListFilter,
            ),
          )
        else if (artists.isEmpty)
          SliverToBoxAdapter(
            child: _EmptyLibrary(
              title: context.s.nothingHereYet,
              hint: context.s.noPlaylistsHint,
            ),
          )
        else
          SliverFixedExtentList.builder(
            itemExtent: SongRow.height,
            addAutomaticKeepAlives: false,
            itemCount: visible.length,
            itemBuilder: (context, index) {
              final artist = visible[index];
              final heroTag = coverHeroTag('library-artists:$index', artist);
              return _maybeGrouped(
                context,
                index: index,
                count: visible.length,
                child: SongRow(
                  item: artist,
                  heroTag: artist.browseId == null ? null : heroTag,
                  subtitle: context.s.artist,
                  showMenu: artist.browseId != null,
                  onTap: () {
                    if (artist.browseId != null) {
                      openMediaItem(
                        context,
                        ref,
                        artist,
                        heroTag: heroTag,
                        heroFromRadius: 26,
                      );
                    } else {
                      unawaited(
                        openArtistForSong(
                          context,
                          ref,
                          artist.copyWith(channel: artist.title),
                        ),
                      );
                    }
                  },
                ),
              );
            },
          ),
      ],
    );
  }
}

/// Álbumes guardados + álbumes de las descargas.
class LibraryAlbumsPage extends ConsumerStatefulWidget {
  const LibraryAlbumsPage({super.key});

  @override
  ConsumerState<LibraryAlbumsPage> createState() => _LibraryAlbumsPageState();
}

class _LibraryAlbumsPageState extends ConsumerState<LibraryAlbumsPage>
    with ListFilterMixin<LibraryAlbumsPage> {
  @override
  Widget build(BuildContext context) {
    final library = ref.watch(userLibraryProvider);
    final downloads = ref.watch(downloadCatalogProvider);
    final byKey = <String, MediaItem>{};
    for (final item in <MediaItem>[...library.favorites, ...library.wishlist]) {
      if (item.isAlbum) byKey[item.browseId ?? item.id] = item;
    }
    for (final download in downloads) {
      final albumTitle = download.albumTitle?.trim();
      if (albumTitle == null || albumTitle.isEmpty) continue;
      final key = download.albumBrowseId ?? albumTitle.toLowerCase();
      byKey.putIfAbsent(
        key,
        () => MediaItem(
          id: download.albumBrowseId ?? 'album:$albumTitle',
          title: albumTitle,
          channel: download.channel,
          thumbnailUrl: download.thumbnailUrl,
          browseId: download.albumBrowseId,
          explicit: download.explicit,
          kind: 'album',
          pageType: download.albumBrowseId == null
              ? null
              : 'MUSIC_PAGE_TYPE_ALBUM',
          artistBrowseId: download.artistBrowseId,
          albumBrowseId: download.albumBrowseId,
          albumTitle: albumTitle,
        ),
      );
    }
    final albums = byKey.values.toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final visible = filterMediaItems(albums, filterQuery);
    return _LibraryPageScaffold(
      title: context.s.albums,
      onFilter: toggleListFilter,
      filterActive: filterOpen,
      filterSliver: listFilterSliver(),
      children: <Widget>[
        if (filtering && visible.isEmpty)
          SliverToBoxAdapter(
            child: ListFilterEmpty(
              query: filterQuery,
              onClear: clearListFilter,
            ),
          )
        else if (albums.isEmpty)
          SliverToBoxAdapter(
            child: _EmptyLibrary(
              title: context.s.nothingHereYet,
              hint: context.s.noPlaylistsHint,
            ),
          )
        else
          SliverFixedExtentList.builder(
            itemExtent: SongRow.height,
            addAutomaticKeepAlives: false,
            itemCount: visible.length,
            itemBuilder: (context, index) {
              final album = visible[index];
              final heroTag = coverHeroTag('library-albums:$index', album);
              return _maybeGrouped(
                context,
                index: index,
                count: visible.length,
                child: SongRow(
                  item: album,
                  heroTag: album.browseId == null ? null : heroTag,
                  subtitle: album.year == null
                      ? album.channel
                      : '${album.channel} • ${album.year}',
                  onTap: () {
                    if (album.browseId != null) {
                      openMediaItem(
                        context,
                        ref,
                        album,
                        heroTag: heroTag,
                        heroFromRadius: 8,
                      );
                    } else {
                      unawaited(openAlbumForSong(context, ref, album));
                    }
                  },
                ),
              );
            },
          ),
      ],
    );
  }
}

/// Canciones descargadas (Biblioteca → Canciones).
class LibrarySongsPage extends ConsumerStatefulWidget {
  const LibrarySongsPage({super.key});

  @override
  ConsumerState<LibrarySongsPage> createState() => _LibrarySongsPageState();
}

class _LibrarySongsPageState extends ConsumerState<LibrarySongsPage>
    with ListFilterMixin<LibrarySongsPage> {
  @override
  Widget build(BuildContext context) {
    final downloads = (ref.watch(downloadCatalogProvider))
        .where((d) => d.status == 'COMPLETED')
        .toList();
    final visible = filtering
        ? downloads
              .where((d) => mediaMatchesFilter(d.toMediaItem(), filterQuery))
              .toList()
        : downloads;
    return _LibraryPageScaffold(
      title: context.s.songs,
      onFilter: toggleListFilter,
      filterActive: filterOpen,
      filterSliver: listFilterSliver(),
      children: <Widget>[
        if (filtering && visible.isEmpty)
          SliverToBoxAdapter(
            child: ListFilterEmpty(
              query: filterQuery,
              onClear: clearListFilter,
            ),
          )
        else if (downloads.isEmpty)
          SliverToBoxAdapter(
            child: _EmptyLibrary(
              title: context.s.noDownloadsYet,
              hint: context.s.noDownloadsHint,
            ),
          )
        else
          SliverFixedExtentList.builder(
            itemExtent: SongRow.height,
            addAutomaticKeepAlives: false,
            itemCount: visible.length,
            itemBuilder: (context, index) {
              final download = visible[index];
              final item = download.toMediaItem();
              final heroTag = coverHeroTag('library-songs:$index', item);
              return _maybeGrouped(
                context,
                index: index,
                count: visible.length,
                child: SongRow(
                  item: item,
                  heroTag: heroTag,
                  onTap: () => context.push(
                    '/library-song',
                    extra: LibrarySongArgs(
                      downloadId: download.id,
                      heroTag: heroTag,
                      heroFromRadius: 8,
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
