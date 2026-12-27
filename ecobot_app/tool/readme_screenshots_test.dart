// ignore_for_file: invalid_use_of_visible_for_testing_member

// Renders the README screenshots from the real widgets, with real fonts.
//
// Run from ecobot_app/:
//   flutter test tool/readme_screenshots_test.dart --update-goldens
// Writes PNGs to docs/screenshots/. It lives outside test/ on purpose: font
// rasterising differs between operating systems, so these images are
// pictures for the README, not goldens that CI compares.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/app_shell.dart';
import 'package:ecobot_app/core/ai/engine_status.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/core/ai/model_catalog.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/features/settings/settings_screen.dart';

import 'package:ecobot_app/core/geo/location_service.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/models/waste_classification.dart';
import 'package:ecobot_app/providers.dart';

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

InferenceRun _run(
  RunKind kind,
  int promptTokens,
  int outputTokens,
  double speed,
  int firstTokenMs,
  int totalMs,
) => InferenceRun(
  kind: kind,
  at: DateTime(2026, 12, 27),
  promptTokens: promptTokens,
  outputTokens: outputTokens,
  firstTokenMs: firstTokenMs,
  tokensPerSecond: speed,
  totalMs: totalMs,
  backend: 'gpu',
  estimated: false,
  cutOff: false,
);

/// Runs measured on a phone; see docs/eval/phone-engine.md.
final _runs = [
  _run(RunKind.bin, 964, 135, 14.4, 1293, 10583),
  _run(RunKind.guide, 441, 80, 16, 905, 5835),
  _run(RunKind.speedTest, 47, 101, 17.9, 259, 5819),
];

/// The engine loaded, with [_runs] behind it.
GemmaService _showcaseEngine() {
  final gemma = GemmaService();
  gemma.status.value = const EngineReady(backend: 'gpu', loadMs: 9894);
  gemma.runs.value = _runs;
  return gemma;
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
          'bin_color': 'black',
          'bin_label': 'Special Care Waste',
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
            'Give it to a battery or e-waste collector.',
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
      responseTimeMs: _runs.first.totalMs,
      searchMs: 6,
      run: _runs.first,
    );
  }
}

/// A phone in the middle of Chennai.
class _InChennai extends LocationService {
  @override
  Future<LatLng?> saved() async => const LatLng(13.06, 80.24);

  @override
  Future<LatLng?> current() => saved();
}

/// The places of the shipped pack, as `AppDatabase.facilities` returns them.
List<Map<String, Object?>> _shippedPlaces() {
  final pack = jsonDecode(File('assets/pack/pack.json').readAsStringSync());
  return [
    for (final place in pack['facilities'] as List)
      {
        ...place as Map<String, dynamic>,
        'accepts': List<String>.from(place['accepts'] as List),
      },
  ];
}

/// The whole app, with its tabs, on the screenshot providers.
Widget _shell({AppTheme theme = AppTheme.black, MemoryHistory? history}) => app(
  ProviderScope(
    overrides: [
      locationServiceProvider.overrideWithValue(_InChennai()),
      facilitiesProvider.overrideWith((ref) async => _shippedPlaces()),
    ],
    child: const AppShell(),
  ),
  theme: theme,
  modelManager: ReadyModelManager.new,
  service: ShowcaseService(),
  gemma: _showcaseEngine(),
  history: history,
);

Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await tester.pumpAndSettle();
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
  await _loadFont(monoFont, [
    'assets/fonts/JetBrainsMono-Regular.ttf',
    'assets/fonts/JetBrainsMono-Bold.ttf',
  ]);
  await _loadFont('EcoIcons', ['assets/fonts/EcoIcons.ttf']);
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
    testWidgets('chat answer in ${theme.name}', (tester) async {
      _phone(tester);
      await tester.pumpWidget(_shell(theme: theme));
      await _decodeImages(tester);
      await tester.enterText(find.byType(TextField), 'used AA battery');
      await tester.tap(find.byTooltip('Get answer'));
      await tester.pumpAndSettle();
      await _shoot(tester, 'chat-${theme.name}');
    });
  }

  testWidgets('engine', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_shell());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Engine'));
    await tester.pumpAndSettle();
    await _shoot(tester, 'engine');
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    await _shoot(tester, 'engine-tune');
  });

  testWidgets('settings', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      app(const SettingsScreen(), modelManager: ReadyModelManager.new),
    );
    await tester.pumpAndSettle();
    await _shoot(tester, 'settings');
  });

  testWidgets('a how-to answer', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_shell());
    await _decodeImages(tester);
    await tester.tap(find.text('How do I start composting?'));
    await tester.pumpAndSettle();
    await _shoot(tester, 'how-to');
  });

  testWidgets('guides', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_shell());
    await tester.pumpAndSettle();
    await _openTab(tester, 'Guides');
    await _shoot(tester, 'guides');
    await tester.tap(find.text('Batteries and power banks'));
    await tester.pumpAndSettle();
    await _shoot(tester, 'guide');
  });

  testWidgets('nearby', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_shell());
    await tester.pumpAndSettle();
    await _openTab(tester, 'Nearby');
    await _shoot(tester, 'nearby');
  });

  testWidgets('history', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      _shell(
        history: MemoryHistory([
          row('1', 'used AA battery', category: 'hazardous'),
          row('2', 'plastic water bottle'),
          row('3', 'banana peel', category: 'wet_waste'),
        ]),
      ),
    );
    await tester.pumpAndSettle();
    await _openTab(tester, 'History');
    await _shoot(tester, 'history');
  });
}
