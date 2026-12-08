import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:frontend/core/database/local_db.dart';
import 'package:frontend/core/services/api_service.dart';
import 'package:frontend/core/services/connectivity_service.dart';
import 'package:frontend/core/services/offline_audio_cache.dart';
import 'package:frontend/data/models/mock_test_model.dart';

class OfflinePackProgress {
  final String phase;
  final int testsDone;
  final int testsTotal;
  final int audioDone;
  final int audioTotal;
  final String? currentTitle;
  final String message;

  const OfflinePackProgress({
    required this.phase,
    required this.testsDone,
    required this.testsTotal,
    this.audioDone = 0,
    this.audioTotal = 0,
    this.currentTitle,
    required this.message,
  });

  double get fraction {
    if (testsTotal <= 0) return 0;
    final testPart = testsDone / testsTotal;
    if (audioTotal <= 0) return testPart.clamp(0.0, 1.0);
    final audioPart = audioDone / audioTotal;
    return ((testPart * 0.75) + (audioPart * 0.25)).clamp(0.0, 1.0);
  }
}

class OfflinePackResult {
  final bool success;
  final int cachedTests;
  final int audioFiles;
  final List<String> failedTestIds;
  final String? error;

  const OfflinePackResult({
    required this.success,
    required this.cachedTests,
    required this.audioFiles,
    required this.failedTestIds,
    this.error,
  });
}

/// Prefetches mock dashboard runtimes + listening audio for rural offline use.
class OfflinePackService {
  OfflinePackService._();
  static final OfflinePackService instance = OfflinePackService._();

  bool _downloading = false;
  bool get isDownloading => _downloading;

