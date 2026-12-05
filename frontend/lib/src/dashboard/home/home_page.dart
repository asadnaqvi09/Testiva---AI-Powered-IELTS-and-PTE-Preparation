import 'package:flutter/material.dart';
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
    return ColoredBox(
      color: AppTheme.scaffoldBg(context),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20),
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
    );
  }
}
