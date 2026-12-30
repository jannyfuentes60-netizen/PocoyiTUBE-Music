import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/app_strings.dart';
import '../core/models/media.dart';
import '../core/providers/providers.dart';
import 'cover_hero.dart';
import 'desktop_platform.dart';
import 'cover_image.dart';
import 'mornye_chrome.dart';
import 'pocoyi_pressable.dart';
import 'song_actions.dart';
import 'pocoyi_icon.dart';

/// Insignia E de contenido explícito. Solo se construye cuando el
/// ítem trae `explicit == true` desde YouTube Music (5.5).
class ExplicitBadge extends StatelessWidget {
  const ExplicitBadge({super.key, this.onDark = false});

  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: context.s.explicit,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 19, minHeight: 19),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: onDark
                ? Colors.white.withValues(alpha: 0.85)
                : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                'E',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: onDark ? Colors.black : theme.colorScheme.surface,
                  height: 1,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Título + E (solo si es explícita) en una línea.
class ExplicitTitle extends StatelessWidget {
  const ExplicitTitle({
    super.key,
    required this.title,
    required this.explicit,
    this.style,
    this.onDark = false,
    this.maxLines = 1,
  });

  final String title;
  final bool explicit;
  final TextStyle? style;
  final bool onDark;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Flexible(
          child: Text(
            title,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        if (explicit) ...<Widget>[
          const SizedBox(width: 6),
          ExplicitBadge(onDark: onDark),
        ],
      ],
    );
  }
}

/// Botón circular de tres puntos (liquid glass si se pide).
class SongMenuButton extends ConsumerWidget {
  const SongMenuButton({
    super.key,
    required this.item,
    this.queue,
    this.glass = false,
    this.onDownload,
    this.extraActions = const <SongMenuExtraAction>[],
    this.glassSize = 48,
  });

  final MediaItem item;
  final List<MediaItem>? queue;
  final bool glass;
  final void Function(MediaItem item)? onDownload;
  final List<SongMenuExtraAction> extraActions;
  final double glassSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final button = IconButton(
      icon: PocoyiIcon(
        CupertinoIcons.ellipsis,
        size: 23,
        color: glass ? Colors.white : null,
      ),
      tooltip: context.s.moreOptions,
      onPressed: () {
        final box = context.findRenderObject();
        final anchor = box is RenderBox
            ? box.localToGlobal(box.size.center(Offset.zero))
            : Offset(MediaQuery.sizeOf(context).width - 32, 120);
        showSongContextMenu(
          context,
          ref,
          item,
          anchor: anchor,
          queue: queue,
          onDownload: onDownload,
          extraActions: extraActions,
        );
      },
    );
    if (!glass) return button;
    // 5.9 fluidez como Mornye: el botón de cada tarjeta NO muestrea
    // el fondo. Antes cada tarjeta de Inicio/Biblioteca/artista
    // llevaba su propio BackdropFilter+lente: decenas de pasadas de
    // blur repintándose por frame al deslizar, el costo dominante
    // del scroll en el A07. Mornye gasta el blur en el cromo
    // (barra, mini-reproductor, hojas), no en cada tile. Aquí se
    // conserva el mismo tinte, borde y sombra del vidrio exacto,
    // sin la pasada de blur sobre la portada (en 44 dp ni se nota);
    // el liquid glass de la barra y demás cromo queda intacto.
    return MornyeGlass.navigation(
      radius: glassSize / 2,
      blurEnabled: true,
      samplesBackdrop: false,
      child: SizedBox.square(dimension: glassSize, child: button),
    );
  }
}

/// Fila de canción como la captura del usuario (5.5): portada,
/// título, artista, E solo si YouTube la marca explícita y menú de
/// tres puntos a la derecha; Descargar va dentro de ese menú.
class SongRow extends ConsumerStatefulWidget {
  /// Alto exacto de la fila (portada 56 + aire 7+7). Las listas lo
  /// usan como extent fijo: el scroll no mide cada fila al entrar.
  static const double height = 70;

  const SongRow({
    super.key,
    required this.item,
    required this.onTap,
    this.queue,
    this.number,
    this.subtitle,
    this.onDownload,
    this.extraActions = const <SongMenuExtraAction>[],
    this.showMenu = true,
    this.heroTag,
    this.showDuration = false,
  });

