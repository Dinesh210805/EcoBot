import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ecobot_app/core/ai/model_catalog.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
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
        overrides: [
          apiConfigProvider.overrideWithValue(config),
          contentPackProvider.overrideWith(
            (ref) =>
                jsonDecode(File('assets/pack/pack.json').readAsStringSync())
                    as Map<String, dynamic>,
          ),
          modelCatalogProvider.overrideWithValue(
            ModelCatalog.parse(File('assets/models.json').readAsStringSync()),
          ),
        ],
        child: EcoBotApp(apiConfig: config),
      ),
    );
    await tester.pump();
    expect(find.textContaining("Hi! I'm EcoBot"), findsOneWidget);
    expect(find.text('Ask'), findsOneWidget);
  });
}
