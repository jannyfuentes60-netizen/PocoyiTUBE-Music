import 'dart:async';
import 'dart:io' show Platform;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/discord/discord_presence.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/material_shapes.dart';
import '../../widgets/mornye_chrome.dart';
import 'settings_layout.dart';
import '../../widgets/pocoyi_icon.dart';

/// Cuenta y integraciones: reemplaza al botón Perfil de hasta
/// arriba en Ajustes. Aquí va la información del perfil y conectar
/// YouTube y Discord, cada uno con su navegador dentro de la app
/// (WebView nativo): la contraseña nunca pasa por la app, el host
/// captura la sesión y la cifra en el teléfono.
class AccountIntegrationsScreen extends ConsumerWidget {
  const AccountIntegrationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final account = ref.watch(youTubeAccountProvider);
    final theme = Theme.of(context);
    final material = isMaterialExpressive(context);
    final en = Localizations.localeOf(context).languageCode == 'en';
    return Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          const BitChordSettingsHeaderSliver(title: 'Cuenta y integraciones'),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 0),
            sliver: SliverList.list(
              children: <Widget>[
                const _ProfileInfoSection(),
                const SettingsSectionHeader(title: 'YouTube'),
                MaterialEntrance(
                  index: 1,
                  id: 'connections-youtube',
                  child: SettingsGroupCard(
                    children: <Widget>[
                      Padding(
                        padding: SettingsLayout.rowPadding,
                        child: Row(
                          children: <Widget>[
                            _AccountAvatar(
                              photoUrl: account.photoUrl,
                              size: 56,
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    account.connected
                                        ? (account.name ?? 'YouTube')
                                        : 'YouTube',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  Text(
                                    account.connected
                                        ? (account.handle ?? s.youtubeConnected)
                                        : account.error == 'expired'
                                        ? 'Sesión vencida. Vuelve a conectar.'
                                        : account.error != null &&
                                              account.error != 'waiting'
                                        ? account.error!
                                        : s.youtubeNotConnected,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (material)
                              _StatusPill(
                                connected: account.connected,
                                label: account.connected
                                    ? (en ? 'Connected' : 'Conectado')
                                    : (en ? 'Not connected' : 'Sin conectar'),
                              )
                            else if (account.connected)
                              PocoyiIcon(
                                CupertinoIcons.checkmark_circle_fill,
                                color: theme.colorScheme.primary,
                                size: 24,
                              ),
                          ],
                        ),
                      ),
                      if (material)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                          child: SizedBox(
                            width: double.infinity,
                            child: MaterialPillButton(
                              tonal: account.connected,
                              icon: account.connected
                                  ? Icons.link_off
                                  : Icons.link,
                              label: account.connected
                                  ? s.disconnectYouTube
                                  : s.connectYouTube,
                              onPressed: () => unawaited(
                                account.connected
                                    ? _disconnect(context, ref)
                                    : _connect(context, ref),
                              ),
                            ),
                          ),
                        )
                      else
                        SettingsRow(
                          icon: account.connected
                              ? CupertinoIcons.xmark_circle
                              : CupertinoIcons.person_crop_circle_badge_plus,
                          title: account.connected
                              ? s.disconnectYouTube
                              : s.connectYouTube,
                          onTap: () => unawaited(
                            account.connected
                                ? _disconnect(context, ref)
                                : _connect(context, ref),
                          ),
                        ),
                    ],
                  ),
                ),
                if (!account.connected) ...<Widget>[
                  const SizedBox(height: 12),
                  MaterialEntrance(
                    index: 2,
                    id: 'connections-cookie',
                    child: SettingsGroupCard(
                      children: <Widget>[
                        if (material)
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: SizedBox(
                              width: double.infinity,
                              child: MaterialPillButton(
                                tonal: true,
                                icon: Icons.content_paste_outlined,
                                label: s.pasteYouTubeCookie,
                                onPressed: () =>
                                    unawaited(_pasteCookie(context, ref)),
                              ),
                            ),
                          )
                        else
                          SettingsRow(
                            icon: CupertinoIcons.doc_on_clipboard,
                            title: s.pasteYouTubeCookie,
                            onTap: () => unawaited(_pasteCookie(context, ref)),
                          ),
                      ],
                    ),
                  ),
                ],
                SettingsNote(text: s.youtubeLoginHint),
                const _DiscordSection(),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: BottomClearanceSpace(extra: 24)),
        ],
      ),
    );
  }

  Future<void> _connect(BuildContext context, WidgetRef ref) async {
    final account = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const _YouTubeLoginPage(),
        fullscreenDialog: true,
      ),
    );
    if (account == true) {
      await ref.read(youTubeAccountProvider.notifier).refresh();
      ref.invalidate(homeSectionsProvider);
    }
  }

  Future<void> _pasteCookie(BuildContext context, WidgetRef ref) async {
    final s = context.s;
    final controller = TextEditingController();
    final cookie = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.pasteYouTubeCookie),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(s.pasteYouTubeCookieHint),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              maxLines: 4,
              obscureText: true,
              decoration: const InputDecoration(
                hintText: 'SAPISID=...; SID=...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(s.close),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: Text(s.done),
          ),
        ],
      ),
    );
    controller.dispose();
    if (cookie == null || cookie.isEmpty || !context.mounted) return;
    final account = await ref
        .read(hostChannelProvider)
        .saveYouTubeCookie(cookie);
    if (!context.mounted) return;
    if (account.connected) {
      ref.read(youTubeAccountProvider.notifier).setAccount(account);
      ref.invalidate(homeSectionsProvider);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.youtubeLoginFailed)));
    }
  }

  Future<void> _disconnect(BuildContext context, WidgetRef ref) async {
    final account = await ref.read(hostChannelProvider).disconnectYouTube();
    ref.read(youTubeAccountProvider.notifier).setAccount(account);
  }
}

