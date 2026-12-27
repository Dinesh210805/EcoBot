import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/inference_run.dart';
import 'package:ecobot_app/core/ai/partial_answer.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/data/lookup.dart';
import 'package:ecobot_app/core/rag/retriever.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/services/connectivity_service.dart';
import 'package:ecobot_app/models/waste_classification.dart';

import 'lookup_test.dart' show seededDatabase;

/// A model tier that answers with [answer] (null = no answer) and counts calls.
///
/// [stream] is what the model "writes" before answering: each prefix is fed
/// to `onPartial` in order, as `GemmaService` does while streaming.
class FakeGemma extends GemmaService {
  FakeGemma(
    this.answer, {
    this.ready = true,
    this.photoName,
    this.stream = const [],
  });

  final Map<String, dynamic>? answer;
  final bool ready;
  final List<String> stream;

  /// What [describe] returns for any photo.
  final String? photoName;
  int calls = 0;

  @override
  Future<String?> describe(Uint8List image) async => photoName;

  @override
  bool get isReady => ready;

  @override
  String? get modelId => ready ? 'fake-gemma' : null;

  /// The `earlierItem` of the last [classify] call.
  String? lastEarlierItem;

  @override
  Future<Map<String, dynamic>?> classify(
    String item, {
    List<String>? context,
    String? earlierItem,
    void Function(PartialAnswer partial)? onPartial,
    void Function(InferenceRun run)? onRun,
  }) async {
    calls++;
    lastEarlierItem = earlierItem;
    for (final prefix in stream) {
      onPartial?.call(PartialAnswer.parse(prefix));
    }
    return answer;
  }
}

/// A cloud tier that is set up and answers [category], counting calls.
class FakeCloud extends CloudClassifier {
  FakeCloud({this.category});

  final String? category;
  int calls = 0;
  int imageCalls = 0;

  @override
  bool get isAvailable => category != null;

  /// Names every photo "cloud bottle".
  @override
  Future<WasteClassification?> classifyImage(File imageFile) async {
    imageCalls++;
    return WasteClassification.fromContract(
      modelAnswer(category!),
      itemName: 'Cloud bottle',
      source: ClassificationSource.cloud,
    );
  }

  @override
  String get sourceName => 'fake-cloud';

  @override
  Future<WasteClassification?> classify(String itemName) async {
    calls++;
    final value = category;
    if (value == null) return null;
    return WasteClassification.fromContract(
      modelAnswer(value),
      itemName: itemName,
      source: ClassificationSource.cloud,
    );
  }
}

class FakeConnectivity extends ConnectivityService {
  FakeConnectivity({required this.online});

  final bool online;

  @override
  bool get isOnline => online;
}

/// A repaired, contract-shaped answer for [category].
Map<String, dynamic> modelAnswer(
  String category, {
  String confidence = 'high',
  String? question,
}) {
  final spec = PromptContract.binTable[category]!;
  return {
    'category': category,
    'bin_color': spec.color,
    'bin_label': spec.label,
    'recyclable': false,
    'confidence': confidence,
    'reason': 'fake',
    'preparation_steps': <String>[],
    'safety_notes': null,
    'special_facility_required': false,
    'clarification_question': question,
  };
}

