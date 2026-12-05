import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frontend/core/services/user_notifier.dart';

/// Instant drawer/header profile: disk cache → [UserNotifier] (no network wait).
class UserProfileCache {
  UserProfileCache._();

  static const _prefsKey = 'testiva_user_profile_cache_v1';

  static Future<void> hydrateNotifier() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final map = Map<String, dynamic>.from(decoded);
      if (map.isEmpty) return;
      UserNotifier.notifier.value = {
        ...UserNotifier.notifier.value,
        ...map,
      };
    } catch (e) {
      debugPrint('[Testiva] profile cache hydrate failed: $e');
    }
  }

  static Future<void> persistFromNotifier() async {
    try {
      final user = UserNotifier.notifier.value;
      if (user.isEmpty) return;
      final slim = <String, dynamic>{
        'id': user['id'],
        'name': user['name'],
        'email': user['email'],
        'preference': user['preference'],
        'role': user['role'],
        'subscription': user['subscription'],
        'unlocked_exam': user['unlocked_exam'],
        'isPremium': user['isPremium'],
        'isPaid': user['isPaid'],
        'avatar_url': user['avatar_url'],
      };
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(slim));
    } catch (e) {
      debugPrint('[Testiva] profile cache persist failed: $e');
    }
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
    } catch (_) {}
  }
}
