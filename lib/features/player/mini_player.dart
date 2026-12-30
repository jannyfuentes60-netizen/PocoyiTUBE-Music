import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/providers.dart';
import '../../core/theme/mornye_theme.dart';
import '../../core/theme/mornye_tokens.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/mornye_glass_press.dart';
import '../../widgets/song_row.dart';
import '../dj/dj_session.dart';
import 'mixing_cover.dart';
import 'sleep_timer_sheet.dart';
import '../../widgets/pocoyi_icon.dart';

/// La pastilla del mini reproductor (Mornye `mini_player.dart`).
///
/// * Se oculta cuando no hay nada sonando (`SizedBox.shrink()`).
/// * Portada **38×38** (`coverMini` de Mornye), radio 6, con el Hero
///   `'now-playing-artwork'` compartido con el reproductor completo.
/// * Tap abre el reproductor completo; swipe arriba también (umbral
///   48 px o velocidad > 300); swipes laterales cambian de rola.
/// * En compacto se oculta el botón siguiente y el padding horizontal
///   baja a 8 (12 en normal); el padding vertical es 0.
/// * **NO hay barra de progreso en la pastilla** (Mornye).
/// * Aparición sin animación propia: cuando llega una rola, la pastilla
///   aparece de golpe; su altura solo se anima como parte del pliegue
///   de la barra.
/// * `bare`: sin vidrio propio (va dentro de la pastilla compacta de
///   la barra, que ya es vidrio).
/// * 90 fps: NO observa el estado entero del reproductor (el ticker
///   nativo emite ~cada 250 ms con la posición). Solo los cinco campos
///   que pinta, con `.select()`: un tick de posición no reconstruye
///   la pastilla, la portada ni el Hero.
class MiniPlayer extends ConsumerStatefulWidget {
  const MiniPlayer({
    super.key,
    this.compact = false,
    this.compactAmount,
    this.bare = false,
  });

  final bool compact;

  /// 1.0.8+94: compacidad continua 0..1 de la división de la
  /// barra. Con esto el botón siguiente se cierra por ancho/
  /// opacidad y los paddings se mueven con la base, sin recrear
  /// el MiniPlayer a mitad del morph (el pop de la +93).
  final ValueListenable<double>? compactAmount;
  final bool bare;

