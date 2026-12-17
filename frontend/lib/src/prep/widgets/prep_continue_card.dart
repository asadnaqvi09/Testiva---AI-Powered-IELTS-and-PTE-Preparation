import 'package:flutter/material.dart';
import 'package:frontend/widgets/app_theme.dart';
import '../listening/listening_details_screen.dart';
import '../reading/reading_details_screen.dart';
import '../speaking/speaking_details_screen.dart';
import '../writing/writing_details_screen.dart';
import 'prep_progress_store.dart';

/// "Continue where you left off" shortcut to the section the student used last.
class PrepContinueCard extends StatelessWidget {
  final String exam;
  const PrepContinueCard({super.key, required this.exam});

  static IconData _icon(String section) {
    switch (section) {
      case 'Reading':
        return Icons.book;
      case 'Writing':
        return Icons.edit_note;
      case 'Listening':
        return Icons.headphones;
      default:
        return Icons.mic;
    }
  }

  void _open(BuildContext context, String section) {
    final Widget screen;
    switch (section) {
      case 'Reading':
        screen = ReadingDetailsScreen(examType: exam);
        break;
      case 'Writing':
        screen = WritingDetailsScreen(examType: exam);
        break;
      case 'Listening':
        screen = ListeningDetailsScreen(examType: exam);
        break;
      default:
        screen = SpeakingDetailsScreen(examType: exam);
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PrepProgressStore.instance,
      builder: (context, _) {
        final section = PrepProgressStore.instance.lastSection(exam);
        if (section == null) return const SizedBox.shrink();
        final done = PrepProgressStore.instance.doneCount(exam, section);
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _open(context, section),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.borderColor(context)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF007BFF).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(_icon(section), color: const Color(0xFF007BFF), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Continue where you left off',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.secondaryText(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$exam $section' + (done > 0 ? ' · $done done' : ''),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primaryText(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.arrow_forward_ios, size: 16, color: Color(0xFF007BFF)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
