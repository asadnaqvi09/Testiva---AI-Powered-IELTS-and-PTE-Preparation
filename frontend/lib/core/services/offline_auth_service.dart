import 'package:flutter/material.dart';
import 'package:frontend/core/services/connectivity_service.dart';
import 'package:frontend/core/services/secure_session_store.dart';
import 'package:frontend/core/services/user_notifier.dart';
import 'package:frontend/core/services/user_profile_cache.dart';
import 'package:frontend/src/auth/signup/preference_selection_screen.dart';
import 'package:frontend/src/dashboard/dashboard_screen.dart';

/// Plan 4 — restore a previously authenticated session without network / passwords.
class OfflineAuthService {
  OfflineAuthService._();
  static final OfflineAuthService instance = OfflineAuthService._();

  Future<bool> hasLocalSession() async {
    final hasToken = await SecureSessionStore.instance.hasAccessToken();
    if (!hasToken) return false;
    await UserProfileCache.hydrateNotifier();
    final id = UserNotifier.notifier.value['id']?.toString() ?? '';
    if (id.isEmpty) {
      final sid = await SecureSessionStore.instance.getSessionUserId();
      return sid != null && sid.isNotEmpty;
    }
    return true;
  }

  /// Builds dashboard / preference destination from cached profile.
  Future<Widget?> restoreOfflineDestination() async {
    final ok = await hasLocalSession();
    if (!ok) return null;

    await UserProfileCache.hydrateNotifier();
    var user = Map<String, dynamic>.from(UserNotifier.notifier.value);
    if ((user['id']?.toString() ?? '').isEmpty) {
      final sid = await SecureSessionStore.instance.getSessionUserId();
      if (sid != null && sid.isNotEmpty) {
        user = {...user, 'id': sid};
        UserNotifier.notifier.value = user;
      }
    }
    if ((user['id']?.toString() ?? '').isEmpty) return null;

    final preference = user['preference'];
    final hasPreference =
        preference != null && preference.toString().trim().isNotEmpty;
    final userName = user['name']?.toString() ?? 'User';

    return hasPreference
        ? const DashboardScreen()
        : PreferenceSelectionScreen(userName: userName);
  }

  Future<bool> isOnline() => ConnectivityService.instance.checkOnline();
}