  @override
  ConsumerState<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends ConsumerState<MiniPlayer> {
  double _dragDx = 0;
  double _dragDy = 0;

  void _openPlayer() => context.push('/player');

  @override
  Widget build(BuildContext context) {
    // 90 fps: cinco `.select()` en vez de observar el estado entero.
    // El ticker de posición (~250 ms) crea un PlayerState nuevo por
    // tick; con el estado entero esto reconstruía la pastilla, la
    // portada (Image.network + Hero) y los botones 4 veces por segundo.
    final hasTrack = ref.watch(
      playerStateProvider.select((state) => state.hasTrack),
    );
    if (!hasTrack) return const SizedBox.shrink();
    final title = ref.watch(playerStateProvider.select((state) => state.title));
    final channel = ref.watch(
      playerStateProvider.select((state) => state.channel),
    );
    final thumbnailUrl = ref.watch(
      playerStateProvider.select((state) => state.thumbnailUrl),
    );
    final videoId = ref.watch(
      playerStateProvider.select((state) => state.videoId),
    );
    final isPlaying = ref.watch(
      playerStateProvider.select((state) => state.isPlaying),
    );
    final explicit = ref.watch(
      playerStateProvider.select((state) => state.explicit),
    );

    // +114: mientras Pocoyin habla, el mini reproductor normal lo
    // muestra como la pista actual (bola verde, no portada).
    final dj = ref.watch(djSessionProvider);
    final material =
        ref.watch(designStyleProvider) == DesignStyle.materialExpressive;
    final host = ref.read(hostChannelProvider);
    final theme = Theme.of(context);
    final compactAmount = widget.compactAmount;
    double amountOf(double? value) => value ?? (widget.compact ? 1.0 : 0.0);
    Widget gap() {
      if (compactAmount == null) {
        return SizedBox(width: widget.compact ? 8 : 12);
      }
      return ValueListenableBuilder<double>(
        valueListenable: compactAmount,
        builder: (context, value, _) =>
            SizedBox(width: 12 - 4 * amountOf(value)),
      );
    }

    final content = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _openPlayer,
      onVerticalDragStart: (_) => _dragDy = 0,
      onVerticalDragUpdate: (details) => _dragDy += details.delta.dy,
      onVerticalDragEnd: (details) {
        // Swipe arriba abre el reproductor (umbral 48 px o velocidad
        // mayor que 300).
        if (_dragDy < -48 || (details.primaryVelocity ?? 0) < -300) {
          _openPlayer();
        }
        _dragDy = 0;
      },
      onHorizontalDragStart: (_) => _dragDx = 0,
      onHorizontalDragUpdate: (details) => _dragDx += details.delta.dx,
      onHorizontalDragEnd: (details) {
        // Swipes laterales cambian de rola: izquierda → siguiente,
        // derecha → anterior.
        final velocity = details.primaryVelocity ?? 0;
        if (_dragDx < -60 || velocity < -300) {
          HapticFeedback.lightImpact();
          host.next();
        } else if (_dragDx > 60 || velocity > 300) {
          HapticFeedback.lightImpact();
          host.previous();
        }
        _dragDx = 0;
      },
      child: SizedBox(
        height: material ? 64 : MornyeBarSizes.playerRowHeight,
        child: Row(
          children: <Widget>[
            gap(),
            RepaintBoundary(
              child: Hero(
                tag: 'now-playing-artwork',
                child: dj.speaking
                    ? Center(
                        child: material
                            ? Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.secondaryContainer,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Center(
                                  child: DjOrb(
                                    amplitude: dj.amplitude,
                                    baseSize: 24,
                                  ),
                                ),
                              )
                            : DjOrb(amplitude: dj.amplitude, baseSize: 24),
                      )
                    : MixingCoverImage(
                        url: thumbnailUrl,
                        videoId: videoId,
                        width: material ? 44 : MornyeBarSizes.miniCover,
                        height: material ? 44 : MornyeBarSizes.miniCover,
                        borderRadius: BorderRadius.circular(material ? 12 : 8),
                      ),
              ),
            ),
            gap(),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  ExplicitTitle(
                    title: dj.speaking ? 'DJ Pocoyin IA' : (title ?? ''),
                    explicit: explicit,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: material ? theme.colorScheme.onSurface : null,
                    ),
                  ),
                  Text(
                    dj.speaking ? dj.script : (channel ?? ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: material
                          ? theme.colorScheme.onSurfaceVariant
                          : theme.colorScheme.secondary,
                    ),
                  ),
                ],
              ),
            ),
            // 1.0.13+126: cuenta regresiva del temporizador solo
            // mientras está activo (apagado no ocupa ni un píxel);
            // en compacto se esconde para no apretar la pastilla.
            if (!widget.compact) const SleepTimerChip(),
            if (material)
              _MiniPlayButton(
                isPlaying: isPlaying,
                onPressed: () {
                  HapticFeedback.lightImpact();
                  host.togglePlay();
                },
              )
            else
              IconButton(
                icon: PocoyiIcon(
                  isPlaying
                      ? CupertinoIcons.pause_fill
                      : CupertinoIcons.play_fill,
                ),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  host.togglePlay();
                },
              ),
            if (material) const SizedBox(width: 8),
            // Botón siguiente: en compacto se cierra continuo
            // (1.0.8+94). Mornye usa `forward_fill`.
            if (compactAmount != null)
              ValueListenableBuilder<double>(
                valueListenable: compactAmount,
                child: material
                    ? IconButton.filledTonal(
                        tooltip: 'Siguiente',
                        style: IconButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          maximumSize: const Size(44, 44),
                          backgroundColor: theme.colorScheme.secondaryContainer,
                          foregroundColor:
                              theme.colorScheme.onSecondaryContainer,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.skip_next, size: 24),
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          host.next();
                        },
                      )
                    : IconButton(
                        icon: const PocoyiIcon(CupertinoIcons.forward_fill),
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          host.next();
                        },
                      ),
                builder: (context, value, child) {
                  final a = amountOf(value).clamp(0.0, 1.0);
                  return ClipRect(
                    child: SizedBox(
                      width: (material ? 52 : 48) * (1 - a),
                      child: IgnorePointer(
                        ignoring: a > 0.5,
                        child: ExcludeSemantics(
                          excluding: a > 0.5,
                          child: Opacity(opacity: 1 - a, child: child),
                        ),
                      ),
                    ),
                  );
                },
              )
            else if (!widget.compact)
              if (material)
                IconButton.filledTonal(
                  tooltip: 'Siguiente',
                  style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
                  icon: const Icon(Icons.skip_next, size: 26),
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    host.next();
                  },
                )
              else
                IconButton(
                  icon: const PocoyiIcon(CupertinoIcons.forward_fill),
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    host.next();
                  },
                ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
    if (material) {
      // Mini flotante Mornye 5.6: tarjeta tonal de radio grande
      // con la línea de progreso pegada abajo (solo Material; la
      // pastilla de vidrio sigue sin progreso). La posición la
      // observa solo esta línea, no toda la tarjeta.
      return Card(
        color: theme.colorScheme.surfaceContainerHigh,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              content,
              Consumer(
                builder: (context, ref, _) {
                  final progress = ref.watch(
                    playerStateProvider.select(
                      (state) => state.durationMs > 0
                          ? (state.positionMs / state.durationMs).clamp(
                              0.0,
                              1.0,
                            )
                          : 0.0,
                    ),
                  );
                  return LinearProgressIndicator(
                    value: progress,
                    minHeight: 2,
                    backgroundColor: theme.colorScheme.onSurface.withValues(
                      alpha: 0.08,
                    ),
                    color: theme.colorScheme.primary,
                  );
                },
              ),
            ],
          ),
        ),
      );
    }
    if (widget.bare) {
      return MornyeGlassPress(
        radius: 34,
        child: Material(color: Colors.transparent, child: content),
      );
    }
    // Vidrio chrome de Mornye (tinte 0.60 oscuro / 0.70 claro): la API
    // real no tiene ctor `.chrome`; es `.navigation` con el tinte chrome.
    // Press de vidrio (glassPress 300 ms / 0.25) como en Mornye.
    return MornyeGlassPress(
      radius: 34,
      child: MornyeGlass.navigation(
        nativeOnIos: true,
        blurEnabled: ref.watch(glassActuallyEnabledProvider),
        tintOpacity: MornyeTheme.chromeOpacity(context),
        child: Material(color: Colors.transparent, child: content),
      ),
    );
  }
}

