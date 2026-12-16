import 'dart:async';
import 'dart:io' show Platform;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/addons/lossless_addon.dart';
import '../../core/discord/discord_presence.dart';
import '../../core/addons/lossless_addons_provider.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../widgets/mornye_sheet.dart';
import '../../widgets/mornye_chrome.dart';
import 'settings_layout.dart';

/// Ajustes → Conexiones: cuenta de YouTube.
///
/// Conectar abre el navegador dentro de la app (WebView nativo de
/// Android) para iniciar sesión de verdad en Google/YouTube. La
/// contraseña nunca pasa por la app: el host captura las cookies de
/// sesión, las cifra en el teléfono y Dart solo ve nombre/foto.
class ConnectionsScreen extends ConsumerWidget {
  const ConnectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final account = ref.watch(youTubeAccountProvider);
    final theme = Theme.of(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          MornyeSheetPageHeaderSliver(title: s.connections),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 96),
            sliver: SliverList.list(
              children: <Widget>[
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
                            Icon(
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
                const _LosslessSourcesSection(),
              ],
            ),
          ),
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

/// Discord Rich Presence fijo: rola, artista, portada, logo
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
                    Icon(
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
              subtitle: 'Rola, portada y tiempo en tu perfil',
              trailing: Ios27Switch(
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
        const SettingsNote(
          text:
              'Al conectar, tu perfil de Discord muestra la rola que '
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
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error)));
  }

}

/// Fuentes lossless: la integrada de PocoyiTUBE precargada, más
/// addons del usuario por URL. Si una fuente resuelve la
/// rola en FLAC real verificado suena eso; si no, YouTube normal.
class _LosslessSourcesSection extends ConsumerWidget {
  const _LosslessSourcesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final addons = ref.watch(losslessAddonsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SettingsSectionHeader(title: s.losslessSources),
        SettingsGroupCard(
          children: <Widget>[
            for (final addon in addons) _AddonRow(addon: addon),
            SettingsRow(
              icon: CupertinoIcons.plus_circle,
              title: s.addAddon,
              onTap: () => unawaited(_add(context, ref)),
            ),
          ],
        ),
        SettingsNote(text: s.losslessSourcesHint),
      ],
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final s = context.s;
    final controller = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.addAddon),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(
            hintText: s.addonUrlHint,
            border: const OutlineInputBorder(),
          ),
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
    if (url == null || url.isEmpty || !context.mounted) return;
    try {
      final addon = await ref.read(losslessAddonsProvider.notifier).add(url);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${addon.name}: ${s.addonOk}')));
    } on AddonException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }
}

class _AddonRow extends ConsumerWidget {
  const _AddonRow({required this.addon});

  final LosslessAddon addon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final theme = Theme.of(context);
    final status = !addon.enabled
        ? s.addonOff
        : addon.bitchordAuth
        ? s.addonBitchordOnly
        : addon.lastHealth == 'ok'
        ? s.addonOk
        : addon.lastHealth == 'error'
        ? '${s.addonDown}${addon.lastError == null ? '' : ': ${addon.lastError}'}'
        : s.addonUntested;
    final subtitle = <String>[
      Uri.parse(addon.baseUrl).host,
      status,
      if (!addon.allowDownloads) s.addonStreamingOnly,
    ].join(' · ');
    return Column(
      children: <Widget>[
        SettingsRow(
          icon: CupertinoIcons.waveform,
          title: addon.name,
          subtitle: subtitle,
          subtitleMaxLines: 2,
          trailing: Ios27Switch(
            value: addon.enabled,
            onChanged: (value) => unawaited(
              ref
                  .read(losslessAddonsProvider.notifier)
                  .setEnabled(addon, value),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: Row(
            children: <Widget>[
              if (addon.qualityOptions.length > 1) ...<Widget>[
                Text(
                  s.addonQuality,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: addon.quality,
                    items: addon.qualityOptions
                        .map(
                          (option) => DropdownMenuItem<String>(
                            value: option.value,
                            child: Text(
                              option.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value == null) return;
                      unawaited(
                        ref
                            .read(losslessAddonsProvider.notifier)
                            .setQuality(addon, value),
                      );
                    },
                  ),
                ),
              ] else
                const Spacer(),
              TextButton(
                onPressed: () => unawaited(_check(context, ref)),
                child: Text(s.addonCheck),
              ),
              TextButton(
                onPressed: () => unawaited(
                  ref.read(losslessAddonsProvider.notifier).remove(addon),
                ),
                child: Text(s.addonRemove),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _check(BuildContext context, WidgetRef ref) async {
    final error = await ref
        .read(losslessAddonsProvider.notifier)
        .checkHealth(addon);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error ?? '${addon.name}: ${context.s.addonOk}')),
    );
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
          ? Icon(CupertinoIcons.person, size: size * 0.55)
          : CachedNetworkImage(
              imageUrl: url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorWidget: (_, _, _) =>
                  Icon(CupertinoIcons.person, size: size * 0.55),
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

  Future<void> _done() async {
    if (_checking) return;
    setState(() => _checking = true);
    final account = await ref.read(hostChannelProvider).captureYouTubeSession();
    if (!mounted) return;
    setState(() => _checking = false);
    if (account.connected) {
      ref.read(youTubeAccountProvider.notifier).setAccount(account);
      Navigator.of(context).pop(true);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.s.youtubeLoginFailed)));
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
                    icon: const Icon(CupertinoIcons.xmark),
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
                            child: CircularProgressIndicator(strokeWidth: 2),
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
                  : Center(child: Text(s.unavailable)),
            ),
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
            'Todavía no hay sesión de Discord. Inicia sesión y toca Listo.',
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
                    icon: const Icon(CupertinoIcons.xmark),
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
                            child: CircularProgressIndicator(strokeWidth: 2),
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
                  'Cuando ya estés dentro de tu cuenta, toca Listo.',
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
                  : Center(child: Text(s.unavailable)),
            ),
          ],
        ),
      ),
    );
  }
}
