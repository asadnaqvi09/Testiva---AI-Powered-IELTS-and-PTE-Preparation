import 'package:flutter/material.dart';
import 'package:frontend/core/utils/responsive.dart';
import 'package:frontend/widgets/app_theme.dart';
import 'widgets/header_section.dart';
import 'widgets/progress_card.dart';
import 'widgets/stats_row.dart';
import 'widgets/quick_actions_grid.dart';
import 'widgets/ai_recommendation_card.dart';
import 'widgets/daily_tips_list.dart';

class HomePage extends StatelessWidget {
  final GlobalKey<ScaffoldState> scaffoldKey;
  final Function(int) onActionTap;
  final VoidCallback onNavigateToPrep;

  const HomePage({
    super.key,
    required this.scaffoldKey,
    required this.onActionTap,
    required this.onNavigateToPrep,
  });

  @override
  Widget build(BuildContext context) {
    final hPad = Responsive.horizontalPadding(context);
    final maxW = Responsive.isWide(context)
        ? Responsive.contentMaxWide
        : Responsive.isTablet(context)
            ? Responsive.contentMaxTablet
            : double.infinity;

    return ColoredBox(
      color: AppTheme.scaffoldBg(context),
      // bottom: false — parent Scaffold owns bottom nav; avoids OEM inset bugs.
      child: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxW),
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 10),
                  HeaderSection(scaffoldKey: scaffoldKey),
                  const SizedBox(height: 20),
                  const ProgressCard(),
                  const SizedBox(height: 25),
                  const StatsRow(),
                  const SizedBox(height: 20),
                  QuickActionsGrid(onActionTap: onActionTap),
                  const SizedBox(height: 25),
                  AIRecommendationCard(onStartTap: onNavigateToPrep),
                  const SizedBox(height: 25),
                  const DailyTipsList(),
                  const SizedBox(height: 30),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
