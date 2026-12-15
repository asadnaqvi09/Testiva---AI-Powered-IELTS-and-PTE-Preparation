import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:frontend/core/database/local_db.dart';
import 'package:frontend/core/services/api_service.dart';
import 'package:frontend/core/services/connectivity_service.dart';
import 'package:frontend/core/services/offline_audio_cache.dart';
import 'package:frontend/data/models/mock_test_model.dart';

enum OfflineDownloadState {
  idle,
  queued,
  downloading,
  paused,
  ready,
  failed,
  cancelled,
}

class OfflineDownloadJob {
  final String testId;
  final String title;
  final String examType;
  final int durationMinutes;
  final OfflineDownloadState state;
  final double progress;
  final String message;
  final String? error;

  const OfflineDownloadJob({
    required this.testId,
    required this.title,
    required this.examType,
    this.durationMinutes = 60,
    required this.state,
    this.progress = 0,
    this.message = '',
    this.error,
  });

  OfflineDownloadJob copyWith({
    String? title,
    String? examType,
    int? durationMinutes,
    OfflineDownloadState? state,
    double? progress,
    String? message,
    String? error,
    bool clearError = false,
  }) {
    return OfflineDownloadJob(
      testId: testId,
      title: title ?? this.title,
      examType: examType ?? this.examType,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      state: state ?? this.state,
      progress: progress ?? this.progress,
      message: message ?? this.message,
      error: clearError ? null : (error ?? this.error),
    );
  }

  bool get isDownloaded => state == OfflineDownloadState.ready;
  bool get isActive =>
      state == OfflineDownloadState.downloading ||
      state == OfflineDownloadState.queued ||
      state == OfflineDownloadState.paused;
}

/// Per-test offline download queue with start / pause / resume / cancel / delete.
class OfflineDownloadManager extends ChangeNotifier {
  OfflineDownloadManager._();
  static final OfflineDownloadManager instance = OfflineDownloadManager._();

  final Map<String, OfflineDownloadJob> _jobs = {};
  final List<String> _queue = [];
  String? _activeTestId;
  bool _pauseRequested = false;
  bool _cancelRequested = false;
  bool _initialized = false;
  bool _pumpRunning = false;

  Map<String, OfflineDownloadJob> get jobs => Map.unmodifiable(_jobs);

  OfflineDownloadJob? jobFor(String testId) => _jobs[testId];

  int get downloadedCount =>
      _jobs.values.where((j) => j.state == OfflineDownloadState.ready).length;

  int get availableCount =>
      _jobs.values.where((j) => j.state != OfflineDownloadState.ready).length;

