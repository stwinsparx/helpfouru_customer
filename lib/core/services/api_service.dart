import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/material.dart';

import '../../main.dart' show rootNavigatorKey;
import '../../screens/login_screen.dart';
import 'token_storage.dart';

class ApiService {
  final Dio _dio;

  /// All ApiService instances share one Dio client and one HttpClient.
  /// This allows requests from different screens to reuse keep-alive
  /// connections instead of repeatedly creating TLS connections.
  static final Dio _sharedDio = _buildDio();

  /// Prevents multiple simultaneous 401 responses from pushing LoginScreen
  /// more than once.
  static bool _isForcingLogout = false;

  ApiService() : _dio = _sharedDio;

  static Dio _buildDio() {
    final dio = Dio(
      BaseOptions(
        baseUrl: 'https://api.helpfouru.com/api',
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 20),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'User-Agent': 'HelpFourU-Customer/1.0 (Android)',
        },
      ),
    );

    // Reuse TCP/TLS connections and keep a small connection pool for
    // simultaneous API calls made by multiple screens.
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 15)
          ..idleTimeout = const Duration(seconds: 60)
          ..maxConnectionsPerHost = 10
          ..autoUncompress = true;
        return client;
      },
    );

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final watch = Stopwatch()..start();
          options.extra['_apiPerfWatch'] = watch;

          try {
            // Preserve an Authorization header explicitly supplied by
            // the caller; otherwise use the saved session token.
            if (!options.headers.containsKey('Authorization')) {
              final token = await TokenStorage.readToken();
              if (token != null && token.isNotEmpty) {
                options.headers['Authorization'] = 'Bearer $token';
              }
            }

            options.headers['device_id'] = await _getUniqueDeviceId();
            handler.next(options);
          } catch (e, stackTrace) {
            debugPrint('[API PREP ERROR] ${options.path} | $e');
            handler.reject(
              DioException(
                requestOptions: options,
                error: e,
                stackTrace: stackTrace,
                type: DioExceptionType.unknown,
                message: 'Failed to prepare API request',
              ),
            );
          }
        },
        onResponse: (response, handler) {
          _logRequestDuration(response.requestOptions);
          _checkForRevokedSession(response.data);
          handler.next(response);
        },
        onError: (error, handler) {
          _logRequestDuration(error.requestOptions);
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
      debugPrint(
        '[API PERF] ${options.method} ${options.path} | '
        '${watch.elapsedMilliseconds}ms',
      );
    }
  }

  /// Resolve the device ID once and reuse it for every API request.
  static Future<String>? _deviceIdFuture;

  static Future<String> _getUniqueDeviceId() {
    return _deviceIdFuture ??= _readDeviceId();
  }

  static Future<String> _readDeviceId() async {
    final deviceInfo = DeviceInfoPlugin();

    try {
      if (Platform.isAndroid) {
        final androidInfo = await deviceInfo.androidInfo;
        return androidInfo.id;
      }

      if (Platform.isIOS) {
        final iosInfo = await deviceInfo.iosInfo;
        return iosInfo.identifierForVendor ?? 'ios_unknown_device';
      }
    } catch (e) {
      debugPrint('[DEVICE ID ERROR] $e');
    }

    return 'fallback_device_id';
  }

  /// Detect a revoked/expired session from the API response body.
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

  /// Clear the saved session and return the user to the login screen.
  static Future<void> _forceLogout() async {
    if (_isForcingLogout) return;

    _isForcingLogout = true;

    try {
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
      debugPrint('[FORCE LOGOUT ERROR] $e');
    } finally {
      _isForcingLogout = false;
    }
  }

  /// Retry only transient network failures. HTTP 4xx/5xx responses are
  /// returned as errors and are not retried.
  Future<Response> _executeWithRetry(
    Future<Response> Function() requestFn, {
    // 1 try + up to 3 automatic retries.
    int maxAttempts = 4,
    bool idempotent = false,
  }) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await requestFn();
      } on DioException catch (e) {
        final retryable =
            _isRetryableNetworkError(e) ||
            (idempotent && (e.response?.statusCode ?? 0) >= 500);
        if (attempt >= maxAttempts || !retryable) {
          throw _handleNetworkError(e);
        }

        debugPrint(
          '[API RETRY] Attempt $attempt for '
          '${e.requestOptions.path} (${e.type})',
        );

        await Future.delayed(Duration(milliseconds: 500 * attempt));
      }
    }
  }

  Future<Response> get(
    String endpoint, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    // GET is safe to repeat, so server errors (5xx) are retried too.
    return _executeWithRetry(
      () => _dio.get(
        endpoint,
        queryParameters: queryParameters,
        options: options,
      ),
      idempotent: true,
    );
  }

  Future<Response> post(
    String endpoint, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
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
  }) {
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
  }) {
    return _executeWithRetry(
      () => _dio.delete(
        endpoint,
        data: data,
        queryParameters: queryParameters,
        options: options,
      ),
    );
  }

  DioException _handleNetworkError(DioException error) {
    final watch = error.requestOptions.extra['_apiPerfWatch'];
    final elapsedMs = watch is Stopwatch ? watch.elapsedMilliseconds : -1;

    debugPrint(
      '[API ERROR] ${error.requestOptions.method} '
      '${error.requestOptions.path} | '
      'elapsed=${elapsedMs}ms | '
      'type=${error.type} | '
      'status=${error.response?.statusCode} | '
      'error=${error.error} | '
      'message=${error.message}',
    );

    return error;
  }

  /// Upload a file to /upload/public/assets/:folder.
  Future<String> uploadFile(String folder, String filePath) {
    return uploadFileTo(
      '/upload/public/assets/$folder',
      filePath,
      fileKey: 'file',
    );
  }

  /// Upload a file to a custom endpoint and multipart field.
  Future<String> uploadFileTo(
    String endpoint,
    String filePath, {
    required String fileKey,
  }) async {
    final fileName = filePath.split('/').last;
    const maxAttempts = 3;

    for (var attempt = 1; ; attempt++) {
      try {
        // Recreate FormData for every attempt because a multipart body
        // cannot safely be sent more than once.
        final formData = FormData.fromMap({
          fileKey: await MultipartFile.fromFile(filePath, filename: fileName),
        });

        final response = await _executeWithRetry(
          () => _dio.post(
            endpoint,
            data: formData,
            options: Options(
              sendTimeout: const Duration(minutes: 2),
              receiveTimeout: const Duration(minutes: 2),
            ),
          ),
          // The outer upload loop handles upload retries and rebuilds
          // FormData each time.
          maxAttempts: 1,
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

        debugPrint('[UPLOAD RETRY] Attempt $attempt failed (${e.type})');

        await Future.delayed(Duration(milliseconds: 700 * attempt));
      }
    }
  }

  bool _isRetryableNetworkError(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        return true;

      case DioExceptionType.unknown:
        return error.response == null;

      default:
        return false;
    }
  }
}
