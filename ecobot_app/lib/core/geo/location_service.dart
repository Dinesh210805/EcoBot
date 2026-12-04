import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the user is, from the phone only: GPS, or the last place saved.
///
/// - Contract: never calls the network (F11). [saved] never asks for a
///   permission; [current] may, so call it only after the user asks.
/// - Fails: no permission, no fix in 8 s or a plugin error → null.
/// - Reads/Writes: prefs `saved_lat`, `saved_lng`.
class LocationService {
  static const _latKey = 'saved_lat';
  static const _lngKey = 'saved_lng';

  /// The last location [current] found, without asking for anything.
  Future<LatLng?> saved() async {
    final prefs = await SharedPreferences.getInstance();
    final lat = prefs.getDouble(_latKey);
    final lng = prefs.getDouble(_lngKey);
    if (lat == null || lng == null) return null;
    return LatLng(lat, lng);
  }

  /// A GPS fix, saved for next time; asks for permission if needed.
  Future<LatLng?> current() async {
    try {
      final permission = await Geolocator.requestPermission();
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 8),
        ),
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_latKey, position.latitude);
      await prefs.setDouble(_lngKey, position.longitude);
      return LatLng(position.latitude, position.longitude);
    } on Exception {
      // Location services off, a timeout, or a plugin error: no location.
      return null;
    }
  }
}
