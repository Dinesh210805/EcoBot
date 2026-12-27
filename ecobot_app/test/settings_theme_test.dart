import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/features/settings/settings_screen.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';

import 'classification_service_test.dart' show FakeConnectivity;
import 'fakes.dart' show NoModelManager;

/// Settings inside a MaterialApp that follows `appThemeProvider`, as
/// `EcoBotApp` does.
Widget settingsApp() {
  return ProviderScope(
    overrides: [
      modelManagerProvider.overrideWith(NoModelManager.new),
      connectivityServiceProvider.overrideWithValue(
        FakeConnectivity(online: false),
      ),
      packVersionProvider.overrideWith((ref) async => 1),
    ],
    child: Consumer(
      builder: (context, ref, _) => MaterialApp(
        theme: themeFor(ref.watch(appThemeProvider)),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const SettingsScreen(),
      ),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'EcoBot',
      packageName: 'com.ecobot.app',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  testWidgets('picking White restyles the app and saves the choice', (
    tester,
  ) async {
    await tester.pumpWidget(settingsApp());
    await tester.pumpAndSettle();

    ThemeData theme() =>
        tester.widget<MaterialApp>(find.byType(MaterialApp)).theme!;
    expect(theme().brightness, Brightness.dark, reason: 'black at first run');

    await tester.tap(find.text('White'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(AppThemeNotifier.prefsKey), 'white');
    expect(theme().brightness, Brightness.light);
  });

  testWidgets('the cloud form stays closed until opened', (tester) async {
    await tester.pumpWidget(settingsApp());
    await tester.pumpAndSettle();
    expect(find.text('Off. Nothing leaves your phone.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text('Cloud provider'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
  });
}
