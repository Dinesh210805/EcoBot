import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/geo/directions.dart';

void main() {
  test('searches the name and address when there is an address', () {
    final url = directionsUrl({
      'name': 'Green Waves & Co',
      'address': 'Sy. No. 43/1, Gajuwaka',
      'lat': 17.68,
      'lng': 83.21,
    });

    expect(url.host, 'www.google.com');
    expect(url.queryParameters['api'], '1');
    expect(
      url.queryParameters['destination'],
      'Green Waves & Co, Sy. No. 43/1, Gajuwaka',
    );
    expect(url.toString(), contains('Green+Waves+%26+Co'));
  });

  test('uses the coordinates when there is no address', () {
    final url = directionsUrl({
      'name': 'Drop-off',
      'address': '',
      'lat': 12.93,
      'lng': 77.62,
    });

    expect(url.queryParameters['destination'], '12.93,77.62');
  });
}
