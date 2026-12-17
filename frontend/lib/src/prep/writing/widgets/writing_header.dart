import 'package:flutter/material.dart';
import '../../widgets/prep_section_header.dart';

class WritingHeader extends StatelessWidget {
  final String exam;
  final int lessonCount;

  const WritingHeader({super.key, this.exam = 'IELTS', this.lessonCount = 0});

  @override
  Widget build(BuildContext context) {
    return PrepSectionHeader(
      exam: exam,
      section: 'Writing',
      lessonCount: lessonCount,
      icon: Icons.edit_note,
      color: Colors.orange,
    );
  }
}
