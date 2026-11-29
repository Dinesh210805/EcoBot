import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocationResult {
  final double latitude;
  final double longitude;
  final String? city;
  final String source;

  const LocationResult({
    required this.latitude,
    required this.longitude,
    this.city,
    required this.source,
  });

  LatLng get latLng => LatLng(latitude, longitude);
}

class LocationService {
  final Dio _dio;

  LocationService({Dio? dio}) : _dio = dio ?? Dio();

  Future<LocationResult?> determineLocation() async {
    final gps = await _tryGps();
    if (gps != null) return gps;

    final ip = await _tryIpGeo();
    if (ip != null) return ip;

    final saved = await _trySaved();
    if (saved != null) return saved;

    return null;
  }

  Future<LocationResult?> _tryGps() async {
    try {
      final permission = await Geolocator.requestPermission();
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 8),
        ),
      );
      final city = await _reverseGeocode(pos.latitude, pos.longitude);
      return LocationResult(
        latitude: pos.latitude,
        longitude: pos.longitude,
        city: city,
        source: 'gps',
      );
    } catch (_) {
      return null;
    }
  }

  Future<LocationResult?> _tryIpGeo() async {
    try {
      final resp = await _dio.get(
        'http://ip-api.com/json',
        options: Options(receiveTimeout: const Duration(seconds: 5)),
      );
      if (resp.statusCode == 200 && resp.data['status'] == 'success') {
        final lat = (resp.data['lat'] as num).toDouble();
        final lon = (resp.data['lon'] as num).toDouble();
        final city = resp.data['city'] as String?;
        return LocationResult(
          latitude: lat,
          longitude: lon,
          city: city,
          source: 'ip',
        );
      }
    } catch (_) {}
    return null;
  }

  Future<LocationResult?> _trySaved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lat = prefs.getDouble('saved_lat');
      final lng = prefs.getDouble('saved_lng');
      final city = prefs.getString('saved_city');
      if (lat != null && lng != null) {
        return LocationResult(
          latitude: lat,
          longitude: lng,
          city: city,
          source: 'saved',
        );
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _reverseGeocode(double lat, double lng) async {
    try {
      final resp = await _dio.get(
        'https://nominatim.openstreetmap.org/reverse',
        queryParameters: {'lat': lat, 'lon': lng, 'format': 'json'},
        options: Options(
          receiveTimeout: const Duration(seconds: 4),
          headers: {'User-Agent': 'EcoBot/1.0'},
        ),
      );
      if (resp.statusCode == 200) {
        final addr = resp.data['address'];
        if (addr != null) {
          return addr['city'] ??
              addr['town'] ??
              addr['village'] ??
              addr['county'] as String?;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> savePreferredLocation(
    double lat,
    double lng, {
    String? city,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('saved_lat', lat);
    await prefs.setDouble('saved_lng', lng);
    if (city != null) await prefs.setString('saved_city', city);
  }
}
