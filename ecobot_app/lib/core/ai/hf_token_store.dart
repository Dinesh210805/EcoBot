// Ported from flutter_gemma's example/lib/services/auth_token_service.dart:
//
// Copyright (c) 2024 Sasha Denisov
// Licensed under the MIT License (see THIRD_PARTY_NOTICES.md).
//
// Changed: the token lives in the Android keystore (flutter_secure_storage)
// instead of SharedPreferences; the dart-define branch is dropped.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The optional Hugging Face read token, kept in the Android keystore.
///
/// - Contract: [read] returns null when no token is saved (never `''`).
/// - Reads/Writes: secure storage key `hf_token`; [migrateFromPrefs] also
///   reads and removes the prefs key `hf_token` written by older builds.
/// - Change together: `ModelManager` passes it only to `huggingface.co` URLs.
class HfTokenStore {
  const HfTokenStore([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;
  static const key = 'hf_token';

  Future<String?> read() async {
    final token = await _storage.read(key: key);
    return (token == null || token.isEmpty) ? null : token;
  }

  Future<void> save(String token) => _storage.write(key: key, value: token);

  Future<void> clear() => _storage.delete(key: key);

  /// Moves a token saved in plain prefs by an older build into the keystore.
  /// Idempotent: once the prefs key is gone it does nothing.
  Future<void> migrateFromPrefs(SharedPreferences prefs) async {
    final old = prefs.getString(key);
    if (old == null) return;
    if (old.isNotEmpty) await save(old);
    await prefs.remove(key);
  }
}
