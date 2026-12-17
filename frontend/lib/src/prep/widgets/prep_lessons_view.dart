import 'package:flutter/material.dart';
import 'package:frontend/widgets/app_theme.dart';
import '../reading/widgets/collapsible_lesson_tile.dart';
import 'prep_progress_store.dart';

/// Search box, "Saved" filter and the lesson tiles of one section.
class PrepLessonsView extends StatefulWidget {
  final Map<String, List<LessonItem>> sections;
  final String exam;
  final String section;
  final bool fromCache;

  const PrepLessonsView({
    super.key,
    required this.sections,
    required this.exam,
    required this.section,
    this.fromCache = false,
  });

  @override
  State<PrepLessonsView> createState() => _PrepLessonsViewState();
}

class _PrepLessonsViewState extends State<PrepLessonsView> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  bool _onlySaved = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(LessonItem item) {
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty &&
        !item.title.toLowerCase().contains(q) &&
        !item.subtitle.toLowerCase().contains(q)) {
      return false;
    }
    if (_onlySaved) {
      final key = item.lessonKey;
      if (key == null || !PrepProgressStore.instance.isSaved(widget.exam, widget.section, key)) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PrepProgressStore.instance,
      builder: (context, _) {
        final filtering = _query.trim().isNotEmpty || _onlySaved;
        final tiles = <Widget>[];
        var shown = 0;
        widget.sections.forEach((name, items) {
          final visible = items.where(_matches).toList();
          if (visible.isEmpty) return;
          shown += visible.length;
          tiles.add(CollapsibleLessonTile(
            key: ValueKey('$name|${_query.trim()}|$_onlySaved'),
            title: name,
            items: visible,
            allItems: items,
            exam: widget.exam,
            section: widget.section,
            startExpanded: filtering,
          ));
        });
        final savedTotal = PrepProgressStore.instance.savedCount(widget.exam, widget.section);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.fromCache)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.cloud_off, size: 16, color: Colors.orange),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Offline copy. Connect to the internet to refresh.',
                        style: TextStyle(fontSize: 12, color: Colors.orange),
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(color: AppTheme.primaryText(context)),
                    decoration: InputDecoration(
                      hintText: 'Search lessons',
                      hintStyle: TextStyle(color: AppTheme.secondaryText(context)),
                      prefixIcon: Icon(Icons.search, color: AppTheme.secondaryText(context)),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              icon: Icon(Icons.close, color: AppTheme.secondaryText(context)),
                              onPressed: () {
                                _search.clear();
                                setState(() => _query = '');
                              },
                            ),
                      filled: true,
                      fillColor: AppTheme.inputFill(context),
                      contentPadding: const EdgeInsets.symmetric(vertical: 0),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  avatar: Icon(
                    _onlySaved ? Icons.bookmark : Icons.bookmark_border,
                    size: 18,
                    color: const Color(0xFFF59E0B),
                  ),
                  label: Text('Saved ($savedTotal)'),
                  selected: _onlySaved,
                  onSelected: (v) => setState(() => _onlySaved = v),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (tiles.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 30),
                child: Center(
                  child: Text(
                    _onlySaved && _query.trim().isEmpty
                        ? 'No saved lessons yet. Tap the bookmark on a lesson to save it.'
                        : 'No lessons match your search.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppTheme.secondaryText(context)),
                  ),
                ),
              )
            else ...[
              if (filtering)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    '$shown lesson${shown == 1 ? '' : 's'} found',
                    style: TextStyle(fontSize: 12, color: AppTheme.secondaryText(context)),
                  ),
                ),
              ...tiles,
            ],
          ],
        );
      },
    );
  }
}
