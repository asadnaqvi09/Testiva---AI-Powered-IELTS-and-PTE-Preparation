import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:frontend/core/database/local_db.dart';
import 'package:frontend/core/services/api_service.dart';
import 'package:frontend/core/services/user_notifier.dart';
import '../reading/widgets/collapsible_lesson_tile.dart' show LessonItem;

/// Lessons + study materials of one preparation section (Reading, Writing...).
class PrepContent {
  final Map<String, List<LessonItem>> sections;
  final List<dynamic> media;

  /// True when the lessons come from the offline copy saved on this phone.
  final bool fromCache;

  const PrepContent({
    this.sections = const {},
    this.media = const [],
    this.fromCache = false,
  });

  int get lessonCount =>
      sections.values.fold<int>(0, (sum, items) => sum + items.length);

  bool get isEmpty => sections.isEmpty;
}

/// Shared loader for the four preparation detail screens.
/// The exam always comes from the tab the student opened (IELTS / PTE),
/// not from the saved preference, and every record of the section is merged.
class PrepContentService {
  PrepContentService._();

  static final RegExp _emojiReg = RegExp(r'([📚💡🎯🎨📜📝⏱️🔥🧠])');

  /// Selected exam if given, otherwise the user's saved preference.
  static String resolveExam(String? exam) {
    final raw = (exam ?? UserNotifier.notifier.value['preference'] ?? 'IELTS')
        .toString()
        .trim()
        .toUpperCase();
    return raw == 'PTE' ? 'PTE' : 'IELTS';
  }

  static Future<PrepContent> load({required String section, String? exam}) async {
    final testType = resolveExam(exam);
    final cacheKey = 'prepsec:$testType:$section';
    try {
      final listResponse = await ApiService.get(
        '/content/preparations?test_type=$testType&section=${Uri.encodeQueryComponent(section)}',
      );
      if (listResponse.statusCode == 200) {
        final listData = jsonDecode(listResponse.body);
        if (listData is Map && listData['success'] == true && listData['data'] is List) {
          final records = (listData['data'] as List).whereType<Map>().toList();
          if (records.isEmpty) return const PrepContent();
          final details = await Future.wait(records.map((r) => _fetchDetail(r['id'])));
          // Keep an offline copy for next time (best effort).
          try {
            await LocalDb.instance.cachePrepLessons(cacheKey: cacheKey, items: records);
          } catch (_) {}
          return _build(records, details);
        }
      }
    } catch (e) {
      debugPrint('PrepContentService.load online failed: $e');
    }
    return _loadFromCache(cacheKey);
  }

  static Future<PrepContent> _loadFromCache(String cacheKey) async {
    try {
      final cached = await LocalDb.instance.getCachedPrepLessons(cacheKey);
      if (cached == null || cached.isEmpty) return const PrepContent();
      final records = cached.whereType<Map>().toList();
      final details = <Map?>[];
      for (final r in records) {
        final id = r['id']?.toString();
        details.add(id == null ? null : await LocalDb.instance.getCachedPrepDetail(id));
      }
      final content = _build(records, details);
      return PrepContent(
        sections: content.sections,
        media: content.media,
        fromCache: content.sections.isNotEmpty,
      );
    } catch (e) {
      debugPrint('PrepContentService cache: $e');
      return const PrepContent();
    }
  }

  static PrepContent _build(List<Map> records, List<Map?> details) {
    final recordIds = records.map((r) => r['id']?.toString() ?? '').toList();
    final sections = <String, List<LessonItem>>{};
    final media = <dynamic>[];
    for (var d = 0; d < details.length; d++) {
      final detail = details[d];
      if (detail == null) continue;
      final recordTitle = (detail['title'] ?? '').toString().trim();
      final parts = detail['parts'] is List ? detail['parts'] as List : const [];
      for (var p = 0; p < parts.length; p++) {
        final part = parts[p];
        if (part is! Map) continue;
        final items = parseLessons(
          (part['part_content'] ?? '').toString(),
          keyPrefix: '${recordIds[d]}|$p',
        );
        if (items.isEmpty) continue;
        var name = (part['part_title'] ?? '').toString().trim();
        if (name.isEmpty) name = 'General Lessons';
        if (sections.containsKey(name) && recordTitle.isNotEmpty) {
          name = '$name · $recordTitle';
        }
        var unique = name;
        var n = 2;
        while (sections.containsKey(unique)) {
          unique = '$name ($n)';
          n++;
        }
        sections[unique] = items;
      }
      if (detail['media'] is List) media.addAll(detail['media'] as List);
    }
    return PrepContent(sections: sections, media: media);
  }

  static Future<Map?> _fetchDetail(dynamic id) async {
    try {
      final response = await ApiService.get('/content/preparations/lesson/$id');
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body is Map && body['success'] == true && body['data'] is Map) {
          final data = body['data'] as Map;
          try {
            await LocalDb.instance.cachePrepDetail(
              prepId: id.toString(),
              payload: Map<String, dynamic>.from(data),
            );
          } catch (_) {}
          return data;
        }
      }
    } catch (e) {
      debugPrint('PrepContentService detail $id: $e');
    }
    try {
      return await LocalDb.instance.getCachedPrepDetail(id.toString());
    } catch (_) {
      return null;
    }
  }

  /// Splits one part's text on the emoji markers into lesson / tip / quiz items.
  static List<LessonItem> parseLessons(String rawText, {String keyPrefix = ''}) {
    final segments = rawText.split(_emojiReg);
    final matches = _emojiReg.allMatches(rawText).toList();
    if (segments.isNotEmpty && segments[0].trim().isEmpty) {
      segments.removeAt(0);
    }

    final parsed = <LessonItem>[];
    for (int i = 0; i < segments.length; i++) {
      final emoji = (i < matches.length) ? matches[i].group(0) ?? '📚' : '📚';
      final segment = segments[i].trim();
      if (segment.isEmpty) continue;

      final lines = segment.split('\n');
      final title = lines[0].trim();
      final subtitle = lines.sublist(1).join('\n').trim();

      String tag = 'LESSON';
      IconData icon = Icons.layers;
      Color baseColor = Colors.blue;
      Color textTagColor = Colors.blue;

      if (emoji == '💡' || emoji == '🔥') {
        tag = 'TIP';
        icon = Icons.lightbulb_outline;
        baseColor = Colors.amber;
        textTagColor = Colors.green;
      } else if (emoji == '🎯' || emoji == '🧠') {
        tag = 'QUIZ';
        icon = Icons.track_changes;
        baseColor = Colors.red;
        textTagColor = Colors.orange;
      } else if (emoji == '⏱️') {
        icon = Icons.timer_outlined;
      }

      // Stable id used to save progress: record | part | lesson title.
      final shortTitle = title.length > 80 ? title.substring(0, 80) : title;
      parsed.add(LessonItem(
        lessonKey: keyPrefix.isEmpty ? null : '$keyPrefix|$shortTitle',
        title: title,
        subtitle: subtitle,
        tag: tag,
        icon: icon,
        bgColor: baseColor.withValues(alpha: 0.12),
        iconColor: baseColor,
        tagColor: textTagColor,
      ));
    }
    return parsed;
  }
}
