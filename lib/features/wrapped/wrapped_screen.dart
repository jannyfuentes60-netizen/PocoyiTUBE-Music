import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/settings/app_settings.dart';
import '../../core/stats/wrapped_stats.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/mornye_chrome.dart';
import '../../widgets/pocoyi_icon.dart';

const _monthNames = <String>[
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];
const _weekdays = <String>[
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

String wrappedMonthLabel(String month) {
  final parts = month.split('-');
  if (parts.length != 2) return month;
  final index = int.tryParse(parts[1]) ?? 1;
  return '${_monthNames[(index - 1).clamp(0, 11)]} de ${parts[0]}';
}

String _grouped(int value) {
  final text = '$value';
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}

/// Wrapped (+123): historia a pantalla completa como el Replay de
/// BitChord y el Rewind de Mornye, pero con periodos, hábitos,
/// gráfica mensual, descubrimientos y póster final. Se entra desde
/// Biblioteca, en tarjetas hero horizontales como Replay de
/// BitChord y el banner Rewind de Mornye (+124). Datos reales.
class WrappedScreen extends ConsumerStatefulWidget {
  const WrappedScreen({super.key, this.initialPeriod = WrappedPeriod.month});

  final WrappedPeriod initialPeriod;

  @override
  ConsumerState<WrappedScreen> createState() => _WrappedScreenState();
}

class _WrappedScreenState extends ConsumerState<WrappedScreen>
    with SingleTickerProviderStateMixin {
  late WrappedPeriod _period = widget.initialPeriod;
  int _page = 0;
  bool _held = false;
  late final AnimationController _progress;

  static const _slideDuration = Duration(seconds: 7);

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: _slideDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _next();
      });
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  void _restart() {
    _progress
      ..stop()
      ..value = 0;
    if (!_held) _progress.forward();
  }

  void _go(int page, int total) {
    if (page < 0 || page >= total) return;
    HapticFeedback.selectionClick();
    setState(() => _page = page);
    _restart();
  }

  void _next() {
    final total = _slideCount(ref.read(wrappedStoreProvider));
    if (_page + 1 < total) {
      _go(_page + 1, total);
    } else {
      _progress.stop();
    }
  }

  int _slideCount(List<WrappedEntry> entries) {
    final summary = summarizeWrappedPeriod(entries, _period);
    if (summary.isEmpty) return 1;
    var count = 5; // portada, minutos, canción, top canciones, artistas
    if (summary.topAlbums.isNotEmpty) count++;
    count += 2; // hábitos + póster
    return count;
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(wrappedStoreProvider);
    final material = ref.watch(effectiveMaterialProvider);
    final summary = summarizeWrappedPeriod(entries, _period);
    final discoveries = wrappedDiscoveries(entries, _period);
    final slides = _slides(context, summary, discoveries, material);
    final page = _page.clamp(0, slides.length - 1);
    if (_progress.status == AnimationStatus.dismissed && !_held) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_held) _progress.forward();
      });
    }
    final scheme = Theme.of(context).colorScheme;
    final hues = <Color>[
      scheme.primary,
      scheme.tertiary,
      scheme.secondary,
      scheme.primary,
      scheme.tertiary,
      scheme.secondary,
      scheme.primary,
      scheme.tertiary,
    ];
    final accent = hues[page % hues.length];

    return Scaffold(
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 600),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(accent.withValues(alpha: 0.55), Colors.black),
              Colors.black,
              Color.alphaBlend(
                hues[(page + 1) % hues.length].withValues(alpha: 0.35),
                Colors.black,
              ),
            ],
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) {
                    final width = MediaQuery.sizeOf(context).width;
                    if (details.globalPosition.dx < width * 0.32) {
                      _go(page - 1, slides.length);
                    } else {
                      _go(page + 1, slides.length);
                    }
                  },
                  onLongPressStart: (_) {
                    setState(() => _held = true);
                    _progress.stop();
                  },
                  onLongPressEnd: (_) {
                    setState(() => _held = false);
                    _progress.forward();
                  },
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 450),
                    switchInCurve: Curves.easeOutCubic,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(
                          begin: const Offset(0.06, 0),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey('$_period-$page'),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 64, 24, 28),
                        child: slides[page],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 10,
                left: 16,
                right: 16,
                child: Row(
                  children: [
                    for (var i = 0; i < slides.length; i++) ...[
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: SizedBox(
                            height: 4,
                            child: i < page
                                ? const ColoredBox(color: Colors.white)
                                : i > page
                                ? ColoredBox(
                                    color: Colors.white.withValues(alpha: 0.3),
                                  )
                                : AnimatedBuilder(
                                    animation: _progress,
                                    builder: (context, _) =>
                                        LinearProgressIndicator(
                                          value: _progress.value,
                                          backgroundColor: Colors.white
                                              .withValues(alpha: 0.3),
                                          color: Colors.white,
                                        ),
                                  ),
                          ),
                        ),
                      ),
                      if (i < slides.length - 1) const SizedBox(width: 5),
                    ],
                  ],
                ),
              ),
              Positioned(
                top: 22,
                left: 12,
                right: 12,
                child: Row(
                  children: [
                    _RoundButton(
                      icon: CupertinoIcons.xmark,
                      material: material,
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'Tu Wrapped',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    _RoundButton(
                      icon: CupertinoIcons.share,
                      material: material,
                      onTap: summary.isEmpty ? null : () => _share(summary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _slides(
    BuildContext context,
    WrappedSummary summary,
    int discoveries,
    bool material,
  ) {
    if (summary.isEmpty) {
      return [
        _EmptySlide(
          period: _period,
          material: material,
          onPeriod: _selectPeriod,
        ),
      ];
    }
    return [
      _IntroSlide(
        summary: summary,
        period: _period,
        material: material,
        onPeriod: _selectPeriod,
      ),
      _MinutesSlide(summary: summary),
      _TopSongSlide(summary: summary),
      _ChartSlide(
        title: 'Tus canciones',
        rows: [
          for (final song in summary.topSongs)
            (
              title: song.title,
              subtitle: song.artist,
              value: song.plays,
              unit: 'veces',
              thumbnailUrl: song.thumbnailUrl,
              songId: song.songId,
              circular: false,
            ),
        ],
      ),
      _ArtistsSlide(summary: summary),
      if (summary.topAlbums.isNotEmpty)
        _ChartSlide(
          title: 'Tus álbumes',
          rows: [
            for (final album in summary.topAlbums)
              (
                title: album.album,
                subtitle: album.artist,
                value: (album.seconds / 60).round(),
                unit: 'min',
                thumbnailUrl: album.thumbnailUrl,
                songId: null,
                circular: false,
              ),
          ],
        ),
      _HabitsSlide(summary: summary, discoveries: discoveries),
      _PosterSlide(
        summary: summary,
        material: material,
        onShare: () => _share(summary),
      ),
    ];
  }

  void _selectPeriod(WrappedPeriod period) {
    setState(() {
      _period = period;
      _page = 0;
    });
    _restart();
  }

  Future<void> _share(WrappedSummary summary) async {
    final shared = await ref
        .read(hostChannelProvider)
        .shareText(summary.shareText, title: 'Mi Wrapped');
    if (!mounted || shared) return;
    await Clipboard.setData(ClipboardData(text: summary.shareText));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Resumen copiado')));
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.material,
    required this.onTap,
  });
  final IconData icon;
  final bool material;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final button = IconButton(
      onPressed: onTap,
      icon: PocoyiIcon(icon, color: Colors.white, size: 20),
    );
    if (material) {
      return Material(
        color: Colors.white.withValues(alpha: 0.16),
        shape: const CircleBorder(),
        child: button,
      );
    }
    return MornyeGlassPanel(radius: 99, child: button);
  }
}

class _PeriodChips extends StatelessWidget {
  const _PeriodChips({
    required this.period,
    required this.material,
    required this.onPeriod,
  });
  final WrappedPeriod period;
  final bool material;
  final ValueChanged<WrappedPeriod> onPeriod;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final value in WrappedPeriod.values)
          ChoiceChip(
            label: Text(value.label),
            selected: value == period,
            onSelected: (_) => onPeriod(value),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(material ? 16 : 99),
            ),
          ),
      ],
    );
  }
}

