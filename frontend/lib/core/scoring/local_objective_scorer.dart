/// Client-side provisional scoring for offline mocks (Plan 3).
/// Mirrors Backend `objective.grade.js` + simplified band tables from `bandScore.js`.
class LocalObjectiveScorer {
  LocalObjectiveScorer._();

  static const _choiceTypes = {
    'mcq',
    'true_false',
    'yes_no',
    'tf_not_given',
    'yn_not_given',
  };
  static const _multiTypes = {'multi_select'};
  static const _matchTypes = {'matching', 'match_the_column'};
  static const _fillTypes = {
    'fill_blank',
    'short_answer',
    'sentence_completion',
    'form_fill',
  };
  static const _aiTypes = {'writing', 'speaking', 'essay'};

  static const _readingMinCorrect = [
    [39, 9.0],
    [37, 8.5],
    [35, 8.0],
    [33, 7.5],
    [30, 7.0],
    [27, 6.5],
    [23, 6.0],
    [19, 5.5],
    [15, 5.0],
    [13, 4.5],
    [10, 4.0],
    [8, 3.5],
    [6, 3.0],
    [4, 2.5],
    [3, 2.0],
    [2, 1.5],
    [1, 1.0],
    [0, 0.0],
  ];

  static const _listeningMinCorrect = [
    [39, 9.0],
    [37, 8.5],
    [35, 8.0],
    [32, 7.5],
    [30, 7.0],
    [26, 6.5],
    [23, 6.0],
    [18, 5.5],
    [16, 5.0],
    [13, 4.5],
    [11, 4.0],
    [8, 3.5],
    [6, 3.0],
    [4, 2.5],
    [3, 2.0],
    [2, 1.5],
    [1, 1.0],
    [0, 0.0],
  ];

