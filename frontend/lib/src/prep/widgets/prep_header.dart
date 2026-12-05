import 'package:flutter/material.dart';
import 'package:frontend/core/constants/app_colors.dart';
import 'package:frontend/widgets/app_theme.dart';
import 'package:frontend/widgets/circle_icon_button.dart';
import 'package:frontend/widgets/user_avatar.dart';
import 'package:frontend/src/profile/profile_screen.dart';

class PrepHeader extends StatelessWidget implements PreferredSizeWidget {
  final GlobalKey<ScaffoldState> scaffoldKey;

  const PrepHeader({super.key, required this.scaffoldKey});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppTheme.appBarBg(context),
      padding: const EdgeInsets.only(top: 20, left: 20, right: 20, bottom: 10),
      child: SafeArea(
        bottom: false,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Menu on the LEFT — same side as Scaffold.drawer
            CircleIconButton(
              icon: Icons.menu_rounded,
              onTap: () => scaffoldKey.currentState?.openDrawer(),
            ),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.menu_book_rounded, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 10),
                Text(
                  'Testiva',
                  style: TextStyle(
                    color: AppTheme.primaryText(context),
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
            UserAvatar(
              radius: 18,
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const ProfileScreen()),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(90);
}
