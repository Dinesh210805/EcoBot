import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ecobot_app/core/geo/location_service.dart';
import 'package:ecobot_app/features/nearby/nearby_screen.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';

import 'classification_service_test.dart' show FakeConnectivity;

class _Phone extends LocationService {
  _Phone(this.here);

  final LatLng? here;
  int asked = 0;

  @override
  Future<LatLng?> current() async {
    asked++;
    return here;
  }
}

Map<String, Object?> _place(String name, String city, double lat, double lng) =>
    {
      'name': name,
      'city': city,
      'address': city,
      'lat': lat,
      'lng': lng,
      'source': 'test',
      'source_date': '2026-11-19',
      'accepts': ['dry_waste'],
    };

final _places = [
  _place('Adyar centre', 'Chennai', 13.00, 80.25),
  _place('Reddiarpalayam centre', 'Oulgaret', 11.93, 79.80),
];

Widget _app(_Phone phone, {required bool active}) => ProviderScope(
  overrides: [
    locationServiceProvider.overrideWithValue(phone),
    facilitiesProvider.overrideWith((ref) async => _places),
    connectivityServiceProvider.overrideWithValue(
      FakeConnectivity(online: false),
    ),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: NearbyScreen(active: active)),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('asks where the phone is once, when the tab is opened', (
    tester,
  ) async {
    final phone = _Phone(const LatLng(11.94, 79.81));
    await tester.pumpWidget(_app(phone, active: false));
    await tester.pumpAndSettle();
    expect(phone.asked, 0);

    await tester.pumpWidget(_app(phone, active: true));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_app(phone, active: false));
    await tester.pumpWidget(_app(phone, active: true));
    await tester.pumpAndSettle();

    expect(phone.asked, 1);
    // The closest place is first, though Chennai comes first by name.
    final near = tester.getTopLeft(find.text('Reddiarpalayam centre')).dy;
    final far = tester.getTopLeft(find.text('Adyar centre')).dy;
    expect(near, lessThan(far));
  });

  testWidgets('without a location the list and the search still work', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_Phone(null), active: true));
    await tester.pumpAndSettle();
    expect(find.text('Adyar centre'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'oulgaret');
    await tester.pumpAndSettle();
    expect(find.text('Adyar centre'), findsNothing);
    expect(find.text('Reddiarpalayam centre'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'nowhere');
    await tester.pumpAndSettle();
    expect(find.textContaining('No places found'), findsOneWidget);
    expect(find.text('Search in Maps'), findsOneWidget);
  });
}