/// Información del perfil: foto, nombre y colección real, lo que
/// antes vivía en la pantalla Perfil.
class _ProfileInfoSection extends ConsumerWidget {
  const _ProfileInfoSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final theme = Theme.of(context);
    final account = ref.watch(youTubeAccountProvider);
    final localName = ref.watch(profileNameProvider);
    final counts = ref.watch(
      downloadsProvider.select((async) {
        final downloads = async.value ?? const [];
        final done = downloads.where((d) => d.status == 'COMPLETED');
        return (
          completed: done.length,
          artists: done.map((d) => d.channel).toSet().length,
        );
      }),
    );
    final completed = counts.completed;
    final artists = counts.artists;
    final name = account.connected && (account.name?.trim().isNotEmpty ?? false)
        ? account.name!.trim()
        : localName;
    final material = isMaterialExpressive(context);
    if (material) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SettingsSectionHeader(title: 'Perfil'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _ExpressiveBox(
              entranceIndex: 0,
              entranceId: 'connections-profile',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: _AccountAvatar(
                          photoUrl: account.photoUrl,
                          size: 64,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              name.isEmpty ? s.noName : name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                account.connected &&
                                        (account.handle?.trim().isNotEmpty ??
                                            false)
                                    ? account.handle!.trim()
                                    : completed > 0
                                    ? s.downloadedCount(completed)
                                    : s.noDownloadsProfile,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: theme.colorScheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: <Widget>[
                      _FactStat(
                        icon: Icons.download_done_outlined,
                        value: '$completed',
                        label: s.downloaded,
                        first: true,
                      ),
                      _FactStat(
                        icon: Icons.people_outline,
                        value: '$artists',
                        label: s.artists,
                        last: true,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SettingsSectionHeader(title: 'Perfil'),
        SettingsGroupCard(
          children: <Widget>[
            Padding(
              padding: SettingsLayout.rowPadding,
              child: Row(
                children: <Widget>[
                  _AccountAvatar(photoUrl: account.photoUrl, size: 64),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          name.isEmpty ? s.noName : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          account.connected &&
                                  (account.handle?.trim().isNotEmpty ?? false)
                              ? account.handle!.trim()
                              : completed > 0
                              ? s.downloadedCount(completed)
                              : s.noDownloadsProfile,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          '$completed ${s.downloaded} · $artists ${s.artists}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Discord Rich Presence fijo: canción, artista, portada, logo
/// chiquito y tiempo de reproducción. El contenido no se edita;
/// solo conectar/desconectar y prender/apagar.
class _DiscordSection extends ConsumerWidget {
  const _DiscordSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final discord = ref.watch(discordPresenceProvider);
    final theme = Theme.of(context);
    final material = isMaterialExpressive(context);
    final en = Localizations.localeOf(context).languageCode == 'en';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SettingsSectionHeader(title: 'Discord'),
        MaterialEntrance(
          index: 3,
          id: 'connections-discord',
          child: SettingsGroupCard(
            children: <Widget>[
              Padding(
                padding: SettingsLayout.rowPadding,
                child: Row(
                  children: <Widget>[
                    _AccountAvatar(photoUrl: discord.avatarUrl, size: 56),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            discord.connected
                                ? (discord.username ?? 'Discord')
                                : 'Discord',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            discord.status,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (material)
                      _StatusPill(
                        connected: discord.connected,
                        label: discord.connected
                            ? (en ? 'Connected' : 'Conectado')
                            : (en ? 'Not connected' : 'Sin conectar'),
                      )
                    else if (discord.connected)
                      PocoyiIcon(
                        CupertinoIcons.checkmark_circle_fill,
                        color: theme.colorScheme.primary,
                        size: 24,
                      ),
                  ],
                ),
              ),
              if (material)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: MaterialPillButton(
                      tonal: discord.connected,
                      icon: discord.connected ? Icons.link_off : Icons.link,
                      label: discord.busy
                          ? 'Conectando con Discord…'
                          : discord.connected
                          ? 'Desconectar Discord'
                          : 'Conectar Discord',
                      onPressed: discord.busy
                          ? null
                          : () => unawaited(
                              discord.connected
                                  ? ref
                                        .read(discordPresenceProvider.notifier)
                                        .disconnect()
                                  : _connect(context, ref),
                            ),
                    ),
                  ),
                )
              else
                SettingsRow(
                  icon: discord.connected
                      ? CupertinoIcons.xmark_circle
                      : CupertinoIcons.person_crop_circle_badge_plus,
                  title: discord.connected
                      ? 'Desconectar Discord'
                      : 'Conectar Discord',
                  subtitle: discord.busy ? 'Conectando con Discord…' : null,
                  onTap: discord.busy
                      ? null
                      : () => unawaited(
                          discord.connected
                              ? ref
                                    .read(discordPresenceProvider.notifier)
                                    .disconnect()
                              : _connect(context, ref),
                        ),
                ),
              SettingsRow(
                icon: CupertinoIcons.music_note_2,
                title: 'Rich Presence',
                subtitle: 'Canción, portada y tiempo en tu perfil',
                trailing: material
                    ? Switch(
                        value: discord.enabled,
                        onChanged: (value) => unawaited(
                          ref
                              .read(discordPresenceProvider.notifier)
                              .setEnabled(value),
                        ),
                      )
                    : Ios27Switch(
                        value: discord.enabled,
                        onChanged: (value) => unawaited(
                          ref
                              .read(discordPresenceProvider.notifier)
                              .setEnabled(value),
                        ),
                      ),
              ),
            ],
          ),
        ),
        const SettingsNote(
          text:
              'Al conectar, tu perfil de Discord muestra la canción que '
              'suena en PocoyiTUBE Music con su portada, el logo de la '
              'app en chiquito y el tiempo de reproducción. Es fijo: '
              'no se puede cambiar el contenido.',
        ),
      ],
    );
  }

  Future<void> _connect(BuildContext context, WidgetRef ref) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const _DiscordLoginPage(),
        fullscreenDialog: true,
      ),
    );
    if (ok != true || !context.mounted) return;
    final error = await ref
        .read(discordPresenceProvider.notifier)
        .finishConnect();
    if (!context.mounted || error == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
  }
}

/// Foto de la cuenta o la personita de siempre si no hay sesión/foto.
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, required this.photoUrl, required this.size});

  final String? photoUrl;
  final double size;

  @override
  Widget build(BuildContext context) =>
      _AccountAvatar(photoUrl: photoUrl, size: size);
}

class _AccountAvatar extends StatelessWidget {
  const _AccountAvatar({required this.photoUrl, required this.size});

