import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:frontend/core/services/api_service.dart';
import 'package:frontend/core/services/auth_navigation_helper.dart';
import 'package:frontend/core/services/connectivity_service.dart';
import 'package:frontend/core/services/offline_auth_service.dart';
import 'package:frontend/core/services/secure_session_store.dart';
import 'package:frontend/src/auth/auth_screen.dart';
import 'package:frontend/src/auth/signup/preference_selection_screen.dart';
import 'package:frontend/src/dashboard/dashboard_screen.dart';
import 'package:frontend/src/onboarding/onboarding_screen.dart';
import 'package:frontend/src/splash/animated_splash_logo.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cold start gate:
/// Splash → (first launch) Onboarding | (returning) Login | (session) Dashboard
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  /// Persisted after user finishes / skips first-run onboarding.
  static const seenOnboardingKey = 'has_seen_onboarding_v3';

  static Future<bool> hasSeenOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(seenOnboardingKey) ?? false;
  }

  static Future<void> markOnboardingSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(seenOnboardingKey, true);
  }

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _loading = true;
  Widget? _destination;
  double _splashOpacity = 1;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<Widget> _resolveLoggedOutHome() async {
    final seen = await AuthGate.hasSeenOnboarding();
    if (!seen) return const OnboardingScreen();
    // Returning user, no session → login (no back to onboarding).
    return const AuthScreen(startOnLogin: true, allowBack: false);
  }

  Future<Widget> _resolveDestination() async {
    await SecureSessionStore.instance.migrateFromSharedPreferencesIfNeeded();

    final token = await ApiService.getToken();
    if (token == null || token.isEmpty) {
      return _resolveLoggedOutHome();
    }

    final online = await ConnectivityService.instance.checkOnline();
    if (!online) {
      final offlineDest =
          await OfflineAuthService.instance.restoreOfflineDestination();
      if (offlineDest != null) return offlineDest;
      return _resolveLoggedOutHome();
    }

    await ApiService.tryRefreshPublic();
    try {
      final profileRes = await ApiService.get('/user/profile');
      if (profileRes.statusCode != 200) {
        final offlineDest =
            await OfflineAuthService.instance.restoreOfflineDestination();
        if (offlineDest != null) return offlineDest;
        await ApiService.clearAuthSession();
        return _resolveLoggedOutHome();
      }

      final body = jsonDecode(profileRes.body);
      if (body is! Map || body['success'] != true) {
        final offlineDest =
            await OfflineAuthService.instance.restoreOfflineDestination();
        if (offlineDest != null) return offlineDest;
        await ApiService.clearAuthSession();
        return _resolveLoggedOutHome();
      }

      final userRaw = body['user'] ?? body['data'];
      final user = userRaw is Map
          ? Map<String, dynamic>.from(userRaw)
          : <String, dynamic>{};
      if (user.isEmpty) {
        await ApiService.clearAuthSession();
        return _resolveLoggedOutHome();
      }

      AuthNavigationHelper.syncUserNotifier(user);
      final uid = user['id']?.toString();
      if (uid != null && uid.isNotEmpty) {
        await SecureSessionStore.instance.setSessionUserId(uid);
      }
      // ignore: unawaited_futures
      AuthNavigationHelper.refreshEntitlements();

      // Session restored → never show onboarding again.
      await AuthGate.markOnboardingSeen();

      final preference = user['preference'];
      final hasPreference =
          preference != null && preference.toString().trim().isNotEmpty;
      final userName = user['full_name'] ?? user['name'] ?? 'User';

      return hasPreference
          ? const DashboardScreen()
          : PreferenceSelectionScreen(userName: userName.toString());
    } catch (_) {
      final offlineDest =
          await OfflineAuthService.instance.restoreOfflineDestination();
      if (offlineDest != null) return offlineDest;
      await ApiService.clearAuthSession();
      return _resolveLoggedOutHome();
    }
  }

  Future<void> _bootstrap() async {
    try {
      // Keep splash visible long enough for the logo animation to land.
      final results = await Future.wait<Object?>([
        _resolveDestination(),
        Future<void>.delayed(const Duration(milliseconds: 2100)),
      ]);
      final page = results[0] as Widget;
      if (!mounted) return;
      setState(() => _splashOpacity = 0);
      await Future<void>.delayed(const Duration(milliseconds: 280));
      _go(page);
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
      _go(await _resolveLoggedOutHome());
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
      return Scaffold(
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFFF0F7FF),
                Colors.white,
                Color(0xFFF8FAFC),
              ],
            ),
          ),
          child: AnimatedOpacity(
            opacity: _splashOpacity,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOut,
            child: const SafeArea(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSplashLogo(),
                    SizedBox(height: 36),
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Color(0xFF007BFF),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return _destination!;
  }
}
