import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/models/media.dart';
import 'pocoyi_icon.dart';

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
    this.decodeLogicalSize,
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
    double? decodeLogicalSize,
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
      decodeLogicalSize: decodeLogicalSize,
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

  /// Lado mayor lógico de una celda de lista/grid cuyo tamaño lo dan
  /// las constraints (Quick play, cuadrícula de Biblioteca): fija el
  /// decode exacto de Mornye sin fijar el layout. Null = se deduce
  /// del tamaño explícito o, si anima (reproductor, vuelo Hero), de
  /// las cubetas estables de siempre.
  final double? decodeLogicalSize;

  /// La URL que de verdad se carga, AL TAMAÑO MOSTRADO (5.9 fluidez
  /// como Mornye). Antes toda portada de red se pedía gigante:
  /// miniaturas de YouTube siempre `maxresdefault` (1280x720) y las
  /// de YouTube Music a 1080, también para una fila de 52 dp. Cada
  /// tarjeta del scroll bajaba y decodificaba una imagen enorme:
  /// pop-in y tirones en el A07, justo lo que se ve en la
  /// comparación con Mornye (que pide la miniatura a su tamaño).
  /// Ahora la URL se ajusta a la cubeta de decodificación:
  ///   - `i.ytimg.com`: cubeta <=320 `mqdefault` (320x180),
  ///     <=512 `hqdefault` (480x360), mayor `maxresdefault`.
  ///   - Google (`=w1080-h1080...` / `=s176...`): se reescribe el
  ///     tamaño pedido a la cubeta, sin pasar del original.
  /// El reproductor completo sigue pidiendo la grande (su cubeta
  /// es grande), así que no se pierde nitidez donde sí se ve.
  static final Map<String, String?> _resolvedCache = <String, String?>{};

  String? _resolvedUrlFor(int bucket) {
    // 1.0.8+92: trim+regex por build en cada portada del scroll;
    // cache acotada por (url, videoId, cubeta).
    final cacheKey = '$url|$videoId|$bucket';
    if (_resolvedCache.containsKey(cacheKey)) {
      return _resolvedCache[cacheKey];
    }
    final result = _resolveUrlUncached(bucket);
    if (_resolvedCache.length > 600) _resolvedCache.clear();
    _resolvedCache[cacheKey] = result;
    return result;
  }

  String? _resolveUrlUncached(int bucket) {
    final trimmed = url?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return sizedCoverUrl(trimmed, bucket);
    }
    final id = videoId?.trim();
    if (id != null && looksLikeYoutubeVideoId(id)) {
      return 'https://i.ytimg.com/vi/$id/${_ytimgSize(bucket)}.jpg';
    }
    return null;
  }

  static String _ytimgSize(int bucket) => bucket <= 320
      ? 'mqdefault'
      : bucket <= 512
      ? 'hqdefault'
      : 'maxresdefault';

  /// Ajusta una URL de portada de red a la cubeta de tamaño
  /// mostrado. URLs que no se reconocen se dejan como están.
  static String sizedCoverUrl(String url, int bucket) {
    final yt = _youtubeThumbPattern.firstMatch(url);
    if (yt != null) return '${yt.group(1)}${_ytimgSize(bucket)}.jpg';
    // Google: ...=w544-h544-l90-rj / ...=s176-c-k-c0x00ffffff-no-rj
    final wh = _googleWhPattern.firstMatch(url);
    if (wh != null) {
      final original = int.parse(wh.group(2)!);
      if (original <= bucket) return url;
      return '${wh.group(1)}w$bucket-h$bucket${wh.group(4)}';
    }
    final s = _googleSPattern.firstMatch(url);
    if (s != null) {
      final original = int.parse(s.group(2)!);
      if (original <= bucket) return url;
      return '${s.group(1)}s$bucket${s.group(3)}';
    }
    return url;
  }

  /// Reintento si la pedida no existe: maxresdefault/mqdefault
  /// bajan a hqdefault (existe siempre). Null en cualquier otro
  /// caso.
  static String? _fallbackFor(String resolved) {
    if (resolved.contains('/maxresdefault.jpg')) {
      return resolved.replaceFirst('/maxresdefault.jpg', '/hqdefault.jpg');
    }
    if (resolved.contains('/mqdefault.jpg')) {
      return resolved.replaceFirst('/mqdefault.jpg', '/hqdefault.jpg');
    }
    return null;
  }

  static final _youtubeThumbPattern = RegExp(
    r'^(https://i\.ytimg\.com/vi/[^/]+/)[a-z0-9]+\.jpg$',
  );
  static final _googleWhPattern = RegExp(r'^(.*[=/-])w(\d+)-h(\d+)(.*)$');
  static final _googleSPattern = RegExp(r'^(.*[=/-])s(\d+)([-/].*)?$');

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
      child: PocoyiIcon(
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
    // 1.0.3 scroll como Mornye de verdad (`cached_cover_image.dart`,
    // `_cacheExtentForLogicalSize`): en filas/tarjetas de tamaño FIJO
    // el decode es exacto, `round(lado * dpr)` acotado a 64..512, no
    // la cubeta siguiente. La cubeta decodificaba de más en cada
    // portada del scroll (fila de 52 dp a dpr 2: 128 px en vez de
    // 104, +51% de píxeles; estantería de 120: 320 en vez de 240,
    // +78%): más decode, más memoria de caché y más muestreo por
    // frame en la Mali del A07. Las cubetas se quedan donde el
    // tamaño ANIMA (portada grande del reproductor, vuelo Hero: sin
    // tamaño explícito ni [decodeLogicalSize] y lado > 200), porque
    // ahí el decode exacto recrearía el proveedor por frame (5.5).
    // 1.0.8+92: el umbral exacto sube a 320 (Top Picks ~230 dp a
    // dpr 2.625 decodificaba cubeta 768 para 604 necesarios, +62%
    // píxeles, y conservaba fade); el clamp exacto sube a 768.
    final fixedListSize =
        decodeLogicalSize ??
        (width != null && height != null && longestSide <= 320
            ? longestSide
            : null);
    final cacheWidth = fixedListSize != null
        ? (fixedListSize * dpr.clamp(1.0, 3.0)).round().clamp(64, 768).toInt()
        : decodeBucket((longestSide * dpr).ceil());
    final resolved = _resolvedUrlFor(cacheWidth);
    Widget child;
    if (resolved == null) {
      child = _placeholder(context);
    } else if (resolved.startsWith('/') || resolved.startsWith('file://')) {
      child = Image.file(
        File(resolved.replaceFirst('file://', '')),
        width: width,
        height: height,
        fit: fit,
        // Como el `filterQuality: FilterQuality.low` de Mornye en
        // portadas de lista (la de red ya lo trae por defecto en
        // cached_network_image): muestreo barato al deslizar.
        filterQuality: fixedListSize != null
            ? FilterQuality.low
            : FilterQuality.medium,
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
        fallbackUrl: _fallbackFor(resolved),
        width: width,
        height: height,
        fit: fit,
        placeholder: _placeholder,
        memCacheWidth: cacheWidth,
        // 5.10: en tarjetas/filas chicas no hay fade-in. Cada
        // portada que entraba al scroll animaba su opacidad 180 ms
        // (repintado por frame, decenas traslapadas en el medio de
        // la lista). La grande del reproductor conserva el
        // crossfade anti-parpadeo de la 5.5 al cambiar de rola.
        // 1.0.3, como Mornye (`_fade` en cached_cover_image.dart):
        // tampoco hay fade en la tarjeta grande que se construye
        // mientras la lista va en fling — se pregunta al eje propio
        // y al vertical, porque una estantería desliza de lado
        // mientras la página baja. Sin capas de opacidad
        // traslapadas en los frames del scroll.
        fadeInDuration:
            fixedListSize != null ||
                longestSide <= 160 ||
                Scrollable.recommendDeferredLoadingForContext(context) ||
                Scrollable.recommendDeferredLoadingForContext(
                  context,
                  axis: Axis.vertical,
                )
            ? Duration.zero
            : const Duration(milliseconds: 180),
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
    required this.fadeInDuration,
  });

  final String url;
  final String? fallbackUrl;
  final double? width;
  final double? height;
  final BoxFit fit;

  /// Constructor del placeholder: se construye solo si hace falta
  /// (1.0.8+92: antes cada portada ya cargada construía su
  /// Container+Icon en cada build del scroll).
  final WidgetBuilder placeholder;

  /// Tamaño de decodificación en memoria (5.0): el mostrado x
  /// densidad, no la resolución completa de la fuente.
  final int memCacheWidth;

  /// Fade-in al cargar: cero en tarjetas/filas (5.10), 180 ms en
  /// la portada grande del reproductor (5.5).
  final Duration fadeInDuration;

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
    if (_failed) return widget.placeholder(context);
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
      fadeInDuration: widget.fadeInDuration,
      fadeOutDuration: widget.fadeInDuration,
      placeholderFadeInDuration: Duration.zero,
      placeholder: (context, _) => widget.placeholder(context),
      errorWidget: (context, _, _) => widget.placeholder(context),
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
