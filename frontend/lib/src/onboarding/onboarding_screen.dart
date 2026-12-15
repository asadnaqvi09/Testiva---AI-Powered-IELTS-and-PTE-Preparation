import 'dart:async';
import 'package:flutter/material.dart';
import 'package:frontend/core/constants/app_colors.dart';
import 'package:frontend/core/services/auth_gate.dart';
import 'package:frontend/core/utils/responsive.dart';
import 'package:frontend/widgets/app_theme.dart';
import '../auth/auth_screen.dart';
import './widgets/onboarding_header.dart';
import './widgets/onboarding_stats.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _currentPage = 0;
  Timer? _timer;

  final List<Map<String, dynamic>> onboardingData = [
    {
      'title': 'Personalized Learning',
      'subtitle':
          'AI-powered study plans tailored to your unique strengths and learning style.',
      'icon': Icons.psychology_outlined,
      'iconColor': const Color(0xFF007BFF),
      'boxColor': const Color(0xFFE8F2FF),
      'dotColor': const Color(0xFF007BFF),
    },
    {
      'title': 'AI-Powered Mocks',
      'subtitle':
          'Practice with realistic IELTS & PTE mock tests. Get instant AI feedback on your answers.',
      'icon': Icons.bolt_rounded,
      'iconColor': const Color(0xFFE6A022),
      'boxColor': const Color(0xFFFFF6E5),
      'dotColor': const Color(0xFFE6A022),
    },
    {
      'title': 'Start Free Today',
      'subtitle':
          'Join 50,000+ students already improving their scores with Testiva. No credit card needed.',
      'icon': Icons.emoji_events_outlined,
      'iconColor': const Color(0xFF2E7D32),
      'boxColor': const Color(0xFFE8F5E9),
      'dotColor': const Color(0xFF43A047),
    },
  ];

  @override
  void initState() {
    super.initState();
    _startAutoCycle();
  }

  void _startAutoCycle() {
    _timer = Timer.periodic(const Duration(seconds: 3), (Timer timer) {
      if (mounted) {
        setState(() {
          _currentPage = (_currentPage + 1) % onboardingData.length;
        });
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _finishOnboarding({required bool startOnLogin}) async {
    await AuthGate.markOnboardingSeen();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => AuthScreen(
          startOnLogin: startOnLogin,
          allowBack: false,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = Responsive.isCompactHeight(context);
    final iconBox = Responsive.scale(context, compact ? 132 : 168, max: 1.15);
    final titleSize = Responsive.scale(context, compact ? 22 : 26);
    final hPad = Responsive.horizontalPadding(context);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      body: SafeArea(
        child: Responsive.constrain(
          context: context,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            child: Column(
              children: [
                SizedBox(height: compact ? 4 : 8),
                const OnboardingHeader(),
                SizedBox(height: compact ? 16 : 28),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 500),
                    child: _buildPageContent(
                      _currentPage,
                      iconBox: iconBox,
                      titleSize: titleSize,
                      compact: compact,
                    ),
                  ),
                ),
                _buildBottomSection(compact: compact),
                SizedBox(height: compact ? 8 : 12),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPageContent(
    int index, {
    required double iconBox,
    required double titleSize,
    required bool compact,
  }) {
    final page = onboardingData[index];
    return Column(
      key: ValueKey<int>(index),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          height: iconBox,
          width: iconBox,
          decoration: BoxDecoration(
            color: page['boxColor'] as Color,
            borderRadius: BorderRadius.circular(iconBox * 0.17),
          ),
          child: Icon(
            page['icon'] as IconData,
            size: iconBox * 0.46,
            color: page['iconColor'] as Color,
          ),
        ),
        SizedBox(height: compact ? 18 : 28),
        Text(
          page['title'] as String,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: titleSize,
            fontWeight: FontWeight.w700,
            color: AppTheme.primaryText(context),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          page['subtitle'] as String,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: Responsive.scale(context, 15),
            color: AppTheme.secondaryText(context),
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildBottomSection({required bool compact}) {
    final activeColor = onboardingData[_currentPage]['dotColor'] as Color;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(3, (index) => _buildDot(index, activeColor)),
        ),
        SizedBox(height: compact ? 14 : 22),
        if (!compact) ...[
          const OnboardingStats(),
          const SizedBox(height: 22),
        ],
        SizedBox(
          width: double.infinity,
          height: 54,
          child: ElevatedButton(
            onPressed: () => _finishOnboarding(startOnLogin: false),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Get Started',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 16,
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(width: 8),
                Icon(Icons.arrow_forward, color: Colors.white, size: 18),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => _finishOnboarding(startOnLogin: true),
          child: Text(
            'Already have an account? Log in',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppTheme.secondaryText(context),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDot(int index, Color activeColor) {
    final active = _currentPage == index;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      height: 8,
      width: active ? 24 : 8,
      margin: const EdgeInsets.only(right: 6),
      decoration: BoxDecoration(
        color: active ? activeColor : const Color(0xFFCBD5E1),
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}
