import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import '../../models/picked_location.dart';
import 'last_known_location.dart';

/// Why a [DeviceInfoService.currentLocationStatus] call couldn't produce a
/// usable fix — lets callers distinguish "ask for permission" from "turn on
/// GPS" from "got nothing, try again" UI, which a plain `null` coordinate
/// string can't.
enum LocationStatus {
  /// A fresh position was obtained — coordinates are available.
  available,

  /// Location services (GPS) are off at the OS level.
  serviceDisabled,

  /// Permission was denied (but can be asked for again).
  permissionDenied,

  /// Permission was permanently denied — only Settings can fix this.
  permissionDeniedForever,

  /// Something else went wrong (e.g. the position request itself failed).
  unavailable,
}

/// Best-effort device name and current coordinates for login telemetry.
/// Both fall back to null when unavailable rather than blocking login.
class DeviceInfoService {
  static Future<String?> deviceName() async {
    try {
      final plugin = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final info = await plugin.androidInfo;
        return '${info.manufacturer} ${info.model}';
      }
      if (Platform.isIOS) {
        final info = await plugin.iosInfo;
        return info.utsname.machine;
      }
    } catch (_) {
      // Ignored — device name is best-effort.
    }
    return null;
  }

  /// Returns "lat,lng", or null if location is unavailable/denied.
  static Future<String?> loginCoordinates() async {
    final position = await _currentPosition();
    if (position == null) return null;
    return '${position.latitude},${position.longitude}';
  }

  /// Returns "lat,lng" for [addressLine] (forward-geocoded), or — when
  /// [addressLine] is `null`/blank, or geocoding fails/finds nothing — falls
  /// back to the device's live GPS position via [loginCoordinates]. Used to
  /// send the coordinates of whichever address the customer explicitly
  /// selected on the home screen (see `AppState.selectedAddress`) rather
  /// than always sending wherever the phone currently is, which may not be
  /// the same place if they picked a saved address like "Office".
  static Future<String?> orderCoordinates({String? addressLine}) async {
    if (addressLine == null || addressLine.trim().isEmpty) {
      return loginCoordinates();
    }
    try {
      final locations = await Geocoding().locationFromAddress(addressLine);
      if (locations.isEmpty) return await loginCoordinates();
      final location = locations.first;
      return '${location.latitude},${location.longitude}';
    } catch (_) {
      // Geocoding failed (no network, address not resolvable, etc.) — fall
      // back to live GPS rather than sending no coordinates at all.
      return await loginCoordinates();
    }
  }

  /// Reverse-geocodes [latitude]/[longitude] (a dropped pin or dragged map
  /// center on [LocationMapPickerScreen]) into a [PickedLocation] — `null`
  /// if geocoding fails or finds nothing for that point.
  static Future<PickedLocation?> reverseGeocode(
    double latitude,
    double longitude,
  ) async {
    try {
      final placemarks = await Geocoding().placemarkFromCoordinates(
        latitude,
        longitude,
      );
      if (placemarks.isEmpty) return null;
      final place = placemarks.first;
      final line = [
        place.street,
        place.subLocality,
        place.locality,
        place.administrativeArea,
        place.postalCode,
      ].where((p) => p != null && p.isNotEmpty).join(', ');
      return PickedLocation(
        latitude: latitude,
        longitude: longitude,
        formattedAddress: line,
        locality: place.locality,
        administrativeArea: place.administrativeArea,
        postalCode: place.postalCode,
      );
    } catch (_) {
      return null;
    }
  }

  /// Returns a short, human-readable "locality, administrative area" string
  /// (e.g. "Udaipur, Rajasthan") for the device's current position, or null
  /// if location/geocoding is unavailable, denied, or fails.
  /// Address line from the last successful lookup. The launch screen resolves
  /// it before the dashboard opens, so the dashboard header doesn't have to
  /// wait on a second GPS fix and reverse-geocode.
  static String? _cachedAddress;
  static DateTime? _cachedAddressAt;

  static Future<String?> currentAddress() async {
    final cachedAt = _cachedAddressAt;
    if (_cachedAddress != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _positionCacheTtl) {
      return _cachedAddress;
    }
    // Join a lookup that's already running (e.g. the launch screen's) rather
    // than starting a second GPS fix and reverse-geocode.
    final inFlight = _addressInFlight;
    if (inFlight != null) return inFlight;
    final lookup = _lookupAddress();
    _addressInFlight = lookup;
    try {
      final address = await lookup;
      if (address != null) {
        _cachedAddress = address;
        _cachedAddressAt = DateTime.now();
        LastKnownLocation.write(address);
      }
      return address;
    } finally {
      _addressInFlight = null;
    }
  }

  static Future<String?>? _addressInFlight;

  static Future<String?> _lookupAddress() async {
    try {
      final position = await _currentPosition();
      if (position == null) return null;

      final placemarks = await Geocoding().placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );
      if (placemarks.isEmpty) return null;

      final place = placemarks.first;
      final parts = [
        place.locality,
        place.administrativeArea,
      ].where((p) => p != null && p.isNotEmpty).toList();
      return parts.isEmpty ? null : parts.join(', ');
    } catch (_) {
      // Ignored — address is best-effort.
      return null;
    }
  }

  static Future<Position?> _currentPosition() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return null;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }

      // One GPS fix per launch: the launch screen, the zone lookup and the
      // address lookup all ask for position, so reuse a fresh fix instead of
      // waiting on the GPS three times in a row.
      final cachedAt = _cachedPositionAt;
      final cached = _cachedPosition;
      if (cached != null &&
          cachedAt != null &&
          DateTime.now().difference(cachedAt) < _positionCacheTtl) {
        return cached;
      }

      // shortcut: a cold GPS fix can hang with no timeout (indoors, emulator),
      // so cap it and fall back to the last known fix; upgrade to a retry loop if users still see no location.
      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 10),
          ),
        );
      } on TimeoutException {
        position = await Geolocator.getLastKnownPosition();
      }
      if (position != null) {
        _cachedPosition = position;
        _cachedPositionAt = DateTime.now();
      }
      return position;
    } catch (_) {
      // Ignored — position is best-effort.
      return null;
    }
  }

  /// Like [loginCoordinates], but reports *why* a fix couldn't be obtained
  /// instead of silently returning null — needed to show the right
  /// "turn on location" / "open settings" UI rather than a generic empty
  /// state. Requests permission (prompting the OS dialog) if not yet
  /// decided, same as [_currentPosition].
  /// Coordinates (and when they were obtained) from the last fresh
  /// [Geolocator.getCurrentPosition] call this app session, shared across
  /// every caller — "Use current location" mode re-resolves a fix from
  /// scratch on every fresh `ProvidersScreen` push (e.g. each time the
  /// customer opens a different category from Home), and a cold GPS fix
  /// commonly takes several seconds, which was the dominant chunk of that
  /// screen's "too slow to open" feel. Reusing a fix this recent is
  /// indistinguishable from a fresh one for picking a service zone/provider
  /// list, so there's no accuracy tradeoff worth a multi-second wait.
  static Position? _cachedPosition;
  static DateTime? _cachedPositionAt;
  static const _positionCacheTtl = Duration(minutes: 2);

  static Future<(LocationStatus, String?)> currentLocationStatus() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return (LocationStatus.serviceDisabled, null);

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        return (LocationStatus.permissionDenied, null);
      }
      if (permission == LocationPermission.deniedForever) {
        return (LocationStatus.permissionDeniedForever, null);
      }

      final cachedAt = _cachedPositionAt;
      final cached = _cachedPosition;
      if (cached != null &&
          cachedAt != null &&
          DateTime.now().difference(cachedAt) < _positionCacheTtl) {
        return (
          LocationStatus.available,
          '${cached.latitude},${cached.longitude}',
        );
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
        ),
      );
      _cachedPosition = position;
      _cachedPositionAt = DateTime.now();
      return (
        LocationStatus.available,
        '${position.latitude},${position.longitude}',
      );
    } catch (_) {
      return (LocationStatus.unavailable, null);
    }
  }
}
