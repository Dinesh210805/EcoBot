import 'package:latlong2/latlong.dart';

import 'package:ecobot_app/core/geo/haversine.dart';

/// One drop-off point, with its distance from the user when that is known.
class RankedFacility {
  const RankedFacility(this.row, this.distanceKm);

  /// A `facilities` row from `AppDatabase.facilities`.
  final Map<String, Object?> row;
  final double? distanceKm;
}

/// Orders [rows] for the Nearby list: nearest first when [from] is known,
/// otherwise by city, then name (rows then carry no distance).
///
/// - Contract: pure; [rows] is not changed.
List<RankedFacility> rankFacilities(
  List<Map<String, Object?>> rows, {
  LatLng? from,
}) {
  if (from == null) {
    final byPlace = [for (final row in rows) RankedFacility(row, null)];
    byPlace.sort((a, b) {
      final city = _text(a.row, 'city').compareTo(_text(b.row, 'city'));
      return city != 0
          ? city
          : _text(a.row, 'name').compareTo(_text(b.row, 'name'));
    });
    return byPlace;
  }
  final byDistance = [
    for (final row in rows)
      RankedFacility(
        row,
        haversineDistance(
          from.latitude,
          from.longitude,
          (row['lat'] as num).toDouble(),
          (row['lng'] as num).toDouble(),
        ),
      ),
  ];
  byDistance.sort((a, b) => a.distanceKm!.compareTo(b.distanceKm!));
  return byDistance;
}

/// Whether [row] matches every word of [query] in its name, address or city.
/// A blank query matches every row.
bool matchesPlace(Map<String, Object?> row, String query) {
  final text = [for (final key in _searched) _text(row, key)].join(' ');
  return query
      .toLowerCase()
      .split(RegExp(r'[\s,]+'))
      .every((word) => text.contains(word));
}

const _searched = ['name', 'address', 'city', 'pincode'];

String _text(Map<String, Object?> row, String key) =>
    (row[key] as String? ?? '').toLowerCase();
