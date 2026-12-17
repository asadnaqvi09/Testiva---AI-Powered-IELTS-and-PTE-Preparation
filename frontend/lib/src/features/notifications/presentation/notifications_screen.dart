import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:frontend/core/services/notification_navigation.dart';
import 'package:frontend/providers/notification_provider.dart';
import 'package:frontend/data/models/notification_model.dart';
import 'package:frontend/widgets/app_theme.dart';
import 'package:frontend/src/features/notifications/presentation/widgets/notification_tile.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<NotificationProvider>().refresh();
    });
  }

  // Groups the (newest first) list into Today / Yesterday / Earlier sections.
  // Each entry is either a String (section title) or a NotificationModel.
  List<Object> _buildGroupedItems(List<NotificationModel> items) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final result = <Object>[];
    String? current;
    for (final n in items) {
      final local = n.createdAt.toLocal();
      final day = DateTime(local.year, local.month, local.day);
      final label = day == today
          ? 'Today'
          : day == yesterday
              ? 'Yesterday'
              : 'Earlier';
      if (label != current) {
        result.add(label);
        current = label;
      }
      result.add(n);
    }
    return result;
  }

  Future<void> _handleTap(NotificationModel notification) async {
    final provider = context.read<NotificationProvider>();
    await provider.markAsRead(notification.id);
    if (!mounted) return;
    await NotificationNavigation.openFromNotification(context, notification);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<NotificationProvider>();

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        backgroundColor: AppTheme.appBarBg(context),
        elevation: 0,
        title: Text(
          'Notifications',
          style: TextStyle(
            color: AppTheme.primaryText(context),
            fontWeight: FontWeight.bold,
          ),
        ),
        iconTheme: IconThemeData(color: AppTheme.iconColor(context)),
        actions: [
          if (provider.unreadCount > 0)
            TextButton(
              onPressed: provider.loading ? null : () => provider.markAllAsRead(),
              child: const Text(
                'Mark all read',
                style: TextStyle(
                  color: Color(0xFF007BFF),
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        color: const Color(0xFF007BFF),
        onRefresh: provider.refresh,
        child: provider.loading && provider.notifications.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 200),
                  Center(child: CircularProgressIndicator(color: Color(0xFF007BFF))),
                ],
              )
            : provider.notifications.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      SizedBox(height: MediaQuery.of(context).size.height * 0.25),
                      Icon(Icons.notifications_none,
                          size: 64, color: Colors.grey.shade400),
                      const SizedBox(height: 16),
                      Center(
                        child: Text(
                          'No notifications yet',
                          style: TextStyle(
                            color: AppTheme.secondaryText(context),
                            fontSize: 16,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: Text(
                          'Likes, comments, test results, and community updates will appear here',
                          style: TextStyle(
                            color: AppTheme.secondaryText(context),
                            fontSize: 13,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  )
                : Builder(
                    builder: (context) {
                      final items = _buildGroupedItems(provider.notifications);
                      return ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final item = items[index];
                          if (item is String) {
                            return Padding(
                              padding: EdgeInsets.only(top: index == 0 ? 0 : 14, bottom: 8),
                              child: Text(
                                item,
                                style: TextStyle(
                                  color: AppTheme.secondaryText(context),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            );
                          }
                          final notification = item as NotificationModel;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: NotificationTile(
                              key: ValueKey(notification.id),
                              notification: notification,
                              onTap: () => _handleTap(notification),
                              onDismiss: () =>
                                  provider.deleteNotification(notification.id),
                            ),
                          );
                        },
                      );
                    },
                  ),
      ),
    );
  }
}
