import 'package:flutter/material.dart';
import '../../../../widgets/app_theme.dart';
import '../../widgets/prep_progress_store.dart';

class CollapsibleLessonTile extends StatefulWidget {
  final String title;
  final List<LessonItem> items;

  /// With [exam] and [section] the tile shows "Mark as done" checks and a done counter.
  final String? exam;
  final String? section;

  /// All lessons of the section (for the done counter when [items] is filtered).
  final List<LessonItem>? allItems;

  /// Open the tile at first build (used while searching).
  final bool startExpanded;

  const CollapsibleLessonTile({
    super.key,
    required this.title,
    required this.items,
    this.exam,
    this.section,
    this.allItems,
    this.startExpanded = false,
  });

  @override
  State<CollapsibleLessonTile> createState() => _CollapsibleLessonTileState();
}

class _CollapsibleLessonTileState extends State<CollapsibleLessonTile> {
  late bool _isExpanded = widget.startExpanded;

  bool get _tracked => widget.exam != null && widget.section != null;

  int _doneCount() {
    if (!_tracked) return 0;
    final store = PrepProgressStore.instance;
    return (widget.allItems ?? widget.items)
        .where((i) => i.lessonKey != null && store.isDone(widget.exam!, widget.section!, i.lessonKey!))
        .length;
  }

  Future<void> _toggle(LessonItem item) async {
    final ok = await PrepProgressStore.instance.toggle(widget.exam!, widget.section!, item.lessonKey!);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save progress. Check your connection.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PrepProgressStore.instance,
      builder: (context, _) => _buildTile(context),
    );
  }

  Widget _buildTile(BuildContext context) {
    final done = _doneCount();
    final total = (widget.allItems ?? widget.items).length;
    return Container(
      margin: const EdgeInsets.only(bottom: 15),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderColor(context)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: widget.startExpanded,
          // Yeh default arrow ko hata kar hamara custom button dikhaye ga
          trailing: _buildMediaButton(),
          onExpansionChanged: (expanded) => setState(() => _isExpanded = expanded),
          title: Text(
            widget.title,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: AppTheme.primaryText(context),
            ),
          ),
          subtitle: _tracked && total > 0
              ? Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    done == total ? 'All $total done' : '$done of $total done',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: done == total ? Colors.green : AppTheme.secondaryText(context),
                    ),
                  ),
                )
              : null,
          children: widget.items.map((item) => _buildItem(context, item)).toList(),
        ),
      ),
    );
  }

  Widget _buildMediaButton() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.blue.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        _isExpanded ? 'Collapse' : 'Media',
        style: const TextStyle(
          color: Colors.blue,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Future<void> _toggleSave(LessonItem item) async {
    final ok = await PrepProgressStore.instance
        .toggleBookmark(widget.exam!, widget.section!, item.lessonKey!);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the bookmark. Check your connection.')),
      );
    }
  }

  Widget _buildSaveButton(LessonItem item) {
    final saved = PrepProgressStore.instance.isSaved(widget.exam!, widget.section!, item.lessonKey!);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _toggleSave(item),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(
          saved ? Icons.bookmark : Icons.bookmark_border,
          size: 22,
          color: saved ? const Color(0xFFF59E0B) : AppTheme.secondaryText(context),
        ),
      ),
    );
  }

  Widget _buildDoneButton(LessonItem item) {
    final isDone = PrepProgressStore.instance.isDone(widget.exam!, widget.section!, item.lessonKey!);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _toggle(item),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isDone ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 20,
              color: isDone ? Colors.green : AppTheme.secondaryText(context),
            ),
            const SizedBox(width: 6),
            Text(
              isDone ? 'Done' : 'Mark as done',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDone ? Colors.green : AppTheme.secondaryText(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItem(BuildContext context, LessonItem item) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppTheme.dividerColor(context))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: item.bgColor,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(item.icon, size: 20, color: item.iconColor),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        item.title,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppTheme.primaryText(context),
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: item.tagColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        item.tag,
                        style: TextStyle(
                          color: item.tagColor,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  item.subtitle,
                  style: TextStyle(
                    color: AppTheme.secondaryText(context),
                    fontSize: 13,
                  ),
                ),
                if (_tracked && item.lessonKey != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _buildDoneButton(item),
                      const Spacer(),
                      _buildSaveButton(item),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class LessonItem {
  /// Stable id for saving progress (null when unknown).
  final String? lessonKey;
  final String title;
  final String subtitle;
  final String tag;
  final IconData icon;
  final Color bgColor;
  final Color iconColor;
  final Color tagColor;

  LessonItem({
    this.lessonKey,
    required this.title,
    required this.subtitle,
    required this.tag,
    required this.icon,
    required this.bgColor,
    required this.iconColor,
    required this.tagColor,
  });
}