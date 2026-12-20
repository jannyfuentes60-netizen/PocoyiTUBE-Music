import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/models/media.dart';
import '../../core/providers/providers.dart';
import '../../core/theme/mornye_tokens.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/song_actions.dart';
import '../../widgets/song_row.dart';
import '../settings/settings_screen.dart';
import '../../widgets/pocoyi_icon.dart';

/// Destinos de la barra lateral de PC. Descargas y Ajustes son
/// destinos propios de escritorio aunque en Android vivan dentro de
/// Biblioteca / hoja de perfil.
enum DesktopDestination { home, radio, search, library, downloads, settings }

/// Interfaz de PC de PocoyiTUBE Music (no un port del teléfono):
/// barra lateral de vidrio, contenido ancho centrado, reproductor
/// inferior de escritorio y panel de cola. Solo se usa en
/// escritorio; Android conserva su shell con barra inferior.
class DesktopShell extends ConsumerStatefulWidget {
  const DesktopShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends ConsumerState<DesktopShell> {
  DesktopDestination _destination = DesktopDestination.home;
  bool _queueOpen = false;
  final FocusNode _shortcutFocus = FocusNode(debugLabel: 'desktop-shell');

  @override
  void dispose() {
    _shortcutFocus.dispose();
    super.dispose();
  }

  void _go(DesktopDestination destination) {
    setState(() => _destination = destination);
    switch (destination) {
      case DesktopDestination.home:
        context.go('/home');
      case DesktopDestination.radio:
        context.go('/radio');
      case DesktopDestination.search:
        context.go('/search');
      case DesktopDestination.library:
        context.go('/library');
      case DesktopDestination.downloads:
        context.go('/downloads');
      case DesktopDestination.settings:
        break; // Panel propio, sin ruta nueva.
    }
    _shortcutFocus.requestFocus();
  }

  bool get _typing {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    return focusContext?.widget is EditableText;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final control =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    if (control && key == LogicalKeyboardKey.keyK) {
      _go(DesktopDestination.search);
      return KeyEventResult.handled;
    }
    if (control) {
      final destinations = DesktopDestination.values;
      final digits = <LogicalKeyboardKey>[
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit5,
      ];
      final index = digits.indexOf(key);
      if (index >= 0 && index < destinations.length) {
        _go(destinations[index]);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    // Escribiendo en Buscar/Ajustes, espacio y flechas son del campo.
    if (_typing) return KeyEventResult.ignored;
    final host = ref.read(hostChannelProvider);
    final player = ref.read(playerStateProvider);
    switch (key) {
      case LogicalKeyboardKey.space:
        if (!player.hasTrack) return KeyEventResult.ignored;
        unawaited(host.togglePlay());
      case LogicalKeyboardKey.arrowRight:
        unawaited(host.next());
      case LogicalKeyboardKey.arrowLeft:
        unawaited(host.previous());
      case LogicalKeyboardKey.arrowUp:
        unawaited(host.setVolume((player.volume + 0.05).clamp(0.0, 1.0)));
      case LogicalKeyboardKey.arrowDown:
        unawaited(host.setVolume((player.volume - 0.05).clamp(0.0, 1.0)));
      case LogicalKeyboardKey.keyQ:
        setState(() => _queueOpen = !_queueOpen);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    // La rama activa manda si el usuario navegó por otro camino
    // (p. ej. un enlace abre Buscar): la lateral se sincroniza sin
    // pisar Descargas/Ajustes, que comparten rama con Biblioteca.
    final branch = widget.navigationShell.currentIndex;
    final branchDestination = switch (branch) {
      0 => DesktopDestination.home,
      1 => DesktopDestination.radio,
      3 => DesktopDestination.search,
      _ => DesktopDestination.library,
    };
    // Ajustes es panel propio sin ruta: manda el destino elegido
    // aunque la rama siga en Inicio/Buscar (antes exigía rama 1 y
    // el botón no abría nada desde Inicio). Descargas sí vive en
    // la rama de Biblioteca.
    final selected = _destination == DesktopDestination.settings
        ? _destination
        : _destination == DesktopDestination.downloads && branch == 2
        ? _destination
        : branchDestination;
    return Focus(
      focusNode: _shortcutFocus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) {
            final compactSidebar = constraints.maxWidth < 1020;
            final queueAsOverlay = constraints.maxWidth < 1240;
            return Column(
              children: <Widget>[
                Expanded(
                  child: Row(
                    children: <Widget>[
                      _DesktopSidebar(
                        compact: compactSidebar,
                        selected: selected,
                        onSelected: _go,
                      ),
                      Expanded(
                        child: Stack(
                          children: <Widget>[
                            Positioned.fill(
                              child: selected == DesktopDestination.settings
                                  ? _DesktopSettingsPanel(
                                      onClose: () =>
                                          _go(DesktopDestination.home),
                                    )
                                  : Center(
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 1500,
                                        ),
                                        child: widget.navigationShell,
                                      ),
                                    ),
                            ),
                            if (_queueOpen && queueAsOverlay)
                              Positioned(
                                top: 12,
                                right: 12,
                                bottom: 12,
                                child: _DesktopQueuePanel(
                                  onClose: () =>
                                      setState(() => _queueOpen = false),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (_queueOpen && !queueAsOverlay)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(0, 12, 12, 12),
                          child: _DesktopQueuePanel(
                            onClose: () => setState(() => _queueOpen = false),
                          ),
                        ),
                    ],
                  ),
                ),
                _DesktopPlayerBar(
                  queueOpen: _queueOpen,
                  onToggleQueue: () => setState(() => _queueOpen = !_queueOpen),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DesktopSidebar extends ConsumerWidget {
  const _DesktopSidebar({
    required this.compact,
    required this.selected,
    required this.onSelected,
  });

  final bool compact;
  final DesktopDestination selected;
  final ValueChanged<DesktopDestination> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final activeDownloads = ref.watch(
      downloadsProvider.select(
        (async) =>
            async.value
                ?.where(
                  (d) => d.status == 'DOWNLOADING' || d.status == 'QUEUED',
                )
                .length ??
            0,
      ),
    );
    final items =
        <({DesktopDestination dest, String label, IconData icon, int badge})>[
          (
            dest: DesktopDestination.home,
            label: context.s.home,
            icon: CupertinoIcons.house_fill,
            badge: 0,
          ),
          (
            dest: DesktopDestination.radio,
            label: context.s.radio,
            icon: CupertinoIcons.antenna_radiowaves_left_right,
            badge: 0,
          ),
          (
            dest: DesktopDestination.search,
            label: context.s.search,
            icon: CupertinoIcons.search,
            badge: 0,
          ),
          (
            dest: DesktopDestination.library,
            label: context.s.library,
            icon: CupertinoIcons.square_stack,
            badge: 0,
          ),
          (
            dest: DesktopDestination.downloads,
            label: context.s.downloads,
            icon: CupertinoIcons.arrow_down_circle,
            badge: activeDownloads,
          ),
        ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
      child: MornyeGlass.navigation(
        radius: 24,
        blurEnabled: ref.watch(glassActuallyEnabledProvider),
        samplesBackdrop: false,
        child: SizedBox(
          width: compact ? 72 : 232,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: EdgeInsets.fromLTRB(
                  compact ? 0 : 18,
                  18,
                  compact ? 0 : 18,
                  14,
                ),
                child: compact
                    ? PocoyiIcon(
                        CupertinoIcons.music_note,
                        size: 28,
                        color: MornyeRed.redOf(context),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'PocoyiTUBE',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                          Text(
                            'Music',
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: MornyeRed.redOf(context),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
              ),
              for (final item in items)
                _SidebarItem(
                  compact: compact,
                  label: item.label,
                  icon: item.icon,
                  badge: item.badge,
                  selected: selected == item.dest,
                  onTap: () => onSelected(item.dest),
                ),
              const Spacer(),
              if (!compact)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
                  child: Text(
                    'Ctrl+K  ${context.s.search}\n'
                    'Espacio  ${context.s.play}\n'
                    '← →  ${context.s.previous} / ${context.s.next}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                ),
              _SidebarItem(
                compact: compact,
                label: context.s.settings,
                icon: CupertinoIcons.gear,
                badge: 0,
                selected: selected == DesktopDestination.settings,
                onTap: () => onSelected(DesktopDestination.settings),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
    required this.compact,
    required this.label,
    required this.icon,
    required this.badge,
    required this.selected,
    required this.onTap,
  });

  final bool compact;
  final String label;
  final IconData icon;
  final int badge;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final red = MornyeRed.redOf(context);
    final foreground = widget.selected
        ? red
        : theme.colorScheme.onSurface.withValues(alpha: _hover ? 1 : 0.78);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Tooltip(
          message: widget.compact ? widget.label : '',
          child: Material(
            color: widget.selected
                ? red.withValues(alpha: 0.14)
                : _hover
                ? theme.colorScheme.onSurface.withValues(alpha: 0.07)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: widget.onTap,
              child: SizedBox(
                height: 44,
                child: Row(
                  mainAxisAlignment: widget.compact
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: <Widget>[
                    if (!widget.compact) const SizedBox(width: 12),
                    Stack(
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        PocoyiIcon(widget.icon, size: 22, color: foreground),
                        if (widget.badge > 0)
                          Positioned(
                            right: -8,
                            top: -6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: PocoyiDesign.badgeBackground,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${widget.badge}',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: PocoyiDesign.badgeForeground,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (!widget.compact) ...<Widget>[
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: widget.selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: foreground,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ajustes como panel de escritorio: mismo contenido real, con su
/// navegación interna, sin hoja de teléfono ni tirador.
class _DesktopSettingsPanel extends StatelessWidget {
  const _DesktopSettingsPanel({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (routeContext) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 18, 16, 8),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          context.s.settings,
                          style: PocoyiDesign.tabTitle.copyWith(
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('desktop-settings-close'),
                        tooltip: context.s.close,
                        onPressed: onClose,
                        icon: const PocoyiIcon(Icons.close, size: 26),
                      ),
                    ],
                  ),
                ),
                const Expanded(child: SettingsContent()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Panel lateral de cola: visible junto al contenido en ventana
/// ancha, flotante en ventana angosta. Clic suena esa rola, clic
/// derecho abre el menú de la canción.
class _DesktopQueuePanel extends ConsumerWidget {
  const _DesktopQueuePanel({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final queue = ref.watch(playerStateProvider.select((s) => s.queue));
    final currentIndex = ref.watch(
      playerStateProvider.select((s) => s.currentIndex),
    );
    return MornyeGlass.navigation(
      radius: 24,
      blurEnabled: ref.watch(glassActuallyEnabledProvider),
      samplesBackdrop: false,
      child: SizedBox(
        width: 330,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 8, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      context.s.upNext,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: context.s.close,
                    onPressed: onClose,
                    icon: const PocoyiIcon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            Expanded(
              child: queue.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          context.s.emptyQueue,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      addAutomaticKeepAlives: false,
                      padding: const EdgeInsets.only(bottom: 12),
                      // Fila 44 + padding 6+6 = 56 exactos.
                      itemExtent: 56,
                      itemCount: queue.length,
                      itemBuilder: (context, index) {
                        final track = queue[index];
                        return _QueueRow(
                          key: ValueKey(
                            'desktop-queue-${track.videoId}-$index',
                          ),
                          track: track,
                          current: index == currentIndex,
                          onTap: () =>
                              ref.read(hostChannelProvider).playAt(index),
                          onSecondaryTap: (anchor) => showSongContextMenu(
                            context,
                            ref,
                            track.toMediaItem(),
                            anchor: anchor,
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QueueRow extends StatefulWidget {
  const _QueueRow({
    super.key,
    required this.track,
    required this.current,
    required this.onTap,
    required this.onSecondaryTap,
  });

  final PlayerTrack track;
  final bool current;
  final VoidCallback onTap;
  final ValueChanged<Offset> onSecondaryTap;

  @override
  State<_QueueRow> createState() => _QueueRowState();
}

class _QueueRowState extends State<_QueueRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final red = MornyeRed.redOf(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onSecondaryTapDown: (details) =>
            widget.onSecondaryTap(details.globalPosition),
        child: Material(
          color: widget.current
              ? red.withValues(alpha: 0.13)
              : _hover
              ? theme.colorScheme.onSurface.withValues(alpha: 0.07)
              : Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                children: <Widget>[
                  CoverImage(
                    url: widget.track.thumbnailUrl,
                    videoId: widget.track.videoId,
                    width: 44,
                    height: 44,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        ExplicitTitle(
                          title: widget.track.title,
                          explicit: widget.track.explicit,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: widget.current
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: widget.current ? red : null,
                          ),
                        ),
                        Text(
                          widget.track.channel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.current)
                    PocoyiIcon(CupertinoIcons.waveform, size: 18, color: red),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reproductor inferior de escritorio: portada, controles,
/// progreso buscable, volumen y cola. Sin rola se queda como barra
/// tranquila (en PC el reproductor no aparece y desaparece).
class _DesktopPlayerBar extends ConsumerStatefulWidget {
  const _DesktopPlayerBar({
    required this.queueOpen,
    required this.onToggleQueue,
  });

  final bool queueOpen;
  final VoidCallback onToggleQueue;

  @override
  ConsumerState<_DesktopPlayerBar> createState() => _DesktopPlayerBarState();
}

class _DesktopPlayerBarState extends ConsumerState<_DesktopPlayerBar> {
  double? _seekingMs;
  double _volumeBeforeMute = 1;

  static String _time(int ms) {
    final total = math.max(0, ms ~/ 1000);
    final minutes = total ~/ 60;
    final seconds = total % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final player = ref.watch(playerStateProvider);
    final host = ref.read(hostChannelProvider);
    final duration = math.max(1, player.durationMs);
    final position = (_seekingMs ?? player.positionMs.toDouble()).clamp(
      0.0,
      duration.toDouble(),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: MornyeGlass.navigation(
        radius: 24,
        blurEnabled: ref.watch(glassActuallyEnabledProvider),
        samplesBackdrop: false,
        child: SizedBox(
          height: 86,
          child: Row(
            children: <Widget>[
              const SizedBox(width: 14),
              MouseRegion(
                cursor: player.hasTrack
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.basic,
                child: GestureDetector(
                  onTap: player.hasTrack ? () => context.push('/player') : null,
                  child: CoverImage(
                    url: player.thumbnailUrl,
                    videoId: player.videoId,
                    width: 58,
                    height: 58,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 180,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    ExplicitTitle(
                      title: player.hasTrack
                          ? player.title!
                          : context.s.noTrack,
                      explicit: player.explicit,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      player.channel ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: player.isLiked
                    ? context.s.removeFavorite
                    : context.s.favorite,
                onPressed: player.hasTrack
                    ? () => unawaited(host.toggleLike())
                    : null,
                icon: PocoyiIcon(
                  player.isLiked
                      ? CupertinoIcons.star_fill
                      : CupertinoIcons.star,
                  color: player.isLiked ? MornyeRed.redOf(context) : null,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: context.s.shuffle,
                onPressed: () => unawaited(host.toggleShuffle()),
                icon: PocoyiIcon(
                  CupertinoIcons.shuffle,
                  size: 20,
                  color: player.shuffle ? MornyeRed.redOf(context) : null,
                ),
              ),
              IconButton(
                tooltip: context.s.previous,
                onPressed: player.hasTrack
                    ? () => unawaited(host.previous())
                    : null,
                icon: const PocoyiIcon(CupertinoIcons.backward_fill, size: 24),
              ),
              IconButton(
                key: const ValueKey('desktop-play-pause'),
                tooltip: context.s.play,
                onPressed: player.hasTrack
                    ? () => unawaited(host.togglePlay())
                    : null,
                iconSize: 40,
                icon: player.isBuffering || player.isLoadingStream
                    ? const SizedBox.square(
                        dimension: 26,
                        child: CupertinoActivityIndicator(radius: 11),
                      )
                    : PocoyiIcon(
                        player.isPlaying
                            ? CupertinoIcons.pause_circle_fill
                            : CupertinoIcons.play_circle_fill,
                      ),
              ),
              IconButton(
                tooltip: context.s.next,
                onPressed: player.hasTrack
                    ? () => unawaited(host.next())
                    : null,
                icon: const PocoyiIcon(CupertinoIcons.forward_fill, size: 24),
              ),
              IconButton(
                tooltip: context.s.repeat,
                onPressed: () => unawaited(host.cycleRepeatMode()),
                icon: PocoyiIcon(
                  player.repeatMode == 2
                      ? CupertinoIcons.repeat_1
                      : CupertinoIcons.repeat,
                  size: 20,
                  color: player.repeatMode != 0
                      ? MornyeRed.redOf(context)
                      : null,
                ),
              ),
              const SizedBox(width: 18),
              Text(_time(position.round()), style: theme.textTheme.bodySmall),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 300),
                  child: Slider(
                    value: position,
                    max: duration.toDouble(),
                    onChanged: player.hasTrack
                        ? (value) => setState(() => _seekingMs = value)
                        : null,
                    onChangeEnd: player.hasTrack
                        ? (value) {
                            setState(() => _seekingMs = null);
                            unawaited(host.seekTo(value.round()));
                          }
                        : null,
                  ),
                ),
              ),
              Text(_time(player.durationMs), style: theme.textTheme.bodySmall),
              const Spacer(),
              IconButton(
                tooltip: context.s.volume,
                onPressed: () {
                  if (player.volume > 0) {
                    _volumeBeforeMute = player.volume;
                    unawaited(host.setVolume(0));
                  } else {
                    unawaited(host.setVolume(_volumeBeforeMute));
                  }
                },
                icon: PocoyiIcon(
                  player.volume == 0
                      ? CupertinoIcons.speaker_slash_fill
                      : CupertinoIcons.speaker_2_fill,
                  size: 20,
                ),
              ),
              SizedBox(
                width: 110,
                child: Slider(
                  value: player.volume.clamp(0.0, 1.0),
                  onChanged: (value) => unawaited(host.setVolume(value)),
                ),
              ),
              IconButton(
                key: const ValueKey('desktop-queue-toggle'),
                tooltip: context.s.upNext,
                onPressed: widget.onToggleQueue,
                icon: PocoyiIcon(
                  CupertinoIcons.list_bullet,
                  color: widget.queueOpen ? MornyeRed.redOf(context) : null,
                ),
              ),
              IconButton(
                tooltip: context.s.lyrics,
                onPressed: player.hasTrack
                    ? () => context.push('/player')
                    : null,
                icon: const PocoyiIcon(CupertinoIcons.text_quote, size: 20),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}