  Future<OfflinePackResult> downloadPack({
    required String examType,
    required List<MockTest> mocks,
    void Function(OfflinePackProgress)? onProgress,
  }) async {
    if (_downloading) {
      return const OfflinePackResult(
        success: false,
        cachedTests: 0,
        audioFiles: 0,
        failedTestIds: [],
        error: 'A pack download is already in progress.',
      );
    }

    final online = await ConnectivityService.instance.checkOnline();
    if (!online) {
      return const OfflinePackResult(
        success: false,
        cachedTests: 0,
        audioFiles: 0,
        failedTestIds: [],
        error: 'Connect to the internet to download mocks for offline use.',
      );
    }

    final unlocked = mocks
        .where((m) => m.id.isNotEmpty)
        .toList(growable: false);
    if (unlocked.isEmpty) {
      return const OfflinePackResult(
        success: false,
        cachedTests: 0,
        audioFiles: 0,
        failedTestIds: [],
        error: 'No unlockable mocks to download.',
      );
    }

    _downloading = true;
    final failedIds = <String>[];
    final cachedIds = <String>[];
    var audioSaved = 0;

    try {
      onProgress?.call(OfflinePackProgress(
        phase: 'dashboard',
        testsDone: 0,
        testsTotal: unlocked.length,
        message: 'Saving mock list…',
      ));

      // Refresh dashboard cache for this exam track from current list.
      await LocalDb.instance.cacheMockDashboard(
        examType: examType,
        items: unlocked.map(_mockToDashboardJson).toList(),
      );

      await LocalDb.instance.saveOfflinePackMeta(
        examType: examType,
        testIds: unlocked.map((m) => m.id).toList(),
        cachedCount: 0,
        audioCount: 0,
        status: 'downloading',
      );

      for (var i = 0; i < unlocked.length; i++) {
        final mock = unlocked[i];
        onProgress?.call(OfflinePackProgress(
          phase: 'runtime',
          testsDone: i,
          testsTotal: unlocked.length,
          currentTitle: mock.title,
          message: 'Downloading “${mock.title}” (${i + 1}/${unlocked.length})…',
        ));

        try {
          final response = await ApiService.get(
            '/content/test/${mock.id}/runtime?offline_keys=true',
          );
          if (response.statusCode != 200) {
            failedIds.add(mock.id);
            debugPrint(
              '[OfflinePack] runtime HTTP ${response.statusCode} for ${mock.id}',
            );
            continue;
          }
          final body = jsonDecode(response.body);
          if (body is! Map || body['success'] != true || body['data'] is! Map) {
            failedIds.add(mock.id);
            continue;
          }
          final data = Map<String, dynamic>.from(body['data'] as Map);
          await LocalDb.instance.cacheTestRuntime(
            testId: mock.id,
            title: mock.title,
            durationMinutes: mock.totalDuration,
            payload: data,
          );
          cachedIds.add(mock.id);

          onProgress?.call(OfflinePackProgress(
            phase: 'audio',
            testsDone: i,
            testsTotal: unlocked.length,
            currentTitle: mock.title,
            message: 'Caching audio for “${mock.title}”…',
          ));

          final audioResult = await OfflineAudioCache.cacheFromRuntimePayload(
            testId: mock.id,
            payload: data,
            onProgress: (ap) {
              onProgress?.call(OfflinePackProgress(
                phase: 'audio',
                testsDone: i,
                testsTotal: unlocked.length,
                audioDone: ap.done,
                audioTotal: ap.total,
                currentTitle: mock.title,
                message: ap.total > 0
                    ? 'Audio ${ap.done}/${ap.total} — ${mock.title}'
                    : 'Caching audio for “${mock.title}”…',
              ));
            },
          );
          audioSaved += audioResult.downloaded + audioResult.skipped;
        } catch (e) {
          failedIds.add(mock.id);
          debugPrint('[OfflinePack] failed ${mock.id}: $e');
        }
      }

      final ok = cachedIds.isNotEmpty;
      await LocalDb.instance.saveOfflinePackMeta(
        examType: examType,
        testIds: cachedIds,
        cachedCount: cachedIds.length,
        audioCount: audioSaved,
        status: ok
            ? (failedIds.isEmpty ? 'ready' : 'partial')
            : 'failed',
        lastError: failedIds.isEmpty
            ? null
            : '${failedIds.length} mock(s) failed to download',
      );

      onProgress?.call(OfflinePackProgress(
        phase: 'done',
        testsDone: cachedIds.length,
        testsTotal: unlocked.length,
        audioDone: audioSaved,
        audioTotal: audioSaved,
        message: ok
            ? 'Offline pack ready: ${cachedIds.length} test(s)'
            : 'Could not download any mocks',
      ));

      return OfflinePackResult(
        success: ok,
        cachedTests: cachedIds.length,
        audioFiles: audioSaved,
        failedTestIds: failedIds,
        error: ok
            ? null
            : 'Could not download mock runtimes. Check your connection and plan access.',
      );
    } catch (e) {
      await LocalDb.instance.saveOfflinePackMeta(
        examType: examType,
        testIds: cachedIds,
        cachedCount: cachedIds.length,
        audioCount: audioSaved,
        status: 'failed',
        lastError: e.toString(),
      );
      return OfflinePackResult(
        success: false,
        cachedTests: cachedIds.length,
        audioFiles: audioSaved,
        failedTestIds: failedIds,
        error: e.toString(),
      );
    } finally {
      _downloading = false;
    }
  }

  Map<String, dynamic> _mockToDashboardJson(MockTest m) {
    return {
      'id': m.id,
      'display_id': m.displayId,
      'title': m.title,
      'exam_type': m.examType,
      'test_category': m.testCategory,
      'difficulty_level': m.difficultyLevel,
      'total_duration': m.totalDuration,
      'min_required_band': m.minRequiredBand,
      'total_questions': m.totalQuestions,
      'sub_question_type_indicators': m.subQuestionTypeIndicators,
      'cta': m.cta,
      'is_premium': m.isPremium,
      if (m.lastAttemptId != null)
        'last_attempt': {
          'id': m.lastAttemptId,
          'overall_band_score': m.lastAttemptScore,
          'status': m.lastAttemptStatus,
        },
    };
  }
}
