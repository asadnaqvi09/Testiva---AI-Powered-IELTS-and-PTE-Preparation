import 'package:flutter/material.dart';
import 'package:frontend/core/services/user_notifier.dart';
import 'package:frontend/widgets/app_theme.dart';

/// Profile photo from [UserNotifier] — falls back to initials instantly.
class UserAvatar extends StatelessWidget {
  final double radius;
  final VoidCallback? onTap;
  final Color? backgroundColor;

  const UserAvatar({
    super.key,
    this.radius = 18,
    this.onTap,
    this.backgroundColor,
  });

  static String initialsFrom(String? name) {
    try {
      final parts = (name ?? 'User').trim().split(RegExp(r'\s+'));
      if (parts.length > 1 &&
          parts[0].isNotEmpty &&
          parts[1].isNotEmpty) {
        return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
      }
      if (parts.isNotEmpty && parts[0].isNotEmpty) {
        return parts[0][0].toUpperCase();
      }
    } catch (_) {}
    return 'U';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, dynamic>>(
      valueListenable: UserNotifier.notifier,
      builder: (context, user, _) {
        final name = (user['name'] ?? 'User').toString();
        final avatarUrl = user['avatar_url']?.toString();
        final initials = initialsFrom(name);
        final bg = backgroundColor ?? AppTheme.brandBlue;
        final hasPhoto = avatarUrl != null && avatarUrl.trim().isNotEmpty;

        final avatar = CircleAvatar(
          radius: radius,
          backgroundColor: bg,
          backgroundImage: hasPhoto ? NetworkImage(avatarUrl) : null,
          onBackgroundImageError: hasPhoto
              ? (_, __) {}
              : null,
          child: hasPhoto
              ? null
              : Text(
                  initials,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    color: Colors.white,
                    fontSize: radius * 0.66,
                    fontWeight: FontWeight.w700,
                  ),
                ),
        );

        if (onTap == null) return avatar;
        return GestureDetector(onTap: onTap, child: avatar);
      },
    );
  }
}