  /// Builds a results payload shaped like `GET /progress/result/:id` for UI reuse.
  static Map<String, dynamic> scoreAttempt({
    required Map<String, dynamic> runtimePayload,
    required List<Map<String, dynamic>> responses,
    String? testTitle,
  }) {
    final examType =
        (runtimePayload['exam_type']?.toString() ?? 'IELTS').toUpperCase();
    final testCategory =
        runtimePayload['test_category']?.toString() ?? 'full_mock';
    final title = testTitle ??
        runtimePayload['title']?.toString() ??
        'Mock Test';

    final questions = _flattenQuestions(runtimePayload);
    final byId = {for (final q in questions) q['id'] as String: q};

    var keysAvailable = 0;
    for (final q in questions) {
      if (_isAiQuestion(q)) continue;
      if (q.containsKey('correct_answer') && q['correct_answer'] != null) {
        keysAvailable++;
      }
    }

    final review = <Map<String, dynamic>>[];
    var objectiveCorrect = 0;
    var objectiveTotal = 0;
    var marksObtained = 0;
    var totalMarks = 0;
    var qNo = 0;

    final sectionBuckets = <String, List<Map<String, dynamic>>>{
      'reading': [],
      'listening': [],
      'writing': [],
      'speaking': [],
    };

    for (final resp in responses) {
      final qid = resp['question_id']?.toString() ?? '';
      final q = byId[qid];
      if (q == null) continue;
      qNo++;
      final section = (q['section_type']?.toString() ?? '').toLowerCase();
      final userAnswer = resp['user_answer'];
      final isAi = _isAiQuestion(q);
      final marks = _asInt(q['marks'], fallback: isAi ? 0 : 1);
      totalMarks += marks;

      bool? isCorrect;
      var obtained = 0;
      if (isAi) {
        isCorrect = null;
      } else if (!q.containsKey('correct_answer') || q['correct_answer'] == null) {
        isCorrect = null;
      } else {
        final graded = _scoreObjective(q, userAnswer);
        isCorrect = graded.$1;
        obtained = graded.$2 ? marks : 0;
        objectiveTotal++;
        if (isCorrect == true) objectiveCorrect++;
        marksObtained += obtained;
      }

      final audioUrl = resp['audio_response_url']?.toString();
      final row = {
        'q_no': qNo,
        'question': q['question_text'],
        'type': q['question_type'],
        'sub_type': q['sub_question_type'],
        'section_type': section,
        'your_answer': userAnswer,
        if (audioUrl != null && audioUrl.isNotEmpty)
          'audio_response_url': audioUrl,
        'correct_answer': isAi ? null : q['correct_answer'],
        'is_correct': isCorrect,
        'marks': obtained,
        'ai_feedback_per_question': null,
        'word_limit_instruction': q['word_limit_instruction'],
      };
      review.add(row);
      if (sectionBuckets.containsKey(section)) {
        sectionBuckets[section]!.add({
          ...row,
          'is_correct': isCorrect,
        });
      }
    }

    final readingBand = _sectionBand(sectionBuckets['reading']!, 'reading', examType);
    final listeningBand =
        _sectionBand(sectionBuckets['listening']!, 'listening', examType);
    final writingCount = sectionBuckets['writing']!.length;
    final speakingCount = sectionBuckets['speaking']!.length;
    final writingPending = writingCount > 0;
    final speakingPending = speakingCount > 0;

    double overall = 0;
    if (testCategory == 'singular_module') {
      if (sectionBuckets['reading']!.isNotEmpty) {
        overall = readingBand;
      } else if (sectionBuckets['listening']!.isNotEmpty) {
        overall = listeningBand;
      } else {
        overall = 0;
      }
    } else {
      final parts = <double>[];
      if (sectionBuckets['reading']!.isNotEmpty) parts.add(readingBand);
      if (sectionBuckets['listening']!.isNotEmpty) parts.add(listeningBand);
      if (parts.isNotEmpty) {
        overall = _roundBand(
          parts.reduce((a, b) => a + b) / parts.length,
          examType,
        );
      }
    }

    final accuracy = objectiveTotal > 0
        ? ((objectiveCorrect / objectiveTotal) * 100).toStringAsFixed(1)
        : '0';

    final keysMissing = keysAvailable == 0 &&
        questions.any((q) => !_isAiQuestion(q));

    return {
      'schema_version': 1,
      'provisional': true,
      'keys_available': keysAvailable > 0,
      'keys_missing': keysMissing,
      'next_poll_after_ms': null,
      'main_info': {
        'test_title': title,
        'test_type': examType,
        'band_score': overall,
        'cefr_level': _bandToCefr(overall, examType),
        'status': 'offline_provisional',
      },
      'stats': {
        'total_questions': review.length,
        'correct_answers': objectiveCorrect,
        'incorrect_answers': objectiveTotal - objectiveCorrect,
        'accuracy': '$accuracy%',
        'marks_obtained': marksObtained,
        'total_marks': totalMarks,
        'objective_total': objectiveTotal,
      },
      'scores_breakdown': {
        'reading': readingBand,
        'listening': listeningBand,
        'writing': 0,
        'speaking': 0,
      },
      'module_stats': {
        'reading': {
          'band': readingBand,
          'cefr': _bandToCefr(readingBand, examType),
          'correct': _countCorrect(sectionBuckets['reading']!),
          'total': _countGradable(sectionBuckets['reading']!),
        },
        'listening': {
          'band': listeningBand,
          'cefr': _bandToCefr(listeningBand, examType),
          'correct': _countCorrect(sectionBuckets['listening']!),
          'total': _countGradable(sectionBuckets['listening']!),
        },
        'writing': {
          'band': 0,
          'cefr': _bandToCefr(0, examType),
          'count': writingCount,
          'pending': writingPending,
        },
        'speaking': {
          'band': 0,
          'cefr': _bandToCefr(0, examType),
          'count': speakingCount,
          'pending': speakingPending,
        },
      },
      'ai_analysis': {
        'feedback': writingPending || speakingPending
            ? 'Unofficial offline score for Reading/Listening only. Writing and Speaking AI evaluation needs a network connection — results will finalize after sync.'
            : keysMissing
                ? 'Objective answer keys were not cached on this device. Re-download the offline pack while online to enable provisional scores.'
                : 'Unofficial offline score. Final bands may update after server sync.',
        'detailed_analysis': null,
        'improvement_suggestions': null,
      },
      'review': review,
    };
  }

