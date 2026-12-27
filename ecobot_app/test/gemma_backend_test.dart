import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/gemma_service.dart';

void main() {
  test('Windows asks for the CPU backend, so a GPU crash never happens', () {
    expect(preferredBackendFor('windows'), PreferredBackend.cpu);
  });

  test('phones let the plugin try the GPU first', () {
    expect(preferredBackendFor('android'), isNull);
  });

  test('Windows waits p95 x 2 for the slower CPU; phones keep 20 s', () {
    expect(generationTimeoutFor('windows'), const Duration(seconds: 72));
    expect(
      generationTimeoutFor('android'),
      GemmaService.defaultGenerationTimeout,
    );
  });

  group('answerFrom', () {
    const cutInReason =
        '{"item": "AA battery", "category": "hazardous", "recyclable": false, '
        '"confidence": "high", "reply": "Keep it out of the bin.", '
        '"reason": "Batteries le';

    test('keeps the closed category when the cut-off fires', () {
      final answer = GemmaService.answerFrom(null, cutInReason);
      expect(answer?['category'], 'hazardous');
      expect(answer?['bin_color'], 'black');
      expect(answer?['reply'], 'Keep it out of the bin.');
    });

    test('a cut-off after the last brace keeps the whole answer', () {
      final answer = GemmaService.answerFrom(
        null,
        '${cutInReason}ak.", "preparation_steps": ["Tape the ends"]}',
      );
      expect(answer?['preparation_steps'], ['Tape the ends']);
    });

    test('gives nothing when the cut-off fires before the category', () {
      expect(GemmaService.answerFrom(null, '{"item": "AA batt'), isNull);
    });

    test('a finished answer is parsed and repaired as before', () {
      final answer = GemmaService.answerFrom(
        '${cutInReason}ak."}<end_of_turn>',
        'ignored',
      );
      expect(answer?['reason'], 'Batteries leak.');
      expect(answer?['bin_label'], 'Special Care Waste');
    });

    test('a finished but broken answer falls back to what it decided', () {
      // e.g. the token budget ran out inside the steps list.
      final answer = GemmaService.answerFrom('${cutInReason}ak.", "prep', '');
      expect(answer?['category'], 'hazardous');
    });
  });
}
