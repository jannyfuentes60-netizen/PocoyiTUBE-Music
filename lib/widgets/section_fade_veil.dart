import 'dart:async';

import 'package:flutter/material.dart';

/// Velo de desvanecido al cambiar de sección (5.1, corregido en 5.2).
///
/// Causa raíz del negro de la 5.1: el shell hacía
/// `_fade.forward(from: 1)`. `forward` anima hacia el límite superior
/// (1), así que partiendo de 1 la opacidad se quedaba en 1 para
/// siempre: velo opaco del color de fondo tapando todo el contenido
/// (la barra inferior, fuera del velo, sí se veía).
///
/// Aquí el controlador es el progreso (0→1) y la opacidad es
/// `1 - easeOutCubic(progreso)`. A prueba de fallos, triple:
///   1. El velo SOLO existe en el árbol mientras la animación corre;
///      al completar se retira (no queda un rectángulo transparente
///      ni, peor, opaco).
///   2. Un temporizador de seguridad fuerza el fin si el ticker se
///      atasca por cualquier motivo.
///   3. Con "reducir animaciones" ni siquiera se monta.
class SectionFadeVeil extends StatefulWidget {
  const SectionFadeVeil({super.key, required this.index, required this.color});

  /// Sección actual; al cambiar, el velo entra opaco y se apaga.
  final int index;

  /// Color del velo (fondo del scaffold).
  final Color color;

  static const Duration duration = Duration(milliseconds: 160);

  @override
  State<SectionFadeVeil> createState() => _SectionFadeVeilState();
}

class _SectionFadeVeilState extends State<SectionFadeVeil>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: SectionFadeVeil.duration,
    value: 1,
  );
  late final Animation<double> _opacity = Tween<double>(
    begin: 1,
    end: 0,
  ).animate(CurvedAnimation(parent: _progress, curve: Curves.easeOutCubic));

  Timer? _failsafe;

  @override
  void didUpdateWidget(covariant SectionFadeVeil oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _finish();
      return;
    }
    _progress.forward(from: 0);
    // Seguridad: pase lo que pase con el ticker, a los 400 ms el
    // velo desaparece. Nunca puede quedarse tapando la pantalla.
    _failsafe?.cancel();
    _failsafe = Timer(const Duration(milliseconds: 320), _finish);
  }

  void _finish() {
    _failsafe?.cancel();
    _failsafe = null;
    if (mounted && _progress.value != 1) {
      _progress.value = 1;
    }
  }

  @override
  void dispose() {
    _failsafe?.cancel();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _progress,
      builder: (context, _) {
        // Fuera del árbol en reposo: imposible que tape el contenido.
        if (!_progress.isAnimating) return const SizedBox.shrink();
        return IgnorePointer(
          child: FadeTransition(
            opacity: _opacity,
            child: ColoredBox(color: widget.color),
          ),
        );
      },
    );
  }
}