const _headline = TextStyle(
  color: Colors.white,
  fontSize: 34,
  height: 1.12,
  fontWeight: FontWeight.w800,
  letterSpacing: -0.5,
);
const _body = TextStyle(color: Colors.white70, fontSize: 16, height: 1.35);

class _EmptySlide extends StatelessWidget {
  const _EmptySlide({
    required this.period,
    required this.material,
    required this.onPeriod,
  });
  final WrappedPeriod period;
  final bool material;
  final ValueChanged<WrappedPeriod> onPeriod;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const PocoyiIcon(
          CupertinoIcons.chart_bar,
          size: 64,
          color: Colors.white,
        ),
        const SizedBox(height: 24),
        const Text(
          'Tu Wrapped se está formando',
          textAlign: TextAlign.center,
          style: _headline,
        ),
        const SizedBox(height: 12),
        const Text(
          'Escucha música en la aplicación y aquí aparecerán tus '
          'canciones, artistas y minutos reales. Nada se inventa.',
          textAlign: TextAlign.center,
          style: _body,
        ),
        const SizedBox(height: 28),
        _PeriodChips(period: period, material: material, onPeriod: onPeriod),
      ],
    );
  }
}

class _IntroSlide extends StatelessWidget {
  const _IntroSlide({
    required this.summary,
    required this.period,
    required this.material,
    required this.onPeriod,
  });
  final WrappedSummary summary;
  final WrappedPeriod period;
  final bool material;
  final ValueChanged<WrappedPeriod> onPeriod;

