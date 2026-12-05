import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:frontend/core/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists dark/light choice locally and syncs to `PUT /user/settings`.
class ThemeProvider extends ChangeNotifier {
  static const _prefsKey = 'theme_is_dark';

  bool _isDarkMode = false;
  bool _loaded = false;

  bool get isDarkMode => _isDarkMode;
  bool get isLoaded => _loaded;

  ThemeProvider() {
    _loadFromPrefs();
  }

  Future<void> _loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _isDarkMode = prefs.getBool(_prefsKey) ?? false;
    } catch (e) {
      debugPrint('[ThemeProvider] load failed: $e');
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  Future<void> toggleTheme(bool value) async {
    _isDarkMode = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, value);
    } catch (e) {
      debugPrint('[ThemeProvider] save failed: $e');
    }
    unawaited(_syncThemeToServer(value));
  }

  Future<void> _syncThemeToServer(bool isDark) async {
    try {
      final res = await ApiService.put('/user/settings', {
        'theme': isDark ? 'dark' : 'light',
      });
      if (res.statusCode != 200) {
        debugPrint('[ThemeProvider] server sync status ${res.statusCode}');
      }
    } catch (e) {
      debugPrint('[ThemeProvider] server sync failed: $e');
    }
  }

  /// Apply theme from `GET /user/profile` / settings payload when present.
  Future<void> hydrateFromServer(Map<String, dynamic>? settings) async {
    if (settings == null) return;
    final theme = settings['theme']?.toString().toLowerCase();
    if (theme != 'dark' && theme != 'light') return;
    final isDark = theme == 'dark';
    if (isDark == _isDarkMode) return;
    _isDarkMode = isDark;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, isDark);
    } catch (_) {}
  }

  /// Parse nested settings blob if profile returns stringified JSON.
  static Map<String, dynamic>? parseSettings(dynamic raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }
}
