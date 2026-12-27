import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:ecobot_app/core/geo/facility_ranking.dart';

/// F8: the offline list is nearest first with a location, by place without.
void main() {
  final rows = <Map<String, Object?>>[
    {'name': 'Delhi Recycler', 'city': 'Delhi', 'lat': 28.61, 'lng': 77.21},
    {
      'name': 'Koramangala E-waste',
      'city': 'Bengaluru',
      'lat': 12.93,
      'lng': 77.62,
    },
    {'name': 'Andheri Drop-off', 'city': 'Mumbai', 'lat': 19.12, 'lng': 72.85},
    {
      'name': 'Bengaluru Central',
      'city': 'Bengaluru',
      'lat': 12.97,
      'lng': 77.59,
    },
  ];

  test('with a location: nearest first, each with a distance', () {
    const majestic = LatLng(12.97, 77.57);
    final ranked = rankFacilities(rows, from: majestic);

    expect(ranked.map((f) => f.row['name']), [
      'Bengaluru Central',
      'Koramangala E-waste',
      'Andheri Drop-off',
      'Delhi Recycler',
    ]);
    expect(ranked.first.distanceKm, lessThan(10));
    expect(ranked.last.distanceKm, greaterThan(1500));
  });

  test('without a location: by city, then name, with no distance', () {
    final ranked = rankFacilities(rows);

    expect(ranked.map((f) => f.row['name']), [
      'Bengaluru Central',
      'Koramangala E-waste',
      'Delhi Recycler',
      'Andheri Drop-off',
    ]);
    expect(ranked.every((f) => f.distanceKm == null), isTrue);
  });

  test('a search matches every word in name, address or city', () {
    const row = {
      'name': 'Dry waste centre',
      'address': 'Ward 3, Oulgaret, Puducherry',
      'city': 'Oulgaret',
    };

    expect(matchesPlace(row, 'oulgaret'), isTrue);
    expect(matchesPlace(row, ' Dry, PUDUCHERRY '), isTrue);
    expect(matchesPlace(row, 'dry chennai'), isFalse);
    expect(matchesPlace(row, ''), isTrue);
  });
}
