// ignore_for_file: invalid_use_of_visible_for_testing_member

// Renders the README screenshots from the real widgets, with real fonts.
//
// Run from ecobot_app/:
//   flutter test tool/readme_screenshots_test.dart --update-goldens
// Writes PNGs to docs/screenshots/. It lives outside test/ on purpose: font
// rasterising differs between operating systems, so these images are
// pictures for the README, not goldens that CI compares.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/ai/model_catalog.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/features/history/history_screen.dart';
import 'package:ecobot_app/features/nearby/nearby_screen.dart';
import 'package:ecobot_app/features/settings/settings_screen.dart';

import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/features/chat/chat_screen.dart';
import 'package:ecobot_app/models/waste_classification.dart';

import '../test/accessibility_test.dart' show app;
import '../test/fakes.dart' show FakeClassificationService;
import '../test/history_screen_test.dart' show MemoryHistory, row;

/// A model manager that reports the offline model as ready, so the
/// screenshots show the app as a user with the model sees it.
class ReadyModelManager extends ModelManager {
  @override
  ModelState build() {
    final catalog = ModelCatalog.parse(
      File('assets/models.json').readAsStringSync(),
    );
    return ModelReady(catalog.entries.first, '/model.litertlm');
  }
}

/// Answers every item like a real on-device answer for a used AA battery.
class ShowcaseService extends FakeClassificationService {
  @override
  Future<ClassificationResult> classify(
    String itemName, {
    List<String> replies = const [],
    String? earlierItem,
    void Function(ClassificationResult early)? onEarly,
  }) async {
    return ClassificationResult(
      classification: WasteClassification.fromContract(
        const {
          'category': 'hazardous',
          'bin_color': 'red',
          'bin_label': 'Hazardous Waste',
          'recyclable': false,
          'confidence': 'high',
          'reply':
              "Careful with this one! Old batteries are hazardous, so they "
              'never go in the regular dustbin.',
          'reason':
              'Batteries hold heavy metals and can catch fire when crushed.',
          'preparation_steps': [
            'Tape both ends of the battery.',
            'Keep it dry, in a small box or bag.',
            'Hand it to an e-waste or hazardous-waste collection point.',
          ],
          'safety_notes':
              'Never put batteries in the dry-waste bin: they can start fires.',
          'special_facility_required': true,
          'clarification_question': null,
        },
        itemName: itemName,
        source: ClassificationSource.local,
      ),
      method: 'on_device_rag',
      responseTimeMs: 1,
    );
  }
}

/// The Flutter SDK's cache folder, found from the running test binary.
String _sdkCache() {
  final path = Platform.resolvedExecutable.replaceAll('\\', '/');
  return path.substring(0, path.indexOf('/bin/cache/') + '/bin/cache'.length);
}

Future<void> _loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final file in files) {
    final bytes = File(file).readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Future<void> _loadFonts() async {
  final material = '${_sdkCache()}/artifacts/material_fonts';
  await _loadFont('Roboto', [
    '$material/roboto-regular.ttf',
    '$material/roboto-medium.ttf',
    '$material/roboto-bold.ttf',
  ]);
  await _loadFont('MaterialIcons', ['$material/materialicons-regular.otf']);
  await _loadFont('ArchivoBlack', ['assets/fonts/ArchivoBlack-Regular.ttf']);
  await _loadFont('VT323', ['assets/fonts/VT323-Regular.ttf']);
  await _loadFont('Righteous', ['assets/fonts/Righteous-Regular.ttf']);
  await _loadFont('CourierPrime', [
    'assets/fonts/CourierPrime-Regular.ttf',
    'assets/fonts/CourierPrime-Bold.ttf',
  ]);
}

/// A phone-sized view: 1080 × 2400 pixels at density 3 (360 × 800).
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Lets asset images (the logo) finish decoding before a screenshot.
Future<void> _decodeImages(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      final image = element.widget as Image;
      await precacheImage(image.image, element);
    }
  });
  await tester.pumpAndSettle();
}

Future<void> _shoot(WidgetTester tester, String name) async {
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../../docs/screenshots/$name.png'),
  );
}

void main() {
  setUpAll(_loadFonts);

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
    testWidgets('scan answer in ${theme.name}', (tester) async {
      _phone(tester);
      await tester.pumpWidget(
        app(
          const Scaffold(body: SafeArea(child: ChatScreen())),
          theme: theme,
          modelManager: ReadyModelManager.new,
          service: ShowcaseService(),
        ),
      );
      await _decodeImages(tester);
      await tester.enterText(find.byType(TextField), 'used AA battery');
      await tester.tap(find.byTooltip('Get answer'));
      await tester.pumpAndSettle();
      // Show the start of EcoBot's answer, as a user sees it arrive.
      await tester.ensureVisible(find.textContaining('Careful with this one'));
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await _shoot(tester, 'scan-${theme.name}');
    });
  }

  testWidgets('settings theme picker', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      app(const SettingsScreen(), modelManager: ReadyModelManager.new),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Theme'));
    await tester.pumpAndSettle();
    await _shoot(tester, 'settings-themes');
  });

  testWidgets('nearby', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      app(
        const Scaffold(body: SafeArea(child: NearbyScreen())),
        modelManager: ReadyModelManager.new,
      ),
    );
    await tester.pumpAndSettle();
    await _shoot(tester, 'nearby');
  });

  testWidgets('history', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      app(
        const Scaffold(body: SafeArea(child: HistoryScreen())),
        modelManager: ReadyModelManager.new,
        history: MemoryHistory([
          row('1', 'used AA battery'),
          row('2', 'plastic water bottle'),
          row('3', 'banana peel'),
        ]),
      ),
    );
    await tester.pumpAndSettle();
    await _shoot(tester, 'history');
  });
}
