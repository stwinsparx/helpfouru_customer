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
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 20),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'User-Agent': 'HelpFourU-Customer/1.0 (Android)',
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
  static void _checkForRevokedSession(dynamic data) {
    if (data is! Map) return;
    final isAuthRevoked =
        (data['is_success'] == false || data['is_success'] == 0) &&
        data['statusCode'] == 401;
    if (isAuthRevoked) {
      // ignore: discarded_futures
      _forceLogout();
    }
  }

  /// Clears the local session and sends the user back to the login screen
  /// from wherever they currently are.
  static Future<void> _forceLogout() async {
    if (_isForcingLogout) return;
    _isForcingLogout = true;
    try {
      // Nothing to revoke without a saved session — e.g. an unauthenticated
      // request made before login must not push a second LoginScreen.
      if (!await TokenStorage.hasAuthData()) return;
      await TokenStorage.clearToken();
      final navigator = rootNavigatorKey.currentState;
      if (navigator != null && !LoginScreen.isShowing) {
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

  /// Retries transient Wi-Fi / socket / timeout failures before throwing.
  Future<Response> _executeWithRetry(
    Future<Response> Function() requestFn, {
    int maxAttempts = 2,
  }) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await requestFn();
      } on DioException catch (e) {
        if (attempt >= maxAttempts || !_isRetryableNetworkError(e)) {
          throw _handleNetworkError(e);
        }
        debugPrint(
          '[API RETRY] Attempt $attempt failed for ${e.requestOptions.path} '
          '(${e.type}), retrying...',
        );
        await Future.delayed(Duration(milliseconds: 500 * attempt));
      }
    }
  }

  Future<Response> get(
    String endpoint, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return _executeWithRetry(
      () => _dio.get(
        endpoint,
        queryParameters: queryParameters,
        options: options,
      ),
    );
  }

  Future<Response> post(
    String endpoint, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return _executeWithRetry(
      () => _dio.post(
        endpoint,
        data: data,
        queryParameters: queryParameters,
        options: options,
      ),
    );
  }

  Future<Response> put(
    String endpoint, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return _executeWithRetry(
      () => _dio.put(
        endpoint,
        data: data,
        queryParameters: queryParameters,
        options: options,
      ),
    );
  }

  Future<Response> delete(
    String endpoint, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return _executeWithRetry(
      () => _dio.delete(
        endpoint,
        data: data,
        queryParameters: queryParameters,
        options: options,
      ),
    );
  }

  dynamic _handleNetworkError(DioException error) {
    final watch = error.requestOptions.extra['_apiPerfWatch'];
    final elapsedMs = watch is Stopwatch ? watch.elapsedMilliseconds : -1;

    debugPrint(
      '[API ERROR] ${error.requestOptions.path} | '
      'elapsed=${elapsedMs}ms | '
      'type=${error.type} | '
      'status=${error.response?.statusCode} | '
      'err=${error.error} | '
      'message=${error.message}',
    );
    return error;
  }

  /// Uploads a single local file to `/upload/public/assets/:folder` and
  /// returns the hosted path from `data.filePath`.
  Future<String> uploadFile(String folder, String filePath) =>
      uploadFileTo('/upload/public/assets/$folder', filePath, fileKey: 'file');

  /// Like [uploadFile], against an arbitrary [endpoint] and multipart field
  /// name ([fileKey]).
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
        // Do NOT override contentType with 'multipart/form-data' manually so
        // Dio attaches the multipart boundary automatically.
        final response = await post(
          endpoint,
          data: formData,
          options: Options(
            sendTimeout: const Duration(minutes: 2),
            receiveTimeout: const Duration(minutes: 2),
          ),
        );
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
        if (attempt >= maxAttempts || !_isRetryableNetworkError(e)) {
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
  bool _isRetryableNetworkError(DioException e) {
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
