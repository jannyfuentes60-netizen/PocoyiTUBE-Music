import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/media.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/providers/providers.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/mornye_sheet.dart';
import '../../widgets/song_row.dart';
import '../dj/dj_session.dart';
import '../../widgets/pocoyi_icon.dart';

/// "Seguir escuchando" — PORT FIEL de Mornye fase 3.4
/// (`mornye_player_queue.dart`).
///
/// En Mornye la cola es la **página 2** del reproductor (no una hoja):
/// `UpNextPage` va en el `PageView` del reproductor. La hoja
/// (`showUpNextSheet`, mismo contenido en `showMornyeSheet`) queda
/// para quien la abra desde fuera del reproductor.
///
/// * **Solo lo que sigue**: `start = currentIndex + 1`, filas =
///   `queue.sublist(start)`. La rola que suena NO está en la lista:
///   la 3.3 mostraba toda la cola con la actual resaltada y se abría
///   en ella; Mornye no la muestra.
/// * Botones de modo (shuffle / repeat / autoplay): cápsulas
///   `StadiumBorder`, fondo blanco 0.30 seleccionado / 0.12 apagado,
///   alto mínimo 44 dp, padding horizontal 8, icono 24 dp, hueco 12,
///   padding horizontal 28. AutoMix NO va (decisión del usuario).
/// * Título "Seguir escuchando" (`titleLarge` w600) + subtítulo
///   "Autoplay desde la biblioteca" cuando el autoplay está activo y
///   no hay repeat; bloqueo de cola (`lock_open` desbloqueada /
///   `lock_fill` bloqueada, fondo blanco 0.3 bloqueada, 44 dp,
///   icono 20). Sin guardar-como-playlist: no existe ninguna
///   playlist (fase 6).
/// * Filas: `ListTile` minTileHeight 55, minVerticalPadding 6,
///   contentPadding start 12, portada 40 dp radio 6, título
///   bodyLarge blanco, subtítulo bodySmall blanco 0.7, padding de
///   lista horizontal 16 / abajo 8. Sin tirador de arrastre: el host
///   no expone reordenar ni quitar (en Mornye es el inicio del
///   arrastre de reordenar, aquí sería un control muerto).
/// * Vacía: texto alineado a la izquierda, padding 28, bodyMedium
///   blanco 0.7 ("La cola está vacía" si no hay cola; "Nada en cola
///   después de esta rola" si la rola que suena es la última).
/// * Cada fila: tap → `playAt(start + index)` del host, háptico
///   ligero. El refill de autoplay sigue siendo el del host
///   (`fetchAutoplay`).
class UpNextPage extends ConsumerStatefulWidget {
  const UpNextPage({
    super.key,
    required this.player,
    required this.onPlayAt,
    this.onClose,
    this.compact = false,
  });

  final PlayerState player;
  final ValueChanged<int> onPlayAt;

  /// Cierra la superficie que contiene la cola (hoja). En la página
  /// del reproductor es null: ahí la cola se cierra volviendo a la
  /// página 0.
  final VoidCallback? onClose;

  /// Apaisado: sin fila de modos y título pegado, para que la
  /// lista tenga alto real en ~360 dp de pantalla.
  final bool compact;

  @override
  ConsumerState<UpNextPage> createState() => _UpNextPageState();
}