  @override
  Widget build(BuildContext context) {
    final covers = summary.topSongs.take(4).toList();
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          period.label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Así sonó\ntu música',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: 48,
            height: 1.05,
            fontWeight: FontWeight.w900,
            letterSpacing: -1,
          ),
        ),
        const SizedBox(height: 28),
        SizedBox(
          width: 230,
          height: 230,
          child: Stack(
            children: [
              for (var i = 0; i < covers.length; i++)
                Positioned(
                  left: (i % 2) * 108.0,
                  top: (i ~/ 2) * 108.0,
                  child: Transform.rotate(
                    angle: (i.isEven ? -1 : 1) * 0.04,
                    child: CoverImage(
                      url: covers[i].thumbnailUrl,
                      videoId: covers[i].songId,
                      width: 122,
                      height: 122,
                      borderRadius: BorderRadius.circular(22),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        _PeriodChips(period: period, material: material, onPeriod: onPeriod),
        const SizedBox(height: 16),
        const Text(
          'Toca para avanzar · mantén presionado para pausar',
          style: _body,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _CountUp extends StatelessWidget {
  const _CountUp({required this.value, required this.style});
  final int value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: const Duration(milliseconds: 1400),
      curve: Curves.easeOutCubic,
      builder: (context, animated, _) =>
          Text(_grouped(animated.round()), style: style),
    );
  }
}

class _MinutesSlide extends StatelessWidget {
  const _MinutesSlide({required this.summary});
  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final monthly = summary.monthlyMinutes;
    final maxMinutes = monthly.values.fold(1, math.max);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Escuchaste', style: _headline),
        _CountUp(
          value: summary.totalMinutes,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 92,
            height: 1,
            fontWeight: FontWeight.w900,
            letterSpacing: -2,
          ),
        ),
        const Text('minutos de música', style: _headline),
        const SizedBox(height: 14),
        Text(
          '${_grouped(summary.totalPlays)} reproducciones en '
          '${summary.activeDays} días con música.',
          style: _body,
        ),
        if (monthly.length > 1) ...[
          const SizedBox(height: 36),
          SizedBox(
            height: 130,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final entry in monthly.entries)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            '${entry.value}',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(height: 4),
                          TweenAnimationBuilder<double>(
                            tween: Tween(
                              begin: 0,
                              end: entry.value / maxMinutes,
                            ),
                            duration: const Duration(milliseconds: 900),
                            curve: Curves.easeOutCubic,
                            builder: (context, fraction, _) => Container(
                              height: 86 * fraction + 4,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _monthNames[(int.tryParse(
                                          entry.key.split('-').last,
                                        ) ??
                                        1) -
                                    1]
                                .substring(0, 3),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (summary.biggestMonth != null)
            Text(
              'Tu mes más fuerte fue '
              '${wrappedMonthLabel(summary.biggestMonth!)}.',
              style: _body,
            ),
        ],
      ],
    );
  }
}

class _TopSongSlide extends StatelessWidget {
  const _TopSongSlide({required this.summary});
  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final top = summary.topSongs.first;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Text(
          'Tu canción número uno',
          textAlign: TextAlign.center,
          style: _headline,
        ),
        const SizedBox(height: 28),
        CoverImage(
          url: top.thumbnailUrl,
          videoId: top.songId,
          width: 250,
          height: 250,
          borderRadius: BorderRadius.circular(32),
          iconSize: 64,
        ),
        const SizedBox(height: 26),
        Text(
          top.title,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(top.artist, textAlign: TextAlign.center, style: _body),
        const SizedBox(height: 14),
        Text(
          'La escuchaste ${top.plays} veces · '
          '${(top.seconds / 60).round()} minutos',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

typedef _ChartRow = ({
  String title,
  String subtitle,
  int value,
  String unit,
  String? thumbnailUrl,
  String? songId,
  bool circular,
});

class _ChartSlide extends StatelessWidget {
  const _ChartSlide({required this.title, required this.rows});
  final String title;
  final List<_ChartRow> rows;

  @override
  Widget build(BuildContext context) {
    final maxValue = rows.fold(1, (m, r) => math.max(m, r.value));
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: _headline),
        const SizedBox(height: 28),
        for (var i = 0; i < rows.length; i++) ...[
          Row(
            children: [
              SizedBox(
                width: 30,
                child: Text(
                  '${i + 1}',
                  style: TextStyle(
                    color: i == 0 ? Colors.white : Colors.white60,
                    fontSize: i == 0 ? 30 : 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              CoverImage(
                url: rows[i].thumbnailUrl,
                videoId: rows[i].songId,
                width: i == 0 ? 64 : 52,
                height: i == 0 ? 64 : 52,
                borderRadius: BorderRadius.circular(rows[i].circular ? 99 : 14),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      rows[i].title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      rows[i].subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _body,
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: rows[i].value / maxValue),
                        duration: Duration(milliseconds: 700 + i * 120),
                        curve: Curves.easeOutCubic,
                        builder: (context, fraction, _) =>
                            LinearProgressIndicator(
                              value: fraction,
                              minHeight: 5,
                              backgroundColor: Colors.white.withValues(
                                alpha: 0.18,
                              ),
                              color: Colors.white,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${rows[i].value} ${rows[i].unit}',
                style: const TextStyle(color: Colors.white70),
              ),
            ],
          ),
          const SizedBox(height: 20),
        ],
      ],
    );
  }
}

class _ArtistsSlide extends StatelessWidget {
  const _ArtistsSlide({required this.summary});
  final WrappedSummary summary;

  @override
  Widget build(BuildContext context) {
    final top = summary.topArtists.first;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Text(
          'Tu artista número uno',
          textAlign: TextAlign.center,
          style: _headline,
        ),
        const SizedBox(height: 26),
        CoverImage(
          url: top.thumbnailUrl,
          width: 190,
          height: 190,
          borderRadius: BorderRadius.circular(99),
          iconSize: 56,
        ),
        const SizedBox(height: 22),
        Text(
          top.artist,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 32,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${(summary.topArtistShare * 100).round()} % de tu tiempo '
          'fue con este artista.',
          textAlign: TextAlign.center,
          style: _body,
        ),
        const SizedBox(height: 30),
        for (var i = 1; i < summary.topArtists.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Text(
                  '${i + 1}',
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    summary.topArtists[i].artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 17),
                  ),
                ),
                Text('${summary.topArtists[i].plays} veces', style: _body),
              ],
            ),
          ),
      ],
    );
  }
}

