import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/app_strings.dart';
import '../core/providers/providers.dart';
import 'cover_image.dart';
import 'mornye_chrome.dart';
import 'profile_glass_button.dart';

/// Promedio de color de píxeles RGBA, pesando más los píxeles con
/// color (no grises) para que el tinte se parezca a la portada.
Color averageColorFromRgba(Uint8List bytes, int width, int height) {
  if (width <= 0 || height <= 0 || bytes.length < 4) {
    return const Color(0xFF2A1215);
  }
  var r = 0.0;
  var g = 0.0;
  var b = 0.0;
  var weightTotal = 0.0;
  final pixels = width * height;
  final step = pixels > 4096 ? pixels ~/ 4096 : 1;
  for (var pixel = 0; pixel < pixels; pixel += step) {
    final offset = pixel * 4;
    if (offset + 3 >= bytes.length) break;
    final alpha = bytes[offset + 3] / 255;
    if (alpha < 0.5) continue;
    final pr = bytes[offset].toDouble();
    final pg = bytes[offset + 1].toDouble();
    final pb = bytes[offset + 2].toDouble();
    final maxChannel = [pr, pg, pb].reduce((a, b) => a > b ? a : b);
    final minChannel = [pr, pg, pb].reduce((a, b) => a < b ? a : b);
    final saturation = maxChannel == 0
        ? 0.0
        : (maxChannel - minChannel) / maxChannel;
    final weight = 0.35 + saturation;
    r += pr * weight;
    g += pg * weight;
    b += pb * weight;
    weightTotal += weight;
  }
  if (weightTotal == 0) return const Color(0xFF2A1215);
  return Color.fromARGB(
    255,
    (r / weightTotal).round().clamp(0, 255),
    (g / weightTotal).round().clamp(0, 255),
    (b / weightTotal).round().clamp(0, 255),
  );
}

/// Fondo teñido del color de la portada (álbum/playlist, 5.5):
/// degradado del color promedio oscurecido hacia el fondo.
class CoverTintBackground extends StatefulWidget {
  const CoverTintBackground({
    super.key,
    required this.imageUrl,
    required this.child,
  });

  final String? imageUrl;
  final Widget child;

  static final Map<String, Color> _cache = <String, Color>{};

  @override
  State<CoverTintBackground> createState() => _CoverTintBackgroundState();
}

class _CoverTintBackgroundState extends State<CoverTintBackground> {
  Color _color = const Color(0xFF2A1215);
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant CoverTintBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) _resolve();
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  void _detach() {
    final stream = _stream;
    final listener = _listener;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
    _stream = null;
    _listener = null;
  }

  void _resolve() {
    _detach();
    final url = widget.imageUrl?.trim();
    if (url == null || url.isEmpty || !url.startsWith('http')) return;
    final cached = CoverTintBackground._cache[url];
    if (cached != null) {
      _color = cached;
      return;
    }
    // Solo se necesita el color medio: pedir/decodificar la
    // miniatura de 96 px, no la portada completa de 1080.
    final stream = ResizeImage(
      NetworkImage(CoverImage.sizedCoverUrl(url, 96)),
      width: 96,
      height: 96,
    ).resolve(const ImageConfiguration());
    _stream = stream;
    _listener = ImageStreamListener((info, _) async {
      final data = await info.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (!mounted || data == null) return;
      final color = averageColorFromRgba(
        data.buffer.asUint8List(),
        info.image.width,
        info.image.height,
      );
      CoverTintBackground._cache[url] = color;
      setState(() => _color = color);
    }, onError: (_, _) {});
    stream.addListener(_listener!);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? Colors.black : const Color(0xFFF6F2F2);
    final tint = Color.lerp(_color, Colors.black, dark ? 0.45 : 0.18)!;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            tint.withValues(alpha: dark ? 0.92 : 0.55),
            Color.lerp(tint, base, 0.72)!,
            base,
          ],
          stops: const <double>[0, 0.42, 0.78],
        ),
      ),
      child: widget.child,
    );
  }
}

