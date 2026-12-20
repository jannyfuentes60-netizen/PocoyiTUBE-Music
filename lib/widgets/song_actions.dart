import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/channels/host_channel.dart';
import '../core/l10n/app_strings.dart';
import '../core/models/media.dart';
import '../core/models/navigation_args.dart';
import '../core/providers/providers.dart';
import '../features/downloads/download_sheet.dart';
import 'cover_image.dart';
import 'mornye_menu.dart';
import 'mornye_sheet.dart';
import 'pocoyi_icon.dart';

/// Acción extra al final del menú (p. ej. quitar de esta lista).
class SongMenuExtraAction {
  const SongMenuExtraAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool destructive;
}

void _snack(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// Abre lo que sea el ítem: artista registrado, álbum, playlist o
/// canción. Un perfil/canal cualquiera no se abre como artista.
void openMediaItem(
  BuildContext context,
  WidgetRef ref,
  MediaItem item, {
  List<MediaItem>? queue,
  bool fromSearch = false,
  bool orderedCollection = false,
  String? heroTag,
  double? heroFromRadius,
}) {
  if (item.isArtist && item.browseId != null) {
    context.push(
      '/artist',
      extra: ArtistPageArgs(
        item: item,
        heroTag: heroTag,
        heroFromRadius: heroFromRadius,
      ),
    );
    return;
  }
  if (item.isArtist) {
    // Artista sin browseId (descargas, biblioteca local): se
    // resuelve por nombre en YouTube Music en vez de no abrir.
    unawaited(
      openArtistForSong(context, ref, item.copyWith(channel: item.title)),
    );
    return;
  }
  if ((item.isAlbum || item.isPlaylist) && item.browseId != null) {
    context.push(
      '/collection',
      extra: CollectionPageArgs(
        item: item,
        heroTag: heroTag,
        heroFromRadius: heroFromRadius,
      ),
    );
    return;
  }
  if (item.browseId != null) {
    _snack(context, context.s.unavailable);
    return;
  }
  if (item.id.startsWith('deezer:')) {
    showDownloadSheet(context, ref, track: item);
    return;
  }
  ref
      .read(hostChannelProvider)
      .playStream(
        item,
        isVideo: item.isVideo,
        queue: queue ?? const <MediaItem>[],
        fromSearch: fromSearch,
        orderedCollection: orderedCollection,
      );
}

/// Tipo real de la colección de una rola, ya confirmado
/// (album/single/ep) por browseId o título+artista. La metadata de
/// la rola no dice si su colección es single o álbum: se confirma
/// con la búsqueda real y se cachea, sin inventar el tipo.
final Map<String, String> _albumKindCache = <String, String>{};
bool _openingAlbum = false;

String _albumCacheKey(MediaItem item) =>
    item.albumBrowseId ?? '${item.channel}|${item.albumTitle ?? item.title}';

String? knownAlbumKind(MediaItem item) {
  if (item.isAlbum) return item.kind;
  return _albumKindCache[_albumCacheKey(item)];
}

String goToAlbumLabel(AppStrings strings, MediaItem item) =>
    switch (knownAlbumKind(item)) {
      'single' => strings.goToSingle,
      'ep' => strings.goToEp,
      _ => strings.goToAlbum,
    };

/// Acción "Ir al álbum/single/EP" para menús de rola y reproductor
/// (1.0.9+100): la etiqueta arranca con lo conocido y se corrige
/// en vivo cuando la búsqueda confirma el tipo real, sin retrasar
/// la apertura del menú ni bloquear toques si no encuentra nada.
MornyeMenuAction goToAlbumAction(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
) {
  final strings = context.s;
  final label = ValueNotifier<String>(goToAlbumLabel(strings, item));
  if (knownAlbumKind(item) == null) {
    unawaited(() async {
      final kind = await _resolveAlbumKind(ref, item);
      if (kind == null) return;
      label.value = switch (kind) {
        'single' => strings.goToSingle,
        'ep' => strings.goToEp,
        _ => strings.goToAlbum,
      };
    }());
  }
  return MornyeMenuAction(
    icon: CupertinoIcons.square_stack,
    label: label.value,
    labelListenable: label,
    onPressed: () => unawaited(openAlbumForSong(context, ref, item)),
  );
}

Future<String?> _resolveAlbumKind(WidgetRef ref, MediaItem item) async {
  try {
    final album = await _findAlbumForSong(ref, item).timeout(
      const Duration(seconds: 6),
    );
    if (album == null) return null;
    _albumKindCache[_albumCacheKey(item)] = album.kind;
    return album.kind;
  } catch (_) {
    return null;
  }
}

/// Busca la colección real de la rola: primero por browseId, luego
/// título de álbum exacto (normalizado) y artista compatible.
/// Nunca la primera a ciegas: abrir la colección equivocada era
/// parte del bug.
Future<MediaItem?> _findAlbumForSong(WidgetRef ref, MediaItem item) async {
  final query = '${item.channel} ${item.albumTitle ?? item.title}'.trim();
  final results = await ref
      .read(hostChannelProvider)
      .searchYtmusicCategorized(query);
  final candidates = results.albums
      .where((c) => c.browseId != null && c.browseId!.isNotEmpty)
      .toList();
  if (candidates.isEmpty) return null;
  for (final candidate in candidates) {
    if (item.albumBrowseId != null &&
        candidate.browseId == item.albumBrowseId) {
      return candidate;
    }
  }
  final wantedTitle = normalizedArtistKey(item.albumTitle ?? item.title);
  final wantedChannel = normalizedArtistKey(item.channel);
  for (final candidate in candidates) {
    if (normalizedArtistKey(candidate.title) != wantedTitle) continue;
    final candidateChannel = normalizedArtistKey(candidate.channel);
    if (wantedChannel.isEmpty ||
        candidateChannel.isEmpty ||
        candidateChannel.contains(wantedChannel) ||
        wantedChannel.contains(candidateChannel)) {
      return candidate;
    }
  }
  return null;
}

Future<void> openAlbumForSong(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
) async {
  // 1.0.9+100: sin doble apertura y sin excepciones sin atrapar.
  // Antes la búsqueda sin timeout ni try/catch podía colgar o
  // tronar en silencio y ningún botón respondía después.
  if (_openingAlbum) return;
  _openingAlbum = true;
  try {
    final albumId = item.albumBrowseId;
    if (albumId != null && albumId.isNotEmpty) {
      if (!context.mounted) return;
      context.push(
        '/collection',
        extra: CollectionPageArgs(
          item: MediaItem(
            id: albumId,
            title: item.albumTitle ?? item.title,
            channel: item.channel,
            thumbnailUrl: item.thumbnailUrl,
            browseId: albumId,
            explicit: item.explicit,
            kind: knownAlbumKind(item) ?? 'album',
            pageType: 'MUSIC_PAGE_TYPE_ALBUM',
            artistBrowseId: item.artistBrowseId,
          ),
        ),
      );
      return;
    }
    MediaItem? album;
    try {
      album = await _findAlbumForSong(ref, item).timeout(
        const Duration(seconds: 12),
      );
    } catch (_) {
      album = null;
    }
    if (!context.mounted) return;
    if (album == null) {
      // No se encontró: error visible y la app sigue usable, sin
      // capa fantasma bloqueando toques.
      _snack(context, context.s.couldNotOpenAlbum);
      return;
    }
    _albumKindCache[_albumCacheKey(item)] = album.kind;
    context.push('/collection', extra: CollectionPageArgs(item: album));
  } catch (_) {
    if (context.mounted) _snack(context, context.s.couldNotOpenAlbum);
  } finally {
    _openingAlbum = false;
  }
}

/// Variantes del nombre para resolver el artista: sin "- Topic"
/// ni "VEVO", el nombre completo y cada colaborador por separado
/// ("El Malilla, Gitana" → también "El Malilla" y "Gitana").
List<String> artistNameVariants(String raw) {
  var name = raw.trim();
  name = name.replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '');
  name = name.replaceAll(RegExp(r'\s*VEVO$', caseSensitive: false), '');
  final parts = name
      .split(
        RegExp(
          r'\s*,\s*|\s+&\s+|\s+feat\.?\s+|\s+ft\.?\s+|\s+x\s+|\s+con\s+',
          caseSensitive: false,
        ),
      )
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty);
  return <String>{name.trim(), ...parts}.where((n) => n.isNotEmpty).toList();
}