  bool get hasActiveDownload =>
      _activeTestId != null ||
      _jobs.values.any(
        (j) =>
            j.state == OfflineDownloadState.downloading ||
            j.state == OfflineDownloadState.queued,
      );

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final rows = await LocalDb.instance.getAllOfflineDownloadJobs();
      for (final row in rows) {
        final id = row['test_id']?.toString() ?? '';
        if (id.isEmpty) continue;
        var status = row['status']?.toString() ?? 'idle';
        // Cold start: never leave a job stuck as downloading.
        if (status == 'downloading' || status == 'queued') {
          status = 'paused';
        }
        final state = _parseState(status);
        _jobs[id] = OfflineDownloadJob(
          testId: id,
          title: row['title']?.toString() ?? 'Mock Test',
          examType: row['exam_type']?.toString() ?? 'IELTS',
          state: state,
          progress: (row['progress'] as num?)?.toDouble() ?? 0,
          message: row['message']?.toString() ?? '',
          error: row['last_error']?.toString(),
        );
      }
    } catch (e) {
      debugPrint('[OfflineDownloadManager] init jobs: $e');
    }
    notifyListeners();
  }

  /// Merge unlockable mocks + LocalDb completeness into job map.
  Future<void> syncFromMocks(List<MockTest> mocks) async {
    await ensureInitialized();
    final unlockable =
        mocks.where((m) => m.id.isNotEmpty).toList(growable: false);

    for (final mock in unlockable) {
      final complete = await OfflineAudioCache.isTestFullyCached(mock.id);
      final existing = _jobs[mock.id];
      if (complete) {
        _jobs[mock.id] = OfflineDownloadJob(
          testId: mock.id,
          title: mock.title,
          examType: mock.examType,
          durationMinutes: mock.totalDuration,
          state: OfflineDownloadState.ready,
          progress: 1,
          message: 'Ready offline',
        );
        unawaited(_persistJob(_jobs[mock.id]!));
        continue;
      }

      if (existing == null) {
        _jobs[mock.id] = OfflineDownloadJob(
          testId: mock.id,
          title: mock.title,
          examType: mock.examType,
          durationMinutes: mock.totalDuration,
          state: OfflineDownloadState.idle,
          message: 'Available for download',
        );
      } else if (existing.state == OfflineDownloadState.ready) {
        // Was ready but audio/runtime incomplete now.
        _jobs[mock.id] = existing.copyWith(
          title: mock.title,
          examType: mock.examType,
          durationMinutes: mock.totalDuration,
          state: OfflineDownloadState.idle,
          progress: 0,
          message: 'Available for download',
          clearError: true,
        );
      } else {
        _jobs[mock.id] = existing.copyWith(
          title: mock.title,
          examType: mock.examType,
          durationMinutes: mock.totalDuration,
        );
      }
    }

    // Do not remove jobs missing from [mocks] — the caller may pass a
    // filter slice (IELTS-only). Deletion is explicit via deleteDownloaded.
    notifyListeners();
  }

  Future<void> refreshCompleteness() async {
    for (final id in _jobs.keys.toList()) {
      final job = _jobs[id]!;
      if (job.state == OfflineDownloadState.downloading ||
          job.state == OfflineDownloadState.queued ||
          job.state == OfflineDownloadState.paused) {
        continue;
      }
      final complete = await OfflineAudioCache.isTestFullyCached(id);
      if (complete && job.state != OfflineDownloadState.ready) {
        _jobs[id] = job.copyWith(
          state: OfflineDownloadState.ready,
          progress: 1,
          message: 'Ready offline',
          clearError: true,
        );
        unawaited(_persistJob(_jobs[id]!));
      } else if (!complete && job.state == OfflineDownloadState.ready) {
        _jobs[id] = job.copyWith(
          state: OfflineDownloadState.idle,
          progress: 0,
          message: 'Available for download',
        );
        unawaited(_persistJob(_jobs[id]!));
      }
    }
    notifyListeners();
  }

  Set<String> get readyIds => _jobs.entries
      .where((e) => e.value.state == OfflineDownloadState.ready)
      .map((e) => e.key)
      .toSet();

  Future<void> start(String testId) async {
    await ensureInitialized();
    final job = _jobs[testId];
    if (job == null) return;
    if (job.state == OfflineDownloadState.ready) return;
    if (job.state == OfflineDownloadState.downloading ||
        job.state == OfflineDownloadState.queued) {
      return;
    }

    final online = await ConnectivityService.instance.checkOnline();
    if (!online) {
      _jobs[testId] = job.copyWith(
        state: OfflineDownloadState.failed,
        message: 'Connect to download',
        error: 'Connect to the internet to download this mock.',
      );
      await _persistJob(_jobs[testId]!);
      notifyListeners();
      return;
    }

    if (!_queue.contains(testId)) {
      _queue.add(testId);
    }
    _jobs[testId] = job.copyWith(
      state: OfflineDownloadState.queued,
      message: 'Queued…',
      clearError: true,
    );
    await _persistJob(_jobs[testId]!);
    notifyListeners();
    unawaited(_pumpQueue());
  }

  Future<void> pause(String testId) async {
    final job = _jobs[testId];
    if (job == null) return;
    if (job.state == OfflineDownloadState.downloading &&
        _activeTestId == testId) {
      _pauseRequested = true;
      _jobs[testId] = job.copyWith(message: 'Pausing…');
      notifyListeners();
      return;
    }
    if (job.state == OfflineDownloadState.queued) {
      _queue.remove(testId);
      _jobs[testId] = job.copyWith(
        state: OfflineDownloadState.paused,
        message: 'Paused',
      );
      await _persistJob(_jobs[testId]!);
      notifyListeners();
    }
  }

  Future<void> resume(String testId) async {
    final job = _jobs[testId];
    if (job == null) return;
    if (job.state != OfflineDownloadState.paused &&
        job.state != OfflineDownloadState.failed &&
        job.state != OfflineDownloadState.cancelled) {
      return;
    }
    await start(testId);
  }

  Future<void> cancel(String testId) async {
    final job = _jobs[testId];
    if (job == null) return;

    if (job.state == OfflineDownloadState.queued) {
      _queue.remove(testId);
      await LocalDb.instance.deleteOfflineTest(testId);
      _jobs[testId] = job.copyWith(
        state: OfflineDownloadState.cancelled,
        progress: 0,
        message: 'Cancelled',
        clearError: true,
      );
      await _persistJob(_jobs[testId]!);
      notifyListeners();
      return;
    }

    if (job.state == OfflineDownloadState.downloading &&
        _activeTestId == testId) {
      _cancelRequested = true;
      _pauseRequested = false;
      _jobs[testId] = job.copyWith(message: 'Cancelling…');
      notifyListeners();
      return;
    }

    if (job.state == OfflineDownloadState.paused ||
        job.state == OfflineDownloadState.failed) {
      await LocalDb.instance.deleteOfflineTest(testId);
      _jobs[testId] = job.copyWith(
        state: OfflineDownloadState.cancelled,
        progress: 0,
        message: 'Cancelled',
        clearError: true,
      );
      await _persistJob(_jobs[testId]!);
      notifyListeners();
    }
  }

  Future<void> deleteDownloaded(String testId) async {
    final job = _jobs[testId];
    await LocalDb.instance.deleteOfflineTest(testId);
    if (job != null) {
      _jobs[testId] = job.copyWith(
        state: OfflineDownloadState.idle,
        progress: 0,
        message: 'Available for download',
        clearError: true,
      );
      await _persistJob(_jobs[testId]!);
    } else {
      await LocalDb.instance.deleteOfflineDownloadJob(testId);
    }
    notifyListeners();
  }

  Future<void> _pumpQueue() async {
    if (_pumpRunning) return;
    _pumpRunning = true;
    try {
      while (_queue.isNotEmpty) {
        final nextId = _queue.removeAt(0);
        final job = _jobs[nextId];
        if (job == null) continue;
        if (job.state == OfflineDownloadState.ready) continue;
        await _runDownload(nextId);
      }
    } finally {
      _pumpRunning = false;
    }
  }

  Future<void> _runDownload(String testId) async {
    final job = _jobs[testId];
    if (job == null) return;

    _activeTestId = testId;
    _pauseRequested = false;
    _cancelRequested = false;

    _jobs[testId] = job.copyWith(
      state: OfflineDownloadState.downloading,
      message: 'Downloading…',
      progress: job.progress > 0 ? job.progress : 0.02,
      clearError: true,
    );
    await _persistJob(_jobs[testId]!);
    notifyListeners();

    try {
      final online = await ConnectivityService.instance.checkOnline();
      if (!online) {
        throw Exception('Connect to the internet to download this mock.');
      }

      if (!await _checkpoint(testId)) return;

      _updateProgress(testId, 0.08, 'Fetching test content…');
      final response = await ApiService.get(
        '/content/test/$testId/runtime?offline_keys=true',
      );
      if (!await _checkpoint(testId)) return;

      if (response.statusCode != 200) {
        throw Exception('Server error (${response.statusCode})');
      }
      final body = jsonDecode(response.body);
      if (body is! Map || body['success'] != true || body['data'] is! Map) {
        throw Exception('Invalid test payload');
      }
      final data = Map<String, dynamic>.from(body['data'] as Map);
      final current = _jobs[testId]!;
      await LocalDb.instance.cacheTestRuntime(
        testId: testId,
        title: current.title,
        durationMinutes: current.durationMinutes,
        payload: data,
      );

      if (!await _checkpoint(testId)) return;

      _updateProgress(testId, 0.35, 'Caching listening audio…');
      final audioResult = await OfflineAudioCache.cacheFromRuntimePayload(
        testId: testId,
        payload: data,
        shouldContinue: () async => _checkpoint(testId),
        onProgress: (ap) {
          if (ap.total <= 0) return;
          final frac = 0.35 + (0.6 * (ap.done / ap.total));
          _updateProgress(
            testId,
            frac.clamp(0.0, 0.95),
            'Audio ${ap.done}/${ap.total}',
          );
        },
      );

      // Pause/cancel already applied inside checkpoints during audio loop.
      final afterAudio = _jobs[testId]?.state;
      if (afterAudio == OfflineDownloadState.paused ||
          afterAudio == OfflineDownloadState.cancelled) {
        return;
      }

      if (!await _checkpoint(testId)) return;

      final complete = await OfflineAudioCache.isTestFullyCached(testId);
      if (!complete) {
        if (audioResult.failed > 0) {
          throw Exception(
            'Some audio files failed (${audioResult.failed}). Try again.',
          );
        }
        throw Exception('Download incomplete. Resume to finish.');
      }

      _jobs[testId] = _jobs[testId]!.copyWith(
        state: OfflineDownloadState.ready,
        progress: 1,
        message: 'Ready offline',
        clearError: true,
      );
      await _persistJob(_jobs[testId]!);
      notifyListeners();
    } catch (e) {
      final already = _jobs[testId]?.state;
      if (already == OfflineDownloadState.paused ||
          already == OfflineDownloadState.cancelled) {
        return;
      }
      if (_cancelRequested) {
        await LocalDb.instance.deleteOfflineTest(testId);
        _jobs[testId] = (_jobs[testId] ?? job).copyWith(
          state: OfflineDownloadState.cancelled,
          progress: 0,
          message: 'Cancelled',
          clearError: true,
        );
      } else if (_pauseRequested) {
        _jobs[testId] = (_jobs[testId] ?? job).copyWith(
          state: OfflineDownloadState.paused,
          message: 'Paused',
        );
      } else {
        debugPrint('[OfflineDownloadManager] $testId failed: $e');
        _jobs[testId] = (_jobs[testId] ?? job).copyWith(
          state: OfflineDownloadState.failed,
          message: 'Download failed',
          error: e.toString(),
        );
      }
      await _persistJob(_jobs[testId]!);
      notifyListeners();
    } finally {
      _activeTestId = null;
      _pauseRequested = false;
      _cancelRequested = false;
    }
  }

  /// Returns false when pause/cancel handled (caller should stop).
  Future<bool> _checkpoint(String testId) async {
    if (_cancelRequested) {
      await LocalDb.instance.deleteOfflineTest(testId);
      final job = _jobs[testId];
      if (job != null) {
        _jobs[testId] = job.copyWith(
          state: OfflineDownloadState.cancelled,
          progress: 0,
          message: 'Cancelled',
          clearError: true,
        );
        await _persistJob(_jobs[testId]!);
        notifyListeners();
      }
      return false;
    }
    if (_pauseRequested) {
      final job = _jobs[testId];
      if (job != null) {
        _jobs[testId] = job.copyWith(
          state: OfflineDownloadState.paused,
          message: 'Paused',
        );
        await _persistJob(_jobs[testId]!);
        notifyListeners();
      }
      return false;
    }
    return true;
  }

  void _updateProgress(String testId, double progress, String message) {
    if (_pauseRequested || _cancelRequested) return;
    final job = _jobs[testId];
    if (job == null || job.state != OfflineDownloadState.downloading) return;
    _jobs[testId] = job.copyWith(
      progress: progress.clamp(0.0, 1.0),
      message: message,
      state: OfflineDownloadState.downloading,
    );
    notifyListeners();
    unawaited(_persistJob(_jobs[testId]!));
  }

  Future<void> _persistJob(OfflineDownloadJob job) async {
    try {
      await LocalDb.instance.upsertOfflineDownloadJob(
        testId: job.testId,
        title: job.title,
        examType: job.examType,
        status: _stateToString(job.state),
        progress: job.progress,
        message: job.message,
        lastError: job.error,
      );
    } catch (e) {
      debugPrint('[OfflineDownloadManager] persist: $e');
    }
  }

  static OfflineDownloadState _parseState(String raw) {
    switch (raw) {
      case 'queued':
        return OfflineDownloadState.queued;
      case 'downloading':
        return OfflineDownloadState.downloading;
      case 'paused':
        return OfflineDownloadState.paused;
      case 'ready':
        return OfflineDownloadState.ready;
      case 'failed':
        return OfflineDownloadState.failed;
      case 'cancelled':
        return OfflineDownloadState.cancelled;
      default:
        return OfflineDownloadState.idle;
    }
  }

  static String _stateToString(OfflineDownloadState state) {
    switch (state) {
      case OfflineDownloadState.idle:
        return 'idle';
      case OfflineDownloadState.queued:
        return 'queued';
      case OfflineDownloadState.downloading:
        return 'downloading';
      case OfflineDownloadState.paused:
        return 'paused';
      case OfflineDownloadState.ready:
        return 'ready';
      case OfflineDownloadState.failed:
        return 'failed';
      case OfflineDownloadState.cancelled:
        return 'cancelled';
    }
  }
}
