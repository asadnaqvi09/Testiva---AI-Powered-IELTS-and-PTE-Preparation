import 'package:flutter/material.dart';
import 'package:frontend/core/utils/responsive.dart';
import 'package:frontend/widgets/app_theme.dart';
import 'package:frontend/widgets/brand_mark.dart';
import 'package:frontend/widgets/circle_icon_button.dart';
import 'login/widgets/login_form.dart';
import 'signup/widgets/signup_form.dart';
import 'login/widgets/login_header.dart';
import 'login/widgets/auth_toggle.dart';

class AuthScreen extends StatefulWidget {
  final bool startOnLogin;
  final bool allowBack;

  const AuthScreen({
    super.key,
    this.startOnLogin = true,
    this.allowBack = true,
  });

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  late bool isLogin;

  @override
  void initState() {
    super.initState();
    isLogin = widget.startOnLogin;
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final hPad = Responsive.horizontalPadding(context);
    final markSize = Responsive.scale(context, 32);
    final maxW = Responsive.isPhone(context)
        ? Responsive.contentMaxPhone
        : Responsive.contentMaxTablet;

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Responsive.constrain(
          context: context,
          maxWidth: maxW,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(hPad - 8, 8, hPad, 0),
                child: Row(
                  children: [
                    if (widget.allowBack) ...[
                      CircleIconButton(
                        icon: Icons.arrow_back_rounded,
                        onTap: () => Navigator.pop(context),
                      ),
                      const SizedBox(width: 12),
                    ],
                    BrandMark(markSize: markSize, fontSize: markSize * 0.5),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    Responsive.isCompactHeight(context) ? 12 : 20,
                    hPad,
                    32 + keyboardInset,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LoginHeader(isLogin: isLogin),
                      const SizedBox(height: 22),
                      AuthToggle(
                        isLogin: isLogin,
                        onChanged: (value) {
                          setState(() {
                            isLogin = value;
                          });
                        },
                      ),
                      const SizedBox(height: 24),
                      isLogin ? const LoginForm() : const SignupForm(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