class _UpNextPageState extends ConsumerState<UpNextPage> {
  final ScrollController _scroll = ScrollController();
  DateTime _lastLoadMore = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    // Radio: al bajar cerca del final se piden más rolas ya,
    // sin esperar a que la cola casi se acabe.
    _scroll.addListener(() {
      if (!widget.player.radioActive || !_scroll.hasClients) return;
      final pos = _scroll.position;
      if (pos.pixels < pos.maxScrollExtent - 480) return;
      final now = DateTime.now();
      if (now.difference(_lastLoadMore).inSeconds < 5) return;
      _lastLoadMore = now;
      ref.read(hostChannelProvider).loadMoreRadio();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Bloqueo de cola (Mornye `queueLocked`): ajuste local; el host no
  /// expone reordenar, así que solo queda el estado del candado.
  bool _locked = false;

  // 1.0.8+92: sublista cacheada por identidad de cola+inicio; antes
  // `queue.sublist(start)` copiaba la cola en cada build.
  List<PlayerTrack>? _upcomingCache;
  List<PlayerTrack>? _queueCache;
  int _startCache = -1;

  List<PlayerTrack> _upcoming(List<PlayerTrack> queue, int start) {
    if (identical(queue, _queueCache) && start == _startCache) {
      return _upcomingCache!;
    }
    _queueCache = queue;
    _startCache = start;
    return _upcomingCache = queue.sublist(start);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final material = isMaterialExpressive(context);
    final scheme = theme.colorScheme;
    // En vidrio la cola vive sobre la portada oscura (blanco); en
    // Material vive sobre la superficie teñida y el texto es el
    // del tema, como la cola de Mornye 5.6.
    final fg = material ? scheme.onSurface : Colors.white;
    final fgSoft = material
        ? scheme.onSurfaceVariant
        : Colors.white.withValues(alpha: 0.7);
    final host = ref.read(hostChannelProvider);
    final autoMix = ref.watch(autoMixProvider);
    final player = widget.player;
    final messenger = ScaffoldMessenger.of(context);
    void snack(String message) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }

    // Solo lo que sigue (Mornye: `start = currentIndex + 1`,
    // `queue.sublist(start)`): la rola que suena no se lista.
    final start = (player.currentIndex + 1).clamp(0, player.queue.length);
    final upcoming = _upcoming(player.queue, start);
    // +114: DJ Pocoyin IA aparece como pista en la fila (antes de
    // las canciones 4, 7, 10...), pero no es canción: no se toca
    // para reproducir, solo anuncia con la bola verde.
    final dj = ref.watch(djSessionProvider);
    final djPositions = dj.active
        ? djRowPositions(dj.playedCount, upcoming.length).toSet()
        : const <int>{};
    final rowCount =
        upcoming.length + djPositions.length + (dj.speaking ? 1 : 0);
    final autoplayOn = true; // El autoplay lo maneja el host siempre.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // Botones de modo: shuffle / repeat / autoplay (Mornye).
        if (!widget.compact)
          Padding(
            padding: EdgeInsets.fromLTRB(
              material ? 16 : 28,
              material ? 12 : 8,
              material ? 16 : 28,
              0,
            ),
            child: Row(
              children: <Widget>[
                _ModeButton(
                  first: true,
                  icon: CupertinoIcons.shuffle,
                  label: player.shuffle
                      ? context.s.shuffleOn
                      : context.s.shuffleOff,
                  selected: player.shuffle,
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    host.toggleShuffle();
                  },
                ),
                SizedBox(width: material ? 2 : 12),
                _ModeButton(
                  icon: player.repeatMode == 2
                      ? CupertinoIcons.repeat_1
                      : CupertinoIcons.repeat,
                  label: switch (player.repeatMode) {
                    1 => context.s.repeatAll,
                    2 => context.s.repeatOne,
                    _ => context.s.repeatOff,
                  },
                  selected: player.repeatMode != 0,
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    host.cycleRepeatMode();
                  },
                ),
                SizedBox(width: material ? 2 : 12),
                _ModeButton(
                  icon: CupertinoIcons.waveform_path,
                  label: autoMix.enabled
                      ? context.s.autoMixOn
                      : context.s.autoMixOff,
                  selected: autoMix.enabled,
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    ref
                        .read(autoMixProvider.notifier)
                        .setEnabled(!autoMix.enabled);
                    snack(
                      autoMix.enabled
                          ? context.s.autoMixOff
                          : context.s.autoMixOn,
                    );
                  },
                ),
                SizedBox(width: material ? 2 : 12),
                _ModeButton(
                  last: true,
                  icon: CupertinoIcons.infinite,
                  label: context.s.autoplayOn,
                  selected: true,
                  onPressed: () => snack(context.s.autoplayHost),
                ),
              ],
            ),
          ),
        // Título + bloqueo de cola (Mornye: padding vertical 12
        // dentro de la columna con inset horizontal 28).
        Padding(
          padding: EdgeInsets.fromLTRB(
            material ? 20 : 28,
            widget.compact ? 2 : (material ? 16 : 12),
            material ? 16 : 28,
            widget.compact ? 2 : (material ? 10 : 12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      context.s.keepListening,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: material
                          ? theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: fg,
                            )
                          : theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: fg,
                            ),
                    ),
                    if (player.radioActive && !widget.compact)
                      Text(
                        player.radioTitle == null
                            ? context.s.radioInfinite
                            : context.s.radioFrom(player.radioTitle!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: fgSoft,
                        ),
                      )
                    else if (autoplayOn &&
                        player.repeatMode == 0 &&
                        !widget.compact)
                      Text(
                        context.s.autoplayLibrary,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: fgSoft,
                        ),
                      ),
                  ],
                ),
              ),
              // Sin guardar-como-playlist: no existe ninguna playlist.
              IconButton(
                icon: material
                    ? MaterialGlyphSwap(
                        child: PocoyiIcon(
                          _locked
                              ? CupertinoIcons.lock_fill
                              : CupertinoIcons.lock_open,
                          key: ValueKey<bool>(_locked),
                          size: 20,
                        ),
                      )
                    : PocoyiIcon(
                        _locked
                            ? CupertinoIcons.lock_fill
                            : CupertinoIcons.lock_open,
                        size: 20,
                      ),
                color: fg,
                style: IconButton.styleFrom(
                  minimumSize: Size.square(material ? 48 : 44),
                  backgroundColor: material
                      ? (_locked
                            ? scheme.primary.withValues(alpha: 0.4)
                            : scheme.onSurface.withValues(alpha: 0.16))
                      : Colors.white.withValues(alpha: _locked ? 0.3 : 0),
                  foregroundColor: material
                      ? (_locked ? scheme.onSurface : scheme.onSurfaceVariant)
                      : fg,
                ),
                tooltip: _locked ? context.s.queueLocked : context.s.lockQueue,
                onPressed: () {
                  HapticFeedback.lightImpact();
                  setState(() => _locked = !_locked);
                },
              ),
            ],
          ),
        ),
        if (player.radioActive && !widget.compact)
          Padding(
            padding: EdgeInsets.fromLTRB(
              material ? 16 : 28,
              0,
              material ? 16 : 28,
              8,
            ),
            child: Container(
              padding: material
                  ? const EdgeInsets.symmetric(horizontal: 14, vertical: 8)
                  : EdgeInsets.zero,
              decoration: material
                  ? BoxDecoration(
                      color: scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(24),
                    )
                  : null,
              child: Row(
                children: <Widget>[
                  PocoyiIcon(
                    CupertinoIcons.antenna_radiowaves_left_right,
                    size: 18,
                    color: material
                        ? scheme.onSecondaryContainer
                        : Colors.white,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      player.radioError ??
                          (player.radioLoading
                              ? context.s.radioLoadingMore
                              : context.s.radioInfinite),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: material
                            ? scheme.onSecondaryContainer
                            : Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                  if (player.radioError != null)
                    TextButton(
                      onPressed: () => host.retryRadio(),
                      child: Text(context.s.retry),
                    ),
                  TextButton(
                    onPressed: () => host.stopRadio(),
                    child: Text(context.s.exitRadio),
                  ),
                ],
              ),
            ),
          ),
        if (upcoming.isEmpty)
          Flexible(
            child: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.all(
                  widget.compact ? 12 : (material ? 16 : 28),
                ),
                child: material
                    ? Material(
                        color: scheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(24),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Row(
                            children: <Widget>[
                              Icon(
                                Icons.queue_music,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  player.queue.isEmpty
                                      ? context.s.emptyQueue
                                      : context.s.nothingAfterSong,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : Text(
                        player.queue.isEmpty
                            ? context.s.emptyQueue
                            : context.s.nothingAfterSong,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: fgSoft,
                        ),
                      ),
              ),
            ),
          )
        else
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              addAutomaticKeepAlives: false,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              itemCount: rowCount + (player.radioLoading ? 1 : 0),
              itemExtent: material ? 70 : 60,
              itemBuilder: (context, rawIndex) {
                var index = rawIndex;
                // Fila DJ actual (hablando) arriba de todo.
                if (dj.speaking && rawIndex == 0) {
                  return _djRow(context, dj, current: true);
                }
                if (dj.speaking) index--;
                // Filas DJ antes de su canción.
                var songIndex = index;
                for (final pos in djPositions) {
                  if (pos == songIndex) return _djRow(context, dj);
                  if (pos < songIndex) songIndex--;
                }
                index = songIndex;
                if (index >= upcoming.length) {
                  return Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (material)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        else
                          const CupertinoActivityIndicator(
                            radius: 8,
                            color: Colors.white,
                          ),
                        const SizedBox(width: 10),
                        Text(
                          context.s.radioLoadingMore,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: fgSoft,
                          ),
                        ),
                      ],
                    ),
                  );
                }
                final track = upcoming[index];
                final row = ListTile(
                  key: ValueKey('upnext-${track.videoId}-${start + index}'),
                  contentPadding: EdgeInsetsDirectional.only(
                    start: 12,
                    end: material ? 4 : 0,
                  ),
                  minTileHeight: material ? 68 : 60,
                  minVerticalPadding: 6,
                  // Portada cacheada y decodificada a su tamaño
                  // exacto (antes Image.network a resolución
                  // completa por fila de la cola).
                  leading: CoverImage(
                    url: track.thumbnailUrl,
                    videoId: track.videoId,
                    width: material ? 48 : 44,
                    height: material ? 48 : 44,
                    borderRadius: BorderRadius.circular(material ? 12 : 8),
                    iconSize: 22,
                  ),
                  title: ExplicitTitle(
                    title: track.title,
                    explicit: track.explicit,
                    onDark: !material,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: material ? FontWeight.w600 : null,
                      color: fg,
                    ),
                  ),
                  subtitle: Text(
                    track.channel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        (material
                                ? theme.textTheme.bodyMedium
                                : theme.textTheme.bodySmall)
                            ?.copyWith(color: fgSoft),
                  ),
                  trailing: SongMenuButton(item: track.toMediaItem()),
                  onTap: () {
                    HapticFeedback.lightImpact();
                    widget.onClose?.call();
                    widget.onPlayAt(start + index);
                  },
                );
                if (!material) return row;
                // Fila conectada Mornye 5.6: superficie propia,
                // hueco de 2 dp, extremos con radio grande y
                // esquinas internas cerradas, sin divisores.
                final first = index == 0 && !dj.speaking;
                final last = index >= upcoming.length - 1;
                return Padding(
                  padding: EdgeInsets.only(bottom: last ? 0 : 2),
                  child: Material(
                    color: scheme.surfaceContainer,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(first ? 24 : 4),
                        bottom: Radius.circular(last ? 24 : 4),
                      ),
                    ),
                    child: row,
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

