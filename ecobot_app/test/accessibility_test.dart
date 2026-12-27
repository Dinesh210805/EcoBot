import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/features/engine/engine_screen.dart';
import 'package:ecobot_app/features/history/history_screen.dart';
import 'package:ecobot_app/features/guides/guides_screen.dart';
import 'package:ecobot_app/features/nearby/nearby_screen.dart';
import 'package:ecobot_app/features/chat/chat_screen.dart';
import 'package:ecobot_app/features/settings/settings_screen.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/services/history_service.dart';
import 'package:ecobot_app/providers.dart';

import 'classification_service_test.dart' show FakeConnectivity;
import 'history_screen_test.dart' show MemoryHistory, row;
import 'fakes.dart'
    show
        FakeClassificationService,
        FakeHistoryService,
        NoModelManager,
        shippedGuides;

const _facility = <String, Object?>{
  'name': 'Koramangala E-waste Centre',
  'city': 'Bengaluru',
  'address': '80 Feet Road',
  'lat': 12.93,
  'lng': 77.62,
  'phone': '080 1234 5678',
  'source': 'CPCB list',
  'source_date': '2026-11-01',
  'accepts': ['e_waste', 'hazardous'],
};

/// [screen] inside [theme], the app's strings and test providers.
Widget app(
  Widget screen, {
  double textScale = 1,
  HistoryService? history,
  AppTheme theme = AppTheme.black,
  ModelManager Function() modelManager = NoModelManager.new,
  ClassificationService? service,
  GemmaService? gemma,
}) {
  return ProviderScope(
    overrides: [
      classificationServiceProvider.overrideWithValue(
        service ?? FakeClassificationService(),
      ),
      if (gemma != null) gemmaServiceProvider.overrideWithValue(gemma),
      historyServiceProvider.overrideWithValue(history ?? FakeHistoryService()),
      modelManagerProvider.overrideWith(modelManager),
      connectivityServiceProvider.overrideWithValue(
        FakeConnectivity(online: false),
      ),
      guidesProvider.overrideWithValue(shippedGuides()),
      facilitiesProvider.overrideWith((ref) async => [_facility]),
      packVersionProvider.overrideWith((ref) async => 1),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: themeFor(theme),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: screen,
    ),
  );
}

Future<void> expectAccessible(WidgetTester tester) async {
  final handle = tester.ensureSemantics();
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  handle.dispose();
}

/// The chat with the red card for "cell: AA battery", answered by tapping
/// the quick reply, as a user would.
Future<void> pumpChatWithCard(
  WidgetTester tester, {
  double textScale = 1,
  AppTheme theme = AppTheme.black,
  ModelManager Function() modelManager = NoModelManager.new,
}) async {
  await tester.pumpWidget(
    app(
      const Scaffold(body: ChatScreen()),
      textScale: textScale,
      theme: theme,
      modelManager: modelManager,
    ),
  );
  await tester.enterText(find.byType(TextField), 'cell');
  await tester.tap(find.byTooltip('Get answer'));
  await tester.pumpAndSettle();
  // At large text sizes the chip can sit past the fold; scroll as a user would.
  final chip = find.widgetWithText(ActionChip, 'AA battery');
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pumpAndSettle();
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

  for (final theme in AppTheme.values) {
    testWidgets('${theme.name}: Chat with a result card', (tester) async {
      // Tall enough for the whole card: the contrast check misreads clipped text.
      tester.view.physicalSize = const Size(1080, 3600);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pumpChatWithCard(tester, theme: theme);
      expect(find.text('Special care (hazardous)'), findsOneWidget);
      await expectAccessible(tester);
    });

    testWidgets(
      '${theme.name}: Chat with a result card does not overflow at 200% text',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        await pumpChatWithCard(tester, textScale: 2, theme: theme);

        expect(find.text('Special care (hazardous)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('${theme.name}: History', (tester) async {
      await tester.pumpWidget(
        app(
          const Scaffold(body: HistoryScreen()),
          history: MemoryHistory([row('1', 'plastic bottle')]),
          theme: theme,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('plastic bottle'), findsOneWidget);
      await expectAccessible(tester);
    });

    testWidgets('${theme.name}: Nearby (list)', (tester) async {
      await tester.pumpWidget(
        app(const Scaffold(body: NearbyScreen()), theme: theme),
      );
      await tester.pumpAndSettle();
      expect(find.text('Koramangala E-waste Centre'), findsOneWidget);
      await expectAccessible(tester);
    });

    testWidgets('${theme.name}: Guides', (tester) async {
      await tester.pumpWidget(
        app(
          Scaffold(body: GuidesScreen(onFindDropOff: (_) {})),
          theme: theme,
        ),
      );
      await tester.pumpAndSettle();
      await expectAccessible(tester);
      await tester.tap(find.text('The four bins at home'));
      await tester.pumpAndSettle();
      expect(find.text('What to do'), findsOneWidget);
      await expectAccessible(tester);
    });

    testWidgets('${theme.name}: Engine, also at 200% text', (tester) async {
      tester.view.physicalSize = const Size(1080, 7200);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(const EngineScreen(), theme: theme));
      await tester.pump();
      await expectAccessible(tester);

      await tester.pumpWidget(
        app(const EngineScreen(), theme: theme, textScale: 2),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('${theme.name}: Settings', (tester) async {
      await tester.pumpWidget(app(const SettingsScreen(), theme: theme));
      await tester.pumpAndSettle();
      expect(find.text('Cloud provider'), findsWidgets);
      await expectAccessible(tester);
    });
  }
}
