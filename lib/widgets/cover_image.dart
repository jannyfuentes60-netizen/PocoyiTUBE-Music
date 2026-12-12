import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/models/media.dart';

/// Portada de una canción, con caché y con portada de verdad.
///
/// 4.1: antes las tarjetas usaban `Image.network` directo y caían al
/// icono ♪ cuando el proveedor no mandaba `thumbnailUrl` (las
/// recuperadas/importadas llegan con `thumbnailUrl` vacío). Ahora:
///
/// * Si hay `thumbnailUrl` se carga con `CachedNetworkImage` (caché en
///   disco: la portada no se vuelve a bajar cada vez que se abre Inicio).
/// * Si NO hay portada y la rola es de YouTube Music, se usa la
///   miniatura real de YouTube (`i.ytimg.com/vi/<videoId>/hqdefault.jpg`):
///   el id de la rola ES el videoId, así que la portada existe aunque
///   el browse no la haya traído.
/// * Si la portada es un archivo local (las importadas de la Kotlin
///   guardan la carátula incrustada como archivo), se carga con
///   `Image.file`.
/// * Si no hay nada, el icono ♪ (mismo placeholder de antes).
class CoverImage extends StatelessWidget {
  const CoverImage({
    super.key,
    required this.url,
    this.videoId,
    this.width,
    this.height,
    this.borderRadius = BorderRadius.zero,
    this.iconSize = 24,
    this.fit = BoxFit.cover,
  });

  /// Portada desde un [MediaItem]: aplica el fallback de YouTube solo
  /// cuando la rola es de streaming (no local) y no es una colección
  /// (las colecciones tienen `browseId`, no videoId).
  factory CoverImage.forItem(
    MediaItem item, {
    double? width,
    double? height,
    BorderRadiusGeometry borderRadius = BorderRadius.zero,
    double iconSize = 24,
    BoxFit fit = BoxFit.cover,
  }) {
    final videoId = item.isLocal || item.browseId != null ? null : item.id;
    return CoverImage(
      url: item.thumbnailUrl,
      videoId: videoId,
      width: width,
      height: height,
      borderRadius: borderRadius,
      iconSize: iconSize,
      fit: fit,
    );
  }

  /// URL de la portada (puede ser http(s) o ruta local absoluta).
  final String? url;

  /// VideoId de YouTube para el fallback cuando [url] viene vacío.
  final String? videoId;

  /// Tamaño explícito. Si no se da, la portada llena el espacio que
  /// le den (celda del grid de Quick play).
  final double? width;
  final double? height;
  final BorderRadiusGeometry borderRadius;
  final double iconSize;
  final BoxFit fit;

