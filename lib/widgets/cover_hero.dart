import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../core/models/media.dart';
import 'cover_image.dart';

/// Tag Hero único y estable para una portada (5.5).
///
/// Incluye el contexto de origen (sección/fila y su índice) además de
/// la identidad (kind + browseId/id): la misma rola o álbum puede
/// estar visible dos veces en la misma ruta (dos estanterías de
/// Inicio, Buscar con Todo + Álbumes) y dos Hero con el mismo tag en
/// una ruta rompen la transición. El tag viaja en los argumentos de
/// navegación para que el destino use exactamente el mismo.
String coverHeroTag(String origin, MediaItem item) =>
    'cover:$origin:${item.kind}:${item.browseId ?? item.id}';

/// Portada compartida entre origen y destino (cuadrícula/lista →
/// detalle, álbum/playlist, cabecera de artista).
///
/// - La imagen vuela y crece mientras la ruta se abre, y al volver
///   hace el camino inverso. Sin blur nuevo durante el vuelo: solo
///   se mueve/recorta la imagen ya cacheada, así que en gama baja no
///   hay tirones y no hay tope de fps (manda vsync).
/// - `flightShuttleBuilder` pinta la misma imagen con el radio
///   interpolado entre el del origen y el del destino, para que el
///   recorte no salte al aterrizar.
/// - `placeholderBuilder` deja el hueco INVISIBLE en ambos
///   extremos mientras vuela la copia: solo se ve la portada en
///   vuelo acomodándose donde va, y la de destino aparece al
///   terminar la animación. Antes dejaba la portada puesta en su
///   sitio y se veía doble (la del menú + la que volaba + la ya
///   acomodada en el destino).
/// - Con "reducir animaciones" no hay Hero en ningún extremo: la
///   navegación es directa, sin vuelo.
class CoverHero extends StatelessWidget {
  const CoverHero({
    super.key,
    required this.tag,
    required this.radius,
    required this.otherRadius,
    required this.imageUrl,
    this.videoId,
    this.fit = BoxFit.cover,
    required this.child,
  });

  /// Null = sin transición compartida (p. ej. se llegó sin origen).
  final String? tag;

  /// Radio de ESTE extremo; [otherRadius] es el del otro extremo.
  final double radius;
  final double otherRadius;
  final String? imageUrl;
  final String? videoId;
  final BoxFit fit;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final heroTag = tag;
    if (heroTag == null || MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return Hero(
      tag: heroTag,
      transitionOnUserGestures: true,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInOutCubic,
      flightShuttleBuilder:
          (flightContext, animation, direction, fromHero, toHero) {
            return AnimatedBuilder(
              animation: animation,
              builder: (context, _) {
                // En push la animación va 0→1 y el radio pasa del
                // origen (otherRadius en el destino) al destino. En
                // pop el builder que manda es el del origen y la
                // animación baja 1→0: en ambos casos el radio sale
                // de interpolar entre este extremo y el otro.
                final t = direction == HeroFlightDirection.push
                    ? 1 - animation.value
                    : animation.value;
                final flightRadius = lerpDouble(radius, otherRadius, t)!;
                return ClipRRect(
                  borderRadius: BorderRadius.circular(flightRadius),
                  child: _FlightCover(
                    imageUrl: imageUrl,
                    videoId: videoId,
                    fit: fit,
                  ),
                );
              },
            );
          },
      placeholderBuilder: (context, heroSize, child) =>
          SizedBox(width: heroSize.width, height: heroSize.height),
      child: child,
    );
  }
}

/// La imagen en vuelo: la MISMA [CoverImage] cacheada del origen y
/// del destino (5.6, vuelo continuo). Antes el shuttle cargaba con
/// `Image.network` directo a 720 px: otro proveedor, otra
/// decodificación y otro recorte que la portada de destino, así
/// que al aterrizar la imagen cambiaba de golpe (el
/// "teletransporte" al final del vuelo). Con CoverImage el vuelo
/// pinta la imagen ya cacheada, con el mismo BoxFit.cover y el
/// mismo recorte cuadrado que el destino: lo que vuela es
/// exactamente lo que aterriza, sin salto de escala ni de recorte.
/// La decodificación va en cubetas estables (5.5), no por frame.
class _FlightCover extends StatelessWidget {
  const _FlightCover({required this.imageUrl, this.videoId, required this.fit});

  final String? imageUrl;
  final String? videoId;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    return CoverImage(url: imageUrl, videoId: videoId, fit: fit, iconSize: 48);
  }
}
