import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:frontend/core/config/api_origin_resolver.dart';
import 'package:frontend/core/config/app_config.dart';
import 'package:frontend/core/constants/app_colors.dart';
import 'package:frontend/core/database/local_db.dart';
import 'package:frontend/core/services/auth_gate.dart';
import 'package:frontend/core/services/connectivity_service.dart';
import 'package:frontend/core/services/fcm_token_service.dart';
import 'package:frontend/core/services/offline_sync_service.dart';
import 'package:frontend/core/services/secure_session_store.dart';
import 'package:frontend/core/services/user_profile_cache.dart';
import 'package:frontend/core/services/offline_download_manager.dart';
import 'package:frontend/providers/theme_provider.dart';
import 'package:frontend/widgets/app_theme.dart';
import 'package:frontend/providers/feedback_provider.dart';
import 'package:frontend/providers/notification_provider.dart';
import 'package:frontend/src/onboarding/onboarding_screen.dart';
import 'package:frontend/src/dashboard/dashboard_screen.dart';
import 'package:frontend/src/profile/profile_screen.dart';
import 'package:frontend/src/profile/all_tests_screen.dart';
import 'package:frontend/src/features/settings/presentation/feedback_screen.dart';
import 'package:frontend/src/prep/prep_screen.dart';
import 'package:frontend/src/auth/signup/email_verified_screen.dart';
import 'package:frontend/src/auth/signup/preference_selection_screen.dart';
import 'package:frontend/src/features/notifications/presentation/notifications_screen.dart';
import 'package:frontend/core/services/notification_navigation.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ConnectivityService.instance.initialize();
  await LocalDb.instance.database;
  await SecureSessionStore.instance.migrateFromSharedPreferencesIfNeeded();
  await OfflineSyncService.instance.initialize();
  await ApiOriginResolver.resolve();

  // Plan 4: keep secure session across restarts (debug + release) for offline restore.
  // Use in-app Logout to clear tokens. Passwords are never stored.
  await UserProfileCache.hydrateNotifier();
  if (kDebugMode) {
    final has = await SecureSessionStore.instance.hasAccessToken();
    debugPrint(
      has
          ? '[Testiva] debug session present — AuthGate may restore offline'
          : '[Testiva] debug — no session, login required',
    );
  }

  debugPrint(
    '[Testiva] API ${AppConfig.apiBaseUrl} (${AppConfig.resolveSource})',
  );
  // Firebase + FCM: graceful if native config missing (desktop / incomplete iOS).
  final firebaseReady = await FcmTokenService.ensureFirebaseInitialized();
  if (firebaseReady) {
    try {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    } catch (e) {
      debugPrint('[Testiva] FCM background handler skipped: $e');
    }
  }
  await FcmTokenService.syncTokenIfAvailable();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => FeedbackProvider()),
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider<OfflineDownloadManager>.value(
          value: OfflineDownloadManager.instance,
        ),
      ],
      child: const TestivaApp(),
    ),
  );
}

