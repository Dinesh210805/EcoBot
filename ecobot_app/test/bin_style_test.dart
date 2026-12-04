import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/ui/bin_style.dart';
import 'package:ecobot_app/l10n/app_localizations_en.dart';

/// WCAG contrast ratio between two colours.
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  final categories = PromptContract.binTable.keys.toList();
  final strings = AppLocalizationsEn();

  test('every category has a style', () {
    for (final category in categories) {
      expect(binStyles.containsKey(category), isTrue, reason: category);
    }
  });

  test('white text on every bin colour reaches 4.5:1', () {
    for (final category in categories) {
      final ratio = contrast(binStyleFor(category).color, Colors.white);
      expect(ratio, greaterThanOrEqualTo(4.5), reason: '$category: $ratio');
    }
  });

  test('categories are told apart without colour', () {
    final icons = categories.map((c) => binStyleFor(c).icon).toSet();
    final names = categories.map(strings.binName).toSet();
    expect(icons, hasLength(categories.length));
    expect(names, hasLength(categories.length));
  });

  test('every real bin colour has words', () {
    for (final spec in PromptContract.binTable.values) {
      if (spec.color == 'unknown') continue;
      expect(
        strings.binColourName(spec.color),
        isNot('No bin yet'),
        reason: spec.color,
      );
    }
  });
}
