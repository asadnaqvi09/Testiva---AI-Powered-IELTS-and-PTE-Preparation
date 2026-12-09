import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:frontend/core/services/api_service.dart';
import 'package:frontend/core/services/auth_navigation_helper.dart';
import 'package:frontend/core/services/connectivity_service.dart';
import 'package:frontend/core/services/offline_auth_service.dart';
import 'package:frontend/core/services/secure_session_store.dart';
import 'package:frontend/src/auth/signup/preference_selection_screen.dart';
import 'package:frontend/src/dashboard/dashboard_screen.dart';
import 'package:frontend/src/onboarding/onboarding_screen.dart';
import 'package:frontend/widgets/brand_mark.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cold start gate:
/// 1) Online + valid JWT → refresh → Dashboard / Preference
/// 2) Offline + cached session (secure tokens + profile) → Dashboard
/// 3) No session → Onboarding
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  static const _legacySeenKeys = [
    'has_seen_onboarding',
    'has_seen_onboarding_v2',
  ];

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _loading = true;
  Widget? _destination;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Widget get _loggedOutHome => const OnboardingScreen();

  Future<void> _bootstrap() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in AuthGate._legacySeenKeys) {
        if (prefs.containsKey(key)) {
          await prefs.remove(key);
        }
      }

      await SecureSessionStore.instance.migrateFromSharedPreferencesIfNeeded();

      final token = await ApiService.getToken();
      if (token == null || token.isEmpty) {
        _go(_loggedOutHome);
        return;
      }

      final online = await ConnectivityService.instance.checkOnline();
      if (!online) {
        final offlineDest =
            await OfflineAuthService.instance.restoreOfflineDestination();
        if (offlineDest != null) {
          _go(offlineDest);
          return;
        }
        _go(_loggedOutHome);
        return;
      }

      // Online: refresh then load profile
      await ApiService.tryRefreshPublic();
      try {
        final profileRes = await ApiService.get('/user/profile');
        if (profileRes.statusCode != 200) {
          // Token may still be usable offline; try cache before wiping
          final offlineDest =
              await OfflineAuthService.instance.restoreOfflineDestination();
          if (offlineDest != null) {
            _go(offlineDest);
            return;
          }
          await ApiService.clearAuthSession();
          _go(_loggedOutHome);
          return;
        }

        final body = jsonDecode(profileRes.body);
        if (body is! Map || body['success'] != true) {
          final offlineDest =
              await OfflineAuthService.instance.restoreOfflineDestination();
          if (offlineDest != null) {
            _go(offlineDest);
            return;
          }
          await ApiService.clearAuthSession();
          _go(_loggedOutHome);
          return;
        }

        final userRaw = body['user'] ?? body['data'];
        final user = userRaw is Map
            ? Map<String, dynamic>.from(userRaw)
            : <String, dynamic>{};
        if (user.isEmpty) {
          await ApiService.clearAuthSession();
          _go(_loggedOutHome);
          return;
        }

        AuthNavigationHelper.syncUserNotifier(user);
        final uid = user['id']?.toString();
        if (uid != null && uid.isNotEmpty) {
          await SecureSessionStore.instance.setSessionUserId(uid);
        }
        // ignore: unawaited_futures
        AuthNavigationHelper.refreshEntitlements();

        final preference = user['preference'];
        final hasPreference =
            preference != null && preference.toString().trim().isNotEmpty;
        final userName = user['full_name'] ?? user['name'] ?? 'User';

        _go(
          hasPreference
              ? const DashboardScreen()
              : PreferenceSelectionScreen(userName: userName.toString()),
        );
      } catch (_) {
        final offlineDest =
            await OfflineAuthService.instance.restoreOfflineDestination();
        if (offlineDest != null) {
          _go(offlineDest);
          return;
        }
        await ApiService.clearAuthSession();
        _go(_loggedOutHome);
      }
    } catch (_) {
      try {
        final offlineDest =
            await OfflineAuthService.instance.restoreOfflineDestination();
        if (offlineDest != null) {
          _go(offlineDest);
          return;
        }
      } catch (_) {}
      try {
        await ApiService.clearAuthSession();
      } catch (_) {}
      _go(_loggedOutHome);
    }
  }

  void _go(Widget page) {
    if (!mounted) return;
    setState(() {
      _destination = page;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _destination == null) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BrandMark(markSize: 56, fontSize: 28),
              SizedBox(height: 28),
              SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ],
          ),
        ),
      );
    }
    return _destination!;
  }
}