  static List<Map<String, dynamic>> _flattenQuestions(
    Map<String, dynamic> runtime,
  ) {
    final out = <Map<String, dynamic>>[];
    final sections = runtime['sections'];
    if (sections is! List) return out;
    for (final sec in sections) {
      if (sec is! Map) continue;
      final sectionType = (sec['section_type']?.toString() ?? '').toLowerCase();
      final questions = sec['questions'];
      if (questions is! List) continue;
      for (final q in questions) {
        if (q is! Map) continue;
        final qt = (q['question_type']?.toString() ?? '').toLowerCase();
        if (qt == 'placeholder') continue;
        final id = q['id']?.toString() ?? '';
        if (id.isEmpty) continue;
        out.add({
          ...Map<String, dynamic>.from(q),
          'section_type': sectionType,
          'id': id,
        });
      }
    }
    return out;
  }

  static bool _isAiQuestion(Map<String, dynamic> q) {
    final qt = (q['question_type']?.toString() ?? '').toLowerCase();
    final sub = (q['sub_question_type']?.toString() ?? '').toLowerCase();
    final section = (q['section_type']?.toString() ?? '').toLowerCase();
    if (section == 'writing' || section == 'speaking') return true;
    return _aiTypes.contains(qt) || _aiTypes.contains(sub);
  }

  static (bool, bool) _scoreObjective(
    Map<String, dynamic> question,
    dynamic userAnswer,
  ) {
    final qType = (question['question_type']?.toString() ?? '').toLowerCase();
    final sub =
        (question['sub_question_type']?.toString() ?? '').toLowerCase();
    final type = _choiceTypes.contains(qType) || _choiceTypes.contains(sub)
        ? 'choice'
        : _multiTypes.contains(qType) || _multiTypes.contains(sub)
            ? 'multi'
            : _matchTypes.contains(qType) || _matchTypes.contains(sub)
                ? 'match'
                : _fillTypes.contains(qType) || _fillTypes.contains(sub)
                    ? 'fill'
                    : 'choice';

    final correct = question['correct_answer'];
    final answer = _unwrap(userAnswer);
    var ok = false;
    if (type == 'multi') {
      ok = _multiSelectEqual(answer, correct);
    } else if (type == 'match') {
      ok = _matchingEqual(answer, correct);
    } else if (type == 'fill') {
      ok = _fillEqual(answer, correct);
    } else {
      final n = _normalize(answer);
      ok = n.isNotEmpty && n == _normalize(correct);
    }
    return (ok, ok);
  }

  static dynamic _unwrap(dynamic userAnswer) {
    if (userAnswer is Map && userAnswer is! List) {
      if (userAnswer['text_essay'] != null) return userAnswer['text_essay'];
      if (userAnswer['selected'] != null) return userAnswer['selected'];
      if (userAnswer['answer'] != null && userAnswer['key'] == null) {
        return userAnswer['answer'];
      }
    }
    return userAnswer;
  }

  static String _normalize(dynamic v) {
    if (v == null) return '';
    if (v is String) {
      return v.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    }
    if (v is List) {
      final parts = v
          .map(_normalize)
          .where((e) => e.isNotEmpty)
          .toList()
        ..sort();
      return parts.join('\u0000');
    }
    if (v is Map) {
      if (v['text_essay'] != null) return _normalize(v['text_essay']);
      if (v['answer'] != null) return _normalize(v['answer']);
      if (v['selected'] != null) return _normalize(v['selected']);
      if (v['value'] != null && v['key'] != null) {
        return '${_normalize(v['key'])}=${_normalize(v['value'])}';
      }
      return v.toString();
    }
    return v.toString().trim().toLowerCase();
  }

