import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:frontend/core/config/api_origin_resolver.dart';
import 'package:frontend/core/config/app_config.dart';
import 'package:frontend/core/services/secure_session_store.dart';
import 'package:frontend/core/services/user_notifier.dart';
import 'package:frontend/core/services/user_profile_cache.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ApiService {
  /// Resolved at startup via [ApiOriginResolver] (define / cache / mDNS / LAN / default).
  static String get baseUrl => AppConfig.apiBaseUrl;

  static String get socketBaseUrl => AppConfig.apiOrigin;

  static Future<void> setToken(String token) async {
    await SecureSessionStore.instance.setAccessToken(token);
  }

  static Future<void> setRefreshToken(String token) async {
    await SecureSessionStore.instance.setRefreshToken(token);
  }

  /// Backend login/google/refresh: `{ success, accessToken, refreshToken, user }`.
  /// Also accepts a nested `{ data: { ... } }` wrapper.
  static Map<String, dynamic> unwrapAuthPayload(Map<String, dynamic> resData) {
    if (resData['accessToken'] != null) return resData;
    final inner = resData['data'];
    if (inner is Map) return Map<String, dynamic>.from(inner);
    return resData;
  }

  static Map<String, dynamic> parseJsonObject(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw FormatException('Expected JSON object, got ${decoded.runtimeType}');
    }
    return Map<String, dynamic>.from(decoded);
  }

  static Map<String, dynamic> userFromAuthPayload(
    Map<String, dynamic> payload,
  ) {
    final raw = payload['user'];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return {};
  }


  static const _blockedPrefillEmails = {
    'freeuser@example.com',
    'premiumuser@example.com',
  };

  static bool isStudentPrefillEmail(String email) {
    final normalized = email.trim().toLowerCase();
    return normalized.isNotEmpty && !_blockedPrefillEmails.contains(normalized);
  }

  // This is a comment: password persistence DISABLED for production safety (demo code kept)
  static Future<void> saveStudentCredentials({
    required String email,
    required String password,
    String? role,
  }) async {
    // final normalized = email.trim().toLowerCase();
    // if (!isStudentPrefillEmail(normalized)) return;
    // if (role != null && role.toLowerCase() == 'admin') return;
    // if (password.isEmpty) return;
    // final prefs = await SharedPreferences.getInstance();
    // await prefs.setString(_savedEmailKey, normalized);
    // await prefs.setString(_savedPasswordKey, password);
    return;
  }

  static Future<({String email, String password})>
      loadStudentCredentials() async {
    // final prefs = await SharedPreferences.getInstance();
    // final email = (prefs.getString(_savedEmailKey) ?? '').trim().toLowerCase();
    // final password = prefs.getString(_savedPasswordKey) ?? '';
    // if (!isStudentPrefillEmail(email)) {
    //   return (email: '', password: '');
    // }
    // return (email: email, password: password);
    return (email: '', password: '');
  }

  static Future<void> persistAuthResponse(Map<String, dynamic> resData) async {
    final payload = unwrapAuthPayload(resData);
    final access = payload['accessToken']?.toString();
    final refresh = payload['refreshToken']?.toString();
    if (access != null && access.isNotEmpty) {
      await setToken(access);
    }
    if (refresh != null && refresh.isNotEmpty) {
      await setRefreshToken(refresh);
    }
    final user = userFromAuthPayload(payload);
    final uid = user['id']?.toString();
    if (uid != null && uid.isNotEmpty) {
      await SecureSessionStore.instance.setSessionUserId(uid);
    }
  }

  static Future<void> clearAuthSession() async {
    await SecureSessionStore.instance.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
    await prefs.remove('refresh_token');
    await prefs.remove('token');
    await prefs.remove('user_data');
    await prefs.remove('saved_password');
    await UserProfileCache.clear();
    UserNotifier.notifier.value = {};
  }

  static Future<void> clearToken() async {
    await clearAuthSession();
  }

  static Future<String?> getToken() async {
    return SecureSessionStore.instance.getAccessToken();
  }

  static Future<String?> getRefreshToken() async {
    return SecureSessionStore.instance.getRefreshToken();
  }

  static bool _isPublicAuthEndpoint(String endpoint) {
    return endpoint.startsWith('/auth/login') ||
        endpoint.startsWith('/auth/register') ||
        endpoint.startsWith('/auth/google') ||
        endpoint.startsWith('/auth/verify-otp') ||
        endpoint.startsWith('/auth/resend-otp') ||
        endpoint.startsWith('/auth/forgot-password') ||
        endpoint.startsWith('/auth/reset-password') ||
        endpoint.startsWith('/auth/refresh-token');
  }

  static Future<Map<String, String>> _getHeaders({String? endpoint}) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (endpoint != null && _isPublicAuthEndpoint(endpoint)) {
      return headers;
    }
    final token = await getToken();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  // Refresh tokens rotate, so concurrent 401s must share one refresh call.
  static Future<bool>? _refreshInFlight;
  // True only when the server explicitly rejected the refresh token (not a timeout / 5xx).
  static bool _refreshRejected = false;

  static Future<bool> _tryRefreshToken() =>
      _refreshInFlight ??= _doRefreshToken().whenComplete(() => _refreshInFlight = null);

  static Future<bool> _doRefreshToken() async {
    _refreshRejected = false;
    final refresh = await getRefreshToken();
    if (refresh == null || refresh.isEmpty) {
      _refreshRejected = true;
      return false;
    }
    try {
      final url = Uri.parse('$baseUrl/auth/refresh-token');
      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refreshToken': refresh}),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        _refreshRejected = response.statusCode == 401 || response.statusCode == 403;
        return false;
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (data['success'] != true) return false;
      unawaited(ApiOriginResolver.persistCurrentBase());
      await persistAuthResponse(data);
      return data['accessToken'] != null;
    } catch (_) {
      return false;
    }
  }

  /// Public wrapper for AuthGate cold-start.
  static Future<bool> tryRefreshPublic() => _tryRefreshToken();

  static Future<void> clearRememberedPassword() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('saved_password');
  }

  static bool _shouldRetryAuth(String endpoint) {
    return !_isPublicAuthEndpoint(endpoint);
  }

  static Duration _timeoutFor(String endpoint) {
    if (endpoint.startsWith('/auth/') || endpoint.startsWith('/ai/')) {
      return const Duration(seconds: 20);
    }
    return const Duration(seconds: 10);
  }

  static Future<http.Response> _request(
    String method,
    String endpoint, {
    Map<String, dynamic>? body,
    bool retried = false,
    bool skipAuthRetry = false,
  }) async {
    final url = Uri.parse('$baseUrl$endpoint');
    final headers = await _getHeaders(endpoint: endpoint);
    final timeout = _timeoutFor(endpoint);
    late http.Response response;
    switch (method) {
      case 'POST':
        response = await http
            .post(
              url,
              headers: headers,
              body: body != null ? jsonEncode(body) : null,
            )
            .timeout(timeout);
        break;
      case 'PUT':
        response = await http
            .put(
              url,
              headers: headers,
              body: body != null ? jsonEncode(body) : null,
            )
            .timeout(timeout);
        break;
      case 'PATCH':
        response = await http
            .patch(
              url,
              headers: headers,
              body: body != null ? jsonEncode(body) : null,
            )
            .timeout(timeout);
        break;
      case 'DELETE':
        response = await http
            .delete(
              url,
              headers: headers,
              body: body != null ? jsonEncode(body) : null,
            )
            .timeout(timeout);
        break;
      default:
        response = await http.get(url, headers: headers).timeout(timeout);
    }
    if (!skipAuthRetry &&
        !retried &&
        response.statusCode == 401 &&
        _shouldRetryAuth(endpoint)) {
      final refreshed = await _tryRefreshToken();
      if (refreshed) {
        return _request(
          method,
          endpoint,
          body: body,
          retried: true,
          skipAuthRetry: skipAuthRetry,
        );
      }
      if (_refreshRejected) await clearAuthSession();
    }
    if (response.statusCode > 0 && response.statusCode < 500) {
      unawaited(ApiOriginResolver.persistCurrentBase());
    }
    return response;
  }

  static Future<void> logout() async {
    final refresh = await getRefreshToken();
    if (refresh != null && refresh.isNotEmpty) {
      try {
        await _request(
          'POST',
          '/auth/logout',
          body: {'refreshToken': refresh},
          skipAuthRetry: true,
        );
      } catch (_) {}
    }
    await clearAuthSession();
  }

  /// Invalidates all refresh tokens / bumps token_version, then clears local session.
  static Future<http.Response> logoutAllDevices() async {
    final response = await _request(
      'POST',
      '/auth/logout-all',
      body: {},
      skipAuthRetry: true,
    );
    await clearAuthSession();
    return response;
  }

  static Future<http.Response> updateFcmToken(String fcmToken) async {
    return put('/user/fcm-token', {'fcm_token': fcmToken});
  }

  /// Multipart avatar upload (`field`: avatar).
  static Future<http.Response> uploadAvatar(String filePath) async {
    final lower = filePath.toLowerCase();
    MediaType mime = MediaType('image', 'jpeg');
    if (lower.endsWith('.png')) {
      mime = MediaType('image', 'png');
    } else if (lower.endsWith('.webp')) {
      mime = MediaType('image', 'webp');
    } else if (lower.endsWith('.gif')) {
      mime = MediaType('image', 'gif');
    }
    return uploadFile(
      '/user/avatar',
      filePath,
      fieldName: 'avatar',
      contentType: mime,
    );
  }

  /// L5 — community post image (`field`: image) → `{ data: { image_url } }`
  static Future<http.Response> uploadCommunityImage(String filePath) async {
    final lower = filePath.toLowerCase();
    MediaType mime = MediaType('image', 'jpeg');
    if (lower.endsWith('.png')) {
      mime = MediaType('image', 'png');
    } else if (lower.endsWith('.webp')) {
      mime = MediaType('image', 'webp');
    }
    return uploadFile(
      '/community/upload-image',
      filePath,
      fieldName: 'image',
      contentType: mime,
    );
  }

  static Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    try {
      return await _request('POST', endpoint, body: body);
    } catch (e) {
      debugPrint('API Error [POST $endpoint]: $e');
      rethrow;
    }
  }

  static Future<http.Response> get(String endpoint) async {
    try {
      return await _request('GET', endpoint);
    } catch (e) {
      debugPrint('API Error [GET $endpoint]: $e');
      rethrow;
    }
  }

  static Future<http.Response> put(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    try {
      return await _request('PUT', endpoint, body: body);
    } catch (e) {
      debugPrint('API Error [PUT $endpoint]: $e');
      rethrow;
    }
  }

  static Future<http.Response> patch(
    String endpoint, [
    Map<String, dynamic>? body,
  ]) async {
    try {
      return await _request('PATCH', endpoint, body: body);
    } catch (e) {
      debugPrint('API Error [PATCH $endpoint]: $e');
      rethrow;
    }
  }

  static Future<http.Response> delete(
    String endpoint, {
    Map<String, dynamic>? body,
  }) async {
    try {
      return await _request('DELETE', endpoint, body: body);
    } catch (e) {
      debugPrint('API Error [DELETE $endpoint]: $e');
      rethrow;
    }
  }

  /// Multipart upload (speaking audio). Returns response; caller parses JSON.
  static Future<http.Response> uploadFile(
    String endpoint,
    String filePath, {
    String fieldName = 'file',
    String? filename,
    MediaType? contentType,
  }) async {
    Future<http.Response> send({required bool retried}) async {
      final uri = Uri.parse('$baseUrl$endpoint');
      final request = http.MultipartRequest('POST', uri);
      final token = await getToken();
      if (token != null && token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      request.files.add(
        await http.MultipartFile.fromPath(
          fieldName,
          filePath,
          filename: filename,
          contentType: contentType,
        ),
      );
      final streamed = await request.send().timeout(
        const Duration(seconds: 60),
      );
      return http.Response.fromStream(streamed);
    }

    try {
      var response = await send(retried: false);
      if (response.statusCode == 401 && _shouldRetryAuth(endpoint)) {
        final refreshed = await _tryRefreshToken();
        if (refreshed) {
          response = await send(retried: true);
        } else {
          await clearAuthSession();
        }
      }
      if (response.statusCode > 0 && response.statusCode < 500) {
        unawaited(ApiOriginResolver.persistCurrentBase());
      }
      return response;
    } catch (e) {
      debugPrint('API Error [UPLOAD $endpoint]: $e');
      rethrow;
    }
  }

  /// Upload speaking recording; returns Cloudinary URL or null.
  static Future<String?> uploadSpeakingAudio(String localPath) async {
    final lower = localPath.toLowerCase();
    MediaType mime = MediaType('audio', 'mp4');
    if (lower.endsWith('.wav')) {
      mime = MediaType('audio', 'wav');
    } else if (lower.endsWith('.mp3')) {
      mime = MediaType('audio', 'mpeg');
    } else if (lower.endsWith('.webm')) {
      mime = MediaType('audio', 'webm');
    } else if (lower.endsWith('.aac')) {
      mime = MediaType('audio', 'aac');
    }
    final response = await uploadFile(
      '/progress/speaking-audio',
      localPath,
      contentType: mime,
    );
    if (response.statusCode != 201 && response.statusCode != 200) {
      return null;
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (body['success'] != true) return null;
    final data = body['data'] as Map<String, dynamic>?;
    final url = data?['url']?.toString();
    return (url != null && url.isNotEmpty) ? url : null;
  }
}
