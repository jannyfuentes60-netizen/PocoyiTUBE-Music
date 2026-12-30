import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/theme/material_expressive_theme.dart';
import '../../core/models/media.dart';
import '../../core/providers/providers.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/material_refresh.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/pocoyi_pressable.dart';
import '../../widgets/profile_glass_button.dart';
import '../dj/dj_session.dart';
import 'radio_mix_page.dart';
import '../../widgets/pocoyi_icon.dart';

/// Radio (1.0.9+99), como BitChord: los mixes que YouTube Music
/// hace según los gustos de la cuenta iniciada (página
/// FEmusic_mixed_for_you) o mixes recomendados sin sesión.
/// Agrupación por el título en inglés, igual que BitChord:
/// mixes con nombre (My Supermix, Discover Mix…) como tiles,
/// tus mixes en carrusel destacado y una estantería por
/// ambiente (Supermix primero, luego los numerados).
/// Tocar un mix abre su página como BitChord (1.0.9+102):
/// portada, artistas, conteo/duración reales y canciones; desde
/// ahí Reproducir arranca el mix con radio infinita.
/// Relleno de grupo Material de Mornye 5.6.1: un paso tranquilo
/// sobre la superficie, sin borde.
Color _groupFill(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  final dark = scheme.brightness == Brightness.dark;
  final quiet = dark && scheme.surface != Colors.black;
  return Color.alphaBlend(
    quiet
        ? Colors.white.withValues(alpha: 0.05)
        : dark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.04),
    scheme.surface,
  );
}

class RadioSections {
  const RadioSections({
    this.stations = const <MediaItem>[],
    this.yours = const <MediaItem>[],
    this.moods = const <({String name, List<MediaItem> items})>[],
  });
  final List<MediaItem> stations;
  final List<MediaItem> yours;
  final List<({String name, List<MediaItem> items})> moods;
  bool get isEmpty => stations.isEmpty && yours.isEmpty && moods.isEmpty;
}

const List<String> _signatureMixes = <String>[
  'my supermix',
  'discover mix',
  'new release mix',
  'replay mix',
  'archive mix',
  'liked music',
];

final RegExp _moodSupermix = RegExp(
  r'^(.+?)\s+supermix$',
  caseSensitive: false,
);
final RegExp _numberedMix = RegExp(
  r'^(.+?)\s+mix\s*(\d+)$',
  caseSensitive: false,
);

RadioSections groupRadioMixes(List<RadioMix> mixes) {
  final seen = <String>{};
  final stations = <(int, MediaItem)>[];
  final yours = <MediaItem>[];
  final moods = <String, List<(int, MediaItem)>>{};
  final moodNames = <String, String>{};
  for (final mix in mixes) {
    final key = mix.item.browseId ?? mix.item.title;
    if (!seen.add(key)) continue;
    final english = mix.englishTitle.trim();
    final rank = _signatureMixes.indexOf(english.toLowerCase());
    final supermix = _moodSupermix.firstMatch(english);
    final numbered = _numberedMix.firstMatch(english);
    if (rank >= 0) {
      stations.add((rank, mix.item));
    } else if (supermix != null) {
      final name = supermix.group(1)!;
      moodNames[name.toLowerCase()] = name;
      moods.putIfAbsent(name.toLowerCase(), () => []).add((0, mix.item));
    } else if (numbered != null && numbered.group(1)!.toLowerCase() != 'my') {
      final name = numbered.group(1)!;
      moodNames[name.toLowerCase()] = name;
      moods.putIfAbsent(name.toLowerCase(), () => []).add((
        int.parse(numbered.group(2)!),
        mix.item,
      ));
    } else {
      yours.add(mix.item);
    }
  }
  stations.sort((a, b) => a.$1.compareTo(b.$1));
  return RadioSections(
    stations: stations.map((e) => e.$2).toList(),
    yours: yours,
    moods: moods.entries.map((entry) {
      final items = List<(int, MediaItem)>.of(entry.value)
        ..sort((a, b) => a.$1.compareTo(b.$1));
      return (
        name: moodNames[entry.key] ?? entry.key,
        items: items.map((e) => e.$2).toList(),
      );
    }).toList(),
  );
}

