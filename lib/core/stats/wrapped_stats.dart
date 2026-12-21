import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/media.dart';

/// Estadísticas locales reales para el resumen mensual (+122).
/// Solo se registra lo que suena en esta app: segundos reproducidos
/// por canción y día, en el teléfono. Nada se inventa ni se sube.
class WrappedEntry {
  WrappedEntry({
    required this.month,
    required this.songId,
    required this.title,
    required this.artist,
    this.thumbnailUrl,
    this.seconds = 0,
    this.plays = 0,
    Set<int>? days,
  }) : days = days ?? <int>{};

  factory WrappedEntry.fromJson(Map<String, dynamic> json) => WrappedEntry(
    month: json['month'] as String? ?? '',
    songId: json['songId'] as String? ?? '',
    title: json['title'] as String? ?? '',
    artist: json['artist'] as String? ?? '',
    thumbnailUrl: json['thumbnailUrl'] as String?,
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
  double seconds;
  int plays;
  final Set<int> days;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'month': month,
    'songId': songId,
    'title': title,
    'artist': artist,
    'thumbnailUrl': thumbnailUrl,
    'seconds': seconds,
    'plays': plays,
    'days': days.toList()..sort(),
  };
}

class WrappedSummary {
  const WrappedSummary({
    required this.month,
    required this.entries,
  });

  final String month;
  final List<WrappedEntry> entries;

  bool get isEmpty => entries.isEmpty;
  double get totalSeconds => entries.fold(0, (sum, e) => sum + e.seconds);
  int get totalMinutes => (totalSeconds / 60).round();
  int get totalPlays => entries.fold(0, (sum, e) => sum + e.plays);
  int get activeDays =>
      entries.expand((e) => e.days).toSet().length;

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
    final sorted = byArtist.entries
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

  String get shareText {
    final songs = topSongs;
    final artists = topArtists;
    final lines = <String>[
      'Mi resumen de $month en PocoyiTUBE Music',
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

WrappedSummary summarizeWrapped(
  Iterable<WrappedEntry> all,
  String month,
) => WrappedSummary(
  month: month,
  entries: all.where((e) => e.month == month && e.seconds > 0).toList(),
);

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
    entry.days.add(at.day);
    if (_lastSongId != player.videoId) {
      entry.plays += 1;
      _lastSongId = player.videoId;
      _lastTick = at;
    } else if (_lastTick != null) {
      final delta = at.difference(_lastTick!).inMilliseconds / 1000;
      if (delta > 0 && delta <= 2) entry.seconds += delta;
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

final wrappedStoreProvider =
    NotifierProvider<WrappedStore, List<WrappedEntry>>(WrappedStore.new);
