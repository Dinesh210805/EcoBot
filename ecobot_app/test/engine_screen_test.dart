import 'package:flutter/material.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/features/engine/engine_screen.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';

import 'fake_engine.dart';
import 'fakes.dart' show NoModelManager;

void main() {
  late GemmaService gemma;

  Future<ProviderContainer> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 7200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          gemmaServiceProvider.overrideWithValue(gemma),
          modelManagerProvider.overrideWith(NoModelManager.new),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: EngineScreen(),
        ),
      ),
    );
    await tester.pump();
    return ProviderScope.containerOf(tester.element(find.byType(EngineScreen)));
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    gemma = GemmaService();
  });

  testWidgets('without a model there is nothing to test or to show', (
    tester,
  ) async {
    await open(tester);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Run speed test'),
        matching: find.bySubtype<FilledButton>(),
      ),
    );
    expect(button.onPressed, isNull);
    expect(find.text('Ask something, or run the speed test.'), findsOneWidget);
  });

  testWidgets('the speed test runs once and its numbers are shown', (
    tester,
  ) async {
    final engine = FakeEngine(
      pieces: const ['Keep ', 'them ', 'apart.'],
      numbers: SessionMetrics(
        inputTokens: 60,
        outputTokens: 128,
        tokensPerSecond: 12.5,
      ),
    );
    gemma.useModel(engine);
    await open(tester);

    await tester.tap(find.text('Run speed test'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(gemma.runs.value.single.kind, RunKind.speedTest);
    expect(engine.sampling.single.maxOutputTokens, 128);
    expect(find.text('12.5'), findsOneWidget);
    expect(find.text('Speed test · 60 tok read'), findsOneWidget);
  });

  testWidgets('a control changes the setting; reset puts it back', (
    tester,
  ) async {
    final container = await open(tester);
    await tester.tap(find.text('4096'));
    await tester.pump();
    expect(container.read(engineSettingsProvider).contextTokens, 4096);

    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(container.read(engineSettingsProvider).contextTokens, 2048);
  });
}
