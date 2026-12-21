import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/providers.dart';
import '../../core/settings/app_settings.dart';
import '../../core/stats/wrapped_stats.dart';
import '../../widgets/bottom_clearance.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/pocoyi_icon.dart';

const _monthNames = <String>[
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
];

String wrappedMonthLabel(String month) {
  final parts = month.split('-');
  if (parts.length != 2) return month;
  final index = int.tryParse(parts[1]) ?? 1;
  return '${_monthNames[(index - 1).clamp(0, 11)]} de ${parts[0]}';
}

/// Resumen mensual (+122): tarjetas con estadísticas reales del
/// historial local. Material tonal o Liquid Glass según el diseño.
class WrappedScreen extends ConsumerStatefulWidget {
  const WrappedScreen({super.key});

  @override
  ConsumerState<WrappedScreen> createState() => _WrappedScreenState();
}

class _WrappedScreenState extends ConsumerState<WrappedScreen> {
  String? _month;
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(wrappedStoreProvider);
    final material = ref.watch(effectiveMaterialProvider);
    final months = entries.map((e) => e.month).toSet().toList()..sort();
    final current = wrappedMonthKey(DateTime.now());
    if (!months.contains(current)) months.add(current);
    months.sort();
    final month = _month ?? months.last;
    final summary = summarizeWrapped(entries, month);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const PocoyiIcon(CupertinoIcons.chevron_back),
          onPressed: () => context.pop(),
        ),
        title: const Text('Tu resumen mensual'),
        actions: [
          IconButton(
            icon: const PocoyiIcon(CupertinoIcons.share),
            tooltip: 'Compartir resumen',
            onPressed: summary.isEmpty ? null : () => _share(summary),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        children: [
          if (months.length > 1)
            Wrap(
              spacing: 8,
              children: [
                for (final value in months.reversed)
                  ChoiceChip(
                    label: Text(wrappedMonthLabel(value)),
                    selected: value == month,
                    onSelected: (_) => setState(() {
                      _month = value;
                      _page = 0;
                    }),
                  ),
              ],
            ),
          const SizedBox(height: 16),
          if (summary.isEmpty)
            _Card(
              material: material,
              child: Column(
                children: [
                  PocoyiIcon(
                    CupertinoIcons.chart_bar,
                    size: 52,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Todavía no hay datos de ${wrappedMonthLabel(month)}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Escucha música en la aplicación y tu resumen se '
                    'formará con tu historial local.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          else ...[
            SizedBox(
              height: 520,
              child: PageView(
                onPageChanged: (value) => setState(() => _page = value),
                children: [
                  _Card(
                    material: material,
                    child: _Hero(summary: summary),
                  ),
                  _Card(
                    material: material,
                    child: _TopSongs(summary: summary),
                  ),
                  _Card(
                    material: material,
                    child: _TopArtists(summary: summary),
                  ),
                  _Card(
                    material: material,
                    child: _Totals(summary: summary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 4; i++)
                  Container(
                    width: i == _page ? 22 : 8,
                    height: 8,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      color: i == _page
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant
                                .withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => _share(summary),
              icon: const PocoyiIcon(CupertinoIcons.share),
              label: const Text('Compartir mi resumen'),
            ),
          ],
          const BottomClearanceSpace(),
        ],
      ),
    );
  }

  Future<void> _share(WrappedSummary summary) async {
    final shared = await ref
        .read(hostChannelProvider)
        .shareText(summary.shareText, title: 'Mi resumen mensual');
    if (!mounted || shared) return;
    await Clipboard.setData(ClipboardData(text: summary.shareText));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Resumen copiado')),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.material, required this.child});
  final bool material;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: const EdgeInsets.all(24), child: child);
    if (material) {
      return Card(
        elevation: 0,
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
        ),
        child: content,
      );
    }
    return MornyeGlassPanel(radius: 32, child: content);
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.summary});
  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final top = summary.topSongs.first;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          'Tu ${wrappedMonthLabel(summary.month)}',
          style: theme.textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        CoverImage(
          url: top.thumbnailUrl,
          videoId: top.songId,
          width: 190,
          height: 190,
          borderRadius: BorderRadius.circular(28),
          iconSize: 52,
        ),
        const SizedBox(height: 20),
        Text(
          '${summary.totalMinutes} minutos de música',
          style: theme.textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Tu canción más escuchada fue ${top.title}',
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _TopSongs extends StatelessWidget {
  const _TopSongs({required this.summary});
  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Canciones más escuchadas', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 20),
        for (var i = 0; i < summary.topSongs.length; i++) ...[
          Row(
            children: [
              Text('${i + 1}', style: theme.textTheme.titleLarge),
              const SizedBox(width: 14),
              CoverImage(
                url: summary.topSongs[i].thumbnailUrl,
                videoId: summary.topSongs[i].songId,
                width: 52,
                height: 52,
                borderRadius: BorderRadius.circular(14),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      summary.topSongs[i].title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      summary.topSongs[i].artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Text('${summary.topSongs[i].plays} veces'),
            ],
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }
}

class _TopArtists extends StatelessWidget {
  const _TopArtists({required this.summary});
  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Artistas más escuchados', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 20),
        for (var i = 0; i < summary.topArtists.length; i++) ...[
          Row(
            children: [
              Text('${i + 1}', style: theme.textTheme.titleLarge),
              const SizedBox(width: 14),
              CoverImage(
                url: summary.topArtists[i].thumbnailUrl,
                width: 52,
                height: 52,
                borderRadius: BorderRadius.circular(99),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  summary.topArtists[i].artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Text('${summary.topArtists[i].plays} veces'),
            ],
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals({required this.summary});
  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget stat(String value, String label) => Column(
      children: [
        Text(value, style: theme.textTheme.displaySmall),
        Text(label, textAlign: TextAlign.center),
      ],
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text('Tu mes en números', style: theme.textTheme.headlineMedium),
        const SizedBox(height: 36),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            stat('${summary.totalMinutes}', 'minutos'),
            stat('${summary.totalPlays}', 'reproducciones'),
          ],
        ),
        const SizedBox(height: 36),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            stat('${summary.activeDays}', 'días con música'),
            stat('${summary.entries.length}', 'canciones distintas'),
          ],
        ),
      ],
    );
  }
}
