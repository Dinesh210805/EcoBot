import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/ui/bin_style.dart';
import 'package:ecobot_app/features/scan/result_card.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/models/waste_classification.dart';

/// Wraps [child] the way the app does, so localisations resolve.
Widget inApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

ClassificationResult paintCan({InferenceRun? run}) {
  return ClassificationResult(
    classification: WasteClassification(
      id: 'p1',
      itemName: 'paint can',
      category: 'hazardous',
      binColor: 'red',
      binLabel: 'Hazardous Waste',
      recyclable: false,
      confidence: 'medium',
      reason: 'Leftover paint is toxic.',
      preparationSteps: const ['Keep the lid on', 'Take it to a drop-off'],
      safetyNotes: 'Do not pour paint down the drain.',
      specialFacilityRequired: true,
      source: ClassificationSource.local,
      timestamp: DateTime(2026, 12, 4),
    ),
    method: 'on_device_rag',
    responseTimeMs: 900,
    searchMs: 12,
    run: run,
    retrievedNotes: const ['Paint: hazardous household waste.'],
  );
}

void main() {
  // paintCan() carries binColor 'red', like a history row saved before 2026.
  testWidgets('a hazardous answer shows the bin first, with words and icon', (
    tester,
  ) async {
    await tester.pumpWidget(inApp(ResultCard(result: paintCan())));

    // On the bin, and again on the danger note.
    expect(find.byIcon(binStyleFor('hazardous').icon), findsNWidgets(2));
    expect(find.text('Special care (hazardous)'), findsOneWidget);
    expect(find.text('Black bin'), findsOneWidget);
    expect(find.text('Do not pour paint down the drain.'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('offline model · 900 ms'), findsOneWidget);
    expect(find.text('Keep the lid on'), findsOneWidget);
    expect(find.text('Fairly sure'), findsOneWidget);
  });

  testWidgets('"Trace" shows each stage with its time, and the notes', (
    tester,
  ) async {
    final run = InferenceRun(
      kind: RunKind.bin,
      at: DateTime(2026, 12, 27),
      promptTokens: 1100,
      outputTokens: 143,
      firstTokenMs: 1900,
      tokensPerSecond: 11.2,
      totalMs: 13400,
      backend: 'gpu',
      estimated: false,
      cutOff: false,
    );
    await tester.pumpWidget(inApp(ResultCard(result: paintCan(run: run))));
    expect(
      find.text('first word 1.9 s · 11.2 tok/s · 143 tok · 13.4 s · GPU'),
      findsOneWidget,
    );

    await tester.tap(find.text('Trace'));
    await tester.pumpAndSettle();

    expect(find.text('offline model'), findsOneWidget);
    expect(find.text('1 note · 12 ms'), findsOneWidget);
    expect(find.text('1100 tok · 1.9 s'), findsOneWidget);
    expect(find.text('143 tok · 11.5 s'), findsOneWidget);
    expect(find.text('passed'), findsOneWidget);
    expect(find.text('• Paint: hazardous household waste.'), findsOneWidget);
  });

  testWidgets('a card still being written shows the note but no numbers', (
    tester,
  ) async {
    await tester.pumpWidget(
      inApp(
        ResultCard(
          result: paintCan(),
          provisional: true,
          onCorrect: (_) async => const CorrectionSaved(),
        ),
      ),
    );

    expect(find.text('Do not pour paint down the drain.'), findsOneWidget);
    expect(find.text('Trace'), findsNothing);
    expect(find.text('Wrong?'), findsNothing);
    expect(find.textContaining('ms'), findsNothing);
  });

  test('a step the safety note already says is not listed again', () {
    expect(
      stepsBeyondNote(const [
        'Do not pour paint down the drain!',
        'Keep the lid on',
        ' ',
      ], 'Do not pour paint down the drain.'),
      ['Keep the lid on'],
    );
    expect(stepsBeyondNote(const ['Rinse it'], ''), ['Rinse it']);
  });

  testWidgets('a refused correction shows the reason', (tester) async {
    String? asked;
    await tester.pumpWidget(
      inApp(
        ResultCard(
          result: paintCan(),
          onCorrect: (category) async {
            asked = category;
            return const CorrectionRefused(
              keptCategory: 'hazardous',
              reason: 'This matches a hazardous pattern.',
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Wrong?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dry waste (recyclable)'));
    await tester.pumpAndSettle();

    expect(asked, 'dry_waste');
    expect(
      find.text('EcoBot kept this as Special care (hazardous)'),
      findsOneWidget,
    );
    expect(find.text('This matches a hazardous pattern.'), findsOneWidget);
  });

  testWidgets('a saved correction says so', (tester) async {
    await tester.pumpWidget(
      inApp(
        ResultCard(
          result: paintCan(),
          onCorrect: (_) async => const CorrectionSaved(),
        ),
      ),
    );

    await tester.tap(find.text('Wrong?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('E-waste'));
    await tester.pumpAndSettle();

    expect(find.text('Saved. EcoBot will use this next time.'), findsOneWidget);
  });

  testWidgets('read-only has no "Wrong?"', (tester) async {
    await tester.pumpWidget(
      inApp(
        ResultCard(
          result: paintCan(),
          readOnly: true,
          onCorrect: (_) async => const CorrectionSaved(),
        ),
      ),
    );

    expect(find.text('Wrong?'), findsNothing);
  });
}
