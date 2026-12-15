import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../widgets/cover_image.dart';

/// Portada con crossfade AutoMix: durante la transición la portada
/// anterior se desvanece y la siguiente aparece, sincronizada con
/// el avance del fundido de audio que manda el host (`mixProgress`,
/// ticks de ~250 ms suavizados aquí a fotograma).
class MixingCoverImage extends ConsumerWidget {
  const MixingCoverImage({
    super.key,
    required this.url,
    this.videoId,
    this.width,
    this.height,
    this.borderRadius = BorderRadius.zero,
    this.iconSize = 24,
  });

  final String? url;
  final String? videoId;
  final double? width;
  final double? height;
  final BorderRadius borderRadius;
  final double iconSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mix = ref.watch(
      playerStateProvider.select(
        (s) => (
          s.isMixing,
          s.mixingNextThumbnailUrl,
          s.mixingNextVideoId,
          s.mixProgress,
        ),
      ),
    );
    final current = CoverImage(
      url: url,
      videoId: videoId,
      width: width,
      height: height,
      borderRadius: borderRadius,
      iconSize: iconSize,
    );
    final nextUrl = mix.$2;
    if (!mix.$1 || (nextUrl == null && (mix.$3?.isEmpty ?? true))) {
      return current;
    }
    return Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        current,
        Positioned.fill(
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: mix.$4.clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 350),
            curve: Curves.linear,
            builder: (context, progress, child) =>
                Opacity(opacity: progress, child: child),
            child: CoverImage(
              url: nextUrl,
              videoId: mix.$3,
              width: width,
              height: height,
              borderRadius: borderRadius,
              iconSize: iconSize,
            ),
          ),
        ),
      ],
    );
  }
}
