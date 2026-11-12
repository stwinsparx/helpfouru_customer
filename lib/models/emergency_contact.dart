/// A single row of `GET /provider/emergency-contacts`.
class EmergencyContact {
  const EmergencyContact({
    this.id,
    required this.label,
    required this.phone,
    this.description,
  });

  /// Used to log a call via `POST /provider/emergency-contacts/:id/call` —
  /// `null` if the API didn't send a recognisable id, in which case the
  /// call itself still goes through but isn't logged (see
  /// `_EmergencyContactRow`).
  final int? id;

  /// e.g. "Police - Manak Chowk, Ratlam" — already includes the
  /// location/station name, per the API, not composed client-side.
  final String label;
  final String phone;

  /// e.g. "Police Assistance" — a short category/purpose line, shown as a
  /// subtitle under [label] when present.
  final String? description;

  factory EmergencyContact.fromJson(Map<String, dynamic> json) =>
      EmergencyContact(
        id: int.tryParse(json['id']?.toString() ?? ''),
        label: json['contact_name'] as String? ?? '',
        phone: json['mobile_number'] as String? ?? '',
        description: json['description'] as String?,
      );
}
