import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/small_talk.dart';

import 'fake_engine.dart';

void main() {
  for (final message in [
    'hi',
    'Hiii',
    'Hello!',
    'hey there',
    'vanakkam',
    'good morning ecobot',
    'thanks',
    'Thank you so much!',
    'ok thanks',
    'hi, how are you?',
    'who are you',
    'who are u and what model are u',
    'introduce urself',
    'what can you do?',
    'do you work offline?',
    'bye',
  ]) {
    test(
      '"$message" is small talk',
      () => expect(isSmallTalk(message), isTrue),
    );
  }

  for (final message in [
    '',
    'hi where does a battery go',
    'hello, old charger',
    'thanks, and the lid?',
    'nice cream cup',
    'ok which bin for syringe',
    'good night lamp',
    'how do I start composting?',
    'and the lid?',
    'asdfgh',
  ]) {
    test('"$message" is not', () => expect(isSmallTalk(message), isFalse));
  }

  test('no item of the test set is taken away from the classifier', () {
    final items = File('assets/eval/golden.jsonl')
        .readAsLinesSync()
        .where((line) => line.trim().isNotEmpty)
        .map((line) => jsonDecode(line) as Map)
        // "thanks" is in the set, and its right answer is "not an item".
        .where((row) => row['category'] != 'unknown')
        .map((row) => row['item'] as String);
    expect(items, isNotEmpty);
    expect(items.where(isSmallTalk), isEmpty);
  });

  test('the reply is capped, cleaned, and never in Indian script', () async {
    final engine = FakeEngine(pieces: const ['**Hi!** ', 'What have you got?']);
    final gemma = GemmaService()..useModel(engine);
    expect(await SmallTalk(gemma).answer('hi'), 'Hi! What have you got?');
    expect(engine.sampling.single.maxOutputTokens, 80);

    gemma.useModel(FakeEngine(pieces: const ['नमस्ते']));
    expect(await SmallTalk(gemma).answer('hi'), isNull);
    expect(await SmallTalk(GemmaService()).answer('hi'), isNull);
  });
}
