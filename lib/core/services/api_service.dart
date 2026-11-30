import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../main.dart' show rootNavigatorKey;
import '../../screens/login_screen.dart';
import 'token_storage.dart';

class ApiService {
  final Dio _dio;

  /// Every screen does `final _apiService = ApiService();` as its own field
  /// — if each of those built its own `Dio` (and so its own `HttpClient`/
  /// connection pool), none of them would ever reuse a keep-alive TLS
  /// connection with another, and a screen that fires several requests in
  /// parallel (e.g. Home's instant-availability check, one request per
  /// category) would pay a fresh ~0.3-0.5s TLS handshake on *every one* of
  /// them simultaneously instead of reusing a pooled connection. Sharing one
  /// underlying `Dio`/`HttpClient` here (while still letting every call site
  /// construct its own throwaway `ApiService()`) fixes that without having
  /// to change any of those 30-odd call sites.
  static final Dio _sharedDio = _buildDio();

  /// Guards against every in-flight request that gets a revoked-session
  /// response at the same moment (e.g. several screens polling in parallel)
  /// each separately clearing storage and pushing the login screen again.
  static bool _isForcingLogout = false;

  ApiService() : _dio = _sharedDio;

  static Dio _buildDio() {
    final dio = Dio(
      BaseOptions(
        baseUrl: 'https://api.helpfouru.com/api',
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ),
    );
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final watch = Stopwatch()..start();
          options.extra['_apiPerfWatch'] = watch;

          // Only attach the stored token when the caller hasn't already set
          // an Authorization header explicitly (e.g. a token passed straight
          // through from a login/verify-otp response before it's persisted).
          if (!options.headers.containsKey('Authorization')) {
            final token = await TokenStorage.readToken();
            if (token != null) {
              options.headers['Authorization'] = 'Bearer $token';
            }
          }
          options.headers['device_id'] = await _getUniqueDeviceId();

          handler.next(options);
        },
        onResponse: (response, handler) {
          _logRequestDuration(response.requestOptions);
          _checkForRevokedSession(response.data);
          handler.next(response);
        },
        onError: (error, handler) {
          _logRequestDuration(error.requestOptions);
          // Covers the rare case where a session-revoked failure is sent
          // with a genuine non-2xx HTTP status rather than this backend's
          // usual 200-with-statusCode-in-body shape (see onResponse above,
          // which handles that normal case).
          _checkForRevokedSession(error.response?.data);
          handler.next(error);
        },
      ),
    );
    return dio;
  }

  static void _logRequestDuration(RequestOptions options) {
    final watch = options.extra['_apiPerfWatch'];
    if (watch is Stopwatch) {
      watch.stop();
      debugPrint('[API PERF] ${options.path} | ${watch.elapsedMilliseconds}ms');
    }
  }

  /// Device id never changes at runtime, so resolve it once instead of on
  /// every request (`DeviceInfoPlugin` is a platform-channel call).
  static Future<String>? _deviceIdFuture;
  static Future<String> _getUniqueDeviceId() =>
      _deviceIdFuture ??= _readDeviceId();

  static Future<String> _readDeviceId() async {
    final deviceInfo = DeviceInfoPlugin();
    try {
      if (Platform.isAndroid) {
        final androidInfo = await deviceInfo.androidInfo;
        return androidInfo.id;
      } else if (Platform.isIOS) {
        final iosInfo = await deviceInfo.iosInfo;
        return iosInfo.identifierForVendor ?? 'ios_unknown_device';
      }
    } catch (e) {
      debugPrint('Failed to read device id: $e');
    }
    return 'fallback_device_id';
  }

  /// Detects a session-revoked failure in a response body and triggers the
  /// global logout, regardless of the HTTP status the body arrived under.
  ///
  /// This backend reports some failures as `is_success: false` with the
  /// real failure code in a body-level `statusCode` field while the HTTP
  /// status itself stays 200 — so a "session no longer valid" response does
  /// not necessarily throw a DioException and reach onError. Checked from
  /// both onResponse (the normal case) and onError (in case a 401 ever does
  /// arrive as a genuine non-2xx HTTP status instead).
  static void _checkForRevokedSession(dynamic data) {
    if (data is! Map) return;
    final isAuthRevoked =
        (data['is_success'] == false || data['is_success'] == 0) &&
        data['statusCode'] == 401;
    if (isAuthRevoked) {
      // Fire-and-forget: the interceptor must still let the
      // response/error propagate synchronously to the original caller
      // (its own is_success check or catch block runs as normal), while
      // the logout happens independently.
      // ignore: discarded_futures
      _forceLogout();
    }
  }

  /// Clears the local session and sends the user back to the login screen
  /// from wherever they currently are — triggered globally by
  /// [_checkForRevokedSession] above, rather than requiring every screen to
  /// notice its own request failed auth and handle it.
  ///
  /// Mirrors the manual logout flow in account_screen.dart, but navigates
  /// via [rootNavigatorKey] since there's no BuildContext available from
  /// inside a Dio interceptor.
  static Future<void> _forceLogout() async {
    if (_isForcingLogout) return;
    _isForcingLogout = true;
    try {
      await TokenStorage.clearToken();
      final navigator = rootNavigatorKey.currentState;
      if (navigator != null) {
        navigator.pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
        );
      }
    } catch (e) {
      debugPrint('Force logout error: $e');
    } finally {
      _isForcingLogout = false;
    }
  }

  Future<Response> get(
    String endpoint, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    try {
      final response = await _dio.get(
        endpoint,
        queryParameters: queryParameters,
        options: options,
      );
      return response;
    } on DioException catch (e) {
      throw _handleNetworkError(e);
    }
  }

  Future<Response> post(
    String endpoint, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    try {
      final response = await _dio.post(
        endpoint,
        data: data,
        queryParameters: queryParameters,
        options: options,
      );
      return response;
    } on DioException catch (e) {
      throw _handleNetworkError(e);
    }
  }

  Future<Response> put(
    String endpoint, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    try {
      final response = await _dio.put(
        endpoint,
        data: data,
        queryParameters: queryParameters,
        options: options,
      );
      return response;
    } on DioException catch (e) {
      throw _handleNetworkError(e);
    }
  }

  Future<Response> delete(
    String endpoint, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    try {
      final response = await _dio.delete(
        endpoint,
        data: data,
        queryParameters: queryParameters,
        options: options,
      );
      return response;
    } on DioException catch (e) {
      throw _handleNetworkError(e);
    }
  }

  dynamic _handleNetworkError(DioException error) {
    return error;
  }

  /// Uploads a single local file to `/upload/public/assets/:folder` (the
  /// admin panel's generic upload endpoint — this app has no upload UI of
  /// its own to draw the contract from otherwise) and returns the hosted
  /// path from `data.filePath`. `is_success` has been observed as both
  /// `true` and `1` across endpoints, so both are accepted defensively.
  Future<String> uploadFile(String folder, String filePath) =>
      uploadFileTo('/upload/public/assets/$folder', filePath, fileKey: 'file');

  /// Like [uploadFile], but against an arbitrary [endpoint] and multipart
  /// field name ([fileKey]) instead of the `/upload/public/assets/:folder`
  /// + `file` convention every other caller uses — e.g. the profile-photo
  /// upload hits the bare `/upload/public` endpoint with field name
  /// `image`, matching the provider app's own call for the same case
  /// rather than this app's usual folder-scoped route.
  Future<String> uploadFileTo(
    String endpoint,
    String filePath, {
    required String fileKey,
  }) async {
    final fileName = filePath.split('/').last;
    const maxAttempts = 3;

    for (var attempt = 1; ; attempt++) {
      try {
        // Rebuilt on every attempt: a multipart body can only be sent once.
        final formData = FormData.fromMap({
          fileKey: await MultipartFile.fromFile(filePath, filename: fileName),
        });
        // Photo/document uploads can easily take longer than the default
        // 15s timeout on a slow mobile connection — give them much more
        // headroom than a typical JSON request.
        final response = await post(
          endpoint,
          data: formData,
          options: Options(
            contentType: 'multipart/form-data',
            sendTimeout: const Duration(minutes: 2),
            receiveTimeout: const Duration(minutes: 2),
          ),
        );
        // Some servers send the multipart-upload response with a
        // content-type Dio doesn't auto-decode as JSON, leaving
        // response.data as a raw String instead of a Map — decode it
        // ourselves in that case.
        final body = response.data is String
            ? jsonDecode(response.data as String) as Map<String, dynamic>
            : response.data as Map<String, dynamic>;
        final isSuccess = body['is_success'] == true || body['is_success'] == 1;
        if (isSuccess) {
          final data = body['data'] as Map<String, dynamic>;
          return data['filePath'] as String;
        }
        throw Exception(body['message'] as String? ?? 'Upload failed');
      } on DioException catch (e) {
        if (attempt >= maxAttempts || !_isRetryableUploadError(e)) {
          throw _handleNetworkError(e);
        }
        debugPrint('Upload attempt $attempt failed (${e.type}), retrying...');
        await Future.delayed(Duration(milliseconds: 700 * attempt));
      }
    }
  }

  /// Network-level failures only. A real HTTP response (4xx/5xx) is not
  /// retried, because the server already answered and retrying would
  /// repeat the same bad request.
  bool _isRetryableUploadError(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        return true;
      case DioExceptionType.unknown:
        return e.response == null;
      default:
        return false;
    }
  }
}
