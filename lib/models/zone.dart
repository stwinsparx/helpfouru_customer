/// The customer's service zone, resolved from `GET /customer/zone` — e.g.
/// `{"id": 22, "zone_name": "Udaipur", "zone_pincode": "313001",
/// "zone_commission_in_percent": 10, "matched_by": "polygon"}`.
///
/// [id] is sent as `zone_id` on other endpoints (provider listing,
/// emergency contacts) in place of raw coordinates, so results can be
/// filtered by zone directly rather than the backend re-deriving it from
/// lat/long on every request.
class Zone {
  const Zone({required this.id, required this.zoneName, this.zonePincode});

  final int id;
  final String zoneName;
  final String? zonePincode;

  factory Zone.fromJson(Map<String, dynamic> json) => Zone(
    id: json['id'] as int,
    zoneName: json['zone_name'] as String? ?? '',
    zonePincode: json['zone_pincode'] as String?,
  );
}
