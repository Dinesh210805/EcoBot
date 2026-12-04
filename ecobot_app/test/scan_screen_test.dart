import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/rag/retriever.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/services/connectivity_service.dart';
import 'package:ecobot_app/core/services/history_service.dart';
import 'package:ecobot_app/features/scan/scan_screen.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/models/waste_classification.dart';
import 'package:ecobot_app/providers.dart';

/// Answers hazardous once the item or a reply names a battery; else asks.
class FakeClassificationService extends ClassificationService {
  FakeClassificationService()
    : super(
        lookup: () async => throw UnimplementedError(),
        corrections: CorrectionStore(() async => throw UnimplementedError()),
        gemma: GemmaService(),
        retriever: Retriever(),
        cloudClassifier: CloudClassifier(),
        connectivity: ConnectivityService(),
      );

  final calls = <String>[];

  /// The `earlierItem` of each call, in order.
  final earlierItems = <String?>[];

  /// What [namePhoto] returns for any photo.
  String? photoName;

  @override
  Future<String?> namePhoto(File image) async => photoName;

  @override
  Future<ClassificationResult> classify(
    String itemName, {
    List<String> replies = const [],
    String? earlierItem,
  }) async {
    calls.add([itemName, ...replies].join(': '));
    earlierItems.add(earlierItem);
    final named = [
      itemName,
      ...replies,
    ].any((part) => part.contains('battery'));
    final answer = named
        ? {
            ...PromptContract.unknownAnswer(''),
            'category': 'hazardous',
            'bin_color': 'red',
            'bin_label': 'Hazardous Waste',
            'confidence': 'high',
            'clarification_question': null,
          }
        : PromptContract.unknownAnswer('Is it a battery?');
    return ClassificationResult(
      classification: WasteClassification.fromContract(
        answer,
        itemName: itemName,
        source: ClassificationSource.local,
      ),
      method: named ? 'lookup_keyword' : 'needs_clarification',
      responseTimeMs: 1,
    );
  }

  @override
  Future<CorrectionOutcome> correct(String item, String category) async =>
      const CorrectionSaved();
}

/// Records what would be saved to history, without a database.
class FakeHistoryService extends HistoryService {
  final saved = <ClassificationResult>[];
  final inputKinds = <String>[];

  @override
  Future<void> saveClassification(
    ClassificationResult result, {
    required String inputKind,
  }) async {
    saved.add(result);
    inputKinds.add(inputKind);
  }

  @override
  Future<List<WasteClassification>> getHistory({
    String query = '',
    int limit = 50,
  }) async => const [];
}

/// A camera that always "takes" the same photo, without a device.
class FakeCamera extends ImagePickerPlatform {
  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => XFile('photo.jpg');
}

/// A model manager that reports "no model" and touches no files.
class NoModelManager extends ModelManager {
  @override
  ModelState build() => const ModelChecking();
}

/// Builds Scan inside the app's providers and localisations.
Widget scanApp(FakeClassificationService service, FakeHistoryService history) {
  return ProviderScope(
    overrides: [
      classificationServiceProvider.overrideWithValue(service),
      historyServiceProvider.overrideWithValue(history),
      modelManagerProvider.overrideWith(NoModelManager.new),
    ],
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: ScanScreen()),
    ),
  );
}

void main() {
  testWidgets('a question, a reply, then the red card', (tester) async {
    final service = FakeClassificationService();
    final history = FakeHistoryService();
    await tester.pumpWidget(scanApp(service, history));

    await tester.enterText(find.byType(TextField), 'cell');
    await tester.tap(find.byTooltip('Get answer'));
    await tester.pumpAndSettle();

    expect(find.text('Is it a battery?'), findsOneWidget);
    expect(history.saved, isEmpty, reason: 'a question is not saved');

    await tester.enterText(find.byType(TextField).last, 'AA battery');
    await tester.tap(find.text('Answer'));
    await tester.pumpAndSettle();

    expect(service.calls, ['cell', 'cell: AA battery']);
    expect(find.text('Hazardous'), findsOneWidget);
    expect(find.text('Red bin'), findsOneWidget);
    expect(history.saved, hasLength(1));
  });

  group('photo', () {
    setUp(() => ImagePickerPlatform.instance = FakeCamera());

    testWidgets('a named photo waits for the user to confirm, then answers', (
      tester,
    ) async {
      final service = FakeClassificationService()..photoName = 'AA battery';
      final history = FakeHistoryService();
      await tester.pumpWidget(scanApp(service, history));

      await tester.tap(find.byTooltip('Take a photo'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextField, 'AA battery'), findsOneWidget);
      expect(find.textContaining('From your photo'), findsOneWidget);
      expect(service.calls, isEmpty, reason: 'no bin before the user confirms');
      expect(find.text('Is it a battery?'), findsNothing);

      await tester.tap(find.byTooltip('Get answer'));
      await tester.pumpAndSettle();

      expect(service.calls, ['AA battery']);
      expect(find.textContaining('From your photo'), findsNothing);
      expect(find.text('Red bin'), findsOneWidget);
      expect(history.inputKinds, ['photo']);
    });

    testWidgets('a photo it cannot name asks the user to type it', (
      tester,
    ) async {
      final service = FakeClassificationService();
      await tester.pumpWidget(scanApp(service, FakeHistoryService()));

      await tester.tap(find.byTooltip('Take a photo'));
      await tester.pumpAndSettle();

      expect(find.textContaining("Couldn't tell what that is"), findsOneWidget);
      expect(service.calls, isEmpty);
    });
  });

  testWidgets('the EcoBot logo sits above the question', (tester) async {
    await tester.pumpWidget(
      scanApp(FakeClassificationService(), FakeHistoryService()),
    );
    await tester.pump();

    expect(find.bySemanticsLabel('EcoBot'), findsOneWidget);
  });

  testWidgets('the banner says when there is no offline model', (tester) async {
    await tester.pumpWidget(
      scanApp(FakeClassificationService(), FakeHistoryService()),
    );
    await tester.pump();

    expect(find.text('Get it'), findsOneWidget);
  });
}