  final String? photoUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final url = photoUrl;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        shape: BoxShape.circle,
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: url == null || url.isEmpty
          ? PocoyiIcon(CupertinoIcons.person, size: size * 0.55)
          : CachedNetworkImage(
              imageUrl: url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              memCacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                  .round()
                  .clamp(64, 256),
              fadeInDuration: Duration.zero,
              fadeOutDuration: Duration.zero,
              errorWidget: (_, _, _) =>
                  PocoyiIcon(CupertinoIcons.person, size: size * 0.55),
            ),
    );
  }
}

/// Navegador interno de inicio de sesión. Al tocar Listo, el host
/// intenta capturar la sesión; si Google aún no dejó cookies de
/// cuenta, se avisa y el navegador sigue abierto.
class _YouTubeLoginPage extends ConsumerStatefulWidget {
  const _YouTubeLoginPage();

  @override
  ConsumerState<_YouTubeLoginPage> createState() => _YouTubeLoginPageState();
}

class _YouTubeLoginPageState extends ConsumerState<_YouTubeLoginPage> {
  bool _checking = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // Como Discord: en cuanto Google deja sesión completa en el
    // navegador interno, se captura, se valida y se cierra solo.
    _poll = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_checking || !mounted) return;
      _checking = true;
      final account = await ref
          .read(hostChannelProvider)
          .captureYouTubeSession();
      _checking = false;
      if (account.connected && mounted) {
        _poll?.cancel();
        ref.read(youTubeAccountProvider.notifier).setAccount(account);
        Navigator.of(context).pop(true);
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _done() async {
    if (_checking) return;
    setState(() => _checking = true);
    final account = await ref.read(hostChannelProvider).captureYouTubeSession();
    if (!mounted) return;
    setState(() => _checking = false);
    if (account.connected) {
      _poll?.cancel();
      ref.read(youTubeAccountProvider.notifier).setAccount(account);
      Navigator.of(context).pop(true);
    } else {
      final reason = switch (account.error) {
        'expired' =>
          'Google no reconoció la sesión. Termina de iniciar sesión '
              'y toca Listo otra vez.',
        'waiting' || null => context.s.youtubeLoginFailed,
        final other => 'No quedó la sesión: $other',
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(reason)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
              child: Row(
                children: <Widget>[
                  if (isMaterialExpressive(context))
                    IconButton.filledTonal(
                      icon: const Icon(Icons.close),
                      tooltip: s.close,
                      onPressed: () => Navigator.of(context).pop(false),
                    )
                  else
                    IconButton(
                      icon: const PocoyiIcon(CupertinoIcons.xmark),
                      tooltip: s.close,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  Expanded(
                    child: Text(
                      s.connectYouTube,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (isMaterialExpressive(context))
                    FilledButton(
                      onPressed: _checking ? null : _done,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        shape: const StadiumBorder(),
                      ),
                      child: _checking
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                              ),
                            )
                          : Text(s.done),
                    )
                  else
                    TextButton(
                      onPressed: _checking ? null : _done,
                      child: _checking
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CupertinoActivityIndicator(radius: 9),
                            )
                          : Text(s.done),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  s.youtubeLoginWaiting,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Platform.isAndroid
                  ? const AndroidView(
                      viewType: 'djfaraon.pocoyitube.music/youtube-login',
                    )
                  : Platform.isIOS
                  ? const UiKitView(
                      viewType: 'djfaraon.pocoyitube.music/youtube-login',
                    )
                  : const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'En esta computadora todavía no hay inicio de '
                          'sesión de YouTube; la música suena sin cuenta.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
            ),
            // 1.0.8+94: las pastillas flotan sobre el fondo, no
            // sobre los botones del login.
            const BottomClearanceSpace(),
          ],
        ),
      ),
    );
  }
}

