import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Título grande que colapsa continuo con el scroll (1.0.8+92,
/// fluidez): el mismo texto sube y se hace chiquito hasta
/// acomodarse junto a regresar, sin pasar detrás de ningún botón.
///
/// Antes el tamaño de fuente se animaba 34→22 y la posición con
/// `Positioned(left/top)` recalculados: cada frame de scroll
/// re-layouteaba el texto, re-rasterizaba los glifos a un tamaño
/// nuevo y re-layouteaba el Stack del encabezado — tirones justo
/// en el gesto que el usuario más hace en Biblioteca/Ajustes.
/// Ahora el texto se layoutea UNA vez a 34 y todo el movimiento es
/// composición: `Transform.translate` + `Transform.scale` sobre un
/// raster cacheado (`RepaintBoundary`). La trayectoria es la misma
/// que ya gustó: primero se corre a la derecha bajo los botones y
/// después sube ya libre.
class CollapsingLargeTitle extends StatelessWidget {
  const CollapsingLargeTitle({
    super.key,
    required this.title,
    required this.compact,
    required this.leftShift,
    required this.topShift,
    this.endFontSize = 22,
    this.color,
  });

  final String title;

  /// 0 = grande bajo los botones, 1 = chiquito junto a regresar.
  final double compact;

  /// Cuánto se corre a la derecha para librar el botón de regresar.
  final double leftShift;

  /// Cuánto sube hasta la fila de botones.
  final double topShift;

  /// Tamaño final equivalente (la escala llega a endFontSize/34).
  final double endFontSize;

  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = compact.clamp(0.0, 1.0);
    final leftT = Curves.easeInOut.transform((t / 0.42).clamp(0.0, 1.0));
    final topT = Curves.easeInOut.transform(
      ((t - 0.28) / 0.72).clamp(0.0, 1.0),
    );
    return Transform.translate(
      offset: Offset(leftShift * leftT, -topShift * topT),
      child: Transform.scale(
        scale: lerpDouble(1, endFontSize / 34, t)!,
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              height: 1.1,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

/// Desvanecido superior de encabezados pegados (sin cuadro sólido):
/// degradado del fondo de la app que aparece cuando el contenido
/// pasa bajo los botones flotantes.
///
/// 1.0.8+92: el degradado es ESTÁTICO y cacheado; lo que anima es
/// la opacidad de la capa (composición). Antes un
/// `TweenAnimationBuilder` reconstruía el `DecoratedBox` con
/// alphas nuevos cada frame y el degradado de todo el ancho se
/// re-pintaba durante 260 ms en pleno scroll.
class HeaderFadeGradient extends StatelessWidget {
  const HeaderFadeGradient({
    super.key,
    required this.visible,
    this.topAlpha = 0.92,
    this.midAlpha = 0.55,
    this.midStop = 0.72,
  });

  final bool visible;
  final double topAlpha;
  final double midAlpha;
  final double midStop;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        child: RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  bg.withValues(alpha: topAlpha),
                  bg.withValues(alpha: midAlpha),
                  bg.withValues(alpha: 0),
                ],
                stops: <double>[0, midStop, 1],
              ),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

/// Igual que [HeaderFadeGradient] pero la opacidad la manda el
/// scroll (compact 0→1 de Ajustes): capa cacheada, solo compone.
class HeaderScrollFadeGradient extends StatelessWidget {
  const HeaderScrollFadeGradient({super.key, required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return IgnorePointer(
      child: Opacity(
        opacity: progress.clamp(0.0, 1.0),
        child: RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  bg.withValues(alpha: 0.94),
                  bg.withValues(alpha: 0.55),
                  bg.withValues(alpha: 0),
                ],
                stops: const <double>[0, 0.75, 1],
              ),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}
