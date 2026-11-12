import '../../models/zone.dart';
import 'api_service.dart';
import 'device_info_service.dart';

/// Resolves the customer's service zone from their current GPS position via
/// `GET /customer/zone?coordinates=lat,long` — called once on app launch
/// (see `AppState.loadZone`) so every screen can filter/display by
/// `zone_id`/`zone_name` instead of raw coordinates.
class ZoneService {
  final _apiService = ApiService();

  /// Returns `null` if GPS is unavailable/denied or the request fails —
  /// callers should leave the zone unset rather than guessing one.
  ///
  /// [coordinates], when given (as `"lat,lng"`), is used as-is instead of
  /// the device's live GPS fix — e.g. a saved address's own coordinates,
  /// so the zone reflects wherever the customer picked rather than wherever
  /// the phone currently is.
  Future<Zone?> fetchCurrentZone({String? coordinates}) async {
    coordinates ??= await DeviceInfoService.loginCoordinates();
    if (coordinates == null) return null;
    try {
      final response = await _apiService.get(
        '/customer/zone',
        queryParameters: {'coordinates': coordinates},
      );
      if (response.statusCode == 200 && response.data is Map) {
        final body = response.data as Map<String, dynamic>;
        // Same `is_success`/`data` envelope as the rest of this app's
        // endpoints — e.g. `{"is_success": true, "data": {"id": 22, ...}}`.
        if (body['is_success'] == true && body['data'] is Map) {
          final zone = body['data'] as Map<String, dynamic>;
          if (zone['id'] != null) return Zone.fromJson(zone);
        }
      }
    } catch (_) {
      // Best-effort — zone is used for display/filtering, not a blocking
      // requirement, so a failed lookup just leaves it unset.
    }
    return null;
  }
}
