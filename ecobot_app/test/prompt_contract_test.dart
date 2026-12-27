import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/models/waste_classification.dart';

/// These tests guard the boundary between a token sampler and a real-world
/// action. A quantised 4B model occasionally emits a category and a bin colour
/// that disagree; the bin colour is what the user acts on. Everything here
/// exists to make sure a bad generation cannot become bad advice.
void main() {
  group('buildUserTurn', () {
    test('bare item matches schema.build_user_turn', () {
      expect(
        PromptContract.buildUserTurn('banana peel'),
        'Item: banana peel\nAnswer in English.',
      );
    });

    test('empty context is treated as no context', () {
      expect(
        PromptContract.buildUserTurn('kulhad', context: const []),
        'Item: kulhad\nAnswer in English.',
      );
    });

    test('context block is numbered from 1 and ends with the item', () {
      final turn = PromptContract.buildUserTurn(
        'thermocol',
        context: const ['expanded polystyrene has no resale value', 'grey bin'],
      );
      expect(
        turn,
        'Reference notes:\n'
        '1. expanded polystyrene has no resale value\n'
        '2. grey bin\n'
        '\n'
        'Item: thermocol\n'
        'Answer in English.',
      );
    });
  });

  group('turn markers', () {
    // Gemma 4's chat template emits a *real* system turn — it does not fold
    // system content into the first user turn the way Gemma 3 did. These
    // literals are printed by Cell 5 of
    // fine_tuning/ecobot_gemma4_unsloth.ipynb, which probes the live tokenizer
    // template. Pinning them means a base-model or template change surfaces as
    // a red test rather than as quietly worse answers on the phone — the
    // failure mode here is silent, which is exactly why it needs a test.
    test('are the Gemma 4 family, not the Gemma 3 one', () {
      expect(PromptContract.turnHead, '<|turn>system\n');
      expect(PromptContract.turnMid, '<turn|>\n<|turn>user\n');
      expect(PromptContract.turnTail, '<turn|>\n<|turn>model\n');
      for (final marker in [
        PromptContract.turnHead,
        PromptContract.turnMid,
        PromptContract.turnTail,
      ]) {
        expect(marker.contains('start_of_turn'), isFalse);
      }
    });

    test('renderedPrompt matches the training string for a bare item', () {
      const golden =
          '<|turn>system\n'
          '${PromptContract.systemPrompt}'
          '<turn|>\n'
          '<|turn>user\n'
          'Item: old newspaper\n'
          'Answer in English.'
          '<turn|>\n'
          '<|turn>model\n';
      expect(PromptContract.renderedPrompt('old newspaper'), golden);
    });

    test(
      'system content sits in its own turn, not merged into the user turn',
      () {
        final prompt = PromptContract.renderedPrompt('old newspaper');
        final sysIndex = prompt.indexOf(PromptContract.systemPrompt);
        final userIndex = prompt.indexOf('Item: old newspaper');
        expect(sysIndex, greaterThan(0));
        expect(userIndex, greaterThan(sysIndex));
        // A turn boundary must separate them. The Gemma 3 form put only a blank
        // line here, and that is precisely the regression this guards.
        final between = prompt.substring(
          sysIndex + PromptContract.systemPrompt.length,
          userIndex,
        );
        expect(between, PromptContract.turnMid);
      },
    );

    // The app must never build the templated string itself: for a .litertlm
    // bundle off iOS, flutter_gemma passes message text through untouched and
    // the LiteRT-LM SDK applies the template. Anything the app pre-wraps gets
    // wrapped a second time. So what GemmaService sends is buildUserTurn only.
    test('the wire payload carries no turn markers of its own', () {
      final payload = PromptContract.buildUserTurn(
        'thermocol',
        context: const ['expanded polystyrene has no resale value'],
      );
      expect(payload.contains('<|turn>'), isFalse);
      expect(payload.contains('<turn|>'), isFalse);
      expect(payload.contains('start_of_turn'), isFalse);
      expect(payload.contains(PromptContract.systemPrompt), isFalse);
      expect(payload, endsWith('Item: thermocol\nAnswer in English.'));
    });
  });

  group('extractJson', () {
    test('parses a bare object', () {
      expect(PromptContract.extractJson('{"category":"wet_waste"}'), {
        'category': 'wet_waste',
      });
    });

    test('survives markdown fences the model was trained not to emit', () {
      expect(
        PromptContract.extractJson('```json\n{"category":"dry_waste"}\n```'),
        {'category': 'dry_waste'},
      );
    });

    test('survives leading prose', () {
      expect(
        PromptContract.extractJson(
          'Sure! Here you go:\n{"category":"sanitary"}',
        ),
        {'category': 'sanitary'},
      );
    });

    test('returns null on unparseable output rather than throwing', () {
      expect(PromptContract.extractJson('I am not sure about that'), isNull);
      expect(PromptContract.extractJson('{"category": '), isNull);
      expect(PromptContract.extractJson(''), isNull);
    });
  });

  group('repair', () {
    test('re-derives bin colour from category, overriding the model', () {
      // The dangerous case: model says hazardous but paints it recycling blue.
      final repaired = PromptContract.repair({
        'category': 'hazardous',
        'bin_color': 'blue',
        'bin_label': 'Dry Recyclable',
        'recyclable': true,
        'confidence': 'high',
        'reason': 'battery',
        'preparation_steps': ['tape terminals'],
        'special_facility_required': true,
      });

      expect(repaired, isNotNull);
      expect(repaired!['bin_color'], 'black');
      expect(repaired['bin_label'], 'Special Care Waste');
      expect(PromptContract.validate(repaired), isEmpty);
    });

    test('downgrades confidence when a high answer also asks a question', () {
      final repaired = PromptContract.repair({
        'category': 'dry_waste',
        'bin_color': 'blue',
        'bin_label': 'Dry Recyclable',
        'recyclable': true,
        'confidence': 'high',
        'reason': 'maybe',
        'preparation_steps': <String>[],
        'special_facility_required': false,
        'clarification_question': 'Is it glass or plastic?',
      });

      // Asking and claiming certainty are contradictory. The question is the
      // more trustworthy signal, so certainty is what gives way.
      expect(repaired!['confidence'], 'medium');
      expect(PromptContract.validate(repaired), isEmpty);
    });

    test('rejects a hallucinated category outright', () {
      expect(PromptContract.repair({'category': 'compostable_ish'}), isNull);
      expect(PromptContract.repair(const {}), isNull);
    });

    test('coerces malformed field types instead of failing', () {
      final repaired = PromptContract.repair({
        'category': 'wet_waste',
        'recyclable': 'yes', // wrong type
        'confidence': 'VERY SURE', // not in enum
        'preparation_steps': 'compost it', // not a list
      });

      expect(repaired!['recyclable'], isFalse);
      expect(repaired['confidence'], 'medium');
      expect(repaired['preparation_steps'], isEmpty);
      expect(PromptContract.validate(repaired), isEmpty);
    });
  });

  group('validate', () {
    test('flags a mismatched bin colour', () {
      expect(
        PromptContract.validate({
          'category': 'e_waste',
          'bin_color': 'blue',
          'bin_label': 'E-Waste',
          'recyclable': false,
          'confidence': 'high',
          'preparation_steps': <String>[],
        }),
        contains('bin_color_mismatch'),
      );
    });

    test('flags unknown that fails to ask anything', () {
      expect(
        PromptContract.validate({
          'category': 'unknown',
          'bin_color': 'unknown',
          'bin_label': 'Needs Clarification',
          'recyclable': false,
          'confidence': 'low',
          'preparation_steps': <String>[],
        }),
        contains('unknown_without_question'),
      );
    });
  });

  group('unknownAnswer', () {
    // Regression guard for the cascade's old behaviour, where every dead end —
    // offline, no provider, parse failure — resolved to dry_waste/blue and
    // told users to put unidentified items in household recycling.
    test('never resolves to a real bin', () {
      final answer = PromptContract.unknownAnswer('What is it made of?');
      expect(answer['category'], 'unknown');
      expect(answer['bin_color'], isNot('blue'));
      expect(answer['bin_color'], 'unknown');
      expect(answer['recyclable'], isFalse);
      expect(answer['confidence'], 'low');
      expect(PromptContract.validate(answer), isEmpty);
    });

    test('maps into a classification that the UI can detect', () {
      final classification = WasteClassification.fromContract(
        PromptContract.unknownAnswer('Which kind of bottle?'),
        itemName: 'bottle',
        source: ClassificationSource.local,
      );
      expect(classification.needsClarification, isTrue);
      expect(classification.clarificationQuestion, 'Which kind of bottle?');
    });
  });

  _identityTests();

  group('bin table', () {
    test('covers every category the model may emit', () {
      expect(
        PromptContract.binTable.keys,
        containsAll(<String>[
          'wet_waste',
          'dry_waste',
          'hazardous',
          'e_waste',
          'sanitary',
          'construction',
          'non_recyclable',
          'unknown',
        ]),
      );
    });

    test('system prompt documents every category', () {
      for (final category in PromptContract.binTable.keys) {
        expect(
          PromptContract.systemPrompt,
          contains(category),
          reason: '$category is missing from the system prompt',
        );
      }
    });
  });

  group('chat fields (contract v3)', () {
    test('Earlier item sits above the item, as in schema.build_user_turn', () {
      expect(
        PromptContract.buildUserTurn('and the lid?', earlierItem: 'pizza box'),
        'Earlier item: pizza box\nItem: and the lid?\nAnswer in English.',
      );
    });

    test('repair drops what is written in an Indian script (rule 10)', () {
      final fixed = PromptContract.repair({
        'item': 'egg shells',
        'category': 'wet_waste',
        'confidence': 'high',
        'reply': 'आप अंडे के छिलके हरे डिब्बे में डाल सकते हैं।',
        'reason': 'ये सड़ जाते हैं।',
        'preparation_steps': ['Crush them', 'सूखा लें'],
        'safety_notes': 'கவனம்',
      })!;
      expect(PromptContract.hasIndicScript(fixed['reply'] as String), isFalse);
      expect(fixed['reply'], isNotEmpty, reason: 'the template line stands in');
      expect(fixed['reason'], '');
      expect(fixed['preparation_steps'], ['Crush them']);
      expect(fixed['safety_notes'], isNull);
    });

    test('Hinglish in Latin letters and emoji are not an Indian script', () {
      expect(PromptContract.hasIndicScript('Yeh wet waste hai 🙂'), isFalse);
      expect(PromptContract.hasIndicScript('இது'), isTrue);
    });

    test('repair keeps item, reply and up to four quick replies', () {
      final fixed = PromptContract.repair({
        'item': 'bulb',
        'category': 'e_waste',
        'confidence': 'low',
        'reply': 'Hmm!',
        'clarification_question': 'LED or CFL?',
        'quick_replies': ['LED', 'CFL', 'Filament', 'Tube', 'Extra'],
      })!;
      expect(fixed['item'], 'bulb');
      expect(fixed['reply'], 'Hmm!');
      expect(fixed['quick_replies'], ['LED', 'CFL', 'Filament', 'Tube']);
      expect(PromptContract.validate(fixed), isEmpty);
    });

    test('repair gives a silent model a line for its own bin', () {
      final fixed = PromptContract.repair({
        'item': 'banana peel',
        'category': 'wet_waste',
        'confidence': 'high',
      })!;
      expect(
        PromptContract.replyTemplates['wet_waste'],
        contains(fixed['reply']),
      );
    });

    test('hash and fallback match the pinned Python values', () {
      // scripts/finetune/test_schema.py pins the same numbers.
      expect(PromptContract.stableHash('pizza box'), 529092480);
      expect(PromptContract.stableHash('used AA battery'), 340131979);
      expect(
        PromptContract.fallbackReply('hazardous', 'used AA battery'),
        PromptContract.replyTemplates['hazardous']![1],
      );
    });

    test('a question gets an asking line, never a bin', () {
      expect(
        PromptContract.replyTemplates['unknown'],
        contains(
          PromptContract.fallbackReply('dry_waste', 'bottle', question: true),
        ),
      );
    });
  });
}

/// Guards the identity-preservation contract that `_applyGuardrail` relies on.
///
/// The guardrail rebuilds a classification from a contract map. Without an
/// explicit id, every DB-path answer would be minted a fresh timestamp id and
/// the `waste_items` row id from `_searchLocalDb` would be silently discarded.
void _identityTests() {
  group('fromContract identity', () {
    test('preserves an explicit id and timestamp', () {
      final when = DateTime(2026, 8, 12, 9, 30);
      final result = WasteClassification.fromContract(
        PromptContract.unknownAnswer('Which one?'),
        itemName: 'bottle',
        source: ClassificationSource.local,
        id: 'waste_items:42',
        timestamp: when,
      );
      expect(result.id, 'waste_items:42');
      expect(result.timestamp, when);
    });

    test('mints an id when none is supplied', () {
      final result = WasteClassification.fromContract(
        PromptContract.unknownAnswer('Which one?'),
        itemName: 'bottle',
        source: ClassificationSource.local,
      );
      expect(result.id, isNotEmpty);
    });
  });
}
