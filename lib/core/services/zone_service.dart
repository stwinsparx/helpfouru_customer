import 'package:dio/dio.dart';
import '../../models/zone.dart';
import 'api_service.dart';
import 'device_info_service.dart';

/// The outcome of a [ZoneService.fetchCurrentZone] call — a successfully
/// resolved [zone], or an [unavailableMessage] when the backend explicitly
/// reports there's no service zone for these coordinates at all (as
/// opposed to a generic network/server failure, which [fetchCurrentZone]
/// still just treats as "leave the zone unset", same as before this type
/// existed). Exactly one of [zone]/[unavailableMessage] is non-null.
class ZoneLookupResult {
  const ZoneLookupResult.resolved(this.zone) : unavailableMessage = null;
  const ZoneLookupResult.unavailable(this.unavailableMessage) : zone = null;
  const ZoneLookupResult.none() : zone = null, unavailableMessage = null;

  final Zone? zone;
  final String? unavailableMessage;
}

/// Resolves the customer's service zone from their current GPS position via
/// `GET /customer/zone?coordinates=lat,long` — called once on app launch
/// (see `AppState.loadZone`) so every screen can filter/display by
/// `zone_id`/`zone_name` instead of raw coordinates.
class ZoneService {
  final _apiService = ApiService();

  /// [coordinates], when given (as `"lat,lng"`), is used as-is instead of
  /// the device's live GPS fix — e.g. a saved address's own coordinates,
  /// so the zone reflects wherever the customer picked rather than wherever
  /// the phone currently is.
  ///
  /// Returns [ZoneLookupResult.none] if GPS is unavailable/denied or the
  /// request fails for any other reason — callers should leave the zone
  /// unset rather than guessing one. Returns
  /// [ZoneLookupResult.unavailable] specifically when the backend's own
  /// response says there's no zone for this location at all (`is_success:
  /// false` with `statusCode: 404`, e.g. `{"message": "No zone available,
  /// please we will provide service soon"}`) — that's a real answer about
  /// the customer's location, not a transient failure, so callers should
  /// surface [ZoneLookupResult.unavailableMessage] rather than silently
  /// proceeding with no zone filter.
  Future<ZoneLookupResult> fetchCurrentZone({String? coordinates}) async {
    coordinates ??= await DeviceInfoService.loginCoordinates();
    if (coordinates == null) return const ZoneLookupResult.none();
    try {
      // Literal comma in the query string: Dio's queryParameters would send it
      // as %2C. Coordinates are digits, '.', '-' and ',' only, so no escaping needed.
      final response = await _apiService.get(
        '/customer/zone?coordinates=$coordinates',
      );
      return _parseResponse(response.statusCode, response.data);
    } on DioException catch (e) {
      // This backend's "no zone" answer arrives as a genuine HTTP 404
      // (confirmed from a real response body), which Dio surfaces as an
      // exception rather than a normal response — same body shape either
      // way, so it's parsed the same way here.
      final data = e.response?.data;
      if (data != null) return _parseResponse(e.response?.statusCode, data);
      return const ZoneLookupResult.none();
    } catch (_) {
      // Best-effort beyond the above — zone is used for display/filtering,
      // not a blocking requirement, so any other failure just leaves it
      // unset rather than surfacing an error.
      return const ZoneLookupResult.none();
    }
  }

  ZoneLookupResult _parseResponse(int? statusCode, dynamic data) {
    if (data is! Map) return const ZoneLookupResult.none();
    final body = data as Map<String, dynamic>;
    // Same `is_success`/`data` envelope as the rest of this app's
    // endpoints — e.g. `{"is_success": true, "data": {"id": 22, ...}}`.
    if (body['is_success'] == true && body['data'] is Map) {
      final zone = body['data'] as Map<String, dynamic>;
      if (zone['id'] != null) {
        return ZoneLookupResult.resolved(Zone.fromJson(zone));
      }
    }
    final bodyStatusCode = body['statusCode'];
    if (body['is_success'] == false &&
        (bodyStatusCode == 404 || statusCode == 404)) {
      final message = body['message'] as String?;
      if (message != null && message.isNotEmpty) {
        return ZoneLookupResult.unavailable(message);
      }
    }
    return const ZoneLookupResult.none();
  }
}
