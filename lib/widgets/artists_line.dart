import 'package:flutter/material.dart';

import '../core/models/media.dart';

/// Línea de artistas (1.0.9+100, como BitChord): todos los
/// artistas completos, cada uno picable a su perfil. Si caben,
/// quietos. Si son muchos y no caben, marquesina suave con pausa
/// inicial para leerse todos, sin duplicado encimado ni
/// convulsión; cada nombre sigue picable aunque se mueva.
class ArtistsLine extends StatefulWidget {
  const ArtistsLine({
    super.key,
    required this.artists,
    required this.style,
    required this.onTapArtist,
  });

  final List<ArtistRef> artists;
  final TextStyle style;
  final void Function(ArtistRef artist) onTapArtist;

  @override
  State<ArtistsLine> createState() => _ArtistsLineState();
}

class _ArtistsLineState extends State<ArtistsLine>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  double _contentWidth = 0;
  double _viewportWidth = 0;

  static const double _gap = 48;
  static const double _speedPxPerSecond = 32;

  String get _joined => widget.artists.map((a) => a.name).join(', ');

  TextPainter _painter(String text, TextScaler scaler) => TextPainter(
    text: TextSpan(text: text, style: widget.style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();

  double _measure(String text, TextScaler scaler) =>
      _painter(text, scaler).width;

  /// Alto real de una línea con este estilo (run iOS #6): la
  /// marquesina necesita altura finita propia, porque el padre
  /// puede dar h=Infinity (columna del reproductor) y el
  /// OverflowBox heredaba ese infinito: Size(238, Infinity).
  double _lineHeight(TextScaler scaler) => _painter('Ag', scaler).height;

  void _syncController() {
    final overflow = _contentWidth > _viewportWidth + 1;
    if (!overflow) {
      _controller?.stop();
      return;
    }
    final distance = _contentWidth + _gap;
    // Pausa inicial legible + recorrido a velocidad constante.
    final seconds = 1.4 + distance / _speedPxPerSecond;
    _controller ??= AnimationController(vsync: this);
    _controller!.duration = Duration(milliseconds: (seconds * 1000).round());
    if (!_controller!.isAnimating) _controller!.repeat();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Widget _row() {
    final children = <Widget>[];
    for (var i = 0; i < widget.artists.length; i++) {
      final artist = widget.artists[i];
      children.add(
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onTapArtist(artist),
          child: Text(artist.name, maxLines: 1, style: widget.style),
        ),
      );
      if (i < widget.artists.length - 1) {
        children.add(Text(', ', maxLines: 1, style: widget.style));
      }
    }
    return Row(mainAxisSize: MainAxisSize.min, children: children);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.artists.isEmpty) {
      return Text('', maxLines: 1, style: widget.style);
    }
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewportWidth = constraints.maxWidth;
        _contentWidth = _measure(_joined, scaler);
        final overflow = _contentWidth > _viewportWidth + 1;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _syncController();
        });
        if (!overflow) return _row();
        final distance = _contentWidth + _gap;
        final lineHeight = _lineHeight(scaler);
        // Altura finita explícita (run iOS #6): sin esto, con el
        // padre dando h=Infinity, el OverflowBox quedaba
        // Size(238, Infinity) y tronaba el layout.
        return SizedBox(
          height: lineHeight,
          child: ClipRect(
            child: AnimatedBuilder(
              animation: _controller ?? const AlwaysStoppedAnimation(0),
              builder: (context, _) {
                final value = _controller?.value ?? 0;
                // 18% del ciclo en pausa al inicio; luego recorrido
                // continuo y vuelta limpia al principio.
                final progress = value < 0.18 ? 0.0 : (value - 0.18) / 0.82;
                final offset = -progress * distance;
                return Transform.translate(
                  offset: Offset(offset, 0),
                  // OverflowBox: la marquesina mide más que el
                  // viewport a propósito; sin esto RenderFlex
                  // reporta overflow (run iOS #5, 856px).
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: 0,
                    maxWidth: double.infinity,
                    // Ancho libre, alto acotado a la línea: ni
                    // overflow de 856px (#5) ni alto infinito (#6).
                    minHeight: 0,
                    maxHeight: lineHeight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _row(),
                        const SizedBox(width: _gap),
                        _row(),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
