import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/media.dart';

/// Estadísticas locales reales para Wrapped (+123, historia tipo
/// Replay de BitChord + Rewind de Mornye, entrada en Ajustes).
/// Solo se registra lo que suena en esta app: segundos reproducidos
/// por canción y día, en el teléfono. Nada se inventa ni se sube.
class WrappedEntry {
  WrappedEntry({
    required this.month,
    required this.songId,
    required this.title,
    required this.artist,
    this.thumbnailUrl,
    this.album,
    this.seconds = 0,
    this.plays = 0,
    Set<int>? days,
    Map<int, double>? hourSeconds,
    Map<int, double>? weekdaySeconds,
  }) : days = days ?? <int>{},
       hourSeconds = hourSeconds ?? <int, double>{},
       weekdaySeconds = weekdaySeconds ?? <int, double>{};

  factory WrappedEntry.fromJson(Map<String, dynamic> json) => WrappedEntry(
    month: json['month'] as String? ?? '',
    songId: json['songId'] as String? ?? '',
    title: json['title'] as String? ?? '',
    artist: json['artist'] as String? ?? '',
    thumbnailUrl: json['thumbnailUrl'] as String?,
    album: json['album'] as String?,
    hourSeconds: _intDoubleMap(json['hourSeconds']),
    weekdaySeconds: _intDoubleMap(json['weekdaySeconds']),
    seconds: (json['seconds'] as num?)?.toDouble() ?? 0,
    plays: (json['plays'] as num?)?.toInt() ?? 0,
    days: ((json['days'] as List<dynamic>?) ?? const [])
        .whereType<num>()
        .map((e) => e.toInt())
        .toSet(),
  );

  final String month; // 2026-12
  final String songId;
  String title;
  String artist;
  String? thumbnailUrl;
  String? album;
  final Map<int, double> hourSeconds;
  final Map<int, double> weekdaySeconds;
  double seconds;
  int plays;
  final Set<int> days;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'month': month,
    'songId': songId,
    'title': title,
    'artist': artist,
    'thumbnailUrl': thumbnailUrl,
    'album': album,
    'hourSeconds': hourSeconds.map((k, v) => MapEntry('$k', v)),
    'weekdaySeconds': weekdaySeconds.map((k, v) => MapEntry('$k', v)),
    'seconds': seconds,
    'plays': plays,
    'days': days.toList()..sort(),
  };
}

Map<int, double> _intDoubleMap(Object? raw) {
  if (raw is! Map) return <int, double>{};
  return {
    for (final e in raw.entries)
      if (int.tryParse('${e.key}') != null && e.value is num)
        int.parse('${e.key}'): (e.value as num).toDouble(),
  };
}

/// Periodos de Wrapped: como Replay (BitChord) y Rewind (Mornye),
/// no solo el mes en curso.
enum WrappedPeriod {
  month('Este mes'),
  quarter('Últimos 3 meses'),
  year('Este año'),
  all('Todo el historial');

  const WrappedPeriod(this.label);
  final String label;
}

class WrappedSummary {
  const WrappedSummary({
    required this.month,
    required this.entries,
    this.activeDaysOverride,
    this.monthlyMinutesOverride,
  });

  final String month;
  final List<WrappedEntry> entries;
  final int? activeDaysOverride;
  final Map<String, int>? monthlyMinutesOverride;

  bool get isEmpty => entries.isEmpty;
  double get totalSeconds => entries.fold(0, (sum, e) => sum + e.seconds);
  int get totalMinutes => (totalSeconds / 60).round();
  int get totalPlays => entries.fold(0, (sum, e) => sum + e.plays);
  int get activeDays =>
      activeDaysOverride ?? entries.expand((e) => e.days).toSet().length;

  List<WrappedEntry> get topSongs {
    final sorted = [...entries]
      ..sort((a, b) {
        final byPlays = b.plays.compareTo(a.plays);
        return byPlays != 0 ? byPlays : b.seconds.compareTo(a.seconds);
      });
    return sorted.take(5).toList();
  }

  List<({String artist, int plays, double seconds, String? thumbnailUrl})>
  get topArtists {
    final byArtist =
        <String, ({int plays, double seconds, String? thumbnailUrl})>{};
    for (final entry in entries) {
      for (final artist in entry.artist.split(',').map((a) => a.trim())) {
        if (artist.isEmpty) continue;
        final current = byArtist[artist];
        byArtist[artist] = (
          plays: (current?.plays ?? 0) + entry.plays,
          seconds: (current?.seconds ?? 0) + entry.seconds,
          thumbnailUrl: current?.thumbnailUrl ?? entry.thumbnailUrl,
        );
      }
    }
    final sorted =
        byArtist.entries
            .map(
              (e) => (
                artist: e.key,
                plays: e.value.plays,
                seconds: e.value.seconds,
                thumbnailUrl: e.value.thumbnailUrl,
              ),
            )
            .toList()
          ..sort((a, b) {
            final byPlays = b.plays.compareTo(a.plays);
            return byPlays != 0 ? byPlays : b.seconds.compareTo(a.seconds);
          });
    return sorted.take(5).toList();
  }

