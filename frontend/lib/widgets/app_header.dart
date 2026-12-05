import 'package:flutter/material.dart';
import 'brand_mark.dart';
import 'circle_icon_button.dart';
import 'user_avatar.dart';
import '../src/profile/profile_screen.dart';
import '../core/services/user_notifier.dart';

class AppHeader extends StatefulWidget implements PreferredSizeWidget {
  final GlobalKey<ScaffoldState>? scaffoldKey;
  final bool? showBackButton;
  final Widget? titleWidget;
  final bool showProfileAvatar;

  const AppHeader({
    super.key,
    this.scaffoldKey,
    this.showBackButton,
    this.titleWidget,
    this.showProfileAvatar = true,
  });

  @override
  State<AppHeader> createState() => _AppHeaderState();

  @override
  Size get preferredSize => const Size.fromHeight(64);
}

class _AppHeaderState extends State<AppHeader> {
  @override
  void initState() {
    super.initState();
    UserNotifier.notifier.addListener(_onUserDataChanged);
  }

  @override
  void dispose() {
    UserNotifier.notifier.removeListener(_onUserDataChanged);
    super.dispose();
  }

  void _onUserDataChanged() {
    if (mounted) setState(() {});
  }

  void _openMenu() {
    final state = widget.scaffoldKey?.currentState;
    if (state == null) return;
    if (state.hasDrawer) {
      state.openDrawer();
    } else if (state.hasEndDrawer) {
      state.openEndDrawer();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool canPop = Navigator.canPop(context);
    final bool displayBackButton = widget.showBackButton ?? canPop;

    // Menu on the LEFT (same side as drawer). Back replaces menu on push routes.
    final Widget left = displayBackButton
        ? CircleIconButton(
            icon: Icons.arrow_back_rounded,
            onTap: () => Navigator.pop(context),
          )
        : CircleIconButton(
            icon: Icons.menu_rounded,
            onTap: _openMenu,
          );

    final Widget right = widget.showProfileAvatar
        ? UserAvatar(
            radius: 18,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const ProfileScreen()),
              );
            },
          )
        : const SizedBox(width: 36);

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Row(
          children: [
            left,
            Expanded(
              child: Center(
                child: widget.titleWidget ??
                    const BrandMark(markSize: 32, fontSize: 17),
              ),
            ),
            right,
          ],
        ),
      ),
    );
  }
}
