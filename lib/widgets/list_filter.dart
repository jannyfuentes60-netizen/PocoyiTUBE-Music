import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/app_strings.dart';
import '../core/models/media.dart';
import '../core/providers/providers.dart';
import '../core/theme/material_expressive_theme.dart';
import 'mornye_chrome.dart';
import 'pocoyi_icon.dart';

/// Filtrar en la lista (1.0.9+103), como BitChord en TODAS las
/// listas de canciones: playlists, álbumes, EPs, singles, mixes de
/// Radio, artista y su Ver todo, Biblioteca y Descargas. La lupa
/// de arriba abre este campo de vidrio Mornye; filtra en vivo por
/// título y artistas completos sin importar acentos ni
/// mayúsculas. Limpiar (×) vacía el texto y Cancelar cierra y
/// restaura la lista completa. Tocar un resultado reproduce con
/// la cola/contexto completos de la lista, no solo lo filtrado.

/// Minúsculas sin acentos: «Canción» y «cancion» coinciden, la ñ
/// se busca como n y las marcas combinantes se descartan.
String foldFilterText(String value) {
  const folded = <int, String>{
    0xE0: 'a',
    0xE1: 'a',
    0xE2: 'a',
    0xE3: 'a',
    0xE4: 'a',
    0xE5: 'a',
    0xE6: 'ae',
    0xE7: 'c',
    0xE8: 'e',
    0xE9: 'e',
    0xEA: 'e',
    0xEB: 'e',
    0xEC: 'i',
    0xED: 'i',
    0xEE: 'i',
    0xEF: 'i',
    0xF0: 'd',
    0xF1: 'n',
    0xF2: 'o',
    0xF3: 'o',
    0xF4: 'o',
    0xF5: 'o',
    0xF6: 'o',
    0xF8: 'o',
    0xF9: 'u',
    0xFA: 'u',
    0xFB: 'u',
    0xFC: 'u',
    0xFD: 'y',
    0xFE: 'th',
    0xFF: 'y',
    0xDF: 'ss',
    0x153: 'oe',
  };
  final buffer = StringBuffer();
  for (final rune in value.toLowerCase().runes) {
    if (rune >= 0x300 && rune <= 0x36F) continue; // marca combinante
    buffer.write(folded[rune] ?? String.fromCharCode(rune));
  }
  return buffer.toString().trim();
}

/// ¿La canción coincide con el filtro? Título, artistas completos
/// (estructurados) y canal. Consulta vacía = todo pasa.
bool mediaMatchesFilter(MediaItem item, String query) {
  final folded = foldFilterText(query);
  if (folded.isEmpty) return true;
  if (foldFilterText(item.title).contains(folded)) return true;
  if (foldFilterText(item.channel).contains(folded)) return true;
  for (final artist in item.displayArtists) {
    if (foldFilterText(artist.name).contains(folded)) return true;
  }
  return false;
}

/// Lista filtrada conservando el orden original. Sin filtro se
/// devuelve la misma lista (sin copiar) para no tocar el scroll.
List<MediaItem> filterMediaItems(List<MediaItem> items, String query) {
  if (foldFilterText(query).isEmpty) return items;
  return items.where((item) => mediaMatchesFilter(item, query)).toList();
}

/// Campo de filtrar de vidrio Mornye con lupa, × para limpiar y
/// Cancelar para cerrar/restaurar. Va dentro del scroll de la
/// lista (bajo el encabezado), así no tapa título, botones ni las
/// pastillas de reproductor/secciones.
class ListFilterField extends ConsumerStatefulWidget {
  const ListFilterField({
    super.key,
    required this.query,
    required this.onChanged,
    required this.onCancel,
  });

  final String query;
  final ValueChanged<String> onChanged;
  final VoidCallback onCancel;

  @override
  ConsumerState<ListFilterField> createState() => _ListFilterFieldState();
}

class _ListFilterFieldState extends ConsumerState<ListFilterField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.query,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _clear() {
    _controller.clear();
    widget.onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = context.s;
    if (isMaterialExpressive(context)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Row(
          children: <Widget>[
            Expanded(
              child: SearchBar(
                controller: _controller,
                autoFocus: true,
                hintText: strings.filterInList,
                leading: const Icon(Icons.search),
                trailing: <Widget>[
                  if (widget.query.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: strings.clear,
                      onPressed: _clear,
                    ),
                ],
                onChanged: widget.onChanged,
              ),
            ),
            TextButton(onPressed: widget.onCancel, child: Text(strings.cancel)),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: MornyeGlass.navigation(
              nativeOnIos: true,
              radius: 22,
              blurEnabled: ref.watch(glassActuallyEnabledProvider),
              child: CupertinoTextField(
                controller: _controller,
                autofocus: true,
                placeholder: strings.filterInList,
                textInputAction: TextInputAction.search,
                prefix: Padding(
                  padding: const EdgeInsets.only(left: 13),
                  child: PocoyiIcon(
                    CupertinoIcons.search,
                    size: 19,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                suffix: widget.query.isEmpty
                    ? null
                    : IconButton(
                        icon: const PocoyiIcon(
                          CupertinoIcons.clear_circled_solid,
                          size: 19,
                        ),
                        tooltip: strings.clear,
                        onPressed: _clear,
                      ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 12,
                ),
                style: TextStyle(
                  fontSize: 16.5,
                  color: theme.colorScheme.onSurface,
                ),
                placeholderStyle: TextStyle(
                  fontSize: 16.5,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                decoration: const BoxDecoration(color: Colors.transparent),
                onChanged: widget.onChanged,
              ),
            ),
          ),
          TextButton(onPressed: widget.onCancel, child: Text(strings.cancel)),
        ],
      ),
    );
  }
}

/// Sin resultados del filtro, honesto y con salida: limpiar el
/// texto restaura la lista completa.
class ListFilterEmpty extends StatelessWidget {
  const ListFilterEmpty({super.key, required this.query, this.onClear});

  final String query;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 36, 28, 28),
      child: Column(
        children: <Widget>[
          PocoyiIcon(
            CupertinoIcons.search,
            size: 40,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            context.s.noResultsFor(query),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600),
          ),
          if (onClear != null) ...<Widget>[
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: onClear,
              child: Text(context.s.clearFilter),
            ),
          ],
        ],
      ),
    );
  }
}

/// Estado de filtrar compartido para pantallas de lista con
/// estado propio (Biblioteca, Descargas): lupa que abre/cierra,
/// texto en vivo y el campo listo como sliver.
mixin ListFilterMixin<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool filterOpen = false;
  String filterQuery = '';

  bool get filtering => foldFilterText(filterQuery).isNotEmpty;

  void toggleListFilter() => setState(() {
    filterOpen = !filterOpen;
    if (!filterOpen) filterQuery = '';
  });

  void clearListFilter() => setState(() => filterQuery = '');

  /// Campo de filtrar como sliver, o null si está cerrado.
  Widget? listFilterSliver() => filterOpen
      ? SliverToBoxAdapter(
          child: ListFilterField(
            query: filterQuery,
            onChanged: (value) => setState(() => filterQuery = value),
            onCancel: toggleListFilter,
          ),
        )
      : null;
}
