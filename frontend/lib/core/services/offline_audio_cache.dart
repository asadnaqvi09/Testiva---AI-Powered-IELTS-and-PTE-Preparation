import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:frontend/core/database/local_db.dart';

class AudioCacheProgress {
  final int done;
  final int total;
  final String? currentUrl;

  const AudioCacheProgress({
    required this.done,
    required this.total,
    this.currentUrl,
  });
}

class AudioCacheResult {
  final int downloaded;
  final int skipped;
  final int failed;

  const AudioCacheResult({
    required this.downloaded,
    required this.skipped,
    required this.failed,
  });

  int get attempted => downloaded + skipped + failed;
}

/// Downloads listening audio while online so offline mocks can play locally.
class OfflineAudioCache {
  OfflineAudioCache._();

  // clean and optimized code — collect unique http(s) audio URLs from runtime
  static Set<String> extractAudioUrls(Map<String, dynamic> payload) {
    final urls = <String>{};
    final sections = payload['sections'];
    if (sections is! List) return urls;
    for (final sec in sections) {
      if (sec is! Map) continue;
      final questions = sec['questions'];
      if (questions is! List) continue;
      for (final q in questions) {
        if (q is! Map) continue;
        final u = q['audio_url']?.toString() ?? '';
        if (u.startsWith('http://') || u.startsWith('https://')) {
          urls.add(u);
        }
      }
    }
    return urls;
  }

  /// True when runtime JSON exists and every listening audio URL is on disk.
  static Future<bool> isTestFullyCached(String testId) async {
    final runtime = await LocalDb.instance.getCachedTestRuntime(testId);
    if (runtime == null) return false;
    final data = runtime['data'];
    if (data is! Map) return false;
    final payload = Map<String, dynamic>.from(data);
    final urls = extractAudioUrls(payload);
    for (final url in urls) {
      final path = await LocalDb.instance.getCachedAudioPath(url);
      if (path == null || !File(path).existsSync()) return false;
    }
    return true;
  }

  /// Returns false from [shouldContinue] to stop between files (pause/cancel).
  static Future<AudioCacheResult> cacheFromRuntimePayload({
    required String testId,
    required Map<String, dynamic> payload,
    void Function(AudioCacheProgress)? onProgress,
    Future<bool> Function()? shouldContinue,
  }) async {
    final urls = extractAudioUrls(payload).toList();
    if (urls.isEmpty) {
      return const AudioCacheResult(downloaded: 0, skipped: 0, failed: 0);
    }

    Directory dir;
    try {
      dir = await getApplicationDocumentsDirectory();
    } catch (e) {
      debugPrint('[OfflineAudioCache] docs dir failed: $e');
      return AudioCacheResult(
        downloaded: 0,
        skipped: 0,
        failed: urls.length,
      );
    }
    final audioDir = Directory(p.join(dir.path, 'testiva_audio_cache'));
    if (!await audioDir.exists()) {
      await audioDir.create(recursive: true);
    }

    var downloaded = 0;
    var skipped = 0;
    var failed = 0;

    for (var i = 0; i < urls.length; i++) {
      if (shouldContinue != null && !await shouldContinue()) {
        break;
      }
      final url = urls[i];
      onProgress?.call(AudioCacheProgress(
        done: i,
        total: urls.length,
        currentUrl: url,
      ));
      try {
        final existing = await LocalDb.instance.getCachedAudioPath(url);
        if (existing != null && File(existing).existsSync()) {
          skipped++;
          continue;
        }

        final response = await http.get(Uri.parse(url));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          failed++;
          continue;
        }

        final ext = _extFromUrl(url);
        final hash = url.hashCode.toUnsigned(32).toRadixString(16);
        final filePath = p.join(audioDir.path, '${testId}_$hash$ext');
        await File(filePath).writeAsBytes(response.bodyBytes, flush: true);
        await LocalDb.instance.saveCachedAudio(
          remoteUrl: url,
          localPath: filePath,
          testId: testId,
        );
        downloaded++;
      } catch (e) {
        failed++;
        debugPrint('[OfflineAudioCache] skip $url: $e');
      }
    }

    onProgress?.call(AudioCacheProgress(
      done: downloaded + skipped + failed,
      total: urls.length,
    ));

    return AudioCacheResult(
      downloaded: downloaded,
      skipped: skipped,
      failed: failed,
    );
  }

  static Future<String?> resolvePlayableSource(String remoteUrl) async {
    final local = await LocalDb.instance.getCachedAudioPath(remoteUrl);
    if (local != null && File(local).existsSync()) return local;
    return null;
  }

  static String _extFromUrl(String url) {
    final path = Uri.tryParse(url)?.path ?? '';
    final ext = p.extension(path).toLowerCase();
    if (ext.length >= 2 && ext.length <= 5) return ext;
    return '.mp3';
  }
}
