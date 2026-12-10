import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:frontend/core/database/local_db.dart';
import 'package:frontend/core/services/api_service.dart';
import 'package:frontend/core/services/connectivity_service.dart';
import 'package:frontend/core/services/secure_session_store.dart';
import 'package:frontend/core/services/user_notifier.dart';

class OfflineSyncService {
  OfflineSyncService._();
  static final OfflineSyncService instance = OfflineSyncService._();

  bool _syncing = false;
  VoidCallback? onSyncComplete;

  Future<void> initialize() async {
    ConnectivityService.instance.addListener(_onConnectivityChanged);
    if (ConnectivityService.instance.isOnline) {
      unawaited(syncPendingAttempts(includeFailed: true));
    }
  }

  void _onConnectivityChanged(bool isOnline) {
    if (isOnline) {
      unawaited(syncPendingAttempts(includeFailed: true));
    }
  }

  Future<int> syncPendingAttempts({bool includeFailed = false}) async {
    if (_syncing) return 0;
    if (!ConnectivityService.instance.isOnline) return 0;

    // Plan 5: don't mark failed when Wi‑Fi has no real API route
    final reachable = await ConnectivityService.instance.hasReachableApi();
    if (!reachable) {
      debugPrint('[OfflineSync] API not reachable — deferring sync');
      return 0;
    }

    final userId = UserNotifier.notifier.value['id']?.toString() ??
        await SecureSessionStore.instance.getSessionUserId();

    if (includeFailed) {
      await LocalDb.instance.resetFailedAttempts(userId: userId);
    }

    await _syncCommunityDrafts();

    // Re-link any uploaded-but-unresolved rows from prior releases
    unawaited(_resolveUploadedLimbo(userId: userId));

    final pending =
        await LocalDb.instance.getPendingAttempts(userId: userId);
    if (pending.isEmpty) return 0;

    _syncing = true;
    var uploaded = 0;

    try {
      for (final row in pending) {
        final localId = row['local_id'] as String;
        final payload =
            jsonDecode(row['payload_json'] as String) as Map<String, dynamic>;

        try {
          final prepared = await _preparePayloadForUpload(payload);
          await LocalDb.instance.updateOfflineAttemptPayload(
            localId: localId,
            payload: prepared,
          );

          final body = Map<String, dynamic>.from(prepared)..['is_offline'] = true;
          final response =
              await ApiService.post('/progress/submit-test', body);
          if (response.statusCode == 202 ||
              response.statusCode == 201 ||
              response.statusCode == 200) {
            final resData = jsonDecode(response.body) as Map<String, dynamic>;
            if (resData['success'] == true) {
              final dataMap = resData['data'] is Map
                  ? Map<String, dynamic>.from(resData['data'] as Map)
                  : <String, dynamic>{};
              final jobId = dataMap['job_id']?.toString();
              await LocalDb.instance.markAttemptUploaded(
                localId,
                syncJobId: jobId,
              );
              uploaded++;

              final attemptId = (dataMap['attempt_id'] ?? dataMap['attemptId'])
                  ?.toString();
              if (attemptId != null &&
                  attemptId.isNotEmpty &&
                  attemptId != 'null') {
                await LocalDb.instance.markAttemptSynced(
                  localId: localId,
                  serverAttemptId: attemptId,
                );
              } else {
                unawaited(_resolveServerAttemptId(
                  localId: localId,
                  testId: row['test_id'] as String,
                  clientStartedAt: row['client_started_at'] as String,
                ));
              }
            } else {
              debugPrint(
                '[OfflineSync] code=${resData['error']?['code'] ?? 'SYNC_REJECTED'} retryable=true',
              );
              await LocalDb.instance.markAttemptFailed(localId);
            }
          } else {
            debugPrint(
              '[OfflineSync] code=HTTP_${response.statusCode} retryable=true',
            );
            await LocalDb.instance.markAttemptFailed(localId);
          }
        } catch (e) {
          debugPrint(
            '[OfflineSync] code=SYNC_ITEM_ERROR retryable=true msg=$e',
          );
          await LocalDb.instance.markAttemptFailed(localId);
        }
      }
    } finally {
      _syncing = false;
      if (uploaded > 0) {
        onSyncComplete?.call();
      }
    }

    return uploaded;
  }

