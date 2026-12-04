import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The last address the dashboard header resolved, kept across launches so
/// the header can show it at once while a fresh GPS lookup runs.
class LastKnownLocation {
  static const _storage = FlutterSecureStorage();
  static const _key = 'last_known_address';

  static Future<String?> read() async {
    try {
      return await _storage.read(key: _key);
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String address) async {
    try {
      await _storage.write(key: _key, value: address);
    } catch (_) {
      // Best-effort: a missed write just means no instant address next launch.
    }
  }
}