/// Play/pausa del mini Material (Mornye 5.6): 60×44, redondo en
/// pausa y cuadrado (radio 14) sonando, con el glifo que se
/// intercambia creciendo y un leve ensanche al presionar.
class _MiniPlayButton extends StatefulWidget {
  const _MiniPlayButton({required this.isPlaying, required this.onPressed});

  final bool isPlaying;
  final VoidCallback onPressed;

  @override
  State<_MiniPlayButton> createState() => _MiniPlayButtonState();
}

class _MiniPlayButtonState extends State<_MiniPlayButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduced = MaterialMotion.reduced(context);
    return Listener(
      onPointerDown: (_) => setState(() => _pressed = true),
      onPointerUp: (_) => setState(() => _pressed = false),
      onPointerCancel: (_) => setState(() => _pressed = false),
      child: AnimatedContainer(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        width: _pressed && !reduced ? 69 : 60,
        height: 44,
        child: IconButton.filled(
          tooltip: widget.isPlaying ? 'Pausar' : 'Reproducir',
          style: IconButton.styleFrom(
            minimumSize: const Size(60, 44),
            maximumSize: const Size(69, 44),
            padding: EdgeInsets.zero,
            backgroundColor: scheme.primary,
            foregroundColor: scheme.onPrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(widget.isPlaying ? 14 : 22),
            ),
          ),
          icon: MaterialGlyphSwap(
            child: Icon(
              widget.isPlaying ? Icons.pause : Icons.play_arrow,
              key: ValueKey<bool>(widget.isPlaying),
              size: 24,
            ),
          ),
          onPressed: widget.onPressed,
        ),
      ),
    );
  }
}
