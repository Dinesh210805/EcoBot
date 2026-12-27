import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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

ClassificationResult paintCan() {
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
    retrievedNotes: const ['Paint: hazardous household waste.'],
  );
}

void main() {
  // paintCan() carries binColor 'red', like a history row saved before 2026.
  testWidgets('a hazardous answer shows the bin first, with words and icon', (
    tester,
  ) async {
    await tester.pumpWidget(inApp(ResultCard(result: paintCan())));

    expect(find.byIcon(binStyleFor('hazardous').icon), findsOneWidget);
    expect(find.text('Special care (hazardous)'), findsOneWidget);
    expect(find.text('Black bin'), findsOneWidget);
    expect(find.text('Do not pour paint down the drain.'), findsOneWidget);
    expect(find.text('1.'), findsOneWidget);
    expect(find.text('Keep the lid on'), findsOneWidget);
    expect(find.text('Fairly sure'), findsOneWidget);
  });

  testWidgets('"Why?" shows the source and the passages', (tester) async {
    await tester.pumpWidget(inApp(ResultCard(result: paintCan())));

    await tester.tap(find.text('Why?'));
    await tester.pumpAndSettle();

    expect(find.text('Answered by: offline model'), findsOneWidget);
    expect(find.text('• Paint: hazardous household waste.'), findsOneWidget);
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
    expect(find.text('EcoBot kept this as Special care (hazardous)'), findsOneWidget);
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