  /// La URL que de verdad se carga (portada del proveedor, fallback de
  /// YouTube, o null si no hay nada que mostrar). 4.2: las miniaturas
  /// de YouTube se piden en su mayor resolución (`maxresdefault`,
  /// 1280x720) en vez de `hqdefault` (480x360): en el reproductor
  /// completo la de 480 se veía borrosa. No todos los videos tienen
  /// maxresdefault: si falla, `_fallbackUrl` baja a hqdefault.
  String? get _resolvedUrl {
    final trimmed = url?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return _upgradeYoutubeThumb(trimmed);
    }
    final id = videoId?.trim();
    if (id != null && looksLikeYoutubeVideoId(id)) {
      return 'https://i.ytimg.com/vi/$id/maxresdefault.jpg';
    }
    return null;
  }

  /// La hqdefault de la misma miniatura, solo cuando la resuelta es
  /// una maxresdefault de YouTube (el reintento si la grande no
  /// existe). Null en cualquier otro caso: la del proveedor ya es de
  /// buena calidad (YouTube Music la da a 1080, y el arte incrustado
  /// se extrae a 1024).
  String? get _fallbackUrl {
    final resolved = _resolvedUrl;
    if (resolved == null) return null;
    if (resolved.contains('/maxresdefault.jpg')) {
      return resolved.replaceFirst('/maxresdefault.jpg', '/hqdefault.jpg');
    }
    return null;
  }

  /// Una miniatura de YouTube (`i.ytimg.com/vi/<id>/<tamaño>.jpg`) se
  /// sube a maxresdefault (1280x720); cualquier otra URL se deja como
  /// está (las de YouTube Music ya vienen a 1080).
  static String _upgradeYoutubeThumb(String url) {
    final match = _youtubeThumbPattern.firstMatch(url);
    if (match == null) return url;
    return '${match.group(1)}maxresdefault.jpg';
  }

  static final _youtubeThumbPattern = RegExp(
    r'^(https://i\.ytimg\.com/vi/[^/]+/)[a-z0-9]+\.jpg$',
  );

  /// Cubeta de decodificación: el siguiente tamaño estable >= [px].
  @visibleForTesting
  static int decodeBucket(int px) {
    // 5.8 papa: cubetas más finas. Antes una fila de 52 dp a
    // densidad 2 (104 px) decodificaba a 192: ~3.4x los píxeles
    // necesarios en cada portada del scroll. Con 128 son ~1.5x.
    // Solo se afina abajo: en el rango del morph del reproductor
    // las cubetas siguen anchas para no recargar la imagen (5.5).
    const buckets = <int>[96, 128, 192, 320, 512, 768, 1080, 1440];
    for (final bucket in buckets) {
      if (px <= bucket) return bucket;
    }
    return buckets.last;
  }

  Widget _placeholder(BuildContext context) {
    return Container(
      width: width,
      height: height,
      alignment: Alignment.center,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Icon(
        Icons.music_note,
        size: iconSize,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 5.0 fluidez: decodificar la portada AL TAMAÑO MOSTRADO, no a
    // resolución completa. Las URLs vienen grandes a propósito
    // (maxresdefault 1280x720, YouTube Music a 1080) para que el
    // reproductor se vea nítido, pero decodificar 1280 px para una
    // fila de 48 dp en cada tarjeta del scroll quemaba CPU/GPU y
    // memoria en gama baja (tirones al deslizar, peor con presupuesto
    // de frame de 120 Hz). El tamaño de decodificación sale del
    // tamaño en pantalla x densidad; la fuente sigue siendo la
    // grande, así que no se pierde nitidez donde sí se ve.
    if (width != null && height != null) {
      return _buildSized(context, width!, height!);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final w =
            width ??
            (constraints.hasBoundedWidth ? constraints.maxWidth : 360.0);
        final h =
            height ??
            (constraints.hasBoundedHeight ? constraints.maxHeight : w);
        return _buildSized(context, w, h);
      },
    );
  }

  Widget _buildSized(BuildContext context, double displayW, double displayH) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // 5.5 anti-parpadeo: el tamaño de decodificación va en CUBETAS
    // estables, no exacto al tamaño mostrado. La portada del
    // reproductor cambia de tamaño por frame durante el morph a
    // header compacto (y en el vuelo Hero desde la pastilla): con
    // el tamaño exacto, cada frame creaba un proveedor de imagen
    // nuevo, la imagen se recargaba y el placeholder parpadeaba
    // (desaparecía y reaparecía). En cubetas el proveedor solo
    // cambia unas pocas veces y el frame anterior se conserva.
    //
    // 5.6 portada estrecha: se decodifica con UNA sola dimensión
    // (el lado mayor). Pasar cacheWidth Y cacheHeight a la vez es
    // ResizeImagePolicy.exact: la imagen se decodifica al tamaño
    // exacto pedido deformando su aspecto (como BoxFit.fill), así
    // que una miniatura 16:9 con franjas laterales quedaba
    // apretada dentro del cuadrado y el BoxFit.cover ya no tenía
    // nada que recortar: la portada se veía estrecha en filas,
    // mini-reproductor y header compacto. Con una dimensión el
    // aspecto real se conserva y cover recorta las franjas: la
    // portada llena su cuadrado sin deformarse en todo tamaño y
    // durante todo el morph/vuelo.
    final longestSide = displayW > displayH ? displayW : displayH;
    final cacheWidth = decodeBucket((longestSide * dpr).ceil());
    final resolved = _resolvedUrl;
    Widget child;
    if (resolved == null) {
      child = _placeholder(context);
    } else if (resolved.startsWith('/') || resolved.startsWith('file://')) {
      child = Image.file(
        File(resolved.replaceFirst('file://', '')),
        width: width,
        height: height,
        fit: fit,
        cacheWidth: cacheWidth,
        // Al cambiar de rola se conserva el frame anterior hasta
        // que la nueva portada decodifica: sin hueco en blanco.
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _placeholder(context),
      );
    } else {
      // 4.2: con reintento (ver `_NetworkCoverImage`): la
      // maxresdefault no existe en todos los videos y sin reintento
      // caería al ♪ aunque la hqdefault sí exista.
      child = _NetworkCoverImage(
        url: resolved,
        fallbackUrl: _fallbackUrl,
        width: width,
        height: height,
        fit: fit,
        placeholder: _placeholder(context),
        memCacheWidth: cacheWidth,
      );
    }
    if (borderRadius != BorderRadius.zero) {
      child = ClipRRect(borderRadius: borderRadius, child: child);
    }
    // Sin tamaño explícito, llena el espacio que le den (celda del
    // grid de Quick play).
    if (width == null || height == null) {
      child = SizedBox.expand(child: child);
    }
    return child;
  }
}