  static bool _multiSelectEqual(dynamic user, dynamic correct) {
    List<String> toList(dynamic v) {
      if (v is List) {
        return v.map(_normalize).where((e) => e.isNotEmpty).toList()..sort();
      }
      if (v is String) {
        return v
            .split(RegExp(r'[,|]'))
            .map(_normalize)
            .where((e) => e.isNotEmpty)
            .toList()
          ..sort();
      }
      final one = _normalize(v);
      return one.isEmpty ? <String>[] : [one];
    }

    final a = toList(user).join('\u0000');
    final b = toList(correct).join('\u0000');
    return a.isNotEmpty && a == b;
  }

  static Map<String, String>? _toMatchingMap(dynamic value) {
    if (value is! List) return null;
    final map = <String, String>{};
    for (final item in value) {
      if (item is! Map) continue;
      map[_normalize(item['key'])] = _normalize(item['value']);
    }
    return map;
  }

  static bool _matchingEqual(dynamic user, dynamic correct) {
    final a = _toMatchingMap(user);
    final b = _toMatchingMap(correct);
    if (a != null && b != null) {
      final keys = {...a.keys, ...b.keys};
      if (keys.isEmpty) return false;
      for (final k in keys) {
        if (a[k] != b[k]) return false;
      }
      return true;
    }
    return _normalize(user) == _normalize(correct);
  }

  static bool _fillEqual(dynamic user, dynamic correct) {
    final raw = _unwrap(user);
    final List<String> acceptable;
    if (correct is List) {
      acceptable = correct
          .map((a) {
            if (a is Map && a['value'] != null) return _normalize(a['value']);
            return _normalize(a);
          })
          .where((e) => e.isNotEmpty)
          .toList();
    } else {
      acceptable = correct
              ?.toString()
              .split(RegExp(r'[|/]'))
              .map(_normalize)
              .where((e) => e.isNotEmpty)
              .toList() ??
          [];
    }
    if (acceptable.isEmpty) return false;
    return acceptable.contains(_normalize(raw));
  }

  static double _sectionBand(
    List<Map<String, dynamic>> rows,
    String section,
    String examType,
  ) {
    final gradable = rows.where((r) => r['is_correct'] != null).toList();
    if (gradable.isEmpty) return 0;
    final correct = gradable.where((r) => r['is_correct'] == true).length;
    if (section == 'listening') {
      return _bandFromTable(correct, gradable.length, _listeningMinCorrect, examType);
    }
    if (section == 'reading') {
      return _bandFromTable(correct, gradable.length, _readingMinCorrect, examType);
    }
    return _roundBand((correct / gradable.length) * 9, examType);
  }

  static double _bandFromTable(
    int correct,
    int total,
    List<List<num>> table,
    String examType,
  ) {
    if (total <= 0) return 0;
    final scaled = ((correct / total) * 40).round().clamp(0, 40);
    var band = 0.0;
    for (final row in table) {
      if (scaled >= row[0]) {
        band = row[1].toDouble();
        break;
      }
    }
    return _roundBand(band, examType);
  }

  static double _roundBand(double band, String examType) {
    final clamped = band.clamp(0, 9).toDouble();
    if (examType.toUpperCase() == 'PTE') return clamped.roundToDouble();
    return (clamped * 2).round() / 2.0;
  }

  static String _bandToCefr(double band, String examType) {
    final b = band;
    if (b >= 8.5) return 'C2';
    if (b >= 7) return 'C1';
    if (b >= 5.5) return 'B2';
    if (b >= 4) return 'B1';
    if (b >= 3) return 'A2';
    if (b > 0) return 'A1';
    return '—';
  }

  static int _countCorrect(List<Map<String, dynamic>> rows) =>
      rows.where((r) => r['is_correct'] == true).length;

  static int _countGradable(List<Map<String, dynamic>> rows) =>
      rows.where((r) => r['is_correct'] != null).length;

  static int _asInt(dynamic v, {int fallback = 0}) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '') ?? fallback;
  }
}
