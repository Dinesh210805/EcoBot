import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ecobot_app/core/db/app_database.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/services/history_service.dart';
import 'package:ecobot_app/models/waste_classification.dart';

ClassificationResult answer(String id, String item, String category) {
  return ClassificationResult(
    classification: WasteClassification(
      id: id,
      itemName: item,
      category: category,
      binColor: 'blue',
      binLabel: 'Dry Recyclable',
      recyclable: true,
      confidence: 'high',
      reason: '',
      preparationSteps: const ['Rinse'],
      specialFacilityRequired: false,
      source: ClassificationSource.local,
      timestamp: DateTime(2026, 12, 4, 10, int.parse(id)),
    ),
    method: 'lookup',
    responseTimeMs: 1,
  );
}

/// F7: search finds by name; deleting one row leaves the others.
void main() {
  late Directory dir;
  final history = HistoryService();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('ecobot_history_');
    await databaseFactory.setDatabasesPath(dir.path);
    for (final (id, item, category) in [
      ('1', 'plastic bottle', 'dry_waste'),
      ('2', 'Glass Bottle', 'dry_waste'),
      ('3', 'banana peel', 'wet_waste'),
      ('4', '100% cotton_rag', 'dry_waste'),
    ]) {
      await history.saveClassification(
        answer(id, item, category),
        inputKind: 'text',
      );
    }
  });

  tearDownAll(() async {
    await (await AppDatabase.database).close();
    await dir.delete(recursive: true);
  });

  test('search finds by name, ignoring case, newest first', () async {
    final found = await history.getHistory(query: 'BOTTLE');
    expect(found.map((item) => item.itemName), [
      'Glass Bottle',
      'plastic bottle',
    ]);
  });

  test('wildcards in a search are plain text', () async {
    expect(await history.getHistory(query: '%'), hasLength(1));
    expect(await history.getHistory(query: '_'), hasLength(1));
  });

  test('deleting one entry leaves the others', () async {
    await history.deleteEntry('1');
    final left = await history.getHistory();
    expect(left.map((item) => item.id), ['4', '3', '2']);
  });
}