class _HabitsSlide extends StatelessWidget {
  const _HabitsSlide({required this.summary, required this.discoveries});
  final WrappedSummary summary;
  final int discoveries;

  @override
  Widget build(BuildContext context) {
    final hour = summary.favoriteHour;
    final weekday = summary.favoriteWeekday;
    Widget stat(String value, String label) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 40,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(label, style: _body),
        ],
      ),
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Tus hábitos', style: _headline),
        const SizedBox(height: 34),
        Row(
          children: [
            stat('${summary.activeDays}', 'días con música'),
            stat('${summary.entries.length}', 'canciones distintas'),
          ],
        ),
        const SizedBox(height: 34),
        Row(
          children: [
            stat(
              summary.playsPerActiveDay.toStringAsFixed(1),
              'reproducciones por día activo',
            ),
            stat('$discoveries', 'canciones nuevas para ti'),
          ],
        ),
        const SizedBox(height: 40),
        if (weekday != null)
          Text(
            'Tu día más musical: ${_weekdays[(weekday - 1).clamp(0, 6)]}.',
            style: const TextStyle(color: Colors.white, fontSize: 19),
          ),
        if (hour != null) ...[
          const SizedBox(height: 10),
          Text(
            'Tu hora favorita: '
            '${hour.toString().padLeft(2, '0')}:00.',
            style: const TextStyle(color: Colors.white, fontSize: 19),
          ),
        ],
        if (weekday == null && hour == null)
          const Text(
            'Desde esta versión también registramos tu día y tu hora '
            'favoritos.',
            style: _body,
          ),
      ],
    );
  }
}

