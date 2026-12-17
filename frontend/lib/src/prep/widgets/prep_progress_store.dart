import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:frontend/core/services/api_service.dart';

/// Which lessons the student finished and which section they opened last.
/// Shared by the Preparation screen (progress bars, Continue card) and the lesson tiles.
class PrepProgressStore extends ChangeNotifier {
  PrepProgressStore._();
  static final PrepProgressStore instance = PrepProgressStore._();

  static String _bucket(String exam, String section) => '$exam|$section';

  final Map<String, Set<String>> _done = {};
  final Map<String, Set<String>> _saved = {};
  // exam -> sections, most recently visited first
  final Map<String, List<String>> _visits = {};

  bool isDone(String exam, String section, String lessonKey) =>
      _done[_bucket(exam, section)]?.contains(lessonKey) ?? false;

  int doneCount(String exam, String section) =>
      _done[_bucket(exam, section)]?.length ?? 0;

  /// Done count limited to lessons that still exist (lesson keys of [existingKeys]).
  int doneAmong(String exam, String section, Iterable<String> existingKeys) {
    final set = _done[_bucket(exam, section)];
    if (set == null) return 0;
    return existingKeys.where(set.contains).length;
  }

  bool isSaved(String exam, String section, String lessonKey) =>
      _saved[_bucket(exam, section)]?.contains(lessonKey) ?? false;

  int savedCount(String exam, String section) =>
      _saved[_bucket(exam, section)]?.length ?? 0;

  Future<void> loadBookmarks(String exam) async {
    try {
      final response = await ApiService.get('/content/preparations/bookmarks?exam=$exam');
      if (response.statusCode != 200) return;
      final body = jsonDecode(response.body);
      if (body is! Map || body['success'] != true || body['data'] is! List) return;
      _saved.removeWhere((key, _) => key.startsWith('$exam|'));
      for (final row in body['data'] as List) {
        if (row is! Map) continue;
        final section = row['section']?.toString();
        final key = row['lesson_key']?.toString();
        if (section == null || key == null) continue;
        _saved.putIfAbsent(_bucket(exam, section), () => <String>{}).add(key);
      }
      notifyListeners();
    } catch (e) {
      debugPrint('PrepProgressStore.loadBookmarks: $e');
    }
  }

  /// Saves / unsaves a lesson. Updates the UI at once and rolls back if the request fails.
  Future<bool> toggleBookmark(String exam, String section, String lessonKey) async {
    final set = _saved.putIfAbsent(_bucket(exam, section), () => <String>{});
    final save = !set.contains(lessonKey);
    if (save) {
      set.add(lessonKey);
    } else {
      set.remove(lessonKey);
    }
    notifyListeners();
    try {
      final response = await ApiService.post('/content/preparations/bookmarks', {
        'exam': exam,
        'section': section,
        'lesson_key': lessonKey,
        'saved': save,
      });
      if (response.statusCode == 200) return true;
    } catch (_) {}
    if (save) {
      set.remove(lessonKey);
    } else {
      set.add(lessonKey);
    }
    notifyListeners();
    return false;
  }

  /// Section the student touched last for this exam, or null.
  String? lastSection(String exam) {
    final list = _visits[exam];
    return (list == null || list.isEmpty) ? null : list.first;
  }

  Future<void> load(String exam) async {
    try {
      final response = await ApiService.get('/content/preparations/progress?exam=$exam');
      if (response.statusCode != 200) return;
      final body = jsonDecode(response.body);
      if (body is! Map || body['success'] != true || body['data'] is! Map) return;
      final data = body['data'] as Map;

      _done.removeWhere((key, _) => key.startsWith('$exam|'));
      for (final row in (data['completed'] as List? ?? const [])) {
        if (row is! Map) continue;
        final section = row['section']?.toString();
        final key = row['lesson_key']?.toString();
        if (section == null || key == null) continue;
        _done.putIfAbsent(_bucket(exam, section), () => <String>{}).add(key);
      }
      _visits[exam] = (data['visits'] as List? ?? const [])
          .whereType<Map>()
          .map((v) => v['section']?.toString() ?? '')
          .where((s) => s.isNotEmpty)
          .toList();
      notifyListeners();
    } catch (e) {
      debugPrint('PrepProgressStore.load: $e');
    }
  }

  void _touch(String exam, String section) {
    final list = _visits.putIfAbsent(exam, () => <String>[]);
    list.remove(section);
    list.insert(0, section);
  }

  /// Called when a section screen opens: refresh progress and remember the visit.
  Future<void> open(String exam, String section) async {
    _touch(exam, section);
    notifyListeners();
    try {
      await ApiService.post('/content/preparations/progress/visit', {
        'exam': exam,
        'section': section,
      });
    } catch (e) {
      debugPrint('PrepProgressStore.open: $e');
    }
    await Future.wait([load(exam), loadBookmarks(exam)]);
  }

  /// Marks / unmarks a lesson. Updates the UI at once and rolls back if the request fails.
  Future<bool> toggle(String exam, String section, String lessonKey) async {
    final bucket = _bucket(exam, section);
    final set = _done.putIfAbsent(bucket, () => <String>{});
    final markDone = !set.contains(lessonKey);
    if (markDone) {
      set.add(lessonKey);
    } else {
      set.remove(lessonKey);
    }
    _touch(exam, section);
    notifyListeners();
    try {
      final response = await ApiService.post('/content/preparations/progress', {
        'exam': exam,
        'section': section,
        'lesson_key': lessonKey,
        'completed': markDone,
      });
      if (response.statusCode == 200) return true;
    } catch (_) {}
    if (markDone) {
      set.remove(lessonKey);
    } else {
      set.add(lessonKey);
    }
    notifyListeners();
    return false;
  }

  void clear() {
    _done.clear();
    _saved.clear();
    _visits.clear();
    notifyListeners();
  }
}
