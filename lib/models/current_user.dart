import 'package:flutter/foundation.dart';
import '../core/services/api_service.dart';
import '../core/services/token_storage.dart';

/// The signed-in customer, read from the `user` object persisted by
/// [TokenStorage] after a successful login/onboarding, refreshed from
/// `GET /auth/me` on every [load] when the network is reachable.
class CurrentUser {
  /// Bumped by [notifyChanged] after the profile is saved, so every screen
  /// showing the avatar or name (Home header, Account) reloads it.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static void notifyChanged() => revision.value++;

  const CurrentUser({
    required this.name,
    required this.email,
    required this.phone,
    this.photoUrl,
  });

  final String name;
  final String email;
  final String phone;

  /// The profile photo saved via Personal Information (`userDetail.img`
  /// on `POST /auth/save-detail`), or `null` if none has been set — every
  /// avatar that reads [CurrentUser] should fall back to [initials] in
  /// that case, same as it already does before a photo exists at all.
  final String? photoUrl;

  /// Up to two initials derived from [name], for avatar badges.
  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final letters = parts.take(2).map((p) => p[0].toUpperCase()).join();
    return letters.isEmpty ? '?' : letters;
  }

  static CurrentUser? _fromUserMap(Map<String, dynamic>? user) {
    final name = user?['name'] as String?;
    if (name == null || name.isEmpty) return null;
    final photoUrl = user?['img'] as String?;
    return CurrentUser(
      name: name,
      email: user?['email'] as String? ?? '',
      phone: user?['phone'] as String? ?? '',
      photoUrl: (photoUrl != null && photoUrl.isNotEmpty) ? photoUrl : null,
    );
  }

  /// Returns the signed-in customer, or `null` if nobody is logged in / the
  /// saved data is missing a name.
  ///
  /// Tries `GET /auth/me` first so every call site (Home's header, Account,
  /// Payment's Razorpay prefill, inline checkout) picks up a profile change
  /// made elsewhere — e.g. on Personal Info, or on another device/session —
  /// without each needing its own refetch logic. Falls back to whatever's
  /// already cached in [TokenStorage] if that call fails (no network, 401,
  /// unexpected shape) rather than returning `null` and making a previously
  /// working screen look logged-out over a flaky connection; the cache is
  /// updated in place on a successful fetch so the next [load] (even
  /// offline) sees the fresh data too.
  static Future<CurrentUser?> load() async {
    try {
      final response = await ApiService().get('/auth/me');
      final isSuccess =
          response.data is Map && response.data['is_success'] == true;
      if (isSuccess) {
        final user = response.data['data']?['user'] as Map<String, dynamic>?;
        if (user != null) {
          final authData = await TokenStorage.readAuthData();
          await TokenStorage.saveAuthData({...authData ?? {}, 'user': user});
          final fresh = _fromUserMap(user);
          if (fresh != null) return fresh;
        }
      }
    } catch (e) {
      debugPrint('CurrentUser /auth/me fetch error: $e');
    }
    final authData = await TokenStorage.readAuthData();
    return _fromUserMap(authData?['user'] as Map<String, dynamic>?);
  }
}
