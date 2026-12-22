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
                        child: DjOrb(amplitude: dj.amplitude, baseSize: 24),
                      )
                    : MixingCoverImage(
                        url: thumbnailUrl,
                        videoId: videoId,
                        width: material ? 48 : MornyeBarSizes.miniCover,
                        height: material ? 48 : MornyeBarSizes.miniCover,
                        borderRadius: BorderRadius.circular(material ? 16 : 8),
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
                    ),
                  ),
                  Text(
                    dj.speaking ? dj.script : (channel ?? ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.secondary,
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
              IconButton.filledTonal(
                icon: PocoyiIcon(isPlaying ? Icons.pause : Icons.play_arrow),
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
            // Botón siguiente: en compacto se cierra continuo
            // (1.0.8+94). Mornye usa `forward_fill`.
            if (compactAmount != null)
              ValueListenableBuilder<double>(
                valueListenable: compactAmount,
                child: IconButton(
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
                      width: 48 * (1 - a),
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
      return Card(
        color: theme.colorScheme.surfaceContainerHigh,
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: Material(color: Colors.transparent, child: content),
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