/// Botón circular liquid glass (atrás/compartir/tres puntos).
class GlassCircleButton extends ConsumerWidget {
  const GlassCircleButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
    this.size = 48,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glassEnabled = ref.watch(glassActuallyEnabledProvider);
    return MornyeGlass.navigation(
      radius: size / 2,
      blurEnabled: glassEnabled,
      child: SizedBox.square(
        dimension: size,
        child: IconButton(
          padding: EdgeInsets.zero,
          icon: Icon(icon, size: size >= 48 ? 23 : 20),
          color: selected ? Theme.of(context).colorScheme.primary : null,
          tooltip: tooltip,
          onPressed: onPressed == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onPressed!();
                },
        ),
      ),
    );
  }
}

/// Barra superior de álbum/playlist/artista/detalle de rola, pegada
/// arriba acompañando el scroll: atrás
/// a la izquierda en su círculo; compartir + tres puntos a la
/// derecha dentro de UNA pastilla liquid glass (captura 5.5).
class CollectionTopBar extends ConsumerWidget {
  const CollectionTopBar({
    super.key,
    required this.onShare,
    required this.onMenu,
    this.showActions = true,
  });

  final VoidCallback onShare;
  final void Function(Offset anchor) onMenu;

  /// Falso en ventanas anidadas (Ver todo): solo regresar, sin
  /// Hero de personita entre los mismos botones.
  final bool showActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glassEnabled = ref.watch(glassActuallyEnabledProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        MediaQuery.paddingOf(context).top + 8,
        16,
        8,
      ),
      child: Row(
        children: <Widget>[
          GlassCircleButton(
            icon: CupertinoIcons.chevron_back,
            tooltip: context.s.back,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const Spacer(),
          if (showActions)
            // La pastilla compartir+••• es la personita estirada:
            // mismo Hero que el botón pegado arriba en las pestañas.
            // Al salir de la colección, regresar se va con la página
            // y esta pastilla se encoge de vuelta a la personita.
            Hero(
              tag: topProfileHeroTag,
              flightShuttleBuilder: topProfileFlightShuttle,
              child: MorphingTopActionsFace(
                icons: const <IconData>[
                  CupertinoIcons.share,
                  CupertinoIcons.ellipsis,
                ],
                child: MornyeGlass.navigation(
                  radius: 24,
                  blurEnabled: glassEnabled,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      SizedBox.square(
                        dimension: 48,
                        child: IconButton(
                          icon: const Icon(CupertinoIcons.share, size: 23),
                          tooltip: context.s.share,
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            onShare();
                          },
                        ),
                      ),
                      Builder(
                        builder: (buttonContext) => SizedBox.square(
                          dimension: 48,
                          child: IconButton(
                            icon: const Icon(CupertinoIcons.ellipsis, size: 23),
                            tooltip: context.s.moreOptions,
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              final box = buttonContext.findRenderObject();
                              final anchor = box is RenderBox
                                  ? box.localToGlobal(
                                      box.size.center(Offset.zero),
                                    )
                                  : Offset(
                                      MediaQuery.sizeOf(context).width - 38,
                                      90,
                                    );
                              onMenu(anchor);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// [CollectionTopBar] pegada arriba acompañando el scroll de
/// playlist/álbum/detalle: regresar a la izquierda y la pastilla
/// compartir+••• a la derecha quedan fijos mientras el contenido
/// pasa debajo del vidrio.
class CollectionTopBarSliver extends StatelessWidget {
  const CollectionTopBarSliver({
    super.key,
    required this.onShare,
    required this.onMenu,
  });

  final VoidCallback onShare;
  final void Function(Offset anchor) onMenu;

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _CollectionTopBarDelegate(
        topPadding: MediaQuery.paddingOf(context).top,
        onShare: onShare,
        onMenu: onMenu,
      ),
    );
  }
}

class _CollectionTopBarDelegate extends SliverPersistentHeaderDelegate {
  const _CollectionTopBarDelegate({
    required this.topPadding,
    required this.onShare,
    required this.onMenu,
  });

  final double topPadding;
  final VoidCallback onShare;
  final void Function(Offset anchor) onMenu;

  // Aire de la barra de estado + 8 + botón 44 + 8, igual que el
  // padding que traía la barra cuando viajaba con el contenido.
  double get _extent => topPadding + 60;

  @override
  double get minExtent => _extent;

  @override
  double get maxExtent => _extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return CollectionTopBar(onShare: onShare, onMenu: onMenu);
  }

  @override
  bool shouldRebuild(covariant _CollectionTopBarDelegate oldDelegate) =>
      oldDelegate.topPadding != topPadding ||
      oldDelegate.onShare != onShare ||
      oldDelegate.onMenu != onMenu;
}

/// Barra superior de pantallas de detalle/lista (Mis listas,
/// Guardados, Artistas, Álbumes, Canciones, Descargas): regresar a
/// la izquierda y la acción de la derecha (p. ej. el + de crear
/// lista) PEGADOS arriba acompañando el scroll, igual que la
/// pastilla compartir+••• de playlist/álbum/artista. La acción de
/// la derecha lleva el mismo Hero de la personita de las pestañas:
/// al entrar, la personita se convierte en ese botón (en el mismo
/// sitio, derecha 16 / arriba +8); al salir, se encoge de vuelta a
/// la personita y regresar se va con la página. El título se
/// encoge un poco y aparece el material de vidrio detrás cuando el
/// contenido pasa por debajo, para que no se encime con la lista.
class DetailTopBarSliver extends StatelessWidget {
  const DetailTopBarSliver({
    super.key,
    required this.title,
    this.action,
    this.onBack,
  });

  final String title;

  /// Botón circular de la derecha (+, compartir, •••…), si la
  /// pantalla tiene uno. Se convierte desde/hacia la personita.
  final Widget? action;

  /// Qué hace regresar; null = `Navigator.maybePop`.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _DetailTopBarDelegate(
        topPadding: MediaQuery.paddingOf(context).top,
        title: title,
        action: action,
        onBack: onBack,
      ),
    );
  }
}

class _DetailTopBarDelegate extends SliverPersistentHeaderDelegate {
  const _DetailTopBarDelegate({
    required this.topPadding,
    required this.title,
    required this.action,
    required this.onBack,
  });

  final double topPadding;
  final String title;
  final Widget? action;
  final VoidCallback? onBack;

  double get _extent => topPadding + 60;

  @override
  double get minExtent => _extent;

  @override
  double get maxExtent => _extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return _DetailTopBar(
      title: title,
      action: action,
      onBack: onBack,
      overlapsContent: overlapsContent,
    );
  }

  @override
  bool shouldRebuild(covariant _DetailTopBarDelegate oldDelegate) =>
      oldDelegate.topPadding != topPadding ||
      oldDelegate.title != title ||
      oldDelegate.action != action ||
      oldDelegate.onBack != onBack;
}

class _DetailTopBar extends ConsumerWidget {
  const _DetailTopBar({
    required this.title,
    required this.action,
    required this.onBack,
    required this.overlapsContent,
  });

  final String title;
  final Widget? action;
  final VoidCallback? onBack;
  final bool overlapsContent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Stack(
      children: <Widget>[
        // Sin cuadro rectangular: fondo continuo de la app y solo
        // un desvanecido suave cuando el contenido pasa debajo de
        // los botones flotantes. Nada de barra sólida borde a borde.
        Positioned.fill(
          child: IgnorePointer(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: overlapsContent ? 1 : 0),
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              builder: (context, progress, _) {
                final bg = Theme.of(context).scaffoldBackgroundColor;
                return DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        bg.withValues(alpha: 0.92 * progress),
                        bg.withValues(alpha: 0.55 * progress),
                        bg.withValues(alpha: 0),
                      ],
                      stops: const <double>[0, 0.72, 1],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            MediaQuery.paddingOf(context).top + 8,
            16,
            8,
          ),
          child: Row(
            children: <Widget>[
              GlassCircleButton(
                icon: CupertinoIcons.chevron_back,
                tooltip: context.s.back,
                onPressed: onBack ?? () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  style: TextStyle(
                    fontSize: overlapsContent ? 22 : 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              if (action != null)
                Hero(
                  tag: topProfileHeroTag,
                  flightShuttleBuilder: topProfileFlightShuttle,
                  child: action!,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