class TestivaApp extends StatelessWidget {
  const TestivaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return MaterialApp(
          title: 'Testiva AI',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.light,
            fontFamily: 'Inter',
            colorScheme: ColorScheme.fromSeed(
              seedColor: AppColors.primary,
              brightness: Brightness.light,
            ),
            scaffoldBackgroundColor: AppColors.scaffoldBackground,
            cardColor: AppColors.cardLight,
            dividerColor: const Color(0xFFE2E8F0),
            dialogTheme: const DialogThemeData(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
            ),
            bottomSheetTheme: const BottomSheetThemeData(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Colors.white,
              foregroundColor: Color(0xFF0F172A),
              elevation: 0,
              scrolledUnderElevation: 0,
              iconTheme: IconThemeData(color: Colors.black87),
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: Colors.grey.shade100,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
            textTheme: ThemeData.light(
              useMaterial3: true,
            ).textTheme.apply(fontFamily: 'Inter'),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            fontFamily: 'Inter',
            colorScheme: const ColorScheme.dark(
              primary: AppColors.primary,
              secondary: AppColors.primary,
              surface: Color(0xFF161A22),
              onPrimary: Colors.white,
              onSecondary: Colors.white,
              onSurface: Color(0xFFF8FAFC),
              error: Color(0xFFF87171),
              onError: Colors.white,
            ),
            scaffoldBackgroundColor: const Color(0xFF0B0D12),
            cardColor: const Color(0xFF161A22),
            canvasColor: const Color(0xFF0B0D12),
            dividerColor: const Color(0xFF2A3140),
            dialogTheme: const DialogThemeData(
              backgroundColor: Color(0xFF161A22),
              surfaceTintColor: Colors.transparent,
            ),
            bottomSheetTheme: const BottomSheetThemeData(
              backgroundColor: Color(0xFF161A22),
              surfaceTintColor: Colors.transparent,
            ),
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFF161A22),
              foregroundColor: Color(0xFFF8FAFC),
              elevation: 0,
              scrolledUnderElevation: 0,
              iconTheme: IconThemeData(color: Color(0xFFF8FAFC)),
              titleTextStyle: TextStyle(
                fontFamily: 'Inter',
                color: Color(0xFFF8FAFC),
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            listTileTheme: const ListTileThemeData(
              iconColor: Color(0xFFCBD5E1),
              textColor: Color(0xFFF8FAFC),
            ),
            switchTheme: SwitchThemeData(
              thumbColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return Colors.white;
                }
                return const Color(0xFF94A3B8);
              }),
              trackColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return AppTheme.brandBlue;
                }
                return const Color(0xFF3A3A3A);
              }),
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: const Color(0xFF1E2430),
              hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
              labelStyle: const TextStyle(color: Color(0xFFB6C2D2)),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
            snackBarTheme: const SnackBarThemeData(
              backgroundColor: Color(0xFF1E2430),
              contentTextStyle: TextStyle(color: Color(0xFFF8FAFC)),
            ),
            textTheme: ThemeData.dark(useMaterial3: true).textTheme.apply(
              fontFamily: 'Inter',
              bodyColor: const Color(0xFFF8FAFC),
              displayColor: const Color(0xFFF8FAFC),
            ),
            iconTheme: const IconThemeData(color: Color(0xFFE2E8F0)),
            primaryIconTheme: const IconThemeData(color: Color(0xFFF8FAFC)),
          ),
          themeMode: themeProvider.isDarkMode
              ? ThemeMode.dark
              : ThemeMode.light,
          initialRoute: '/',
          routes: {
            '/': (context) => const AuthGate(),
            '/onboarding': (context) => const OnboardingScreen(),
            '/home': (context) {
              final tab = NotificationNavigation.tabFromArgs(
                    ModalRoute.of(context)?.settings.arguments,
                  ) ??
                  0;
              return DashboardScreen(initialIndex: tab);
            },
            '/dashboard': (context) {
              final tab = NotificationNavigation.tabFromArgs(
                    ModalRoute.of(context)?.settings.arguments,
                  ) ??
                  0;
              return DashboardScreen(initialIndex: tab);
            },
            '/prep': (context) => const PrepScreen(),
            // Named tab shortcuts used by notification / deep-link navigation
            '/mocks': (context) => const DashboardScreen(initialIndex: 1),
            '/community': (context) => const DashboardScreen(initialIndex: 3),
            '/prep-tab': (context) => const DashboardScreen(initialIndex: 2),
            '/profile': (context) => const ProfileScreen(),
            '/all-tests': (context) {
              final attemptId =
                  ModalRoute.of(context)?.settings.arguments as String?;
              return AllTestsScreen(initialAttemptId: attemptId);
            },
            '/settings': (context) => const ProfileScreen(),
            '/feedback': (context) => const FeedbackScreen(),
            '/notifications': (context) => const NotificationsScreen(),
            '/email-verified': (context) {
              final userName =
                  ModalRoute.of(context)!.settings.arguments as String? ??
                  'User';
              return EmailVerifiedScreen(userName: userName);
            },
            '/select-preference': (context) {
              final userName =
                  ModalRoute.of(context)!.settings.arguments as String? ??
                  'User';
              return PreferenceSelectionScreen(userName: userName);
            },
          },
        );
      },
    );
  }
}
