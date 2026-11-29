import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/data/lookup.dart';
import 'package:ecobot_app/core/rag/knowledge_base.dart';
import 'package:ecobot_app/core/search/exa_search.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/services/connectivity_service.dart';

import 'lookup_test.dart' show seededDatabase;

/// The cascade on a phone with no model, no network and no cloud key.
void main() {
  late Directory dir;
  late Database db;
  late ClassificationService service;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('ecobot_cascade_');
    db = await seededDatabase(dir);
    final index = await LookupIndex.load(db);
    service = ClassificationService(
      lookup: () async => index,
      gemma: GemmaService(),
      knowledgeBase: KnowledgeBase(),
      cloudClassifier: CloudClassifier(),
      exaSearch: ExaSearch(apiKey: ''),
      connectivity: ConnectivityService(),
    );
  });

  tearDownAll(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test('a keyword hit is a medium guess when nothing else answers', () async {
    final result = await service.classify('raddi');
    expect(result.classification.category, 'dry_waste');
    expect(result.classification.confidence, 'medium');
    expect(result.method, 'lookup_keyword');
    expect(result.isFullyOffline, isTrue);
  });

  test('an exact name answers at once with high confidence', () async {
    final result = await service.classify('newspaper');
    expect(result.classification.category, 'dry_waste');
    expect(result.classification.confidence, 'high');
    expect(result.method, 'lookup');
  });

  test('an unknown item gets a question, not a bin', () async {
    final result = await service.classify('zzqx');
    expect(result.classification.category, 'unknown');
    expect(result.classification.clarificationQuestion, isNotEmpty);
  });
}
