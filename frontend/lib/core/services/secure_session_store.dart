import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Plan 4 — JWT session vault (Keystore / Keychain). Never stores passwords.
class SecureSessionStore {
  SecureSessionStore._();
  static final SecureSessionStore instance = SecureSessionStore._();

  static const _accessKey = 'testiva_access_token';
  static const _refreshKey = 'testiva_refresh_token';
  static const _userIdKey = 'testiva_session_user_id';
  static const _migratedKey = 'testiva_secure_session_migrated_v1';

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  Future<void> migrateFromSharedPreferencesIfNeeded() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_migratedKey) == true) return;

      final legacyAccess = prefs.getString('auth_token');
      final legacyRefresh = prefs.getString('refresh_token');
      if (legacyAccess != null && legacyAccess.isNotEmpty) {
        await setAccessToken(legacyAccess);
      }
      if (legacyRefresh != null && legacyRefresh.isNotEmpty) {
        await setRefreshToken(legacyRefresh);
      }

      await prefs.remove('auth_token');
      await prefs.remove('refresh_token');
      await prefs.remove('token');
      await prefs.remove('saved_password');
      await prefs.setBool(_migratedKey, true);
    } catch (e) {
      debugPrint('[SecureSession] migrate failed: $e');
    }
  }

  Future<void> setAccessToken(String token) =>
      _storage.write(key: _accessKey, value: token);

  Future<void> setRefreshToken(String token) =>
      _storage.write(key: _refreshKey, value: token);

  Future<void> setSessionUserId(String userId) =>
      _storage.write(key: _userIdKey, value: userId);

  Future<String?> getAccessToken() => _storage.read(key: _accessKey);

  Future<String?> getRefreshToken() => _storage.read(key: _refreshKey);

  Future<String?> getSessionUserId() => _storage.read(key: _userIdKey);

  Future<bool> hasAccessToken() async {
    final t = await getAccessToken();
    return t != null && t.isNotEmpty;
  }

  Future<void> clear() async {
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
    await _storage.delete(key: _userIdKey);
  }
}
