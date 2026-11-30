import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists the customer auth token and the raw auth response (as returned
/// by `auth/verify-otp`) across app restarts, so a returning user can skip
/// straight past onboarding/login.
class TokenStorage {
  static const _tokenKey = 'auth_token';
  static const _authDataKey = 'auth_data';
  static const _onboardingSeenKey = 'onboarding_seen';
  static const _permissionsIntroSeenKey = 'permissions_intro_seen';
  static const _storage = FlutterSecureStorage();

  /// Reads [key], treating a decrypt failure as "no value" instead of
  /// crashing. The Android Keystore key backing this storage can be
  /// invalidated by the OS (observed as `BadPaddingException`/
  /// `InvalidKeyException` from `flutter_secure_storage`) after things like
  /// a backup restore, a lock-screen/biometric change, or certain MIUI
  /// update paths — any previously-written value then throws on every read
  /// attempt forever, which otherwise permanently crashes app launch (this
  /// is read unguarded from [SplashScreen]'s routing). Wiping the whole
  /// store on first failure clears the unreadable entry (and anything else
  /// under the same now-dead key) so the app falls back to "not logged in"
  /// and future reads/writes succeed again, rather than failing forever.
  static Future<String?> _readOrSelfHeal(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (e, st) {
      debugPrint('Secure storage read failed for "$key", clearing: $e');
      try {
        await _storage.deleteAll();
      } catch (_) {
        // Ignored — if even delete fails, there's nothing more to do here;
        // treating this read as "no value" below still avoids the crash.
      }
      FlutterError.reportError(
        FlutterErrorDetails(exception: e, stack: st, library: 'token_storage'),
      );
      return null;
    }
  }

  static Future<bool> hasSeenOnboarding() async {
    final raw = await _readOrSelfHeal(_onboardingSeenKey);
    return raw == 'true';
  }

  static Future<void> markOnboardingSeen() =>
      _storage.write(key: _onboardingSeenKey, value: 'true');

  static Future<bool> hasSeenPermissionsIntro() async {
    final raw = await _readOrSelfHeal(_permissionsIntroSeenKey);
    return raw == 'true';
  }

  static Future<void> markPermissionsIntroSeen() =>
      _storage.write(key: _permissionsIntroSeenKey, value: 'true');

  static Future<void> saveToken(String token) =>
      _storage.write(key: _tokenKey, value: token);

  static Future<String?> readToken() => _readOrSelfHeal(_tokenKey);

  /// Persists the full `data` object from `auth/verify-otp` (token + user).
  static Future<void> saveAuthData(Map<String, dynamic> authData) =>
      _storage.write(key: _authDataKey, value: jsonEncode(authData));

  static Future<Map<String, dynamic>?> readAuthData() async {
    final raw = await _readOrSelfHeal(_authDataKey);
    if (raw == null) return null;
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  static Future<bool> hasAuthData() async {
    final raw = await _readOrSelfHeal(_authDataKey);
    return raw != null;
  }

  static Future<void> clearToken() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _authDataKey);
  }
}
