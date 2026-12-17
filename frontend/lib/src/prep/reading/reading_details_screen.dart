import 'package:flutter/material.dart';
import 'widgets/reading_header.dart';
import 'widgets/reading_ai_card.dart';
import 'widgets/collapsible_lesson_tile.dart';
import '../widgets/prep_segmented_control.dart';
import '../widgets/media_tab_content.dart';
import '../widgets/prep_content_service.dart';
import '../widgets/prep_progress_store.dart';
import '../widgets/prep_lessons_view.dart';
import '../../../../widgets/app_theme.dart';
import '../../../../widgets/app_header.dart';

class ReadingDetailsScreen extends StatefulWidget {
  /// 'IELTS' or 'PTE' (the tab the student opened). Null falls back to the saved preference.
  final String? examType;
  const ReadingDetailsScreen({super.key, this.examType});

  @override
  State<ReadingDetailsScreen> createState() => _ReadingDetailsScreenState();
}

class _ReadingDetailsScreenState extends State<ReadingDetailsScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _isLoading = true;
  Map<String, List<LessonItem>> _liveSections = {};
  List<dynamic> _mediaItems = [];
  bool _fromCache = false;
  int _selectedTabIndex = 0;

  @override
  void initState() {
    super.initState();
    _fetchReadingLessons();
  }

  int get _lessonCount =>
      _liveSections.values.fold<int>(0, (sum, items) => sum + items.length);

  String get _exam => PrepContentService.resolveExam(widget.examType);

  Future<void> _fetchReadingLessons() async {
    final content = await PrepContentService.load(section: 'Reading', exam: widget.examType);
    PrepProgressStore.instance.open(PrepContentService.resolveExam(widget.examType), 'Reading');
    if (!mounted) return;
    setState(() {
      _liveSections = content.sections;
      _mediaItems = content.media;
      _fromCache = content.fromCache;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: AppTheme.scaffoldBg(context),
      body: SafeArea(
        child: Column(
          children: [
            AppHeader(
              showBackButton: true,
              titleWidget: Row(
                children: [
                  const Icon(Icons.book, color: Color(0xFF007BFF), size: 24),
                  const SizedBox(width: 8),
                  Text(
                    'Reading Prep',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primaryText(context),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator(color: Color(0xFF007BFF)))
                  : RefreshIndicator(
                onRefresh: _fetchReadingLessons,
                color: const Color(0xFF007BFF),
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    children: [
                      const SizedBox(height: 15),
                      ReadingHeader(exam: _exam, lessonCount: _lessonCount),
                      PrepSegmentedControl(
                        selectedIndex: _selectedTabIndex,
                        onChanged: (index) {
                          setState(() {
                            _selectedTabIndex = index;
                          });
                        },
                        mediaCount: _mediaItems.length,
                      ),
                      const SizedBox(height: 10),
                      if (_selectedTabIndex == 0) ...[
                        ReadingAICard(exam: _exam),
                        const SizedBox(height: 25),
                        if (_liveSections.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 40),
                            child: Text(
                              'No lessons yet — add content in Admin Preparation.',
                              textAlign: TextAlign.center,
                            ),
                          )
                        else
                          PrepLessonsView(
  sections: _liveSections,
  exam: PrepContentService.resolveExam(widget.examType),
  section: 'Reading',
  fromCache: _fromCache,
),
                      ] else ...[
                        MediaTabContent(mediaItems: _mediaItems),
                      ],
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}