import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ecobot_app/main.dart';
import 'package:ecobot_app/providers.dart';

void main() {
  // This smoke test pumps the whole app, and several screens hit SQLite in
  // `initState` (the map screen loads complaints, for one). The Flutter test VM
  // has no platform channels, so `sqflite` has no factory registered and every
  // one of those calls throws `databaseFactory not initialized`. Pointing the
  // global factory at the FFI implementation gives the test a real in-process
  // SQLite instead, which is what a full-app smoke test actually needs.
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('EcoBot app loads', (WidgetTester tester) async {
    final config = ApiConfig();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiConfigProvider.overrideWithValue(config)],
        child: EcoBotApp(apiConfig: config, setupComplete: true),
      ),
    );
    await tester.pump();
    expect(find.text('Eco AI'), findsOneWidget);
  });
}