  List<
    ({
      String album,
      String artist,
      int plays,
      double seconds,
      String? thumbnailUrl,
    })
  >
  get topAlbums {
    final byAlbum =
        <
          String,
          ({String artist, int plays, double seconds, String? thumbnailUrl})
        >{};
    for (final e in entries) {
      final album = e.album?.trim() ?? '';
      if (album.isEmpty) continue;
      final c = byAlbum[album];
      byAlbum[album] = (
        artist: c?.artist ?? e.artist,
        plays: (c?.plays ?? 0) + e.plays,
        seconds: (c?.seconds ?? 0) + e.seconds,
        thumbnailUrl: c?.thumbnailUrl ?? e.thumbnailUrl,
      );
    }
    final sorted =
        byAlbum.entries
            .map(
              (e) => (
                album: e.key,
                artist: e.value.artist,
                plays: e.value.plays,
                seconds: e.value.seconds,
                thumbnailUrl: e.value.thumbnailUrl,
              ),
            )
            .toList()
          ..sort((a, b) => b.seconds.compareTo(a.seconds));
    return sorted.take(5).toList();
  }

  /// Hora (0-23) y día de semana (1=lunes) con más escucha, si hay datos.
  int? get favoriteHour => _favoriteKey((e) => e.hourSeconds);
  int? get favoriteWeekday => _favoriteKey((e) => e.weekdaySeconds);

