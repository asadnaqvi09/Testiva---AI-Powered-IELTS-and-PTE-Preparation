import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'home/home_page.dart';
import '../../widgets/custom_drawer.dart';
import '../profile/all_tests_screen.dart';
import '../profile/profile_screen.dart';
import '../mocks/mocks_screen.dart';
import '../prep/prep_screen.dart';
import '../features/community/presentation/community_screen.dart';
import 'package:frontend/core/services/api_service.dart';
import 'package:frontend/core/services/auth_navigation_helper.dart';
import 'package:frontend/core/database/local_db.dart';
import 'package:frontend/core/services/offline_sync_service.dart';
import 'package:frontend/providers/notification_provider.dart';
import 'package:frontend/providers/theme_provider.dart';
import 'package:frontend/widgets/app_theme.dart';
import 'package:frontend/core/utils/responsive.dart';

class DashboardScreen extends StatefulWidget {
  // This is a comment: optional tab index for named routes (e.g. /mocks → 1)
  final int initialIndex;

  const DashboardScreen({super.key, this.initialIndex = 0});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late int _selectedIndex;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  NotificationProvider? _notificationProvider;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex.clamp(0, 4);
    _fetchUserProfileAndCheckPreference();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _notificationProvider ??= context.read<NotificationProvider>();
      await _notificationProvider!.initialize();
      // Apply any deep-link that was prepared before this Dashboard mounted.
      _handlePendingNavigation();
      OfflineSyncService.instance.onSyncComplete = () {
        if (mounted) {
          context.read<NotificationProvider>().refresh();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Offline test uploaded. You will be notified when evaluation completes.',
              ),
              backgroundColor: Colors.green,
            ),
          );
        }
      };
      // This is a comment: pending offline sync count indicator
      try {
        final counts = await LocalDb.instance.getSyncStatusCounts();
        final pending = (counts['pending'] ?? 0) + (counts['failed'] ?? 0);
        if (pending > 0 && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '$pending offline attempt(s) waiting to sync. Will retry when online.',
              ),
              action: SnackBarAction(
                label: 'Retry',
                onPressed: () {
                  OfflineSyncService.instance.syncPendingAttempts();
                },
              ),
            ),
          );
        }
      } catch (_) {}
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _notificationProvider?.removeListener(_handlePendingNavigation);
    _notificationProvider = context.read<NotificationProvider>();
    _notificationProvider!.addListener(_handlePendingNavigation);
  }

  @override
  void dispose() {
    _notificationProvider?.removeListener(_handlePendingNavigation);
    super.dispose();
  }

  void _handlePendingNavigation() {
    final provider = _notificationProvider;
    if (provider == null || !mounted) return;

    final tab = provider.pendingDashboardTab;
    final openAllTests = provider.pendingOpenAllTests;
    final attemptId = provider.pendingAttemptId;
    final postId = provider.pendingPostId;

    // Nothing actionable (postId alone is consumed by CommunityScreen).
    if (tab == null && !openAllTests) return;

    final keepPost = (tab == 3 || _selectedIndex == 3) &&
        postId != null &&
        postId.trim().isNotEmpty;

    if (tab != null && tab != _selectedIndex) {
      setState(() => _selectedIndex = tab);
    }

    if (openAllTests) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => AllTestsScreen(initialAttemptId: attemptId),
          ),
        );
      });
    }

    // Keep community deep-link id until CommunityScreen consumes it.
    provider.clearPendingNavigation(keepPostId: keepPost);
  }

  Future<void> _fetchUserProfileAndCheckPreference() async {
    try {
      final response = await ApiService.get('/user/profile');
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true && data['user'] != null) {
          final user = data['user'];
          AuthNavigationHelper.syncUserNotifier(
            Map<String, dynamic>.from(user as Map),
          );
          unawaited(AuthNavigationHelper.refreshEntitlements());
          if (mounted) {
            final settings = ThemeProvider.parseSettings(
              user['settings'] ?? user['ui_settings'] ?? user['notif_prefs'],
            );
            unawaited(context.read<ThemeProvider>().hydrateFromServer(settings));
          }

          if (user['preference'] == null && mounted) {
            final userName = user['full_name'] ?? user['name'] ?? 'User';
            Navigator.pushReplacementNamed(
              context,
              '/select-preference',
              arguments: userName,
            );
          }
        }
      }
    } catch (e) {
      debugPrint('Dashboard profile fetch error: $e');
    }
  }

  void _onTabChanged(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  void _handleStartTestFlow() {
    setState(() {
      _selectedIndex = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> screens = [
      HomePage(
        scaffoldKey: _scaffoldKey,
        onActionTap: _onTabChanged,
        onNavigateToPrep: () => _onTabChanged(2),
      ),
      MocksScreen(onStartTestRequested: _handleStartTestFlow),
      const PrepScreen(),
      const CommunityScreen(),
      const ProfileScreen(asTab: true),
    ];

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: AppTheme.scaffoldBg(context),
      drawer: const CustomDrawer(),
      body: ColoredBox(
        color: AppTheme.scaffoldBg(context),
        child: IndexedStack(
          index: _selectedIndex,
          children: screens,
        ),
      ),
      bottomNavigationBar: _TestivaBottomNav(
        currentIndex: _selectedIndex,
        onTap: _onTabChanged,
      ),
    );
  }
}

class _TestivaBottomNav extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const _TestivaBottomNav({
    required this.currentIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const items = [
      (Icons.home_outlined, Icons.home_rounded, 'Home'),
      (Icons.description_outlined, Icons.description, 'Mocks'),
      (Icons.menu_book_outlined, Icons.menu_book, 'Prep'),
      (Icons.people_outline, Icons.people, 'Community'),
      (Icons.person_outline, Icons.person, 'Profile'),
    ];

    final navBg = AppTheme.cardBg(context);
    final border = AppTheme.borderColor(context);
    final inactive = AppTheme.isDark(context)
        ? const Color(0xFF94A3B8)
        : const Color(0xFF94A3B8);

    final iconSize = Responsive.scale(context, 22, max: 1.15);
    final labelSize = Responsive.scale(context, 11, max: 1.15);
    final hPad = Responsive.isTablet(context) || Responsive.isWide(context)
        ? 24.0
        : 4.0;
    // Cap OEM-inflated insets so the bar stays docked (Itel/HiOS etc.).
    final bottomInset = Responsive.safeBottomInset(context);
    final mediaQuery = MediaQuery.of(context);

    return Container(
      decoration: BoxDecoration(
        color: navBg,
        border: Border(top: BorderSide(color: border)),
      ),
      child: MediaQuery(
        data: mediaQuery.removeViewPadding(removeBottom: true),
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Align(
            alignment: Alignment.center,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: Responsive.isWide(context)
                    ? Responsive.contentMaxWide
                    : double.infinity,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 6),
                child: Row(
                  children: List.generate(items.length, (index) {
                    final active = currentIndex == index;
                    final item = items[index];
                    final color = active ? const Color(0xFF007BFF) : inactive;
                    return Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onTap(index),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              active ? item.$2 : item.$1,
                              color: color,
                              size: iconSize,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              item.$3,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: labelSize,
                                fontWeight:
                                    active ? FontWeight.w600 : FontWeight.w500,
                                color: color,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: active
                                    ? const Color(0xFF007BFF)
                                    : Colors.transparent,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}