/// Clave de comparación de nombres: minúsculas, sin acentos ni
/// puntuación.
String normalizedArtistKey(String raw) {
  const accents = <String, String>{
    'á': 'a',
    'é': 'e',
    'í': 'i',
    'ó': 'o',
    'ú': 'u',
    'ü': 'u',
    'ñ': 'n',
    'à': 'a',
    'è': 'e',
    'ì': 'i',
    'ò': 'o',
    'ù': 'u',
    'ä': 'a',
    'ë': 'e',
    'ï': 'i',
    'ö': 'o',
    'ç': 'c',
  };
  final lower = raw.toLowerCase();
  final buffer = StringBuffer();
  for (final ch in lower.split('')) {
    buffer.write(accents[ch] ?? ch);
  }
  return buffer
      .toString()
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Elige el artista registrado que corresponde al nombre entre los
/// candidatos de búsqueda: igualdad normalizada, o uno contiene al
/// otro con largo parecido ("Dani Flow" vs "Dani Flow Oficial" no
/// entra si difiere mucho). Nunca un canal sin browseId.
MediaItem? pickArtistCandidate(List<MediaItem> candidates, String name) {
  final key = normalizedArtistKey(name);
  if (key.isEmpty) return null;
  final registered = candidates
      .where(
        (c) =>
            c.isArtist &&
            c.browseId != null &&
            c.browseId!.isNotEmpty &&
            c.pageType == 'MUSIC_PAGE_TYPE_ARTIST',
      )
      .toList();
  for (final candidate in registered) {
    if (normalizedArtistKey(candidate.title) == key) return candidate;
  }
  for (final candidate in registered) {
    final candidateKey = normalizedArtistKey(candidate.title);
    final shorter = key.length < candidateKey.length ? key : candidateKey;
    final longer = key.length < candidateKey.length ? candidateKey : key;
    if (shorter.length >= 4 &&
        longer.startsWith(shorter) &&
        longer.length - shorter.length <= 4) {
      return candidate;
    }
  }
  return null;
}

/// Abre el perfil de UN artista específico (1.0.9+100): con su
/// browseId directo, o resolviendo solo ese nombre. Error visible
/// sin congelar botones si no se encuentra.
Future<void> openSpecificArtist(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
  ArtistRef artist,
) async {
  final browseId = artist.browseId;
  if (browseId != null && browseId.isNotEmpty) {
    if (!context.mounted) return;
    context.push(
      '/artist',
      extra: ArtistPageArgs(
        item: MediaItem(
          id: browseId,
          title: artist.name,
          channel: context.s.artist,
          browseId: browseId,
          kind: 'artist',
          pageType: 'MUSIC_PAGE_TYPE_ARTIST',
        ),
      ),
    );
    return;
  }
  try {
    final host = ref.read(hostChannelProvider);
    final resolved = await resolveArtistItem(
      host,
      item.copyWith(channel: artist.name),
    ).timeout(const Duration(seconds: 12));
    if (!context.mounted) return;
    if (resolved == null || (resolved.browseId?.isEmpty ?? true)) {
      _snack(context, context.s.couldNotOpenArtist);
      return;
    }
    context.push('/artist', extra: ArtistPageArgs(item: resolved));
  } catch (_) {
    if (context.mounted) _snack(context, context.s.couldNotOpenArtist);
  }
}

/// Acción "Ir al artista": con varios artistas abre la elección
/// (cada uno a su perfil), no siempre el primero.
MornyeMenuAction goToArtistAction(
  BuildContext context,
  WidgetRef ref,
  MediaItem item, {
  void Function(ArtistRef artist)? onPick,
}) {
  return MornyeMenuAction(
    icon: CupertinoIcons.mic,
    label: context.s.goToArtist,
    disclosure: item.displayArtists.length > 1,
    onPressed: () {
      final artists = item.displayArtists;
      if (artists.length <= 1) {
        if (onPick != null && artists.isNotEmpty) {
          onPick(artists.first);
        } else {
          unawaited(openArtistForSong(context, ref, item));
        }
        return;
      }
      unawaited(
        showMornyeSheet<void>(
          context,
          glassEnabled: ref.read(glassActuallyEnabledProvider),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final artist in artists)
                MornyeMenuRow(
                  icon: CupertinoIcons.mic,
                  label: artist.name,
                  onTap: () {
                    Navigator.of(context).pop();
                    if (onPick != null) {
                      onPick(artist);
                    } else {
                      unawaited(
                        openSpecificArtist(context, ref, item, artist),
                      );
                    }
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> openArtistForSong(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
) async {
  final artistId =
      item.artistBrowseId ?? (item.isArtist ? item.browseId : null);
  if (artistId != null && artistId.isNotEmpty) {
    if (!context.mounted) return;
    context.push(
      '/artist',
      extra: ArtistPageArgs(
        item: MediaItem(
          id: artistId,
          title: item.isArtist ? item.title : item.channel,
          channel: context.s.artist,
          thumbnailUrl: item.isArtist ? item.thumbnailUrl : null,
          browseId: artistId,
          kind: 'artist',
          pageType: 'MUSIC_PAGE_TYPE_ARTIST',
        ),
      ),
    );
    return;
  }
  final host = ref.read(hostChannelProvider);
  final artist = await resolveArtistItem(host, item);
  if (!context.mounted) return;
  if (artist == null || (artist.browseId?.isEmpty ?? true)) {
    _snack(context, context.s.couldNotOpenArtist);
    return;
  }
  context.push('/artist', extra: ArtistPageArgs(item: artist));
}

/// Busca el artista registrado de una rola sin navegar: variantes
/// del nombre, match exacto del host y respaldo con búsqueda
/// categorizada + match normalizado. Null si no se encontró.
Future<MediaItem?> resolveArtistItem(HostChannel host, MediaItem item) async {
  final names = artistNameVariants(
    item.channel.trim().isNotEmpty ? item.channel : item.title,
  );
  for (final name in names) {
    final artist = await host.resolveArtist(name);
    if (artist != null) return artist;
  }
  for (final name in names.take(3)) {
    final results = await host.searchYtmusicCategorized(name);
    final artist = pickArtistCandidate(results.artists, name);
    if (artist != null) return artist;
  }
  return null;
}

Future<String?> resolveYoutubeMusicLink(WidgetRef ref, MediaItem item) async {
  final direct = item.youtubeMusicUrl;
  if (direct != null) return direct;
  if (item.id.startsWith('deezer:') || item.isSong) {
    final results = await ref
        .read(hostChannelProvider)
        .searchYtmusicCategorized('${item.title} ${item.channel}'.trim());
    if (results.songs.isNotEmpty) return results.songs.first.youtubeMusicUrl;
  }
  return null;
}

Future<void> shareMediaItem(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
) async {
  final link = await resolveYoutubeMusicLink(ref, item);
  final heading = item.channel.isEmpty
      ? item.title
      : '${item.title} - ${item.channel}';
  final text = link == null ? heading : '$heading\n$link';
  final shared = await ref
      .read(hostChannelProvider)
      .shareText(text, title: item.title);
  if (!context.mounted || shared) return;
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  _snack(context, link == null ? context.s.shareFailed : context.s.linkCopied);
}

Future<void> _copy(BuildContext context, String text, String message) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  _snack(context, message);
}

/// Pide el nombre de una lista (crear o renombrar).
Future<String?> promptPlaylistName(
  BuildContext context, {
  String initial = '',
  bool rename = false,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(
        rename ? dialogContext.s.renamePlaylist : dialogContext.s.newPlaylist,
      ),
      content: TextField(
        controller: controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: dialogContext.s.playlistName,
          hintText: dialogContext.s.playlistNameHint,
        ),
        onSubmitted: (value) {
          final name = value.trim();
          if (name.isNotEmpty) Navigator.of(dialogContext).pop(name);
        },
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(dialogContext.s.cancel),
        ),
        FilledButton(
          onPressed: () {
            final name = controller.text.trim();
            if (name.isNotEmpty) Navigator.of(dialogContext).pop(name);
          },
          child: Text(rename ? dialogContext.s.save : dialogContext.s.create),
        ),
      ],
    ),
  );
}

/// Hoja "Añadir a la lista": listas propias + crear una nueva.
Future<void> showAddToPlaylistSheet(
  BuildContext context,
  WidgetRef ref,
  List<MediaItem> tracks,
) async {
  if (tracks.isEmpty) return;
  final messenger = ScaffoldMessenger.of(context);
  final strings = context.s;
  await showMornyeSheet<void>(
    context,
    glassEnabled: ref.read(glassActuallyEnabledProvider),
    child: Consumer(
      builder: (sheetContext, sheetRef, _) {
        final library = sheetRef.watch(userLibraryProvider);
        // 1.0.8+92 fluidez: alto fijo reservado (72%) para que la
        // llegada de playlists de cuenta no cambie el alto a media
        // entrada, y lista perezosa de extent fijo: antes
        // SingleChildScrollView+Column construía TODAS las playlists
        // con su portada en el primer frame.
        return SafeArea(
          top: false,
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.72,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                  child: Text(
                    strings.addToPlaylist,
                    style: Theme.of(sheetContext).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                ListTile(
                  leading: const PocoyiIcon(CupertinoIcons.add_circled_solid),
                  title: Text(strings.createPlaylist),
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    final name = await promptPlaylistName(context);
                    if (name == null || !context.mounted) return;
                    final notifier = ref.read(userLibraryProvider.notifier);
                    final playlist = notifier.createPlaylist(
                      name,
                      firstTrack: tracks.first,
                    );
                    for (final track in tracks.skip(1)) {
                      notifier.addToPlaylist(playlist.id, track);
                    }
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(strings.addedToPlaylist(playlist.name)),
                      ),
                    );
                  },
                ),
                Expanded(
                  child: ListView.builder(
                    addAutomaticKeepAlives: false,
                    padding: const EdgeInsets.only(bottom: 16),
                    itemCount: library.playlists.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return _AccountPlaylistsTiles(
                          tracks: tracks,
                          messenger: messenger,
                        );
                      }
                      final playlist = library.playlists[index - 1];
                      return ListTile(
                        key: ValueKey('addto-local-${playlist.id}'),
                        leading: playlist.coverTrack == null
                            ? const PocoyiIcon(CupertinoIcons.music_note_list)
                            : CoverImage.forItem(
                                playlist.coverTrack!,
                                width: 44,
                                height: 44,
                                borderRadius: BorderRadius.circular(8),
                              ),
                        title: Text(
                          playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          strings.songCount(playlist.tracks.length),
                        ),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          final notifier = ref.read(
                            userLibraryProvider.notifier,
                          );
                          var added = 0;
                          for (final track in tracks) {
                            if (notifier.addToPlaylist(playlist.id, track)) {
                              added++;
                            }
                          }
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(
                                added == 0
                                    ? strings.alreadyInPlaylist(playlist.name)
                                    : strings.addedToPlaylist(playlist.name),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// 1.0.9+98 radio infinita: desde una canción suena esa y siguen
/// similares sin fin; desde artista/álbum/playlist/mix la semilla
/// es su primera canción real y la radio lleva el nombre de la
/// colección. Sin canciones reales, error visible, nada inventado.
///
/// 1.0.9+101: un mix se abre con getRadioTracks (una página, máx.
/// 50), NO con getCollection (hasta 12 continuaciones / 1000
/// pistas: en un mix, cola sin fin, la app se lagueaba y nunca
/// abría). Guardia de reentrada, timeouts y error real con
/// Reintentar; los botones nunca quedan muertos.
bool _startingRadio = false;

Future<void> startRadio(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
) async {
  if (_startingRadio) return;
  _startingRadio = true;
  final host = ref.read(hostChannelProvider);
  final strings = context.s;
  void fail(String reason) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(strings.radioOpenFailed(reason)),
        action: SnackBarAction(
          label: strings.retry,
          onPressed: () => unawaited(startRadio(context, ref, item)),
        ),
      ),
    );
  }

  try {
    // 1.0.9+101: radio desde Biblioteca/descargada/local. La
    // canción local suena primero (su archivo) y la cola sigue
    // con similares reales de YouTube Music: semilla por su
    // videoId real si lo trae, o buscando título+artista. Antes
    // caía a getRadioTracks sin browseId y la radio no jalaba.
    if (item.isLocal || item.id.startsWith('local:')) {
      var seedId = looksLikeYoutubeVideoId(item.id) ? item.id : null;
      if (seedId == null) {
        final query = '${item.title} ${item.channel}'.trim();
        final results = await host
            .searchYtmusic(query, limit: 5)
            .timeout(
              const Duration(seconds: 15),
              onTimeout: () => const <MediaItem>[],
            );
        seedId = results
            .where((t) => looksLikeYoutubeVideoId(t.id))
            .firstOrNull
            ?.id;
      }
      if (!context.mounted) return;
      if (seedId == null) {
        fail(host.lastError ?? strings.noTracksHere);
        return;
      }
      final similar = await host.fetchAutoplay(seedId).timeout(
        const Duration(seconds: 15),
        onTimeout: () => const <MediaItem>[],
      );
      if (!context.mounted) return;
      final queue = <MediaItem>[
        item,
        ...similar.where((t) => t.id != seedId).take(49),
      ];
      await host.playStream(
        item,
        queue: queue,
        orderedCollection: true,
        radio: true,
        radioTitle: item.channel.isEmpty
            ? item.title
            : '${item.title} · ${item.channel}',
      );
      if (context.mounted) _snack(context, strings.radioStarted);
      return;
    }
    if (item.browseId == null) {
      await host.playStream(
        item,
        isVideo: item.isVideo,
        radio: true,
        radioTitle: item.channel.isEmpty
            ? item.title
            : '${item.title} · ${item.channel}',
      );
      if (context.mounted) _snack(context, strings.radioStarted);
      return;
    }
    final tracks = item.isArtist
        ? (await host.getArtistPage(item).timeout(
                const Duration(seconds: 15),
                onTimeout: () => null,
              ))?.topSongs ??
            const <MediaItem>[]
        : await host.getRadioTracks(item);
    final queue = tracks
        .where((t) => t.browseId == null && t.id.isNotEmpty)
        .take(50)
        .toList();
    if (!context.mounted) return;
    if (queue.isEmpty) {
      fail(host.lastError ?? strings.noTracksHere);
      return;
    }
    // El mix entra con su cola real en orden y al acabarse sigue
    // el relleno infinito de similares de la +98.
    await host.playStream(
      queue.first,
      queue: queue,
      orderedCollection: true,
      radio: true,
      radioTitle: item.title,
    );
    if (context.mounted) _snack(context, strings.radioStarted);
  } catch (error) {
    fail('$error');
  } finally {
    _startingRadio = false;
  }
}

bool _canDownload(MediaItem item) =>
    item.id.isNotEmpty &&
    !item.id.startsWith('local:') &&
    item.browseId == null;

/// Menú de tres puntos de una canción, en el orden exacto pedido
/// (5.5): Descargar / Favorito / Compartir; Ir al álbum, Añadir a
/// la lista, Añadir a la lista de deseos, Copiar el nombre de la
/// pista, Ir al artista, Copiar canción y artista, Copiar enlace.
/// En canciones ya descargadas (Biblioteca, 5.6) Descargar NO
/// sale: ya está en el teléfono. El resto queda igual y en el
/// mismo orden; en streaming (Inicio, Buscar, álbum, artista)
/// Descargar sigue saliendo.
Future<void> showSongContextMenu(
  BuildContext context,
  WidgetRef ref,
  MediaItem item, {
  required Offset anchor,
  List<MediaItem>? queue,
  void Function(MediaItem item)? onDownload,
  List<SongMenuExtraAction> extraActions = const <SongMenuExtraAction>[],
}) async {
  final library = ref.read(userLibraryProvider);
  final isFavorite = library.isFavorite(item);
  final isWishlisted = library.isWishlisted(item);
  final strings = context.s;
  await showMornyeContextMenu<void>(
    context,
    anchor: anchor,
    width: 336,
    quickActions: <MornyeMenuAction>[
      if (!item.isLocal)
        MornyeMenuAction(
          icon: CupertinoIcons.arrow_down_circle,
          label: strings.download,
          onPressed: _canDownload(item)
              ? () {
                  final callback = onDownload;
                  if (callback != null) {
                    callback(item);
                  } else {
                    showDownloadSheet(context, ref, track: item);
                  }
                }
              : null,
        ),
      MornyeMenuAction(
        icon: isFavorite ? CupertinoIcons.star_fill : CupertinoIcons.star,
        label: strings.favorite,
        selected: isFavorite,
        onPressed: () {
          final nowFavorite = ref
              .read(userLibraryProvider.notifier)
              .toggleFavorite(item);
          _snack(
            context,
            nowFavorite
                ? strings.addedToFavorites
                : strings.removedFromFavorites,
          );
        },
      ),
      MornyeMenuAction(
        icon: CupertinoIcons.share,
        label: strings.share,
        onPressed: () => unawaited(shareMediaItem(context, ref, item)),
      ),
    ],
    groups: <List<MornyeMenuAction>>[
      <MornyeMenuAction>[
        MornyeMenuAction(
          icon: CupertinoIcons.text_insert,
          label: strings.playNext,
          onPressed: () => unawaited(() async {
            final ok = await ref.read(hostChannelProvider).playNext(item);
            if (context.mounted) {
              _snack(
                context,
                ok
                    ? strings.playNextDone
                    : strings.radioOpenFailed(
                        ref.read(hostChannelProvider).lastError ??
                            strings.noTracksHere,
                      ),
              );
            }
          }()),
        ),
        MornyeMenuAction(
          icon: CupertinoIcons.antenna_radiowaves_left_right,
          label: strings.startRadio,
            onPressed: () => unawaited(startRadio(context, ref, item)),
          ),
        goToAlbumAction(context, ref, item),
        MornyeMenuAction(
          icon: CupertinoIcons.music_note_list,
          label: strings.addToPlaylist,
          onPressed: () => unawaited(
            showAddToPlaylistSheet(context, ref, <MediaItem>[item]),
          ),
        ),
        MornyeMenuAction(
          icon: isWishlisted ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
          label: isWishlisted
              ? strings.removeFromWishlist
              : strings.addToWishlist,
          selected: isWishlisted,
          onPressed: () {
            final nowWishlisted = ref
                .read(userLibraryProvider.notifier)
                .toggleWishlist(item);
            _snack(
              context,
              nowWishlisted
                  ? strings.addedToWishlist
                  : strings.removedFromWishlist,
            );
          },
        ),
        MornyeMenuAction(
          icon: CupertinoIcons.doc_on_doc,
          label: strings.copyTrackName,
          onPressed: () =>
              unawaited(_copy(context, item.title, strings.trackNameCopied)),
        ),
        goToArtistAction(context, ref, item),
        MornyeMenuAction(
          icon: CupertinoIcons.text_quote,
          label: strings.copySongAndArtist,
          onPressed: () => unawaited(
            _copy(
              context,
              item.channel.isEmpty
                  ? item.title
                  : '${item.title} - ${item.channel}',
              strings.songAndArtistCopied,
            ),
          ),
        ),
        MornyeMenuAction(
          icon: CupertinoIcons.link,
          label: strings.copyLink,
          onPressed: () async {
            final link = await resolveYoutubeMusicLink(ref, item);
            if (!context.mounted) return;
            if (link == null) {
              _snack(context, strings.unavailable);
              return;
            }
            await _copy(context, link, strings.linkCopied);
          },
        ),
        for (final extra in extraActions)
          MornyeMenuAction(
            icon: extra.icon,
            label: extra.label,
            destructive: extra.destructive,
            onPressed: extra.onPressed,
          ),
      ],
    ],
  );
}

/// Menú de tres puntos de un álbum/playlist/artista.
Future<void> showCollectionContextMenu(
  BuildContext context,
  WidgetRef ref,
  MediaItem item, {
  required Offset anchor,
  List<MediaItem> tracks = const <MediaItem>[],
  Future<List<MediaItem>> Function()? loadTracks,
  List<SongMenuExtraAction> extraActions = const <SongMenuExtraAction>[],
}) async {
  final library = ref.read(userLibraryProvider);
  final isFavorite = library.isFavorite(item);
  final isWishlisted = library.isWishlisted(item);
  final strings = context.s;

  Future<List<MediaItem>> resolveTracks() async {
    if (tracks.isNotEmpty) return tracks;
    if (loadTracks != null) return loadTracks();
    if (item.isArtist) {
      final page = await ref.read(hostChannelProvider).getArtistPage(item);
      return page?.topSongs ?? const <MediaItem>[];
    }
    final page = await ref.read(hostChannelProvider).getCollection(item);
    return page?.tracks ?? const <MediaItem>[];
  }

  await showMornyeContextMenu<void>(
    context,
    anchor: anchor,
    width: 336,
    quickActions: <MornyeMenuAction>[
      MornyeMenuAction(
        icon: CupertinoIcons.arrow_down_circle,
        label: strings.download,
        onPressed: () async {
          final resolved = await resolveTracks();
          if (!context.mounted) return;
          if (resolved.isEmpty) {
            _snack(context, strings.noTracksHere);
            return;
          }
          showDownloadSheet(
            context,
            ref,
            track: resolved.first,
            albumTracks: resolved,
            albumTitle: item.title,
          );
        },
      ),
      MornyeMenuAction(
        icon: isFavorite ? CupertinoIcons.star_fill : CupertinoIcons.star,
        label: strings.favorite,
        selected: isFavorite,
        onPressed: () {
          final nowFavorite = ref
              .read(userLibraryProvider.notifier)
              .toggleFavorite(item);
          _snack(
            context,
            nowFavorite
                ? strings.addedToFavorites
                : strings.removedFromFavorites,
          );
        },
      ),
      MornyeMenuAction(
        icon: CupertinoIcons.share,
        label: strings.share,
        onPressed: () => unawaited(shareMediaItem(context, ref, item)),
      ),
    ],
    groups: <List<MornyeMenuAction>>[
      <MornyeMenuAction>[
        MornyeMenuAction(
          icon: CupertinoIcons.antenna_radiowaves_left_right,
          label: strings.startRadio,
          onPressed: () => unawaited(startRadio(context, ref, item)),
        ),
        if (!item.isArtist) goToArtistAction(context, ref, item),
        MornyeMenuAction(
          icon: CupertinoIcons.music_note_list,
          label: strings.addToPlaylist,
          onPressed: () async {
            final resolved = await resolveTracks();
            if (!context.mounted) return;
            if (resolved.isEmpty) {
              _snack(context, strings.noTracksHere);
              return;
            }
            await showAddToPlaylistSheet(context, ref, resolved);
          },
        ),
        MornyeMenuAction(
          icon: isWishlisted ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
          label: isWishlisted
              ? strings.removeFromWishlist
              : strings.addToWishlist,
          selected: isWishlisted,
          onPressed: () {
            final nowWishlisted = ref
                .read(userLibraryProvider.notifier)
                .toggleWishlist(item);
            _snack(
              context,
              nowWishlisted
                  ? strings.addedToWishlist
                  : strings.removedFromWishlist,
            );
          },
        ),
        MornyeMenuAction(
          icon: CupertinoIcons.doc_on_doc,
          label: strings.copyTrackName,
          onPressed: () =>
              unawaited(_copy(context, item.title, strings.trackNameCopied)),
        ),
        MornyeMenuAction(
          icon: CupertinoIcons.text_quote,
          label: strings.copySongAndArtist,
          onPressed: () => unawaited(
            _copy(
              context,
              item.channel.isEmpty
                  ? item.title
                  : '${item.title} - ${item.channel}',
              strings.songAndArtistCopied,
            ),
          ),
        ),
        MornyeMenuAction(
          icon: CupertinoIcons.link,
          label: strings.copyLink,
          onPressed: () async {
            final link = await resolveYoutubeMusicLink(ref, item);
            if (!context.mounted) return;
            if (link == null) {
              _snack(context, strings.unavailable);
              return;
            }
            await _copy(context, link, strings.linkCopied);
          },
        ),
        for (final extra in extraActions)
          MornyeMenuAction(
            icon: extra.icon,
            label: extra.label,
            destructive: extra.destructive,
            onPressed: extra.onPressed,
          ),
      ],
    ],
  );
}

/// Playlists de la cuenta de YouTube dentro de "Añadir a la
/// lista" (3 puntos): agregar la rola ahí o crear una nueva en la
/// cuenta ya con la rola. Si no hay cuenta, dice el motivo real.
class _AccountPlaylistsTiles extends ConsumerStatefulWidget {
  const _AccountPlaylistsTiles({required this.tracks, required this.messenger});

  final List<MediaItem> tracks;
  final ScaffoldMessengerState messenger;

  @override
  ConsumerState<_AccountPlaylistsTiles> createState() =>
      _AccountPlaylistsTilesState();
}

class _AccountPlaylistsTilesState
    extends ConsumerState<_AccountPlaylistsTiles> {
  List<MediaItem>? _playlists;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final host = ref.read(hostChannelProvider);
    final playlists = await host.getAccountPlaylists();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _playlists = playlists;
      _error = playlists == null ? host.lastError : null;
    });
  }

  void _snack(String message) =>
      widget.messenger.showSnackBar(SnackBar(content: Text(message)));

  Future<void> _add(MediaItem playlist) async {
    if (_busy) return;
    setState(() => _busy = true);
    final host = ref.read(hostChannelProvider);
    final ok = await host.addToAccountPlaylist(
      playlist.id,
      widget.tracks.map((e) => e.id).toList(),
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    _snack(
      ok
          ? context.s.addedToAccountPlaylist
          : (host.lastError ?? context.s.noPlaylistsHint),
    );
  }

  Future<void> _create() async {
    if (_busy) return;
    final name = await promptPlaylistName(context);
    if (name == null || !mounted) return;
    setState(() => _busy = true);
    final host = ref.read(hostChannelProvider);
    final created = await host.createAccountPlaylist(
      name,
      videoIds: widget.tracks.map((e) => e.id).toList(),
    );
    if (!mounted) return;
    Navigator.of(context).pop();
    _snack(
      created != null
          ? context.s.playlistCreated
          : (host.lastError ?? context.s.noPlaylistsHint),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            context.s.playlistsInAccount,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        if (_loading)
          const SizedBox(
            height: 72,
            child: Center(child: CupertinoActivityIndicator()),
          )
        else if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(_error!),
          )
        else
          for (final playlist in _playlists ?? const <MediaItem>[])
            ListTile(
              key: ValueKey('addto-account-${playlist.id}'),
              leading: CoverImage.forItem(
                playlist,
                width: 44,
                height: 44,
                borderRadius: BorderRadius.circular(8),
              ),
              title: Text(
                playlist.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: const Text('YouTube'),
              onTap: _busy ? null : () => _add(playlist),
            ),
        ListTile(
          leading: const PocoyiIcon(CupertinoIcons.add_circled),
          title: Text(context.s.createPlaylistInAccount),
          onTap: _busy ? null : _create,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            context.s.playlistsLocal,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}