  int? _favoriteKey(Map<int, double> Function(WrappedEntry) pick) {
    final totals = <int, double>{};
    for (final e in entries) {
      pick(e).forEach((k, v) => totals[k] = (totals[k] ?? 0) + v);
    }
    if (totals.isEmpty) return null;
    return totals.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// Minutos por mes dentro del resumen, para la gráfica.
  Map<String, int> get monthlyMinutes {
    if (monthlyMinutesOverride != null) return monthlyMinutesOverride!;
    final totals = <String, double>{};
    for (final e in entries) {
      totals[e.month] = (totals[e.month] ?? 0) + e.seconds;
    }
    final keys = totals.keys.toList()..sort();
    return {for (final k in keys) k: (totals[k]! / 60).round()};
  }

  String? get biggestMonth {
    final m = monthlyMinutes;
    if (m.isEmpty) return null;
    return m.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// Parte del tiempo que se llevó el artista número uno (0-1).
  double get topArtistShare {
    if (totalSeconds <= 0 || topArtists.isEmpty) return 0;
    return (topArtists.first.seconds / totalSeconds).clamp(0, 1);
  }

  double get playsPerActiveDay => activeDays == 0 ? 0 : totalPlays / activeDays;

  String get shareText {
    final songs = topSongs;
    final artists = topArtists;
    final lines = <String>[
      'Mi Wrapped de PocoyiTUBE Music ($month)',
      '$totalMinutes minutos · $totalPlays reproducciones · $activeDays días con música',
      if (songs.isNotEmpty)
        'Canción más escuchada: ${songs.first.title} — ${songs.first.artist}',
      if (artists.isNotEmpty) 'Artista más escuchado: ${artists.first.artist}',
      'Descarga PocoyiTUBE Music: https://pocoyitube.vercel.app',
    ];
    return lines.join('\n');
  }
}

String wrappedMonthKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}';

WrappedSummary summarizeWrapped(Iterable<WrappedEntry> all, String month) =>
    WrappedSummary(
      month: month,
      entries: all.where((e) => e.month == month && e.seconds > 0).toList(),
    );

/// Agrega entradas de varios meses en una sola por canción, para
/// periodos largos sin duplicar días entre meses distintos.
WrappedSummary summarizeWrappedPeriod(
  Iterable<WrappedEntry> all,
  WrappedPeriod period, {
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  bool inPeriod(String month) {
    final parts = month.split('-');
    if (parts.length != 2) return false;
    final y = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    return switch (period) {
      WrappedPeriod.month => y == at.year && m == at.month,
      WrappedPeriod.quarter => DateTime(
        y,
        m,
      ).isAfter(DateTime(at.year, at.month - 3)),
      WrappedPeriod.year => y == at.year,
      WrappedPeriod.all => true,
    };
  }

  final merged = <String, WrappedEntry>{};
  for (final e in all.where((e) => e.seconds > 0 && inPeriod(e.month))) {
    final c = merged[e.songId];
    if (c == null) {
      merged[e.songId] = WrappedEntry(
        month: e.month,
        songId: e.songId,
        title: e.title,
        artist: e.artist,
        thumbnailUrl: e.thumbnailUrl,
        album: e.album,
        seconds: e.seconds,
        plays: e.plays,
        days: {...e.days},
        hourSeconds: {...e.hourSeconds},
        weekdaySeconds: {...e.weekdaySeconds},
      );
    } else {
      c.seconds += e.seconds;
      c.plays += e.plays;
      c.album ??= e.album;
      c.thumbnailUrl ??= e.thumbnailUrl;
      e.hourSeconds.forEach(
        (k, v) => c.hourSeconds[k] = (c.hourSeconds[k] ?? 0) + v,
      );
      e.weekdaySeconds.forEach(
        (k, v) => c.weekdaySeconds[k] = (c.weekdaySeconds[k] ?? 0) + v,
      );
    }
  }
  // Días activos reales: pares (mes, día) de las entradas originales.
  final activeDayCount = all
      .where((e) => e.seconds > 0 && inPeriod(e.month))
      .expand((e) => e.days.map((d) => '${e.month}-$d'))
      .toSet()
      .length;
  return WrappedSummary(
    month: period.label,
    entries: merged.values.toList(),
    activeDaysOverride: activeDayCount,
    monthlyMinutesOverride: () {
      final totals = <String, double>{};
      for (final e in all.where((e) => e.seconds > 0 && inPeriod(e.month))) {
        totals[e.month] = (totals[e.month] ?? 0) + e.seconds;
      }
      final keys = totals.keys.toList()..sort();
      return {for (final k in keys) k: (totals[k]! / 60).round()};
    }(),
  );
}

/// Canciones que aparecen por primera vez en el periodo.
int wrappedDiscoveries(
  Iterable<WrappedEntry> all,
  WrappedPeriod period, {
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final firstMonth = <String, String>{};
  for (final e in all) {
    final c = firstMonth[e.songId];
    if (c == null || e.month.compareTo(c) < 0) firstMonth[e.songId] = e.month;
  }
  final start = switch (period) {
    WrappedPeriod.month => wrappedMonthKey(at),
    WrappedPeriod.quarter => wrappedMonthKey(DateTime(at.year, at.month - 2)),
    WrappedPeriod.year => '${at.year}-01',
    WrappedPeriod.all => '',
  };
  return firstMonth.values.where((m) => m.compareTo(start) >= 0).length;
}

class WrappedStore extends Notifier<List<WrappedEntry>> {
  static const preferenceKey = 'wrapped_stats_v1';
  bool _loaded = false;
  String? _lastSongId;
  DateTime? _lastTick;
  DateTime? _lastSave;

  @override
  List<WrappedEntry> build() {
    unawaited(_load());
    return const <WrappedEntry>[];
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(preferenceKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as List<dynamic>;
        state = decoded
            .whereType<Map<dynamic, dynamic>>()
            .map(
              (e) => WrappedEntry.fromJson(
                e.map((k, v) => MapEntry(k.toString(), v)),
              ),
            )
            .where((e) => e.songId.isNotEmpty && e.month.isNotEmpty)
            .toList();
      } catch (_) {
        state = const <WrappedEntry>[];
      }
    }
    _loaded = true;
  }

  /// Registra un estado del reproductor. Los segundos salen del
  /// tiempo real entre estados mientras suena la misma canción,
  /// con tope por salto para no contar pausas ni cierres.
  void record(PlayerState player, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final title = player.title?.trim() ?? '';
    if (!_loaded ||
        !player.isPlaying ||
        player.videoId.isEmpty ||
        title.isEmpty ||
        title == 'DJ Pocoyin IA') {
      _lastTick = null;
      if (!player.isPlaying) _lastSongId = null;
      return;
    }
    final month = wrappedMonthKey(at);
    final entries = [...state];
    var index = entries.indexWhere(
      (e) => e.month == month && e.songId == player.videoId,
    );
    if (index < 0) {
      entries.add(
        WrappedEntry(
          month: month,
          songId: player.videoId,
          title: title,
          artist: player.channel?.trim() ?? '',
          thumbnailUrl: player.thumbnailUrl,
          album: player.albumTitle,
        ),
      );
      index = entries.length - 1;
    }
    final entry = entries[index];
    entry.title = title;
    if ((player.channel ?? '').trim().isNotEmpty) {
      entry.artist = player.channel!.trim();
    }
    entry.thumbnailUrl ??= player.thumbnailUrl;
    if ((player.albumTitle ?? '').trim().isNotEmpty) {
      entry.album = player.albumTitle!.trim();
    }
    entry.days.add(at.day);
    if (_lastSongId != player.videoId) {
      entry.plays += 1;
      _lastSongId = player.videoId;
      _lastTick = at;
    } else if (_lastTick != null) {
      final delta = at.difference(_lastTick!).inMilliseconds / 1000;
      if (delta > 0 && delta <= 2) {
        entry.seconds += delta;
        entry.hourSeconds[at.hour] = (entry.hourSeconds[at.hour] ?? 0) + delta;
        entry.weekdaySeconds[at.weekday] =
            (entry.weekdaySeconds[at.weekday] ?? 0) + delta;
      }
      _lastTick = at;
    } else {
      _lastTick = at;
    }
    state = entries;
    if (_lastSave == null ||
        at.difference(_lastSave!) >= const Duration(seconds: 10)) {
      _lastSave = at;
      unawaited(_save(entries));
    }
  }

  Future<void> _save(List<WrappedEntry> entries) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      preferenceKey,
      jsonEncode(entries.map((e) => e.toJson()).toList()),
    );
  }
}

final wrappedStoreProvider = NotifierProvider<WrappedStore, List<WrappedEntry>>(
  WrappedStore.new,
);
