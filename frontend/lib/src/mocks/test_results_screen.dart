import 'dart:async';
import 'dart:convert';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/database/local_db.dart';
import '../../core/services/api_service.dart';
import '../../providers/notification_provider.dart';
import '../../widgets/app_theme.dart';
import '../dashboard/home/widgets/skill_scores_row.dart';
import 'models/runtime_question.dart';

class TestResultsScreen extends StatefulWidget {
  final String attemptId;
  final bool initialPending;
  final bool isOfflineSaved;
  final String? testTitle;
  final Map<String, dynamic>? provisionalResult;
  final VoidCallback onRetake;
  final VoidCallback onAllTestsPressed;
  final VoidCallback? onHomePressed;

  const TestResultsScreen({
    super.key,
    required this.attemptId,
    this.initialPending = false,
    this.isOfflineSaved = false,
    this.testTitle,
    this.provisionalResult,
    required this.onRetake,
    required this.onAllTestsPressed,
    this.onHomePressed,
  });

  @override
  State<TestResultsScreen> createState() => _TestResultsScreenState();
}

class _TestResultsScreenState extends State<TestResultsScreen> {
  Map<String, dynamic>? _resultData;
  bool _isLoading = false;
  bool _isPending = false;
  bool _isProvisional = false;
  Timer? _pollTimer;
  int _pollCount = 0;
  NotificationProvider? _notifProvider;
  bool _pollTimedOut = false;
  final AudioPlayer _reviewPlayer = AudioPlayer();
  StreamSubscription? _reviewPlayerSub;
  String? _playingReviewUrl;
  bool _reviewPlaying = false;