/// Navegador interno de Discord, igual que el de YouTube: el
/// usuario pone su correo/usuario y contraseña en la página
/// oficial de Discord sin salir de la app. Al tocar Listo, el host
/// captura la sesión que Discord dejó en el WebView; si aún no hay
/// sesión, se avisa y el navegador sigue abierto.
class _DiscordLoginPage extends ConsumerStatefulWidget {
  const _DiscordLoginPage();

  @override
  ConsumerState<_DiscordLoginPage> createState() => _DiscordLoginPageState();
}

class _DiscordLoginPageState extends ConsumerState<_DiscordLoginPage> {
  bool _checking = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // El login se detecta solo: en cuanto Discord deja sesión en
    // el navegador interno, el host la guarda cifrada y esta
    // pantalla se cierra sin tocar Listo.
    _poll = Timer.periodic(const Duration(milliseconds: 1500), (_) async {
      if (_checking || !mounted) return;
      final ok = await ref.read(hostChannelProvider).discordCaptureSession();
      if (ok && mounted) {
        _poll?.cancel();
        Navigator.of(context).pop(true);
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _done() async {
    if (_checking) return;
    setState(() => _checking = true);
    final ok = await ref.read(hostChannelProvider).discordCaptureSession();
    if (!mounted) return;
    setState(() => _checking = false);
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Todavía no hay sesión de Discord. Inicia sesión y se conecta solo.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
              child: Row(
                children: <Widget>[
                  if (isMaterialExpressive(context))
                    IconButton.filledTonal(
                      icon: const Icon(Icons.close),
                      tooltip: s.close,
                      onPressed: () => Navigator.of(context).pop(false),
                    )
                  else
                    IconButton(
                      icon: const PocoyiIcon(CupertinoIcons.xmark),
                      tooltip: s.close,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  Expanded(
                    child: Text(
                      'Conectar Discord',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (isMaterialExpressive(context))
                    FilledButton(
                      onPressed: _checking ? null : _done,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        shape: const StadiumBorder(),
                      ),
                      child: _checking
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                              ),
                            )
                          : Text(s.done),
                    )
                  else
                    TextButton(
                      onPressed: _checking ? null : _done,
                      child: _checking
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CupertinoActivityIndicator(radius: 9),
                            )
                          : Text(s.done),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Pon tu correo o usuario y contraseña de Discord. '
                  'En cuanto entres, se conecta solo.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Platform.isAndroid
                  ? const AndroidView(
                      viewType: 'djfaraon.pocoyitube.music/discord-login',
                    )
                  : Platform.isIOS
                  ? const UiKitView(
                      viewType: 'djfaraon.pocoyitube.music/discord-login',
                    )
                  : const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'En esta computadora todavía no hay inicio de '
                          'sesión de Discord.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
            ),
            const BottomClearanceSpace(),
          ],
        ),
      ),
    );
  }
}

