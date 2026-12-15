import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:frontend/data/models/notification_model.dart';
import 'package:frontend/providers/notification_provider.dart';

/// Resolves inbox / push taps to the correct Dashboard tab or dedicated screen.
class NotificationNavigation {
  NotificationNavigation._();

  static const int homeTab = 0;
  static const int mocksTab = 1;
  static const int prepTab = 2;
  static const int communityTab = 3;
  static const int profileTab = 4;

  /// Entry point for notification list / tile taps.
  static Future<void> openFromNotification(
    BuildContext context,
    NotificationModel notification,
  ) async {
    if (notification.isTestResultSynced) {
      await openAllTests(context, attemptId: notification.attemptId);
      return;
    }

    if (notification.isCommunityRelated ||
        notification.type == 'post_flagged' ||
        notification.type == 'post_deleted' ||
        notification.type == 'post_unflagged') {
      await openCommunity(context, postId: notification.postId);
      return;
    }
  }

  /// Community tab (+ optional scroll/highlight to [postId]).
  static Future<void> openCommunity(
    BuildContext context, {
    String? postId,
  }) async {
    final provider = context.read<NotificationProvider>();
    // Silent prepare avoids a buried Dashboard clearing the tab before we land.
    provider.prepareCommunityNavigation(postId: postId);
    await _revealDashboard(context, tab: communityTab, routeName: '/community');
    if (!context.mounted) return;
    provider.notifyListeners();
  }

  /// All Tests screen (optional attempt highlight). Uses the dedicated route
  /// so we do not rely on Dashboard pending state (avoids double-push).
  static Future<void> openAllTests(
    BuildContext context, {
    String? attemptId,
  }) async {
    final provider = context.read<NotificationProvider>();
    provider.clearPendingNavigation();

    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    if (!context.mounted) return;
    await Navigator.of(context).pushNamed(
      '/all-tests',
      arguments: attemptId,
    );
  }

  /// Mocks tab (for future mock-related notification types).
  static Future<void> openMocks(BuildContext context) async {
    final provider = context.read<NotificationProvider>();
    provider.prepareDashboardTab(mocksTab);
    await _revealDashboard(context, tab: mocksTab, routeName: '/mocks');
    if (!context.mounted) return;
    provider.notifyListeners();
  }

  /// Prep tab (for future prep-related notification types).
  static Future<void> openPrep(BuildContext context) async {
    final provider = context.read<NotificationProvider>();
    provider.prepareDashboardTab(prepTab);
    await _revealDashboard(context, tab: prepTab, routeName: '/prep-tab');
    if (!context.mounted) return;
    provider.notifyListeners();
  }

  /// Pop back to the live Dashboard when possible; otherwise open a fresh one
  /// already focused on [tab].
  static Future<void> _revealDashboard(
    BuildContext context, {
    required int tab,
    required String routeName,
  }) async {
    final navigator = Navigator.of(context);

    // Typical stack: `/` (Dashboard) → `/notifications`
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }

    await navigator.pushNamedAndRemoveUntil(
      routeName,
      (route) => false,
      arguments: tab,
    );
  }

  /// Parse tab index from route arguments (`int` or `{tab: int}`).
  static int? tabFromArgs(Object? args) {
    if (args is int) return args;
    if (args is Map) {
      final tab = args['tab'];
      if (tab is int) return tab;
      if (tab is String) return int.tryParse(tab);
    }
    return null;
  }
}