  @override
  void initState() {
    super.initState();
    _isPending = widget.initialPending;
    if (widget.isOfflineSaved) {
      unawaited(_loadProvisional());
    } else {
      _fetchResults();
      if (_isPending) _startPolling();
    }
    _reviewPlayerSub = _reviewPlayer.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _reviewPlaying = false;
          _playingReviewUrl = null;
        });
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _notifProvider = context.read<NotificationProvider>();
        _notifProvider?.addListener(_onNotificationUpdate);
      } catch (_) {}
    });
  }

  Future<void> _loadProvisional() async {
    var data = widget.provisionalResult;
    if (data == null && widget.attemptId.isNotEmpty) {
      data = await LocalDb.instance.getProvisionalResult(widget.attemptId);
    }
    if (!mounted) return;
    setState(() {
      _resultData = data;
      _isProvisional = data != null;
      _isPending = data != null &&
          ((data['module_stats'] as Map?)?['writing']?['pending'] == true ||
              (data['module_stats'] as Map?)?['speaking']?['pending'] == true);
    });
  }

  // clean and optimized code — refresh when AI sync notification arrives
  void _onNotificationUpdate() {
    if (!_isPending || widget.isOfflineSaved) return;
    final hit = _notifProvider?.notifications.any(
          (n) =>
              n.isTestResultSynced &&
              (n.attemptId == widget.attemptId || widget.attemptId.isEmpty),
        ) ??
        false;
    if (hit) {
      _fetchResults(silent: true);
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollCount = 0;
    _pollTimedOut = false;
    // ~6 minutes (90 × 4s) — Gemini + Bull can be slow on demo machines
    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_pollCount >= 90) {
        _pollTimer?.cancel();
        if (mounted) {
          setState(() => _pollTimedOut = true);
        }
        return;
      }
      _pollCount++;
      _fetchResults(silent: true);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _reviewPlayerSub?.cancel();
    unawaited(_reviewPlayer.dispose());
    _notifProvider?.removeListener(_onNotificationUpdate);
    super.dispose();
  }

  Future<void> _toggleReviewAudio(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    try {
      if (_reviewPlaying && _playingReviewUrl == trimmed) {
        await _reviewPlayer.stop();
        if (!mounted) return;
        setState(() {
          _reviewPlaying = false;
          _playingReviewUrl = null;
        });
        return;
      }
      await _reviewPlayer.stop();
      await _reviewPlayer.play(UrlSource(trimmed));
      if (!mounted) return;
      setState(() {
        _reviewPlaying = true;
        _playingReviewUrl = trimmed;
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not play your speaking response.')),
      );
    }
  }

  /// Parse structured speaking AI JSON; plain tip strings stay as tips-only.
  Map<String, dynamic>? _parseSpeakingFeedback(dynamic raw) {
    if (raw == null) return null;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    final text = raw.toString().trim();
    if (text.isEmpty) return null;
    if (text.startsWith('{')) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return {'improvement_tips': text, 'type': 'speaking_legacy'};
  }

  /// Writing feedback ka readable text (payload JSON ho to improvement_tips, warna plain text)
  String _writingFeedbackText(Map<String, dynamic>? fb, dynamic raw) {
    final tips = fb?['improvement_tips']?.toString().trim() ?? '';
    if (tips.isNotEmpty) return tips;
    return raw?.toString() ?? '';
  }

  /// Backend PTE result ke liye "10-90" scale bhejta hai (andar ka band 0-9 hi rehta hai)
  bool get _isPteScale => _resultData?['score_scale']?.toString() == '10-90';

  /// 0-9 band -> PTE estimated score (backend ke `bandToPteScore` jaisa)
  int _pteScore(double band) {
    if (band <= 0) return 0;
    final v = (10 + (band.clamp(0, 9) / 9) * 80).round();
    return v.clamp(10, 90);
  }

  /// Band ko screen ke liye text: PTE = 10-90 integer, IELTS = band (x ya x.5)
  String _fmtBand(double band) {
    if (_isPteScale) return _pteScore(band).toString();
    return band.toStringAsFixed(band % 1 == 0 ? 0 : 1);
  }

  String get _scoreWord => _isPteScale ? 'Score' : 'Band';

  String _speakingQualityLabel(double band) {
    if (band <= 0) return 'Pending';
    if (band >= 6.5) return 'Strong';
    if (band >= 5.0) return 'Developing';
    return 'Needs work';
  }

  Color _speakingQualityColor(double band) {
    if (band <= 0) return Colors.blueGrey;
    if (band >= 6.5) return const Color(0xFF16A34A);
    if (band >= 5.0) return const Color(0xFFF59E0B);
    return const Color(0xFFDC2626);
  }

  bool _modulePresent({
    required String sectionKey,
    required Map<String, dynamic> mod,
    required double score,
    required List reviewList,
  }) {
    if (_parseInt(mod['total']) > 0) return true;
    if (mod['pending'] == true) return true;
    if (score > 0) return true;
    for (final q in reviewList) {
      if (q is! Map) continue;
      final section = (q['section_type']?.toString() ?? '').toLowerCase();
      if (section == sectionKey) return true;
    }
    return false;
  }

  Future<void> _fetchResults({bool silent = false}) async {
    if (!silent) setState(() => _isLoading = true);
    try {
      final response = await ApiService.get('/progress/result/${widget.attemptId}');
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        if (body['success'] == true) {
          final data = body['data'] as Map<String, dynamic>;
          final status = (data['main_info'] as Map?)?['status']?.toString() ?? '';
          final pending = status == 'pending' || status == 'in_progress';
          if (mounted) {
            setState(() {
              _resultData = data;
              _isPending = pending;
              if (!pending) _pollTimedOut = false;
            });
          }
          if (!pending) _pollTimer?.cancel();
        }
      }
    } catch (_) {}
    if (mounted && !silent) setState(() => _isLoading = false);
  }

  double _parseDouble(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0.0;
    return 0.0;
  }

  int _parseInt(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  /// Question text ke shuru ka "[Task Name] ..." (agar ho) alag nikalta hai
  String? _taskNameFromText(String text) {
    final m = RegExp(r'^\s*\[([^\]]{2,60})\]').firstMatch(text);
    if (m == null) return null;
    // "Personal Introduction — not scored" -> "Personal Introduction"
    return m.group(1)!.split(RegExp(r'\s[—–-]\s')).first.trim();
  }

  String _stripTaskPrefix(String text) =>
      text.replaceFirst(RegExp(r'^\s*\[[^\]]{2,60}\]\s*'), '');

  /// Chip ka naam: pehle question ka asli task naam, warna type se (IELTS wale
  /// "Speaking P1" / "Opinion Essay" PTE par nahi dikhte)
  String _chipText(String questionText, String typeRaw, String fallbackType) {
    final named = _taskNameFromText(questionText);
    if (named != null) return named;
    final isPte = (_resultData?['main_info']?['test_type']?.toString() ?? '')
        .toUpperCase()
        .contains('PTE');
    final key = typeRaw.toLowerCase().replaceAll(' ', '_');
    if (isPte) {
      if (key.startsWith('part_')) return 'Speaking';
      const essays = {
        'opinion', 'discussion', 'problem_solution',
        'advantages_disadvantages', 'two_part_question',
      };
      if (essays.contains(key)) return 'Writing';
    }
    return TestRuntimeParser.chipLabel(typeRaw.isNotEmpty ? typeRaw : fallbackType);
  }

  /// Matching/reorder answer: [{key: sentence, value: position}, ...]
  bool _isMatchingList(dynamic v) =>
      v is List &&
      v.isNotEmpty &&
      v.every((e) => e is Map && e.containsKey('key') && e.containsKey('value'));

  /// Position ke order mein "1. sentence" (raw {key:..., value:...} nahi)
  String _formatMatching(List items) {
    final rows = items.map((e) {
      final m = e as Map;
      return MapEntry(_parseInt(m['value']), m['key']?.toString() ?? '');
    }).toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return rows
        .map((r) => '${r.key > 0 ? '${r.key}.' : '-'} ${r.value}')
        .join('\n');
  }

  /// Correct answer ka saaf text: matching sorted, list comma se, "a|b|c" mein se pehla jawab
  String _formatCorrectAnswer(dynamic c) {
    if (c == null) return '';
    if (_isMatchingList(c)) return _formatMatching(c as List);
    if (c is List) return c.map((e) => e.toString()).join(', ');
    final text = c.toString();
    if (text.contains('|')) {
      final parts =
          text.split('|').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
      if (parts.isNotEmpty) return parts.first;
    }
    return text;
  }

  String _formatAnswer(dynamic ans, {String? audioUrl, String? sectionType}) {
    final section = (sectionType ?? '').toLowerCase();
    final hasAudio = audioUrl != null && audioUrl.trim().isNotEmpty;

    if (ans == null) {
      if (section == 'speaking' && hasAudio) return 'Audio recorded';
      return '';
    }
    if (ans is String) {
      final text = ans.trim();
      if (text.isNotEmpty) return text;
      if (section == 'speaking' && hasAudio) return 'Audio recorded';
      return '';
    }
    if (ans is Map) {
      final essay = ans['text_essay'];
      if (essay != null && essay.toString().trim().isNotEmpty) {
        return essay.toString();
      }
      final transcript = ans['transcript'] ?? ans['text'] ?? ans['answer'];
      if (transcript != null && transcript.toString().trim().isNotEmpty) {
        return transcript.toString();
      }
      // Speaking submits `{}` with audio in audio_response_url — don't show "{}"
      if (section == 'speaking' || hasAudio) {
        return hasAudio ? 'Audio recorded' : 'Recording submitted';
      }
      if (ans.isEmpty) return '';
      return ans.toString();
    }
    if (_isMatchingList(ans)) return _formatMatching(ans as List);
    if (ans is List) return ans.join(', ');
    final asText = ans.toString().trim();
    if (asText == '{}' || asText == 'null') {
      if (section == 'speaking' && hasAudio) return 'Audio recorded';
      return '';
    }
    return asText;
  }

  @override
  Widget build(BuildContext context) {
    // Offline submit with no provisional payload yet — waiting placeholder
    if (widget.isOfflineSaved && _resultData == null && !_isLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Test Saved Offline')),
        body: Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            24,
            24,
            24 + MediaQuery.of(context).padding.bottom,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.cloud_off, size: 64, color: Colors.orange.shade400),
              const SizedBox(height: 20),
              Text(
                widget.testTitle ?? 'Mock Test',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Your answers are saved on this device and will upload when online. Provisional Reading/Listening scores need a cached offline pack with answer keys.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: Colors.grey.shade600,
                ),
              ),
              const SizedBox(height: 32),
              _buildActionButtons(context, retakeLabel: 'Back'),
            ],
          ),
        ),
      );
    }

    if (_isLoading && _resultData == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_resultData == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Test Results')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Failed to load results.'),
              const SizedBox(height: 12),
              ElevatedButton(onPressed: _fetchResults, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    final mainInfo = _resultData!['main_info'] as Map<String, dynamic>? ?? {};
    final stats = _resultData!['stats'] as Map<String, dynamic>? ?? {};
    final scoresBreakdown = _resultData!['scores_breakdown'] as Map<String, dynamic>? ?? {};
    final moduleStats = _resultData!['module_stats'] as Map<String, dynamic>? ?? {};
    final aiAnalysis = _resultData!['ai_analysis'] as Map<String, dynamic>? ?? {};
    final reviewList = _resultData!['review'] as List? ?? [];

    final double bandScore = _parseDouble(mainInfo['band_score']);
    final int correctCount = _parseInt(stats['correct_answers']);
    final int totalQuestions = _parseInt(stats['total_questions']);
    final int objectiveTotal = stats['objective_total'] != null
        ? _parseInt(stats['objective_total'])
        : totalQuestions;
    final int incorrectCount = stats['incorrect_answers'] != null
        ? _parseInt(stats['incorrect_answers'])
        : (objectiveTotal - correctCount).clamp(0, objectiveTotal).toInt();
    final int marksObtained = _parseInt(stats['marks_obtained']);
    final int totalMarks = _parseInt(stats['total_marks']);
    final String accuracyString = stats['accuracy']?.toString() ?? '0%';
    final String marksString = totalMarks > 0 ? '$marksObtained/$totalMarks' : '$marksObtained';
    final double accuracyValue =
        objectiveTotal > 0 ? correctCount / objectiveTotal : 0.0;
    final bool showObjectiveStats = objectiveTotal > 0;

    final double rScore = _parseDouble(scoresBreakdown['reading']);
    final double lScore = _parseDouble(scoresBreakdown['listening']);
    final double wScore = _parseDouble(scoresBreakdown['writing']);
    final double sScore = _parseDouble(scoresBreakdown['speaking']);
    final readingMod = moduleStats['reading'] as Map<String, dynamic>? ?? {};
    final listeningMod = moduleStats['listening'] as Map<String, dynamic>? ?? {};
    final writingMod = moduleStats['writing'] as Map<String, dynamic>? ?? {};
    final speakingMod = moduleStats['speaking'] as Map<String, dynamic>? ?? {};
    final rCorrect = _parseInt(readingMod['correct']);
    final rTotal = _parseInt(readingMod['total']);
    final lCorrect = _parseInt(listeningMod['correct']);
    final lTotal = _parseInt(listeningMod['total']);
    final writingPending = writingMod['pending'] == true;
    final speakingPending = speakingMod['pending'] == true;

    String aiFeedback = aiAnalysis['feedback'] as String? ?? '';
    if (aiFeedback.isEmpty) {
      aiFeedback = 'Review your answers below for detailed feedback.';
    }

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        backgroundColor: AppTheme.appBarBg(context),
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: AppTheme.primaryText(context)),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          _isProvisional ? 'Offline Results' : 'Test Results',
          style: TextStyle(
            color: AppTheme.primaryText(context),
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        actions: [
          if (!_isProvisional)
            IconButton(
              icon: Icon(Icons.refresh, color: AppTheme.iconColor(context)),
              onPressed: _fetchResults,
            ),
        ],
      ),
      body: SingleChildScrollView(
        // Bottom inset: navigation bar ke peeche buttons na chhupein
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.of(context).padding.bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_isProvisional)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFBFDBFE)),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, color: Color(0xFF1D4ED8), size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Unofficial offline score. Reading/Listening are graded on-device. Final bands update after sync.',
                        style: TextStyle(fontSize: 13, color: Color(0xFF1E3A8A), height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
            if (_isPending)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFED7AA)),
                ),
                child: Row(
                  children: [
                    if (!_isProvisional)
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      Icon(Icons.cloud_off, size: 20, color: Colors.orange.shade800),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _isProvisional
                            ? 'Writing/Speaking AI needs network. Connect to upload — you will get a notification when evaluation finishes.'
                            : _pollTimedOut
                                ? 'Still evaluating… Tap refresh or open All Tests when the notification arrives.'
                                : 'AI is evaluating your writing and speaking… usually finishes in about 2–6 minutes. Scores update automatically.',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF9A3412),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFF0066F5),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                children: [
                  Text(
                    _isProvisional
                        ? 'UNOFFICIAL OFFLINE BAND'
                        : _isPending
                            ? 'PRELIMINARY SCORE'
                            : (_isPteScale
                                ? 'ESTIMATED PTE SCORE (10-90)'
                                : 'ESTIMATED BAND SCORE'),
                    style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1),
                  ),
                  const SizedBox(height: 8),
                  Text(
                      _isPteScale
                          ? (_resultData?['pte_scores'] is Map
                              ? '${_parseInt((_resultData!['pte_scores'] as Map)['overall'])}'
                              : '${_pteScore(bandScore)}')
                          : '$bandScore',
                      style: const TextStyle(color: Colors.white, fontSize: 54, fontWeight: FontWeight.bold)),
                  if ((mainInfo['cefr_level']?.toString() ?? '').isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'CEFR ${mainInfo['cefr_level']}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    mainInfo['test_title']?.toString() ?? '',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  if (showObjectiveStats) ...[
                    const SizedBox(height: 20),
                    const Divider(color: Colors.white24, height: 1),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _buildScoreStat('$correctCount', 'Correct'),
                        Container(height: 30, width: 1, color: Colors.white24),
                        _buildScoreStat('$incorrectCount', 'Incorrect'),
                        Container(height: 30, width: 1, color: Colors.white24),
                        _buildScoreStat(marksString, 'Marks'),
                      ],
                    ),
                  ] else if (_isPending) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Objective marks appear after Reading/Listening items are graded. Writing/Speaking use AI bands.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.75),
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.cardBg(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.borderColor(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Performance Breakdown',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: AppTheme.primaryText(context),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Builder(
                    builder: (context) {
                      final skills = <SkillScore>[];
                      if (_modulePresent(
                        sectionKey: 'reading',
                        mod: readingMod,
                        score: rScore,
                        reviewList: reviewList,
                      )) {
                        skills.add(SkillScore(
                          label: 'Reading',
                          icon: Icons.menu_book_outlined,
                          color: Colors.purple,
                          band: _isPteScale ? _pteScore(rScore).toDouble() : rScore,
                          subtitle: rTotal > 0 ? '$rCorrect/$rTotal' : '',
                        ));
                      }
                      if (_modulePresent(
                        sectionKey: 'listening',
                        mod: listeningMod,
                        score: lScore,
                        reviewList: reviewList,
                      )) {
                        skills.add(SkillScore(
                          label: 'Listening',
                          icon: Icons.headphones_outlined,
                          color: Colors.green,
                          band: _isPteScale ? _pteScore(lScore).toDouble() : lScore,
                          subtitle: lTotal > 0 ? '$lCorrect/$lTotal' : '',
                        ));
                      }
                      if (_modulePresent(
                        sectionKey: 'writing',
                        mod: writingMod,
                        score: wScore,
                        reviewList: reviewList,
                      )) {
                        skills.add(SkillScore(
                          label: 'Writing',
                          icon: Icons.edit_outlined,
                          color: Colors.orange,
                          band: _isPteScale ? _pteScore(wScore).toDouble() : wScore,
                          pending: writingPending && wScore <= 0,
                          subtitle:
                              writingPending && wScore <= 0 ? 'AI…' : '',
                        ));
                      }
                      if (_modulePresent(
                        sectionKey: 'speaking',
                        mod: speakingMod,
                        score: sScore,
                        reviewList: reviewList,
                      )) {
                        skills.add(SkillScore(
                          label: 'Speaking',
                          icon: Icons.mic_none_rounded,
                          color: Colors.pink,
                          band: _isPteScale ? _pteScore(sScore).toDouble() : sScore,
                          pending: speakingPending && sScore <= 0,
                          subtitle:
                              speakingPending && sScore <= 0 ? 'AI…' : '',
                        ));
                      }
                      if (skills.isEmpty) {
                        return Text(
                          'No module scores available yet.',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppTheme.secondaryText(context),
                          ),
                        );
                      }
                      return SkillScoresRow(skills: skills);
                    },
                  ),
                  const SizedBox(height: 12),
                  if (showObjectiveStats)
                    _buildBreakdownRow(
                      'Accuracy',
                      accuracyValue,
                      accuracyString,
                      Colors.blue,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.isDark(context)
                    ? const Color(0xFF1A2A40)
                    : const Color(0xFFEDF5FF),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppTheme.isDark(context)
                      ? const Color(0xFF2563EB).withValues(alpha: 0.3)
                      : const Color(0xFFD0E4FF),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.psychology, color: Color(0xFF0066F5), size: 20),
                      SizedBox(width: 8),
                      Text('AI FEEDBACK', style: TextStyle(color: Color(0xFF0066F5), fontWeight: FontWeight.bold, fontSize: 12)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    aiFeedback,
                    style: TextStyle(
                      color: AppTheme.primaryText(context),
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            if (reviewList.isNotEmpty) ...[
              Text(
                'Question Review',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: AppTheme.primaryText(context),
                ),
              ),
              const SizedBox(height: 12),
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: reviewList.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final q = reviewList[index] as Map<String, dynamic>;
                  final section =
                      (q['section_type']?.toString() ?? '').toLowerCase();
                  final isSpeaking = section == 'speaking';
                  final isAi =
                      section == 'writing' || isSpeaking;
                  final hasGrade = q['is_correct'] != null;
                  final isCorrect = q['is_correct'] as bool? ?? false;
                  final audioUrl = q['audio_response_url']?.toString();
                  final speakingFb =
                      isSpeaking ? _parseSpeakingFeedback(q['ai_feedback_per_question']) : null;
                  final speakingBand = speakingFb != null
                      ? _parseDouble(speakingFb['overall_band_score'])
                      : 0.0;
                  final writingFb = section == 'writing'
                      ? _parseSpeakingFeedback(q['ai_feedback_per_question'])
                      : null;
                  final writingBand = writingFb != null
                      ? _parseDouble(writingFb['overall_band_score'])
                      : 0.0;
                  final displayBand = isSpeaking ? speakingBand : writingBand;
                  // Personal Introduction jaisa task: score nahi hota
                  final notScored =
                      isSpeaking && speakingFb?['not_scored'] == true;
                  final qualityLabel = isSpeaking && speakingBand > 0
                      ? _speakingQualityLabel(speakingBand)
                      : null;
                  final qualityColor = isSpeaking
                      ? _speakingQualityColor(speakingBand)
                      : null;
                  final userAns = _formatAnswer(
                    q['your_answer'],
                    audioUrl: audioUrl,
                    sectionType: section,
                  );
                  final typeRaw = q['sub_type']?.toString() ?? q['type']?.toString() ?? '';
                  final rawQuestionText = q['question'] as String? ?? '';
                  final typeLabel = _chipText(
                      rawQuestionText, typeRaw, q['type']?.toString() ?? '');
                  final hasAudio = audioUrl != null && audioUrl.trim().isNotEmpty;
                  final isThisPlaying =
                      _reviewPlaying && _playingReviewUrl == audioUrl?.trim();

                  // Visual status: objective Correct/Incorrect; speaking quality bands.
                  final Color statusColor;
                  final String statusText;
                  final IconData statusIcon;
                  if (!isAi && hasGrade) {
                    statusColor = isCorrect
                        ? const Color(0xFF16A34A)
                        : const Color(0xFFDC2626);
                    statusText = isCorrect ? 'Correct' : 'Incorrect';
                    statusIcon =
                        isCorrect ? Icons.check_circle : Icons.cancel;
                  } else if (notScored) {
                    statusColor = const Color(0xFF64748B);
                    statusText = 'Not scored';
                    statusIcon = Icons.remove_circle_outline;
                  } else if (isSpeaking && speakingBand > 0) {
                    statusColor = qualityColor ?? const Color(0xFFDC2626);
                    statusText = qualityLabel ?? 'Needs work';
                    statusIcon = speakingBand >= 5.0
                        ? Icons.check_circle
                        : Icons.cancel;
                  } else if (isSpeaking &&
                      q['ai_feedback_per_question'] != null) {
                    // Legacy tip-only rows — treat undeveloped tips as weak.
                    final tip = q['ai_feedback_per_question'].toString().toLowerCase();
                    final weakHint = tip.contains('hello') ||
                        tip.contains('short') ||
                        tip.contains('full sentence') ||
                        tip.contains('directly') ||
                        tip.contains('more detail');
                    statusColor = weakHint
                        ? const Color(0xFFDC2626)
                        : const Color(0xFFF59E0B);
                    statusText = weakHint ? 'Needs work' : 'Reviewed';
                    statusIcon =
                        weakHint ? Icons.cancel : Icons.info_outline;
                  } else if (section == 'writing' && writingBand > 0) {
                    statusColor = _speakingQualityColor(writingBand);
                    statusText = _speakingQualityLabel(writingBand);
                    statusIcon = writingBand >= 5.0
                        ? Icons.check_circle
                        : Icons.cancel;
                  } else if (isAi) {
                    statusColor = const Color(0xFFF59E0B);
                    statusText = 'AI reviewed';
                    statusIcon = Icons.psychology;
                  } else {
                    statusColor = Colors.blueGrey;
                    statusText = 'Not graded';
                    statusIcon = Icons.remove_circle_outline;
                  }

                  // Section badalne par heading (Speaking / Writing / Reading / Listening)
                  final prevSection = index > 0
                      ? ((reviewList[index - 1] as Map)['section_type']
                              ?.toString() ??
                          '')
                          .toLowerCase()
                      : '';
                  final showSectionHeader = index == 0 || prevSection != section;
                  final reviewCard = Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.55),
                        width: 1.5,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(statusIcon, size: 18, color: statusColor),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                statusText,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: statusColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Q${q['q_no'] ?? index + 1}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: AppTheme.primaryText(context),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceBg(context),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                typeLabel,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppTheme.secondaryText(context),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (displayBand > 0) ...[
                              const Spacer(),
                              Text(
                                '$_scoreWord ${_fmtBand(displayBand)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: statusColor,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _stripTaskPrefix(rawQuestionText),
                          style: TextStyle(
                            fontSize: 13,
                            color: AppTheme.primaryText(context),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Divider(height: 1),
                        const SizedBox(height: 8),
                        if (isSpeaking && hasAudio)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: OutlinedButton.icon(
                              onPressed: () => _toggleReviewAudio(audioUrl!),
                              icon: Icon(
                                isThisPlaying ? Icons.pause : Icons.play_arrow,
                                size: 18,
                              ),
                              label: Text(
                                isThisPlaying
                                    ? 'Pause my response'
                                    : 'Play my response',
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF0066F5),
                                side: const BorderSide(color: Color(0xFFBFDBFE)),
                              ),
                            ),
                          )
                        else
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (isSpeaking) ...[
                                Icon(
                                  Icons.mic,
                                  size: 14,
                                  color: Colors.pink.shade400,
                                ),
                                const SizedBox(width: 6),
                              ],
                              Expanded(
                                child: Text(
                                  section == 'writing'
                                      ? 'Your essay'
                                      : 'Your answer: ${userAns.trim().isNotEmpty ? userAns : "Not answered"}',
                                  style: TextStyle(
                                    color: !isAi && hasGrade
                                        ? (isCorrect
                                            ? const Color(0xFF16A34A)
                                            : const Color(0xFFDC2626))
                                        : userAns.trim().isNotEmpty
                                            ? Colors.grey.shade700
                                            : Colors.red.shade400,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        // Writing long answers: collapsible body (Task 3 also expands this).
                        if (section == 'writing' &&
                            userAns.trim().isNotEmpty)
                          _ExpandableAnswerText(
                            text: userAns,
                            accentColor: statusColor,
                          ),
                        if (isSpeaking &&
                            speakingFb != null &&
                            (speakingFb['transcribed_text']?.toString() ?? '')
                                .trim()
                                .isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Transcript: ${speakingFb['transcribed_text']}',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTheme.secondaryText(context),
                              height: 1.35,
                            ),
                          ),
                        ],
                        if (isSpeaking &&
                            speakingFb != null &&
                            speakingBand > 0) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              _criteriaChip(
                                context,
                                'Fluency',
                                _parseDouble(
                                    speakingFb['fluency_coherence_score']),
                              ),
                              _criteriaChip(
                                context,
                                'Lexical',
                                _parseDouble(
                                    speakingFb['lexical_resource_score']),
                              ),
                              _criteriaChip(
                                context,
                                'Grammar',
                                _parseDouble(
                                    speakingFb['grammatical_range_score']),
                              ),
                            ],
                          ),
                          if ((speakingFb['pronunciation_feedback']
                                      ?.toString() ??
                                  '')
                              .trim()
                              .isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Pronunciation: ${speakingFb['pronunciation_feedback']}',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.secondaryText(context),
                              ),
                            ),
                          ],
                        ],
                        if (!isAi && q['correct_answer'] != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Correct: ${_formatCorrectAnswer(q['correct_answer'])}',
                            style: const TextStyle(color: Colors.green, fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ],
                        if (isSpeaking &&
                            speakingFb != null &&
                            (speakingFb['improvement_tips']?.toString() ?? '')
                                .trim()
                                .isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            speakingFb['improvement_tips'].toString(),
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.blue.shade700,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ] else if (!isSpeaking &&
                            q['ai_feedback_per_question'] != null) ...[
                          const SizedBox(height: 8),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFBFDBFE),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  section == 'writing'
                                      ? 'AI feedback & improvements'
                                      : 'AI feedback',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.blue.shade800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                if (section == 'writing' &&
                                    writingFb != null &&
                                    writingBand > 0) ...[
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      _criteriaChip(context, 'Task',
                                          _parseDouble(writingFb['task_response_score'])),
                                      _criteriaChip(context, 'Coherence',
                                          _parseDouble(writingFb['coherence_cohesion_score'])),
                                      _criteriaChip(context, 'Lexical',
                                          _parseDouble(writingFb['lexical_resource_score'])),
                                      _criteriaChip(context, 'Grammar',
                                          _parseDouble(writingFb['grammatical_range_score'])),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                ],
                                Text(
                                  section == 'writing'
                                      ? _writingFeedbackText(
                                          writingFb, q['ai_feedback_per_question'])
                                      : q['ai_feedback_per_question'].toString(),
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.4,
                                    color: Colors.blue.shade700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                  if (!showSectionHeader) return reviewCard;
                  final headerTitle = section.isEmpty
                      ? 'Questions'
                      : '${section[0].toUpperCase()}${section.substring(1)}';
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(top: index == 0 ? 0 : 10, bottom: 8),
                        child: Text(
                          headerTitle,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: AppTheme.primaryText(context),
                          ),
                        ),
                      ),
                      reviewCard,
                    ],
                  );
                },
              ),
            ],
            const SizedBox(height: 30),
            _buildActionButtons(context, retakeLabel: 'Retake'),
          ],
        ),
      ),
    );
  }

  void _goHome(BuildContext context) {
    if (widget.onHomePressed != null) {
      widget.onHomePressed!();
      return;
    }
    Navigator.of(context).pushNamedAndRemoveUntil('/home', (route) => false);
  }

  Widget _buildActionButtons(BuildContext context, {required String retakeLabel}) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: widget.onRetake,
                  icon: Icon(
                    Icons.refresh,
                    color: AppTheme.primaryText(context),
                    size: 18,
                  ),
                  label: Text(
                    retakeLabel,
                    style: TextStyle(
                      color: AppTheme.primaryText(context),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: AppTheme.borderColor(context)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    backgroundColor: AppTheme.cardBg(context),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: widget.onAllTestsPressed,
                  icon: const Icon(Icons.grid_view, color: Colors.white, size: 18),
                  label: const Text(
                    'All Tests',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0066F5),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton.icon(
            onPressed: () => _goHome(context),
            icon: const Icon(Icons.home_rounded, color: Colors.white, size: 20),
            label: const Text(
              'Go to Home',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.brandBlue,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _criteriaChip(BuildContext context, String label, double band) {
    final text = band > 0 ? '$label ${_fmtBand(band)}' : label;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg(context),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.borderColor(context)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: AppTheme.primaryText(context),
        ),
      ),
    );
  }

  Widget _buildScoreStat(String value, String label) {
    return Column(
      children: [
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 12)),
      ],
    );
  }

  Widget _buildBreakdownRow(String title, double progressValue, String percentage, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: const TextStyle(color: Colors.grey, fontSize: 13)),
              Text(percentage, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: color)),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: progressValue.clamp(0.0, 1.0),
            minHeight: 6,
            borderRadius: BorderRadius.circular(10),
            backgroundColor: const Color(0xFFF1F5F9),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ],
      ),
    );
  }
}

/// Collapsible body for long writing responses on the results screen.
class _ExpandableAnswerText extends StatefulWidget {
  final String text;
  final Color accentColor;

  const _ExpandableAnswerText({
    required this.text,
    required this.accentColor,
  });

  @override
  State<_ExpandableAnswerText> createState() => _ExpandableAnswerTextState();
}

class _ExpandableAnswerTextState extends State<_ExpandableAnswerText> {
  bool _expanded = false;
  static const int _collapseThreshold = 220;

  @override
  Widget build(BuildContext context) {
    final long = widget.text.length > _collapseThreshold;
    final shown = !_expanded && long
        ? '${widget.text.substring(0, _collapseThreshold).trimRight()}…'
        : widget.text;

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.surfaceBg(context),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.borderColor(context)),
            ),
            child: Text(
              shown,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: AppTheme.primaryText(context),
              ),
            ),
          ),
          if (long)
            TextButton(
              onPressed: () => setState(() => _expanded = !_expanded),
              style: TextButton.styleFrom(
                foregroundColor: widget.accentColor,
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
              child: Text(_expanded ? 'Show less' : 'Show full answer'),
            ),
        ],
      ),
    );
  }
}
