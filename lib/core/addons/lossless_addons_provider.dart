import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/providers.dart';
import 'lossless_addon.dart';

/// Fuentes lossless (Ajustes → Conexiones → Fuentes): la integrada
/// de PocoyiTUBE viene precargada y activada, sin pegar link; el
/// usuario puede apagarla, quitarla o agregar más por URL. Se
/// guardan en el teléfono y se sincronizan con el host nativo.
final losslessAddonsProvider =
    NotifierProvider<LosslessAddonsNotifier, List<LosslessAddon>>(
      LosslessAddonsNotifier.new,
    );

class LosslessAddonsNotifier extends Notifier<List<LosslessAddon>> {
  LosslessAddonsNotifier({LosslessAddonClient? client})
    : _client = client ?? LosslessAddonClient();

  final LosslessAddonClient _client;
  static const preferenceKey = 'lossless_addons_v1';
  static const builtInRemovedKey = 'lossless_builtin_removed_v1';

  @override
  List<LosslessAddon> build() {
    unawaited(_load());
    return const <LosslessAddon>[];
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(preferenceKey);
    var loaded = <LosslessAddon>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as List<dynamic>;
        loaded = decoded
            .whereType<Map<dynamic, dynamic>>()
            .map((e) => LosslessAddon.fromJson(Map<String, dynamic>.from(e)))
            .where((addon) => addon.baseUrl.isNotEmpty && addon.id.isNotEmpty)
            .toList();
      } catch (_) {
        loaded = <LosslessAddon>[];
      }
    }
    // Fuente integrada: precargada salvo que el usuario la haya
    // quitado. Si ya la tenía agregada a mano, no se duplica.
    final removed = prefs.getBool(builtInRemovedKey) ?? false;
    if (!removed) {
      // Si ya estaba agregada a mano (mismo índice), se convierte en
      // la integrada: un solo renglón, primero, con su interruptor.
      final manual = loaded
          .where((a) => a.baseUrl == builtInLosslessAddon.baseUrl)
          .firstOrNull;
      loaded = <LosslessAddon>[
        LosslessAddon(
          baseUrl: builtInLosslessAddon.baseUrl,
          id: builtInLosslessAddon.id,
          name: builtInLosslessAddon.name,
          version: builtInLosslessAddon.version,
          enabled: manual?.enabled ?? true,
          lastHealth: manual?.lastHealth,
          lastError: manual?.lastError,
        ),
        ...loaded.where((a) => a.baseUrl != builtInLosslessAddon.baseUrl),
      ];
    }
    state = loaded;
    await _save();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      preferenceKey,
      jsonEncode(state.map((addon) => addon.toJson()).toList()),
    );
    await _syncNative();
  }

  Future<void> _syncNative() async {
    await ref
        .read(hostChannelProvider)
        .setLosslessAddons(
          jsonEncode(state.map((addon) => addon.toJson()).toList()),
        );
  }

  /// Agrega por URL (raíz o manifest). Lanza [AddonException] con el
  /// motivo real si el manifest no jala.
  Future<LosslessAddon> add(String rawUrl) async {
    final addon = await _client.fetchManifest(rawUrl);
    final existing = state.indexWhere((a) => a.baseUrl == addon.baseUrl);
    if (existing >= 0) {
      final updated = List<LosslessAddon>.of(state);
      updated[existing] = addon;
      state = updated;
    } else {
      state = <LosslessAddon>[...state, addon];
    }
    await _save();
    return addon;
  }

  Future<void> remove(LosslessAddon addon) async {
    if (addon.baseUrl == builtInLosslessAddon.baseUrl) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(builtInRemovedKey, true);
    }
    state = state.where((a) => a.baseUrl != addon.baseUrl).toList();
    await _save();
  }

  Future<void> setEnabled(LosslessAddon addon, bool enabled) async {
    state = state
        .map(
          (a) => a.baseUrl == addon.baseUrl ? a.copyWith(enabled: enabled) : a,
        )
        .toList();
    await _save();
  }

  Future<void> setQuality(LosslessAddon addon, String quality) async {
    state = state
        .map(
          (a) => a.baseUrl == addon.baseUrl
              ? a.copyWith(selectedQuality: quality)
              : a,
        )
        .toList();
    await _save();
  }

  /// Prueba el estado y deja el resultado en la fila (ok o el motivo
  /// real del fallo). Devuelve el error o null si jaló.
  /// Verifica en vivo la integrada (al entrar a Ajustes): deja su
  /// estado Jalando / No responde visible sin abrir subpantallas.
  Future<void> checkBuiltIn() async {
    final builtIn = state
        .where((a) => a.baseUrl == builtInLosslessAddon.baseUrl)
        .firstOrNull;
    if (builtIn == null || !builtIn.enabled) return;
    await checkHealth(builtIn);
  }

  Future<String?> checkHealth(LosslessAddon addon) async {
    try {
      final fresh = await _client.checkHealth(addon);
      final isBuiltIn = addon.baseUrl == builtInLosslessAddon.baseUrl;
      state = state
          .map(
            (a) => a.baseUrl == addon.baseUrl
                ? LosslessAddon(
                    baseUrl: fresh.baseUrl,
                    id: isBuiltIn ? builtInLosslessAddon.id : fresh.id,
                    name: isBuiltIn ? builtInLosslessAddon.name : fresh.name,
                    version: fresh.version,
                    allowDownloads: fresh.allowDownloads,
                    bitchordAuth: fresh.bitchordAuth,
                    qualityOptions: fresh.qualityOptions,
                    selectedQuality: fresh.selectedQuality,
                    enabled: fresh.enabled,
                    lastHealth: 'ok',
                  )
                : a,
          )
          .toList();
      await _save();
      return null;
    } on AddonException catch (error) {
      state = state
          .map(
            (a) => a.baseUrl == addon.baseUrl
                ? a.copyWith(lastHealth: 'error', lastError: error.message)
                : a,
          )
          .toList();
      await _save();
      return error.message;
    }
  }
}
