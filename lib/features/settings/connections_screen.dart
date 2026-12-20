import 'dart:async';
import 'dart:io' show Platform;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/discord/discord_presence.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../widgets/bottom_clearance.dart';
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
                SettingsGroupCard(
                  children: <Widget>[
                    Padding(
                      padding: SettingsLayout.rowPadding,
                      child: Row(
                        children: <Widget>[
                          _AccountAvatar(photoUrl: account.photoUrl, size: 56),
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
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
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
                          if (account.connected)
                            PocoyiIcon(
                              CupertinoIcons.checkmark_circle_fill,
                              color: theme.colorScheme.primary,
                              size: 24,
                            ),
                        ],
                      ),
                    ),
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
                if (!account.connected) ...<Widget>[
                  const SizedBox(height: 12),
                  SettingsGroupCard(
                    children: <Widget>[
                      SettingsRow(
                        icon: CupertinoIcons.doc_on_clipboard,
                        title: s.pasteYouTubeCookie,
                        onTap: () => unawaited(_pasteCookie(context, ref)),
                      ),
                    ],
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SettingsSectionHeader(title: 'Discord'),
        SettingsGroupCard(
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
                  if (discord.connected)
                    PocoyiIcon(
                      CupertinoIcons.checkmark_circle_fill,
                      color: theme.colorScheme.primary,
                      size: 24,
                    ),
                ],
              ),
            ),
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
              trailing: Ios27Switch(
                value: discord.enabled,
                onChanged: (value) => unawaited(
                  ref.read(discordPresenceProvider.notifier).setEnabled(value),
                ),
              ),
            ),
          ],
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(reason)));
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
