import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/photo_name.dart';

void main() {
  test('a clean name is kept, lowercased', () {
    expect(itemNameFromReply('Plastic water bottle'), 'plastic water bottle');
  });

  test('quotes, a full stop and a leading article are stripped', () {
    expect(itemNameFromReply('"A used AA battery."'), 'used aa battery');
    expect(itemNameFromReply('**The banana peel**'), 'banana peel');
  });

  test('the first non-empty line is the name', () {
    expect(itemNameFromReply('\n  glass jar\nIt looks empty.'), 'glass jar');
  });

  test('unknown means no name', () {
    expect(itemNameFromReply('Unknown.'), isNull);
  });

  test('a rambling sentence is not a name', () {
    expect(
      itemNameFromReply(
        'This appears to be some kind of crumpled packaging from a snack',
      ),
      isNull,
    );
  });

  test('an empty reply is no name', () {
    expect(itemNameFromReply('  \n '), isNull);
  });
}