/// Cabecera expresiva tranquila Material (+139, Mornye 5.6.1):
/// caja surfaceContainerLow radio 28 con una forma tonal suave
/// por esquina y entrada escalonada. Solo se usa en Material.
class _ExpressiveBox extends StatelessWidget {
  const _ExpressiveBox({
    required this.entranceIndex,
    required this.entranceId,
    required this.child,
  });

  final int entranceIndex;
  final String entranceId;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MaterialEntrance(
      index: entranceIndex,
      id: entranceId,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: DecoratedBox(
          decoration: BoxDecoration(color: scheme.surfaceContainerLow),
          child: Stack(
            children: <Widget>[
              Positioned(
                top: -52,
                right: -36,
                child: MaterialShape(
                  kind: MaterialShapeKind.blob,
                  color: scheme.primaryContainer.withValues(alpha: 0.45),
                  size: 148,
                  rotation: 0.4,
                ),
              ),
              Positioned(
                bottom: -60,
                left: -42,
                child: MaterialShape(
                  kind: MaterialShapeKind.scallop,
                  color: scheme.tertiaryContainer.withValues(alpha: 0.35),
                  size: 156,
                ),
              ),
              Padding(padding: const EdgeInsets.all(20), child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pastilla de estado de conexión en Material: tonal tranquila
/// con punto de estado, sin colores saturados.
class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.connected, required this.label});

  final bool connected;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: connected
            ? scheme.secondaryContainer
            : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: connected ? scheme.primary : scheme.onSurfaceVariant,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: connected
                  ? scheme.onSecondaryContainer
                  : scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Fact tile tranquilo (Mornye 5.6.1): surfaceContainerHigh,
/// valor 16.5 w600, etiqueta 13, esquinas conectadas 26/6.
class _FactStat extends StatelessWidget {
  const _FactStat({
    required this.icon,
    required this.value,
    required this.label,
    this.first = false,
    this.last = false,
  });

  final IconData icon;
  final String value;
  final String label;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const outer = Radius.circular(26);
    const inner = Radius.circular(6);
    return Expanded(
      child: Container(
        margin: EdgeInsets.only(left: first ? 0 : 3),
        constraints: const BoxConstraints(minHeight: 70),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.only(
            topLeft: first ? outer : inner,
            bottomLeft: first ? outer : inner,
            topRight: last ? outer : inner,
            bottomRight: last ? outer : inner,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(icon, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16.5,
                height: 22 / 16.5,
                letterSpacing: -0.1,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 18 / 13,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
