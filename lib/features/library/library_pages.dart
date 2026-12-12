import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/media.dart';
import '../../core/models/navigation_args.dart';
import '../../core/providers/providers.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/collection_chrome.dart';
import '../../widgets/cover_hero.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/song_actions.dart';
import '../../widgets/song_row.dart';

class _LibraryPageScaffold extends StatelessWidget {
  const _LibraryPageScaffold({
    required this.title,
    required this.children,
    this.action,
  });

  final String title;
  final List<Widget> children;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        scrollCacheExtent: const ScrollCacheExtent.pixels(600),
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                MediaQuery.paddingOf(context).top + 8,
                20,
                10,
              ),
              child: Row(
                children: <Widget>[
                  GlassCircleButton(
                    icon: CupertinoIcons.chevron_back,
                    tooltip: context.s.back,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontSize: 26, fontWeight: FontWeight.w800),
                    ),
                  ),
                  ?action,
                ],
              ),
            ),
          ),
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
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        children: <Widget>[
          Icon(
            CupertinoIcons.music_note_list,
            size: 52,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(hint, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

/// Mis listas: crear, abrir, reproducir/descargar desde su página.
class UserPlaylistsPage extends ConsumerWidget {
  const UserPlaylistsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(userLibraryProvider);
    return _LibraryPageScaffold(
      title: context.s.myPlaylists,
      action: GlassCircleButton(
        icon: CupertinoIcons.add,
        tooltip: context.s.createPlaylist,
        onPressed: () async {
          final name = await promptPlaylistName(context);
          if (name == null || !context.mounted) return;
          ref.read(userLibraryProvider.notifier).createPlaylist(name);
        },
      ),
      children: <Widget>[
        if (library.playlists.isEmpty)
          SliverToBoxAdapter(
            child: _EmptyLibrary(
              title: context.s.noPlaylistsYet,
              hint: context.s.noPlaylistsHint,
            ),
          )
        else
          SliverList.builder(
            itemCount: library.playlists.length,
            itemBuilder: (context, index) {
              final playlist = library.playlists[index];
              final item = MediaItem(
                id: playlist.id,
                title: playlist.name,
                channel: context.s.myPlaylists,
                thumbnailUrl: playlist.coverTrack?.thumbnailUrl,
                kind: 'playlist',
              );
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 6,
                ),
                leading: playlist.coverTrack == null
                    ? Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(CupertinoIcons.music_note_list),
                      )
                    : CoverHero(
                        tag: coverHeroTag('library-playlists:$index', item),
                        radius: 8,
                        otherRadius: 16,
                        imageUrl: playlist.coverTrack!.thumbnailUrl,
                        child: CoverImage.forItem(
                          playlist.coverTrack!,
                          width: 52,
                          height: 52,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                title: Text(
                  playlist.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(context.s.songCount(playlist.tracks.length)),
                trailing: Builder(
                  builder: (buttonContext) => IconButton(
                    icon: const Icon(CupertinoIcons.ellipsis),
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
                    heroFromRadius: 8,
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

/// Favoritos o lista de deseos guardados.
class SavedItemsPage extends ConsumerWidget {
  const SavedItemsPage({super.key, required this.wishlist});

  final bool wishlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(userLibraryProvider);
    final items = wishlist ? library.wishlist : library.favorites;
    return _LibraryPageScaffold(
      title: wishlist ? context.s.wishlist : context.s.favorites,
      children: <Widget>[
        if (items.isEmpty)
          SliverToBoxAdapter(
            child: _EmptyLibrary(
              title: context.s.nothingHereYet,
              hint: context.s.noPlaylistsHint,
            ),
          )
        else
          SliverList.builder(
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              final heroTag = coverHeroTag(
                'library-saved-${wishlist ? 'wishlist' : 'favorites'}:$index',
                item,
              );
              return SongRow(
                item: item,
                heroTag: item.browseId == null ? null : heroTag,
                queue: items.where((e) => e.browseId == null).toList(),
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
class LibraryArtistsPage extends ConsumerWidget {
  const LibraryArtistsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(userLibraryProvider);
    final downloads =
        ref.watch(downloadsProvider).value ?? const <DownloadEntity>[];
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
    return _LibraryPageScaffold(
      title: context.s.artists,
      children: <Widget>[
        if (artists.isEmpty)
          SliverToBoxAdapter(
            child: _EmptyLibrary(
              title: context.s.nothingHereYet,
              hint: context.s.noPlaylistsHint,
            ),
          )
        else
          SliverList.builder(
            itemCount: artists.length,
            itemBuilder: (context, index) {
              final artist = artists[index];
              final heroTag = coverHeroTag('library-artists:$index', artist);
              return SongRow(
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
              );
            },
          ),
      ],
    );
  }
}

/// Álbumes guardados + álbumes de las descargas.
class LibraryAlbumsPage extends ConsumerWidget {
  const LibraryAlbumsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(userLibraryProvider);
    final downloads =
        ref.watch(downloadsProvider).value ?? const <DownloadEntity>[];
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
    return _LibraryPageScaffold(
      title: context.s.albums,
      children: <Widget>[
        if (albums.isEmpty)
          SliverToBoxAdapter(
            child: _EmptyLibrary(
              title: context.s.nothingHereYet,
              hint: context.s.noPlaylistsHint,
            ),
          )
        else
          SliverList.builder(
            itemCount: albums.length,
            itemBuilder: (context, index) {
              final album = albums[index];
              final heroTag = coverHeroTag('library-albums:$index', album);
              return SongRow(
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
              );
            },
          ),
      ],
    );
  }
}

/// Canciones descargadas (Biblioteca → Canciones).
class LibrarySongsPage extends ConsumerWidget {
  const LibrarySongsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads =
        (ref.watch(downloadsProvider).value ?? const <DownloadEntity>[])
            .where((d) => d.status == 'COMPLETED')
            .toList();
    return _LibraryPageScaffold(
      title: context.s.songs,
      children: <Widget>[
        if (downloads.isEmpty)
          SliverToBoxAdapter(
            child: _EmptyLibrary(
              title: context.s.noDownloadsYet,
              hint: context.s.noDownloadsHint,
            ),
          )
        else
          SliverList.builder(
            itemCount: downloads.length,
            itemBuilder: (context, index) {
              final download = downloads[index];
              final item = download.toMediaItem();
              final heroTag = coverHeroTag('library-songs:$index', item);
              return SongRow(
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
              );
            },
          ),
      ],
    );
  }
}
