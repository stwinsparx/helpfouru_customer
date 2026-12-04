import '../../models/home_data.dart';
import '../../models/service_category.dart';
import 'api_service.dart';

/// Dashboard data fetched during the launch screen, so Home opens with its
/// banner, categories and popular services already in place instead of
/// spinners. Home takes each value once; pull-to-refresh fetches fresh data.
class DashboardPrefetch {
  static HomeData? home;
  static List<ServiceCategory>? categories;
  static List<PopularService>? popular;

  /// Fetches all three in parallel. A failed part stays null, and Home then
  /// fetches that part itself as it did before.
  static Future<void> run() => Future.wait([
    _get('/customer/home', (data) => home = HomeData.fromJson(data)),
    _get(
      '/customer/services',
      (data) => categories = (data['categories'] as List<dynamic>? ?? [])
          .map((e) => ServiceCategory.fromJson(e as Map<String, dynamic>))
          .toList(),
    ),
    _get(
      '/customer/services/popular',
      (data) => popular = (data['popularServices'] as List<dynamic>? ?? [])
          .map((e) => PopularService.fromJson(e as Map<String, dynamic>))
          .toList(),
    ),
  ]);

  static Future<void> _get(
    String path,
    void Function(Map<String, dynamic> data) onData,
  ) async {
    try {
      final response = await ApiService().get(path);
      if (response.statusCode == 200 && response.data['is_success'] == true) {
        onData(response.data['data'] as Map<String, dynamic>);
      }
    } catch (_) {
      // Best-effort: Home fetches the missing part itself.
    }
  }
}
