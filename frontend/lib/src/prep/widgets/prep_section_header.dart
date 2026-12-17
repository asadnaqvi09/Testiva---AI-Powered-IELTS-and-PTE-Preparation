import 'package:flutter/material.dart';
import '../../../../widgets/app_theme.dart';

/// Title block shown at the top of every preparation section screen.
/// Title and lesson count come from the selected exam and the loaded content.
class PrepSectionHeader extends StatelessWidget {
  final String exam;
  final String section;
  final int lessonCount;
  final IconData icon;
  final Color color;

  const PrepSectionHeader({
    super.key,
    required this.exam,
    required this.section,
    required this.lessonCount,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: isDark ? 0.15 : 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: color),
        ),
        const SizedBox(width: 15),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$exam $section',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryText(context),
                ),
              ),
              Text(
                lessonCount > 0 ? '$lessonCount lessons & tips' : 'No lessons yet',
                style: TextStyle(color: AppTheme.secondaryText(context), fontSize: 14),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
