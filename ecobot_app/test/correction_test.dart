import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/data/lookup.dart';
import 'package:ecobot_app/core/rag/retriever.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/models/waste_classification.dart';

import 'classification_service_test.dart' show FakeConnectivity;
import 'lookup_test.dart' show seededDatabase;

/// F6: corrections are stored, answer first next time, and stay guarded.
void main() {
  late Directory dir;
  late Database db;
  late ClassificationService service;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ecobot_corrections_');
    db = await seededDatabase(dir);
    final index = await LookupIndex.load(db);
    service = ClassificationService(
      lookup: () async => index,
      corrections: CorrectionStore(() async => db),
      gemma: GemmaService(),
      retriever: Retriever(),
      cloudClassifier: CloudClassifier(),
      connectivity: FakeConnectivity(online: false),
    );
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('a saved correction answers the item next time', () async {
    // "tetra pak" is not a pack name or alias: today it is only a guess.
    expect((await service.classify('tetra pak')).method, isNot('correction'));

    final outcome = await service.correct('tetra pak', 'dry_waste');
    expect(outcome, isA<CorrectionSaved>());

    final result = await service.classify('Tetra  Pak');
    expect(result.method, 'correction');
    expect(result.classification.category, 'dry_waste');
    expect(result.classification.source, ClassificationSource.correction);
    expect(result.isFullyOffline, isTrue);
  });

  test('the guard refuses to send a battery to dry waste', () async {
    final outcome = await service.correct('AA battery', 'dry_waste');

    expect(outcome, isA<CorrectionRefused>());
    final refused = outcome as CorrectionRefused;
    expect(refused.keptCategory, 'hazardous');
    expect(refused.reason, isNotEmpty);
    expect(await db.query('corrections'), isEmpty);
    expect((await service.classify('AA battery')).method, 'lookup');
  });

  test('a correction for an item also answers its alias', () async {
    final outcome = await service.correct('AA battery', 'e_waste');
    expect(outcome, isA<CorrectionSaved>());

    final result = await service.classify('dry cell');
    expect(result.method, 'correction');
    expect(result.classification.category, 'e_waste');
  });

  test('a newer correction replaces the older one', () async {
    await service.correct('tetra pak', 'non_recyclable');
    await service.correct('tetra pak', 'dry_waste');

    expect(await db.query('corrections'), hasLength(1));
    expect(
      (await service.classify('tetra pak')).classification.category,
      'dry_waste',
    );
  });

  test('unknown is not a bin the user can pick', () async {
    await expectLater(
      service.correct('tetra pak', 'unknown'),
      throwsArgumentError,
    );
  });
}
