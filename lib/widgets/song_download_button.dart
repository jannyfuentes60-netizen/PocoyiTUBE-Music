import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/app_strings.dart';
import '../core/models/media.dart';
import '../features/downloads/download_sheet.dart';
import 'pocoyi_icon.dart';

/// Botón de descarga VISIBLE en la canción misma (4.1).
///
/// El usuario dijo "No las encuentro las descargas": en la 4.0 la
/// descarga solo existía en long-press / menú "•••" (y nada en el
/// reproductor), así que nadie la encontraba. Este botón se pone en la
/// tarjeta/fila de cada canción (Inicio, Buscar, reproductor) y al
/// picarlo abre DIRECTO la hoja de descarga (Plataforma, Formato,
/// Calidad) — no es un submenú ni un long-press escondido.
///
/// La pastilla oscura con el icono blanco se ve sobre cualquier
/// portada, y el `tooltip` dice "Descargar".
class SongDownloadButton extends ConsumerWidget {
  const SongDownloadButton({
    super.key,
    required this.item,
    this.diameter = 28,
    this.iconSize = 16,
  });

  final MediaItem item;

  /// Diámetro de la pastilla (28 en portadas, 32 en filas si se quiere
  /// más grande).
  final double diameter;
  final double iconSize;

  void _openSheet(BuildContext context, WidgetRef ref) {
    showDownloadSheet(context, ref, track: item);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Tooltip(
      message: context.s.download,
      child: Material(
        color: Colors.black54,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => _openSheet(context, ref),
          child: SizedBox.square(
            dimension: diameter,
            child: PocoyiIcon(
              CupertinoIcons.arrow_down_circle,
              size: iconSize,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