class RadioScreen extends ConsumerStatefulWidget {
  const RadioScreen({super.key});

  @override
  ConsumerState<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends ConsumerState<RadioScreen> {
  /// 1.0.9+102: tocar un mix abre su página al instante (nace con
  /// portada/nombre de la tarjeta y carga con indicador), como
  /// BitChord. Ya no reproduce a ciegas.
  void _open(MediaItem item) => openRadioMix(context, item);

  @override
  Widget build(BuildContext context) {
    final strings = context.s;
    final mixes = ref.watch(radioMixesProvider);
    // +139 Material moderno (lenguaje Mornye 5.6.1) solo en
    // Material; el vidrio queda tal cual.
    final material = isMaterialExpressive(context);
    final theme = Theme.of(context);
    return Stack(
      children: <Widget>[
        CustomScrollView(
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  material ? 24 : 20,
                  MediaQuery.viewPaddingOf(context).top + (material ? 12 : 12),
                  76,
                  4,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Semantics(
                      header: true,
                      child: Text(
                        strings.radio,
                        style: material
                            ? theme.textTheme.displaySmall?.copyWith(
                                fontSize: 34,
                                height: 40 / 34,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.8,
                              )
                            : const TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                              ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      strings.radioSubtitle,
                      style: material
                          ? theme.textTheme.bodyLarge?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            )
                          : TextStyle(
                              fontSize: 15,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                    ),
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(
              child: MaterialEntrance(
                index: 0,
                id: 'radio:dj',
                child: DjAiEntryCard(),
              ),
            ),
            ...mixes.when(
              loading: () => <Widget>[
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: material
                        ? const CircularProgressIndicator()
                        : const CupertinoActivityIndicator(radius: 14),
                  ),
                ),
              ],
              error: (error, _) => <Widget>[
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _RadioMessage(
                    title: strings.radioLoadFailed,
                    message: '$error',
                    actionLabel: strings.retry,
                    onAction: () => ref.invalidate(radioMixesProvider),
                  ),
                ),
              ],
              data: (items) {
                final sections = groupRadioMixes(items);
                if (sections.isEmpty) {
                  return <Widget>[
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _RadioMessage(
                        title: strings.radioEmpty,
                        message: strings.radioEmptyHint,
                        actionLabel: strings.retry,
                        onAction: () => ref.invalidate(radioMixesProvider),
                      ),
                    ),
                  ];
                }
                var entrance = 1;
                return <Widget>[
                  if (sections.stations.isNotEmpty)
                    SliverToBoxAdapter(
                      child: MaterialEntrance(
                        index: entrance++,
                        id: 'radio:stations',
                        child: _StationGrid(
                          items: sections.stations,
                          onOpen: _open,
                        ),
                      ),
                    ),
                  if (sections.yours.isNotEmpty)
                    SliverToBoxAdapter(
                      child: MaterialEntrance(
                        index: entrance++,
                        id: 'radio:yours',
                        child: _MixShelf(
                          title: strings.radioYours,
                          items: sections.yours,
                          cardWidth: 240,
                          onOpen: _open,
                        ),
                      ),
                    ),
                  for (final mood in sections.moods)
                    SliverToBoxAdapter(
                      child: MaterialEntrance(
                        index: entrance++,
                        id: 'radio:mood:${mood.name}',
                        child: _MixShelf(
                          title: mood.name,
                          items: mood.items,
                          cardWidth: 168,
                          onOpen: _open,
                        ),
                      ),
                    ),
                  const SliverToBoxAdapter(child: BottomClearanceSpace()),
                ];
              },
            ),
          ],
        ),
        const PinnedProfileButton(),
      ],
    );
  }
}

