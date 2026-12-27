import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ecobot_app/core/data/lookup.dart';
import 'package:ecobot_app/core/data/pack_loader.dart';
import 'package:ecobot_app/core/db/app_database.dart';

/// Opens a fresh database in [dir] seeded from the real shipped pack.
Future<Database> seededDatabase(Directory dir) async {
  final db = await AppDatabase.openAt(join(dir.path, 'app.db'));
  await PackLoader.ensureSeeded(
    db,
    jsonDecode(File('assets/pack/pack.json').readAsStringSync())
        as Map<String, dynamic>,
  );
  return db;
}

void main() {
  late Directory dir;
  late Database db;
  late LookupIndex index;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    dir = await Directory.systemTemp.createTemp('ecobot_lookup_');
    db = await seededDatabase(dir);
    index = await LookupIndex.load(db);
  });

  tearDownAll(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  void expectHit(String query, LookupMatch match, String category) {
    final hit = index.find(query);
    expect(hit, isNotNull, reason: query);
    expect(hit!.match, match, reason: query);
    expect(hit.item.category, category, reason: query);
  }

  test('an exact name matches whatever the case and spacing', () {
    expectHit('Newspaper', LookupMatch.name, 'dry_waste');
    expectHit('  NEWSPAPER ', LookupMatch.name, 'dry_waste');
  });

  test('an alias matches its item', () {
    expectHit('incense stick ash', LookupMatch.alias, 'wet_waste');
  });

  test('a keyword is a medium-confidence guess', () {
    expectHit('raddi', LookupMatch.keyword, 'dry_waste');
    expect(index.find('raddi')!.confidence, 'medium');
    expect(index.find('newspaper')!.confidence, 'high');
  });

  test('the longest keyword in the query wins', () {
    // "box" is a cardboard pattern, but "pizza box" says more.
    expectHit('pizza box with cheese', LookupMatch.keyword, 'non_recyclable');
    expectHit('old shoe box', LookupMatch.keyword, 'dry_waste');
    // Before: "foam packaging" hit a washing machine through "pack".
    expectHit('foam packaging', LookupMatch.keyword, 'non_recyclable');
  });

  test('LED bulbs are e-waste, not the generic light bulb', () {
    expectHit(
      'diwali ke baad bache hue led bulbs ko kaise dispose karun?',
      LookupMatch.keyword,
      'e_waste',
    );
  });

  test('a pizza box is its own item: the grease spoils the paper bale', () {
    expectHit('Pizza box', LookupMatch.name, 'non_recyclable');
  });

  test('a fragment is not an exact hit', () {
    expect(index.find('a'), isNull);
    expect(index.find(''), isNull);
    expect(index.find('bottle')?.match, isNot(LookupMatch.name));
  });

  test('an item and its alias share one canonical key', () {
    expect(index.canonicalKey('dry cell'), index.canonicalKey('AA battery'));
    expect(index.canonicalKey('  AA  Battery '), 'aa battery');
    expect(index.canonicalKey('Some  Unknown Thing'), 'some unknown thing');
  });

  test('bin colour and label come from the contract, ids are fresh', () {
    final hit = index.find('newspaper')!;
    final first = hit.toClassification('newspaper');
    final second = hit.toClassification('newspaper');
    expect(first.binColor, 'blue');
    expect(first.binLabel, isNotEmpty);
    expect(first.id, isNot(second.id));
  });
}
