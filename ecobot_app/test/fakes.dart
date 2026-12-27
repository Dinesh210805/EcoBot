// Test doubles shared by the widget tests and tool/readme_screenshots_test.dart.
import 'dart:convert';
import 'dart:io';

import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/guides/guide.dart';
import 'package:ecobot_app/core/rag/retriever.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/services/connectivity_service.dart';
import 'package:ecobot_app/core/services/history_service.dart';
import 'package:ecobot_app/models/waste_classification.dart';

/// The guides of the real shipped pack.
List<Guide> shippedGuides() => guidesFromPack(
  jsonDecode(File('assets/pack/pack.json').readAsStringSync())
      as Map<String, dynamic>,
);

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
    void Function(ClassificationResult early)? onEarly,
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
            'bin_color': 'black',
            'bin_label': 'Hazardous Waste',
            'confidence': 'high',
            'reply': 'Careful with that one, it is hazardous.',
            'clarification_question': null,
            'quick_replies': const <String>[],
          }
        : PromptContract.unknownAnswer(
            'Is it a battery?',
            quickReplies: const ['AA battery', 'Not sure'],
          );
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