Widget _djRow(BuildContext context, DjSessionState dj, {bool current = false}) {
  final theme = Theme.of(context);
  final material = isMaterialExpressive(context);
  final scheme = theme.colorScheme;
  final fg = material
      ? (current ? scheme.onPrimaryContainer : scheme.onSurface)
      : Colors.white;
  final fgSoft = material
      ? (current
            ? scheme.onPrimaryContainer.withValues(alpha: 0.8)
            : scheme.onSurfaceVariant)
      : Colors.white.withValues(alpha: 0.7);
  final row = ListTile(
    key: ValueKey('upnext-dj-pocoyin-$current-${dj.playedCount}'),
    contentPadding: const EdgeInsetsDirectional.only(start: 12),
    minTileHeight: material ? 68 : 60,
    minVerticalPadding: 6,
    leading: SizedBox(
      width: material ? 48 : 44,
      height: material ? 48 : 44,
      child: Center(
        child: DjOrb(amplitude: current ? dj.amplitude : 0.25, baseSize: 26),
      ),
    ),
    title: Text(
      'DJ Pocoyin IA',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyLarge?.copyWith(
        color: fg,
        fontWeight: material ? FontWeight.w600 : null,
      ),
    ),
    subtitle: Text(
      current ? dj.script : 'Presentación con voz',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(color: fgSoft),
    ),
    onTap: null,
  );
  if (!material) return row;
  // La presentación que suena es la tarjeta de la cola: contenedor
  // primario; las que vienen, superficie conectada tranquila.
  return Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Material(
      color: current ? scheme.primaryContainer : scheme.surfaceContainer,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: row,
    ),
  );
}

