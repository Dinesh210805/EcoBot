import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/partial_answer.dart';

const _full =
    '{"item": "AA battery", "category": "hazardous", "recyclable": false, '
    '"confidence": "high", "reply": "Please keep it out of the bin.", '
    '"reason": "Batteries leak.", "preparation_steps": ["Tape the ends"], '
    '"safety_notes": null, "special_facility_required": true, '
    '"clarification_question": null, "quick_replies": []}';

void main() {
  group('PartialAnswer.parse', () {
    test('gives nothing for a category that is still being written', () {
      final partial = PartialAnswer.parse(
        '{"item": "AA battery", "category": "haz',
      );
      expect(partial.item, 'AA battery');
      expect(partial.category, isNull);
      expect(partial.replySoFar, isNull);
    });

    test(
      'reads the reply while it is still open, escapes and emoji included',
      () {
        final partial = PartialAnswer.parse(
          '{"item": "cup", "category": "dry_waste", "confidence": "high", '
          r'"reply": "A \"clean\" cup 🙂 goes in\nblue A',
        );
        expect(partial.category, 'dry_waste');
        expect(partial.confidence, 'high');
        expect(partial.replySoFar, 'A "clean" cup 🙂 goes in\nblue A');
        expect(partial.replyClosed, isFalse);
      },
    );

    test('a signed unicode escape is not a character and does not throw', () {
      expect(PartialAnswer.parse(r'{"reply": "a\u-001b"}').replySoFar, 'a');
    });

    test('drops an escape that is cut in half', () {
      final partial = PartialAnswer.parse(r'{"reply": "Wait \u00');
      expect(partial.replySoFar, 'Wait ');
    });

    test('reads a whole answer, skipping lists and keeping literals', () {
      final partial = PartialAnswer.parse(_full);
      expect(partial.item, 'AA battery');
      expect(partial.category, 'hazardous');
      expect(partial.replySoFar, 'Please keep it out of the bin.');
      expect(partial.replyClosed, isTrue);
      expect(partial.fields['recyclable'], false);
      expect(partial.fields['special_facility_required'], true);
      expect(partial.fields.containsKey('safety_notes'), isTrue);
    });

    test('ignores whatever follows the object, like a stop marker', () {
      final partial = PartialAnswer.parse(
        '$_full<end_of_turn>{"category": "x"}',
      );
      expect(partial.category, 'hazardous');
    });

    test('skips a fence before the object', () {
      expect(PartialAnswer.parse('```json\n$_full').category, 'hazardous');
    });

    test('gives nothing for text with no object', () {
      expect(PartialAnswer.parse('Sure! Here it is').category, isNull);
    });
  });

  group('PartialAnswer.toAnswer', () {
    test('a closed, confident category becomes an answer with its bin', () {
      final answer = PartialAnswer.parse(
        '{"item": "AA battery", "category": "hazardous", "recyclable": false, '
        '"confidence": "high", "reply": "Please keep it out',
      ).toAnswer();
      expect(answer?['category'], 'hazardous');
      expect(answer?['bin_color'], 'black');
      expect(answer?['item'], 'AA battery');
      expect(
        answer?['special_facility_required'],
        isTrue,
        reason: 'cut off before the flag; a hazard still needs its drop-off',
      );
      // An unfinished reply is not shown as if the model had said it;
      // repair's template line for the bin stands in.
      expect(answer?['reply'], isNot(contains('Please keep it out')));
      expect(answer?['reply'], isNotEmpty);
    });

    test('nothing before the category closes', () {
      expect(
        PartialAnswer.parse('{"item": "AA battery", "categ').toAnswer(),
        isNull,
      );
    });

    test('an unsure answer waits for its question', () {
      const head =
          '{"item": "bottle", "category": "dry_waste", '
          '"recyclable": true, "confidence": "low", "reply": "Hmm.", "reason": "x"';
      expect(PartialAnswer.parse(head).toAnswer(), isNull);
      final asked = PartialAnswer.parse(
        '$head, "preparation_steps": [], "safety_notes": null, '
        '"special_facility_required": false, '
        '"clarification_question": "Plastic or glass?"',
      ).toAnswer();
      expect(asked?['clarification_question'], 'Plastic or glass?');
    });

    test('unknown is never answered early', () {
      expect(
        PartialAnswer.parse(
          '{"item": "x", "category": "unknown", "confidence": "high"',
        ).toAnswer(),
        isNull,
      );
    });
  });
}
