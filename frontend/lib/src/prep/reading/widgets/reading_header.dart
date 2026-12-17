import 'package:flutter/material.dart';
import '../../widgets/prep_section_header.dart';

class ReadingHeader extends StatelessWidget {
  final String exam;
  final int lessonCount;

  const ReadingHeader({super.key, this.exam = 'IELTS', this.lessonCount = 0});

  @override
  Widget build(BuildContext context) {
    return PrepSectionHeader(
      exam: exam,
      section: 'Reading',
      lessonCount: lessonCount,
      icon: Icons.menu_book,
      color: Colors.blue,
    );
  }
}