/// The cascade: its order and where it falls through.
void main() {
  late Directory dir;
  late Database db;
  late LookupIndex index;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('ecobot_cascade_');
    db = await seededDatabase(dir);
    index = await LookupIndex.load(db);
  });

  tearDownAll(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  ClassificationService service({
    GemmaService? gemma,
    CloudClassifier? cloud,
    bool online = false,
  }) {
    return ClassificationService(
      lookup: () async => index,
      corrections: CorrectionStore(() async => db),
      gemma: gemma ?? GemmaService(),
      retriever: Retriever(),
      cloudClassifier: cloud ?? CloudClassifier(),
      connectivity: FakeConnectivity(online: online),
    );
  }

  group('no model, no network, no cloud key', () {
    test('a keyword hit is a medium guess when nothing else answers', () async {
      final result = await service().classify('raddi');
      expect(result.classification.category, 'dry_waste');
      expect(result.classification.confidence, 'medium');
      expect(result.method, 'lookup_keyword');
      expect(result.isFullyOffline, isTrue);
    });

    test('an exact name answers at once with high confidence', () async {
      final result = await service().classify('newspaper');
      expect(result.classification.category, 'dry_waste');
      expect(result.classification.confidence, 'high');
      expect(result.method, 'lookup');
    });

    test('an unknown item gets a question, not a bin', () async {
      final result = await service().classify('zzqx');
      expect(result.classification.category, 'unknown');
      expect(result.classification.clarificationQuestion, isNotEmpty);
    });

    test(
      'a model that is still loading is not called "not downloaded"',
      () async {
        final result = await service(
          gemma: FakeGemma(null, ready: false),
        ).classify('zzqx');
        expect(
          result.classification.clarificationQuestion,
          isNot(contains('not downloaded')),
          reason: 'a downloaded model is not ready while it loads',
        );
      },
    );
  });

  group('order and fall-through', () {
    test('an exact lookup hit answers and the model is not called', () async {
      final gemma = FakeGemma(modelAnswer('wet_waste'));
      final result = await service(gemma: gemma).classify('newspaper');
      expect(result.method, 'lookup');
      expect(gemma.calls, 0);
    });

    test('a keyword hit is held back when the model answers', () async {
      final gemma = FakeGemma(modelAnswer('wet_waste'));
      final result = await service(gemma: gemma).classify('raddi');
      expect(result.method, 'on_device');
      expect(result.classification.category, 'wet_waste');
      expect(result.modelId, 'fake-gemma');
    });

    test(
      'a low-confidence model question is returned, not sent to the cloud',
      () async {
        final gemma = FakeGemma(
          modelAnswer('dry_waste', confidence: 'low', question: 'Is it metal?'),
        );
        final cloud = FakeCloud(category: 'wet_waste');
        final result = await service(
          gemma: gemma,
          cloud: cloud,
          online: true,
        ).classify('zzqx');
        expect(result.classification.clarificationQuestion, 'Is it metal?');
        expect(cloud.calls, 0);
      },
    );

    test('model null → the cloud answers when online and set up', () async {
      final cloud = FakeCloud(category: 'wet_waste');
      final result = await service(
        gemma: FakeGemma(null),
        cloud: cloud,
        online: true,
      ).classify('zzqx');
      expect(result.method, 'cloud');
      expect(result.classification.category, 'wet_waste');
    });

    test('model null and offline → the keyword guess at medium', () async {
      final cloud = FakeCloud(category: 'wet_waste');
      final result = await service(
        gemma: FakeGemma(null),
        cloud: cloud,
      ).classify('raddi');
      expect(result.method, 'lookup_keyword');
      expect(result.classification.confidence, 'medium');
      expect(cloud.calls, 0);
    });
  });
  group('clarify round-trip (F3)', () {
    test(
      '"cell" gets a question; replying "AA battery" gives a black bin',
      () async {
        final asked = await service().classify('cell');
        expect(asked.classification.category, 'unknown');
        expect(asked.classification.clarificationQuestion, isNotEmpty);

        final answered = await service().classify(
          'cell',
          replies: ['AA battery'],
        );
        expect(answered.classification.category, anyOf('hazardous', 'e_waste'));
        expect(answered.classification.binColor, 'black');
      },
    );

    test('after two unhelpful replies it stops asking', () async {
      final result = await service().classify('zzqx', replies: ['qqq', 'www']);
      expect(result.method, 'clarify_exhausted');
      expect(result.classification.category, 'unknown');
      expect(result.classification.clarificationQuestion, isNull);
      expect(result.classification.preparationSteps, hasLength(1));
      expect(
        result.classification.reply,
        ClassificationService.giveUpReply,
        reason:
            'the "let me ask one thing" lines promise a question it no '
            'longer asks',
      );
    });

    test('one unhelpful reply still asks again', () async {
      final result = await service().classify('zzqx', replies: ['qqq']);
      expect(result.classification.clarificationQuestion, isNotEmpty);
    });

    test('the guard sees a hazard named only in a reply', () async {
      final result = await service(
        gemma: FakeGemma(modelAnswer('dry_waste')),
      ).classify('thing', replies: ['it has a lithium battery']);
      expect(result.classification.category, anyOf('hazardous', 'e_waste'));
      expect(result.safetyOverride, isNotNull);
    });
  });

  group('chat replies (contract v3)', () {
    test('a lookup answer still speaks', () async {
      final result = await service().classify('newspaper');
      expect(result.method, 'lookup');
      expect(result.classification.reply, isNotEmpty);
    });

    test('a guard override replaces a reply that named the blue bin', () async {
      final gemma = FakeGemma({
        ...modelAnswer('dry_waste'),
        'item': 'AA battery',
        'reply': 'Toss it in the blue bin!',
      });
      final result = await service(gemma: gemma).classify('zzqx battery');
      expect(result.safetyOverride, isNotNull);
      expect(result.classification.reply, isNot(contains('blue')));
      expect(
        PromptContract.replyTemplates[result.classification.category],
        contains(result.classification.reply),
      );
    });

    test('a safety note alone keeps the model reply', () async {
      final gemma = FakeGemma({
        ...modelAnswer('hazardous'),
        'reply': 'Careful, that one bites!',
      });
      final result = await service(gemma: gemma).classify('zzqx battery');
      expect(result.safetyOverride, isNull);
      expect(result.classification.reply, 'Careful, that one bites!');
    });

    test('the earlier item reaches the model', () async {
      final gemma = FakeGemma(modelAnswer('dry_waste'));
      await service(
        gemma: gemma,
      ).classify('and the zzqx lid?', earlierItem: 'pizza box');
      expect(gemma.lastEarlierItem, 'pizza box');
    });

    test('the model item names the answer and the guard reads it', () async {
      final gemma = FakeGemma({
        ...modelAnswer('dry_waste'),
        'item': 'old phone battery',
      });
      final result = await service(gemma: gemma).classify('and the zzqx?');
      expect(result.classification.itemName, 'old phone battery');
      expect(
        result.classification.category,
        isNot('dry_waste'),
        reason: 'a battery named only by the model must still be caught',
      );
    });

    test('a dead end offers tap-able materials', () async {
      final result = await service(
        gemma: FakeGemma(null, ready: false),
      ).classify('zzqx');
      expect(
        result.classification.quickReplies,
        ClassificationService.materialQuickReplies,
      );
    });
  });

  group('namePhoto', () {
    late File photo;

    setUpAll(() async {
      photo = File('${dir.path}/photo.jpg');
      await photo.writeAsBytes(List.filled(2048, 7));
    });

    test('the on-device name wins and the cloud is not asked', () async {
      final cloud = FakeCloud(category: 'dry_waste');
      final name = await service(
        gemma: FakeGemma(null, photoName: 'plastic water bottle'),
        cloud: cloud,
        online: true,
      ).namePhoto(photo);
      expect(name, 'plastic water bottle');
      expect(cloud.imageCalls, 0);
    });

    test(
      'no on-device name asks the cloud when online with a provider',
      () async {
        final cloud = FakeCloud(category: 'dry_waste');
        final name = await service(
          gemma: FakeGemma(null),
          cloud: cloud,
          online: true,
        ).namePhoto(photo);
        expect(name, 'cloud bottle');
        expect(cloud.imageCalls, 1);
      },
    );

    test('offline with no on-device name gives no name', () async {
      final cloud = FakeCloud(category: 'dry_waste');
      final name = await service(
        gemma: FakeGemma(null, ready: false),
        cloud: cloud,
      ).namePhoto(photo);
      expect(name, isNull);
      expect(cloud.imageCalls, 0);
    });

    test('online without a provider gives no name', () async {
      final name = await service(
        gemma: FakeGemma(null),
        online: true,
      ).namePhoto(photo);
      expect(name, isNull);
    });
  });

  group('early answer while the model writes', () {
    const head =
        '{"item": "AA battery", "category": "dry_waste", '
        '"recyclable": true, "confidence": "high", "reply": "Rinse it';

    test(
      'a battery the model calls dry is already red when it shows',
      () async {
        final gemma = FakeGemma(modelAnswer('dry_waste'), stream: [head]);
        final early = <ClassificationResult>[];
        final result = await service(
          gemma: gemma,
        ).classify('zzqx battery', onEarly: early.add);
        expect(early, isNotEmpty);
        expect(early.first.classification.category, 'hazardous');
        expect(
          early.first.classification.reply,
          isNot(contains('Rinse')),
          reason: "the guard's line, not the model's words for the blue bin",
        );
        expect(result.classification.category, 'hazardous');
      },
    );

    test('an unsure answer shows no early bin', () async {
      final gemma = FakeGemma(
        modelAnswer('dry_waste', confidence: 'low', question: 'Metal?'),
        stream: [head.replaceFirst('"high"', '"low"')],
      );
      final early = <ClassificationResult>[];
      await service(gemma: gemma).classify('zzqx', onEarly: early.add);
      expect(early, isEmpty);
    });

    test('the reply arrives word by word', () async {
      const peel =
          '{"item": "peel", "category": "wet_waste", '
          '"recyclable": false, "confidence": "high"';
      final gemma = FakeGemma(
        modelAnswer('wet_waste'),
        stream: [
          peel,
          '$peel, "reply": "Green',
          '$peel, "reply": "Green bin!"',
        ],
      );
      final early = <ClassificationResult>[];
      await service(gemma: gemma).classify('zzqx peel', onEarly: early.add);
      expect(early.map((e) => e.classification.reply), [
        '',
        'Green',
        'Green bin!',
      ]);
      expect(early.map((e) => e.classification.category).toSet(), {
        'wet_waste',
      });
    });

    test('a reply in Hindi script never shows on the early card', () async {
      const peel =
          '{"item": "peel", "category": "wet_waste", '
          '"recyclable": false, "confidence": "high"';
      final gemma = FakeGemma(
        modelAnswer('wet_waste'),
        stream: ['$peel, "reply": "आप इसे हरे'],
      );
      final early = <ClassificationResult>[];
      await service(gemma: gemma).classify('zzqx peel', onEarly: early.add);
      expect(early, isNotEmpty, reason: 'the bin still shows early');
      expect(early.map((e) => e.classification.reply), everyElement(''));
    });
  });
}