  Future<Map<String, dynamic>> _preparePayloadForUpload(
    Map<String, dynamic> payload,
  ) async {
    final responses = payload['responses'];
    if (responses is! List) return payload;

    final nextResponses = <Map<String, dynamic>>[];
    for (final raw in responses) {
      if (raw is! Map) continue;
      final resp = Map<String, dynamic>.from(raw);
      final existingUrl = resp['audio_response_url']?.toString() ?? '';
      final localPath = resp['local_audio_path']?.toString() ?? '';

      if (existingUrl.isEmpty && localPath.isNotEmpty) {
        final file = File(localPath);
        if (!file.existsSync()) {
          throw StateError(
            'Speaking audio missing on device: $localPath',
          );
        }
        final url = await ApiService.uploadSpeakingAudio(localPath);
        if (url == null || url.isEmpty) {
          throw StateError(
            'Speaking audio upload failed for $localPath',
          );
        }
        resp['audio_response_url'] = url;
      }

      resp.remove('local_audio_path');
      nextResponses.add(resp);
    }

    return {
      ...payload,
      'responses': nextResponses,
    };
  }

  Future<int> retryFailedAttempts() async {
    return syncPendingAttempts(includeFailed: true);
  }

  /// Normalize ISO timestamps for fuzzy match (timezone / ms differences).
  static String _stampKey(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    final normalized = raw.replaceFirst(' ', 'T').replaceAll('Z', '');
    final plus = normalized.indexOf('+');
    final cut = plus > 0 ? normalized.substring(0, plus) : normalized;
    return cut.length >= 19 ? cut.substring(0, 19) : cut;
  }

  Future<void> _resolveUploadedLimbo({String? userId}) async {
    final rows =
        await LocalDb.instance.getUploadedUnresolvedAttempts(userId: userId);
    for (final row in rows) {
      unawaited(_resolveServerAttemptId(
        localId: row['local_id'] as String,
        testId: row['test_id'] as String,
        clientStartedAt: row['client_started_at'] as String,
      ));
    }
  }

  Future<void> _resolveServerAttemptId({
    required String localId,
    required String testId,
    required String clientStartedAt,
  }) async {
    final want = _stampKey(clientStartedAt);
    for (var i = 0; i < 18; i++) {
      if (i > 0) {
        await Future<void>.delayed(const Duration(seconds: 4));
      }
      if (!ConnectivityService.instance.isOnline) return;

      try {
        List? results;
        for (final path in ['/user/results', '/progress/my-attempts']) {
          final response = await ApiService.get(path);
          if (response.statusCode != 200) continue;
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          if (body['success'] != true) continue;
          results = body['data'] as List? ?? [];
          break;
        }
        if (results == null) continue;

        for (final item in results) {
          final map = item as Map<String, dynamic>;
          if (map['test_id']?.toString() != testId) continue;

          final started = map['client_started_at']?.toString() ??
              map['created_at']?.toString();
          final got = _stampKey(started);
          if (want.isNotEmpty && got.isNotEmpty && want == got) {
            final attemptId = map['attempt_id']?.toString();
            if (attemptId != null && attemptId.isNotEmpty) {
              await LocalDb.instance.markAttemptSynced(
                localId: localId,
                serverAttemptId: attemptId,
              );
              onSyncComplete?.call();
              return;
            }
          }
        }
      } catch (e) {
        debugPrint('[OfflineSync] Resolve attempt id failed: $e');
      }
    }
  }

  Future<void> _syncCommunityDrafts() async {
    try {
      final drafts = await LocalDb.instance.getPendingCommunityDrafts();
      for (final row in drafts) {
        final localId = row['local_id'] as String;
        final payload =
            jsonDecode(row['payload_json'] as String) as Map<String, dynamic>;
        try {
          final response =
              await ApiService.post('/community/create-post', payload);
          if (response.statusCode == 201) {
            await LocalDb.instance.markCommunityDraftSynced(localId);
          }
        } catch (e) {
          debugPrint('[OfflineSync] community draft $localId failed: $e');
        }
      }
    } catch (e) {
      debugPrint('[OfflineSync] community drafts: $e');
    }
  }

  void dispose() {
    ConnectivityService.instance.removeListener(_onConnectivityChanged);
  }
}
