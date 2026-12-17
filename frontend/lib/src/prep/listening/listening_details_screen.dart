import 'package:flutter/material.dart';
import '../reading/widgets/collapsible_lesson_tile.dart';
import '../widgets/prep_segmented_control.dart';
import '../widgets/media_tab_content.dart';
import '../widgets/prep_content_service.dart';
import '../widgets/prep_progress_store.dart';
import '../widgets/prep_lessons_view.dart';
import '../../../../widgets/app_theme.dart';
import '../../../../widgets/app_header.dart';

class ListeningDetailsScreen extends StatefulWidget {
  /// 'IELTS' or 'PTE' (the tab the student opened). Null falls back to the saved preference.
  final String? examType;
  const ListeningDetailsScreen({super.key, this.examType});

  @override
  State<ListeningDetailsScreen> createState() => _ListeningDetailsScreenState();
}

class _ListeningDetailsScreenState extends State<ListeningDetailsScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _isLoading = true;
  Map<String, List<LessonItem>> _liveSections = {};
  List<dynamic> _mediaItems = [];
  bool _fromCache = false;
  int _selectedTabIndex = 0;

  @override
  void initState() {
    super.initState();
    _fetchListeningLessons();
  }

  Future<void> _fetchListeningLessons() async {
    final content = await PrepContentService.load(section: 'Listening', exam: widget.examType);
    PrepProgressStore.instance.open(PrepContentService.resolveExam(widget.examType), 'Listening');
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
                  const Icon(Icons.headphones, color: Color(0xFFFFC107), size: 24),
                  const SizedBox(width: 8),
                  Text(
                    'Listening Prep',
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
                  ? const Center(child: CircularProgressIndicator(color: Color(0xFFFFC107)))
                  : RefreshIndicator(
                      onRefresh: _fetchListeningLessons,
                      color: const Color(0xFFFFC107),
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Column(
                          children: [
                            const SizedBox(height: 15),
                            Container(
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [Color(0xFFFFD54F), Color(0xFFFFC107)],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: const Row(
                                children: [
                                  Icon(Icons.headphones_outlined, size: 48, color: Colors.white),
                                  SizedBox(width: 20),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Listening Section',
                                          style: TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                        SizedBox(height: 4),
                                        Text(
                                          'Master auditory comprehension and details prediction.',
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: Color(0xE6FFFFFF),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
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
                              PrepLessonsView(
  sections: _liveSections,
  exam: PrepContentService.resolveExam(widget.examType),
  section: 'Listening',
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
