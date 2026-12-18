import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/media.dart';

/// Restauración de sesión (1.0.9+99, orden de Linejaque): si la
/// app se cerró en Buscar/Biblioteca (o cualquier sección) y
/// escuchando una rola, al abrir queda como estaba. Se guarda en
/// SharedPreferences, throttled (nunca por frame): sección, texto
/// de búsqueda y foto del reproductor (cola, índice, posición,
/// radio). Al reabrir, la rola queda PAUSADA en su posición; si el
/// servicio seguía vivo sonando, el host no toca nada.
class SessionSnapshot {
  const SessionSnapshot({
    this.tabIndex = 0,
    this.searchQuery = '',
    this.queue = const <MediaItem>[],
    this.currentIndex = 0,
    this.positionMs = 0,
    this.durationMs = 0,
    this.radioActive = false,
    this.radioTitle,
  });

  final int tabIndex;
  final String searchQuery;
  final List<MediaItem> queue;
  final int currentIndex;
  final int positionMs;
  final int durationMs;
  final bool radioActive;
  final String? radioTitle;

  bool get hasTrack => queue.isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'tabIndex': tabIndex,
    'searchQuery': searchQuery,
    'queue': queue.map((item) => item.toJson()).toList(),
    'currentIndex': currentIndex,
    'positionMs': positionMs,
    'durationMs': durationMs,
    'radioActive': radioActive,
    'radioTitle': radioTitle,
  };

  static SessionSnapshot? fromJson(Map<String, dynamic> json) {
    final queue = (json['queue'] as List<dynamic>? ?? <dynamic>[])
        .whereType<Map<dynamic, dynamic>>()
        .map((e) => MediaItem.fromJson(Map<String, dynamic>.from(e)))
        .where((item) => item.id.isNotEmpty && item.title.isNotEmpty)
        .toList();
    return SessionSnapshot(
      tabIndex: (json['tabIndex'] as num?)?.toInt() ?? 0,
      searchQuery: json['searchQuery'] as String? ?? '',
      queue: queue,
      currentIndex: (json['currentIndex'] as num?)?.toInt() ?? 0,
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      radioActive: json['radioActive'] as bool? ?? false,
      radioTitle: json['radioTitle'] as String?,
    );
  }
}

class SessionStore {
  SessionStore._();

  static const preferenceKey = 'session_restore_v1';
  static SessionSnapshot? _current;
  static Timer? _timer;
  static String? _lastWritten;

  static SessionSnapshot? get current => _current;

  static SessionSnapshot? loadFromPrefs(SharedPreferences prefs) {
    final raw = prefs.getString(preferenceKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        _current = SessionSnapshot.fromJson(decoded);
        return _current;
      }
    } on FormatException {
      // Foto corrupta: se ignora, la app abre normal.
    }
    return null;
  }

  /// Actualiza la foto en memoria y programa la escritura
  /// (debounce 800 ms; la posición se guarda cada ~5 s de avance
  /// desde el shell, no en cada tick).
  static void update(SessionSnapshot snapshot) {
    _current = snapshot;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 800), () {
      unawaited(_write());
    });
  }

  static Future<void> _write() async {
    final snapshot = _current;
    if (snapshot == null) return;
    final encoded = jsonEncode(snapshot.toJson());
    if (encoded == _lastWritten) return;
    _lastWritten = encoded;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(preferenceKey, encoded);
  }
}
