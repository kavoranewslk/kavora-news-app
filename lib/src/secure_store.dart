/// Secrets (the account session) live in the OS keystore:
/// Android Keystore, Windows Credential Manager, Linux Secret Service.
///
/// If the platform store is unavailable (e.g. a Linux session without a keyring,
/// or unit tests) it falls back to app preferences so sign-in still works.
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import 'state.dart';

class SecureStore {
  SecureStore._();

  static const _s = FlutterSecureStorage(aOptions: AndroidOptions(resetOnError: true));
  static const _fallbackPrefix = 'secure.fallback.';
  static bool _broken = false;

  static Future<String?> read(String key) async {
    if (!_broken) {
      try {
        final v = await _s.read(key: key);
        if (v != null) return v;
      } catch (e) {
        _broken = true;
        debugPrint('secure storage unavailable: $e');
      }
    }
    return AppState.I.prefs.getString('$_fallbackPrefix$key');
  }

  static Future<void> write(String key, String value) async {
    if (!_broken) {
      try {
        await _s.write(key: key, value: value);
        await AppState.I.prefs.remove('$_fallbackPrefix$key');
        return;
      } catch (e) {
        _broken = true;
        debugPrint('secure storage unavailable: $e');
      }
    }
    await AppState.I.prefs.setString('$_fallbackPrefix$key', value);
  }

  static Future<void> delete(String key) async {
    try {
      if (!_broken) await _s.delete(key: key);
    } catch (_) {
      _broken = true;
    }
    await AppState.I.prefs.remove('$_fallbackPrefix$key');
  }
}