class _RadioMessage extends StatelessWidget {
  const _RadioMessage({
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (isMaterialExpressive(context)) {
      // Estado de página Material de Mornye: insignia circular 56,
      // título titleLarge en negrita y una línea tranquila, sin caja.
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.radio_outlined,
                    size: 28,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                MaterialPillButton(
                  tonal: true,
                  icon: Icons.refresh,
                  label: actionLabel,
                  onPressed: onAction,
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const PocoyiIcon(
            CupertinoIcons.antenna_radiowaves_left_right,
            size: 52,
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 20),
          CupertinoButton.filled(onPressed: onAction, child: Text(actionLabel)),
        ],
      ),
    );
  }
}

/// Mixes con nombre como tiles cuadrados, tres por fila, con la
/// portada real de fondo y el nombre encima (como las estaciones
/// de BitChord/Apple Music).
class _StationGrid extends StatelessWidget {
  const _StationGrid({required this.items, required this.onOpen});
  final List<MediaItem> items;
  final void Function(MediaItem item) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (isMaterialExpressive(context)) {
      // Mixes con nombre como botones preset de la Radio Material
      // de Mornye: dos por fila, hueco 8, radio 16, relleno de
      // grupo, portada 44 radio 10 y nombre bodyMedium w600.
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            mainAxisExtent: 60,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return PocoyiPressable(
              visualOnly: true,
              pressedScale: 0.97,
              highlightAlpha: 0.04,
              borderRadius: BorderRadius.circular(16),
              child: Material(
                color: _groupFill(context),
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onOpen(item),
                  borderRadius: BorderRadius.circular(16),
                  splashColor: scheme.primary.withValues(alpha: 0.12),
                  highlightColor: Colors.transparent,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 12, 8),
                    child: Row(
                      children: <Widget>[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: CoverImage.forItem(
                            item,
                            width: 44,
                            height: 44,
                            decodeLogicalSize: 44,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          final radius = BorderRadius.circular(12);
          final tile = ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                CoverImage.forItem(item, decodeLogicalSize: 160),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[Color(0x22000000), Color(0xAA000000)],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Text(
                      item.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
          return PocoyiPressable(onTap: () => onOpen(item), child: tile);
        },
      ),
    );
  }
}

class _MixShelf extends StatelessWidget {
  const _MixShelf({
    required this.title,
    required this.items,
    required this.cardWidth,
    required this.onOpen,
  });
  final String title;
  final List<MediaItem> items;
  final double cardWidth;
  final void Function(MediaItem item) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final material = isMaterialExpressive(context);
    // Estantería Material de Mornye: portada 148 (168 la
    // destacada), hueco 12 y pie tranquilo sin caja alrededor.
    final width = material ? (cardWidth > 200 ? 168.0 : 148.0) : cardWidth;
    return Padding(
      padding: EdgeInsets.only(top: material ? 32 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: EdgeInsets.symmetric(horizontal: material ? 24 : 20),
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: material
                    ? theme.textTheme.titleLarge
                    : const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: width + 52,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: material ? 16 : 20),
              itemCount: items.length,
              separatorBuilder: (_, _) => SizedBox(width: material ? 12 : 14),
              itemBuilder: (context, index) {
                final item = items[index];
                final card = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(material ? 16 : 14),
                      child: Stack(
                        children: <Widget>[
                          CoverImage.forItem(
                            item,
                            width: width,
                            height: width,
                            decodeLogicalSize: width,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: material
                          ? theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            )
                          : const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                    ),
                    if ((item.subtitle ?? item.channel).isNotEmpty)
                      Text(
                        item.subtitle ?? item.channel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: material
                            ? theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              )
                            : TextStyle(
                                fontSize: 14,
                                color: scheme.onSurfaceVariant,
                              ),
                      ),
                  ],
                );
                return SizedBox(
                  width: width,
                  child: PocoyiPressable(
                    onTap: () => onOpen(item),
                    pressedScale: material ? 0.97 : 0.985,
                    child: card,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
