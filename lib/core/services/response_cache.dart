import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps the last good JSON payload of a dashboard request on the device, so
/// the next launch can paint it at once while the fresh response loads.
class ResponseCache {
  static const _storage = FlutterSecureStorage();

  /// Returns the cached `data` object for [key], or null if none / unreadable.
  static Future<Map<String, dynamic>?> read(String key) async {
    try {
      final raw = await _storage.read(key: _prefix + key);
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String key, Map<String, dynamic> data) async {
    try {
      await _storage.write(key: _prefix + key, value: jsonEncode(data));
    } catch (_) {
      // Cache is best-effort; a failed write just means no instant paint next time.
    }
  }

  static const _prefix = 'api_cache_';
}