/// Portada de red con UN reintento (4.2).
///
/// La URL principal es la miniatura grande (`maxresdefault`,
/// 1280x720); no todos los videos la tienen (404). Si falla, se
/// reintenta con la chica (`hqdefault`, 480x360) antes de rendirse
/// al placeholder. Sin esto, pedir la grande directo dejaría con
/// el ♪ a los videos sin maxresdefault aunque la chica sí exista.
class _NetworkCoverImage extends StatefulWidget {
  const _NetworkCoverImage({
    required this.url,
    required this.fallbackUrl,
    required this.width,
    required this.height,
    required this.fit,
    required this.placeholder,
    required this.memCacheWidth,
  });

  final String url;
  final String? fallbackUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget placeholder;

  /// Tamaño de decodificación en memoria (5.0): el mostrado x
  /// densidad, no la resolución completa de la fuente.
  final int memCacheWidth;

  @override
  State<_NetworkCoverImage> createState() => _NetworkCoverImageState();
}

class _NetworkCoverImageState extends State<_NetworkCoverImage> {
  late String _current = widget.url;
  bool _failed = false;

  @override
  void didUpdateWidget(covariant _NetworkCoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.url != oldWidget.url) {
      _current = widget.url;
      _failed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.placeholder;
    return CachedNetworkImage(
      imageUrl: _current,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      memCacheWidth: widget.memCacheWidth,
      // 5.5 anti-parpadeo: el default del paquete es fade-in de
      // 500 ms desde el placeholder en CADA carga (cambio de rola,
      // de cubeta de decodificación, reintento hq): la portada se
      // quitaba y se ponía. Con el frame anterior conservado y un
      // crossfade corto, la imagen ya cargada nunca desaparece y
      // el cambio de rola es suave sin blanco.
      useOldImageOnUrlChange: true,
      fadeInDuration: const Duration(milliseconds: 180),
      fadeOutDuration: const Duration(milliseconds: 180),
      placeholderFadeInDuration: Duration.zero,
      placeholder: (_, _) => widget.placeholder,
      errorWidget: (_, _, _) => widget.placeholder,
      errorListener: (_) {
        final fallback = widget.fallbackUrl;
        if (fallback != null && _current != fallback) {
          setState(() => _current = fallback);
        } else {
          setState(() => _failed = true);
        }
      },
    );
  }
}