/// Botón de modo de la cola (Mornye `modeButton`): cápsula con fondo
/// blanco 0.30 seleccionado / 0.12 apagado, alto mínimo 44 dp.
class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.first = false,
    this.last = false,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onPressed;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final material = isMaterialExpressive(context);
    final scheme = Theme.of(context).colorScheme;
    if (!material) {
      return Expanded(
        child: Semantics(
          selected: selected,
          child: Tooltip(
            message: label,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white.withValues(
                  alpha: selected ? 0.30 : 0.12,
                ),
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                shape: const StadiumBorder(),
              ),
              onPressed: onPressed,
              child: PocoyiIcon(icon, semanticLabel: label, size: 24),
            ),
          ),
        ),
      );
    }
    // Segmento conectado Mornye 5.6: extremos redondos, esquinas
    // internas cerradas, velo del color de texto en reposo y velo
    // del acento al elegir; el relleno se tiñe, no salta.
    final radius = BorderRadius.horizontal(
      left: Radius.circular(first ? 24 : 4),
      right: Radius.circular(last ? 24 : 4),
    );
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Tooltip(
          message: label,
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: selected ? 1 : 0),
            duration: MaterialMotion.reduced(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            builder: (context, t, _) {
              final fill = Color.lerp(
                scheme.onSurface.withValues(alpha: 0.16),
                scheme.primary.withValues(alpha: 0.4),
                t,
              )!;
              final fg = Color.lerp(
                scheme.onSurfaceVariant,
                scheme.onSurface,
                t,
              )!;
              return Material(
                color: fill,
                borderRadius: radius,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onPressed,
                  borderRadius: radius,
                  child: SizedBox(
                    height: 48,
                    child: Center(
                      child: MaterialGlyphSwap(
                        child: PocoyiIcon(
                          icon,
                          key: ValueKey<bool>(selected),
                          semanticLabel: label,
                          size: 24,
                          color: fg,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Hoja "A continuación" con el mismo contenido de la página 2, en
/// `showMornyeSheet` (vidrio real, entrada slow 500 ms / salida fast
/// 250 ms). El arrastre hacia abajo en la hoja minimiza el
/// reproductor (no solo la hoja); el scrim y Atrás solo cierran la hoja.
Future<void> showUpNextSheet(
  BuildContext context, {
  required PlayerState player,
  required ValueChanged<int> onPlayAt,
  required VoidCallback onMinimizePlayer,
}) {
  return showMornyeSheet<void>(
    context,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          // El arrastre hacia abajo en la hoja minimiza el reproductor
          // (no solo la hoja); el scrim y Atrás solo cierran la hoja.
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) > 1000) {
              Navigator.of(context).pop();
              onMinimizePlayer();
            }
          },
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.72,
            child: UpNextPage(
              player: player,
              onPlayAt: onPlayAt,
              onClose: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ],
    ),
  );
}