class _PosterSlide extends StatelessWidget {
  const _PosterSlide({
    required this.summary,
    required this.material,
    required this.onShare,
  });
  final WrappedSummary summary;
  final bool material;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final song = summary.topSongs.first;
    final artist = summary.topArtists.first;
    final poster = Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(material ? 28 : 36),
        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'PocoyiTUBE Music',
            style: TextStyle(
              color: Colors.white70,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 8),
          Text('Mi Wrapped · ${summary.month}', style: _headline),
          const SizedBox(height: 24),
          _PosterLine(label: 'Minutos', value: _grouped(summary.totalMinutes)),
          _PosterLine(
            label: 'Canción número uno',
            value: '${song.title} — ${song.artist}',
          ),
          _PosterLine(label: 'Artista número uno', value: artist.artist),
          _PosterLine(label: 'Días con música', value: '${summary.activeDays}'),
        ],
      ),
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (material) poster else MornyeGlassPanel(radius: 36, child: poster),
        const SizedBox(height: 26),
        FilledButton.icon(
          onPressed: onShare,
          icon: const PocoyiIcon(CupertinoIcons.share),
          label: const Text('Compartir mi Wrapped'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(material ? 18 : 99),
            ),
          ),
        ),
      ],
    );
  }
}

class _PosterLine extends StatelessWidget {
  const _PosterLine({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: _body),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 21,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