  final MediaItem item;
  final VoidCallback onTap;
  final List<MediaItem>? queue;
  final int? number;
  final String? subtitle;
  final void Function(MediaItem item)? onDownload;
  final List<SongMenuExtraAction> extraActions;
  final bool showMenu;

  /// Transición compartida de la portada al abrir álbum/artista/
  /// detalle desde esta fila. Null = sin vuelo (rolas que suenan).
  final String? heroTag;

  /// 1.0.9+102: duración a la derecha, como la lista del mix de
  /// BitChord. Solo donde se pide; el resto de filas igual.
  final bool showDuration;

  @override
  ConsumerState<SongRow> createState() => _SongRowState();
}

class _SongRowState extends ConsumerState<SongRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final queue = widget.queue;
    final number = widget.number;
    final subtitle = widget.subtitle;
    final onDownload = widget.onDownload;
    final extraActions = widget.extraActions;
    final showMenu = widget.showMenu;
    final heroTag = widget.heroTag;
    final theme = Theme.of(context);
    final material =
        ref.watch(designStyleProvider) == DesignStyle.materialExpressive;
    final subtitleText = subtitle ?? item.channel;
    void openMenu(Offset anchor) => showSongContextMenu(
      context,
      ref,
      item,
      anchor: anchor,
      queue: queue,
      onDownload: onDownload,
      extraActions: extraActions,
    );
    // 1.0.8+92: MouseRegion solo en PC; en móvil cada fila visible
    // cargaba un MouseRegion con hit-test de hover que nunca se usa.
    final row = GestureDetector(
      onLongPressStart: showMenu
          ? (details) => openMenu(details.globalPosition)
          : null,
      // PC: clic derecho abre el mismo menú que el long-press.
      onSecondaryTapDown: showMenu && isDesktopPlatform
          ? (details) => openMenu(details.globalPosition)
          : null,
      child: Material(
        color: _hover
            ? theme.colorScheme.onSurface.withValues(alpha: 0.06)
            : Colors.transparent,
        child: PocoyiPressable(
          pressedScale: material ? 0.985 : 0.995,
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onTap();
          },
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: material ? 16 : 20,
              vertical: material ? 8 : 7,
            ),
            child: Row(
              children: <Widget>[
                if (number != null) ...<Widget>[
                  SizedBox(
                    width: 30,
                    child: Text(
                      '$number',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                // Sin RepaintBoundary de portada: la fila entera ya
                // va en el del delegate de la lista (1.0.3; el de
                // aquí duplicaba capa y memoria raster por fila,
                // como no hace Mornye en sus filas).
                CoverHero(
                  tag: heroTag,
                  radius: item.isArtist ? 30 : (material ? 18 : 10),
                  otherRadius: item.isArtist ? 0 : 18,
                  imageUrl: item.thumbnailUrl,
                  child: CoverImage.forItem(
                    item,
                    width: material ? 60 : 56,
                    height: material ? 60 : 56,
                    borderRadius: BorderRadius.circular(
                      item.isArtist ? 30 : (material ? 18 : 10),
                    ),
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      ExplicitTitle(
                        title: item.title,
                        explicit: item.explicit,
                        style: material
                            ? theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)
                            : const TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w500,
                              ),
                      ),
                      if (subtitleText.isNotEmpty)
                        // El nombre del artista abre su perfil
                        // (cuando el subtítulo ES el artista, no
                        // un texto custom de la pantalla).
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap:
                              subtitle == null &&
                                  !item.isArtist &&
                                  item.channel.trim().isNotEmpty
                              ? () {
                                  HapticFeedback.selectionClick();
                                  openArtistForSong(context, ref, item);
                                }
                              : null,
                          child: Text(
                            subtitleText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (widget.showDuration && (item.durationMs ?? 0) > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      formatTrackDuration(item.durationMs!),
                      style: TextStyle(
                        fontSize: 14.5,
                        color: theme.colorScheme.onSurfaceVariant,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                if (showMenu)
                  SongMenuButton(
                    item: item,
                    queue: queue,
                    onDownload: onDownload,
                    extraActions: extraActions,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!isDesktopPlatform) return row;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: row,
    );
  }
}

/// Duración de canción «2:07» / «1:02:03» (1.0.9+102).
String formatTrackDuration(int durationMs) {
  final totalSeconds = (durationMs / 1000).round();
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) return '$hours:${minutes.toString().padLeft(2, '0')}:$ss';
  return '$minutes:$ss';
}
