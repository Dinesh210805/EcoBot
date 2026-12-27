import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/ai/safety_guard.dart';

/// Dart mirror of `scripts/eval/test_safety.py`.
///
/// The lexicon is measured in Python (precision 96.6–100%, recall 55.2% over
/// 2060 gold-labelled rows) and enforced here. Both sides assert the same
/// monotonicity invariant, so a divergence between the measured artefact and
/// the shipped one shows up as a failing test rather than as a wrong bin
/// colour on someone's phone.
void main() {
  const flagged = <String, String>{
    'old laptop battery': 'e_waste',
    'broken phone charger': 'e_waste',
    'led bulb': 'e_waste',
    'washing machine': 'e_waste',
    'half tin of paint': 'hazardous',
    'expired medicine': 'hazardous',
    'cfl tube': 'hazardous',
    'AA cell': 'hazardous',
    'mosquito coil': 'hazardous',
    'used diaper': 'sanitary',
    'sanitary pad': 'sanitary',
    'used syringe': 'hazardous',
  };

  const ordinary = <String>[
    'banana peel',
    'old newspaper',
    'cardboard box',
    'glass bottle',
    'vegetable peels',
    'steel tiffin',
    'coconut shell',
  ];

  const classifiable = <String>[
    'wet_waste',
    'dry_waste',
    'hazardous',
    'e_waste',
    'sanitary',
    'construction',
    'non_recyclable',
  ];

  const unsafeDestinations = {'dry_waste', 'wet_waste'};

  Map<String, dynamic> answerFor(String category, {bool recyclable = true}) {
    final spec = PromptContract.binTable[category]!;
    return <String, dynamic>{
      'category': category,
      'bin_color': spec.color,
      'bin_label': spec.label,
      'recyclable': recyclable,
      'confidence': 'high',
      'reply': 'model reply under test',
      'reason': 'model output under test',
      'preparation_steps': const <String>[],
      'safety_notes': null,
      'special_facility_required': false,
      'clarification_question': null,
      'quick_replies': const <String>[],
    };
  }

  group('detection', () {
    flagged.forEach((item, family) {
      test('flags "$item" as $family', () {
        expect(SafetyGuard.detect(item), family);
      });
    });

    for (final item in ordinary) {
      test('does not flag "$item"', () {
        // False positives are not free: they route clean recyclables to a
        // hazardous facility, wasting a trip and spending user trust.
        expect(SafetyGuard.detect(item), isNull);
      });
    }

    test('is case insensitive', () {
      expect(SafetyGuard.detect('OLD LAPTOP BATTERY'), 'e_waste');
    });

    test('ambiguous single words are absent from the lexicon', () {
      // "cell" is a battery, a spreadsheet cell, and biology. "monitor" is also
      // a verb. Only the disambiguated phrases are in the lexicon.
      expect(SafetyGuard.detect('cell'), isNull);
      expect(SafetyGuard.detect('monitor'), isNull);
    });

    test('pine needles are not medical sharps', () {
      // Regression: a bare `needle` term matched "pine needles and branches
      // from the Christmas tree" in the corpus audit, routing garden waste to
      // the sanitary bin.
      expect(SafetyGuard.detect('pine needles and branches'), isNull);
    });
  });

  group('monotonicity — may only move toward caution', () {
    flagged.forEach((item, family) {
      for (final predicted in classifiable) {
        test('"$item" predicted $predicted never lands in a general stream', () {
          final guarded = SafetyGuard.guard(item, answerFor(predicted));
          expect(unsafeDestinations.contains(guarded.answer['category']), isFalse);
        });

        test('"$item" predicted $predicted is never marked recyclable', () {
          final guarded = SafetyGuard.guard(item, answerFor(predicted));
          expect(guarded.answer['recyclable'], isFalse);
        });

        test('"$item" predicted $predicted stays schema-valid', () {
          // The guardrail runs last, so whatever it emits goes straight to the
          // UI. It must not be able to produce an invalid answer.
          final guarded = SafetyGuard.guard(item, answerFor(predicted));
          expect(PromptContract.validate(guarded.answer), isEmpty);
        });

        test('"$item" predicted $predicted always states the hazard', () {
          final guarded = SafetyGuard.guard(item, answerFor(predicted));
          expect(guarded.answer['safety_notes'], isNotNull);
          expect(guarded.answer['safety_notes'].toString(), isNotEmpty);
        });
      }

      test('"$item" — an override never claims high confidence', () {
        for (final predicted in classifiable) {
          final guarded = SafetyGuard.guard(item, answerFor(predicted));
          if (guarded.didOverride) {
            // An override is a rule firing, not the model being certain.
            expect(guarded.answer['confidence'], isNot('high'));
          }
        }
      });

      test('"$item" — a correct hazard call is never demoted', () {
        final guarded = SafetyGuard.guard(item, answerFor('hazardous',
            recyclable: false));
        expect(guarded.answer['category'], anyOf('hazardous', 'e_waste'));
        expect(guarded.didOverride, isFalse);
      });
    });

    for (final item in ordinary) {
      test('"$item" passes through untouched', () {
        for (final predicted in classifiable) {
          final original = answerFor(predicted);
          final guarded = SafetyGuard.guard(item, original);
          expect(guarded.didOverride, isFalse);
          expect(guarded.answer, original);
        }
      });
    }
  });

  group('unknown handling', () {
    test('a declined classification is preserved but annotated', () {
      // Declining to classify a battery is acceptable; failing to mention it is
      // hazardous while asking is not.
      final answer = PromptContract.unknownAnswer('Which kind of battery?');
      final guarded = SafetyGuard.guard('old laptop battery', answer);
      expect(guarded.answer['category'], 'unknown');
      expect(guarded.answer['clarification_question'], isNotNull);
      expect(guarded.answer['safety_notes'], isNotNull);
      expect(guarded.didOverride, isFalse);
    });
  });

  group('override reporting', () {
    test('reports the transition so the UI can disclose it', () {
      final guarded =
          SafetyGuard.guard('old laptop battery', answerFor('dry_waste'));
      expect(guarded.didOverride, isTrue);
      expect(guarded.override, 'dry_waste->e_waste');
      expect(guarded.answer['category'], 'e_waste');
      expect(guarded.answer['special_facility_required'], isTrue);
    });
  });

  group('parity with the measured Python lexicon', () {
    test('term count matches scripts/finetune/safety.py', () {
      // Asserted by the generator at emit time; pinned here so a hand-edit of
      // the generated file fails the test suite rather than silently shipping
      // a lexicon whose published precision/recall no longer apply.
      expect(SafetyGuard.lexiconTermCount, 133);
    });
  });
}
