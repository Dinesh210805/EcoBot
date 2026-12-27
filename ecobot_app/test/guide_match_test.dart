import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/guides/guide_match.dart';
import 'package:ecobot_app/core/rag/retriever.dart';

import 'fakes.dart' show shippedGuides;

/// Which guide, if any, the chat uses for a message. Uses the shipped guides.
void main() {
  final guides = shippedGuides();
  String? guideId(String message) => guideForQuestion(message, guides)?.id;

  const questions = {
    'How do I start composting?': 'compost-start',
    'how to make compost in a flat': 'compost-start',
    'can I add citrus peels to compost?': 'compost-start',
    'Why does my compost smell?': 'compost-problems',
    'why are there maggots in my compost': 'compost-problems',
    'what are the new waste rules': 'four-bins',
    'What goes in the black bin?': 'four-bins',
    'why should I segregate waste': 'four-bins',
    'how do I store used needles': 'needles',
    'What do I do with a swollen battery?': 'batteries',
    'is a broken CFL dangerous?': 'bulbs-thermometers',
    'can I burn dry leaves': 'burning-dumping',
    'are thermocol plates banned?': 'banned-plastic',
    'how should our apartment manage waste': 'apartments-events',
    'ok so how do I wipe my phone?': 'e-waste',
    'should I rinse milk packets': 'dry-waste',
    'explain sanitary waste': 'sanitary',
    'how to clean up a broken thermometer': 'bulbs-thermometers',
    'what can I do with old clothes?': 'clothes-shoes',
    'my kid broke a thermometer': 'bulbs-thermometers',
    'thermometer toot gaya': 'bulbs-thermometers',
  };
  questions.forEach((message, id) {
    test('"$message" → $id', () => expect(guideId(message), id));
  });

  for (final message in [
    'old battery',
    'compost',
    'which bin for batteries?',
    'where do I throw old medicines',
    'how do I dispose of a CFL bulb?',
    'can I put a diaper in the dry bin?',
    'does paint go in the blue bin?',
    'is this battery e-waste?',
    'and the lid?',
    'broken thermometer',
    'which bin, I broke a CFL',
    'my phone broke',
    'laptop toot gaya',
    'hello',
    'how are you',
    '',
  ]) {
    test('"$message" is not a how-to question', () {
      expect(guideId(message), isNull);
    });
  }

  test('no item of the test set is taken away from the classifier', () {
    final items = File('assets/eval/golden.jsonl')
        .readAsLinesSync()
        .where((line) => line.trim().isNotEmpty)
        .map((line) => (jsonDecode(line) as Map)['item'] as String);

    expect(items, isNotEmpty);
    expect(items.where((item) => guideId(item) != null), isEmpty);
  });

  test('a question with no topic stays with the current guide', () {
    final compost = guideForQuestion('how do I start composting', guides);

    expect(
      guideForQuestion('how long does it take?', guides, current: compost)?.id,
      'compost-start',
    );
    expect(
      guideForQuestion('why are needles risky', guides, current: compost)?.id,
      'needles',
    );
    expect(guideForQuestion('pizza box', guides, current: compost), isNull);
    expect(
      guideForQuestion('I broke a plate', guides, current: compost),
      isNull,
    );
  });

  test('an item gets its own guide, else the one for its bin', () {
    expect(
      guideForItem('used AA battery', 'hazardous', guides)?.id,
      'batteries',
    );
    expect(guideForItem('insulin needle', 'hazardous', guides)?.id, 'needles');
    expect(
      guideForItem('banana peel', 'wet_waste', guides)?.id,
      'compost-start',
    );
    expect(guideForItem('chips packet', 'non_recyclable', guides), isNull);
  });

  test('a follow-up brings the earlier item to the search', () {
    expect(searchText('and the lid?', 'pizza box'), 'pizza box and the lid?');
    expect(
      searchText('what about its cap', 'bottle'),
      'bottle what about its cap',
    );
    expect(searchText('banana peel', 'phone charger'), 'banana peel');
    expect(searchText('and the lid?', null), 'and the lid?');
  });
}
