import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/app/theme.dart';

import 'bin_style_test.dart' show contrast;

void main() {
  test('there are two themes, one dark and one light', () {
    expect(AppTheme.values, hasLength(2));
    expect(themeFor(AppTheme.black).brightness, Brightness.dark);
    expect(themeFor(AppTheme.white).brightness, Brightness.light);
  });

  test('a missing name, or one of an older version, gives black', () {
    for (final name in [null, 'nonsense', 'poster', 'night']) {
      expect(AppTheme.fromName(name), AppTheme.black, reason: '$name');
    }
    expect(AppTheme.fromName('white'), AppTheme.white);
  });

  for (final theme in AppTheme.values) {
    final data = themeFor(theme);
    final scheme = data.colorScheme;

    test('${theme.name}: no colour but the danger red', () {
      final greys = {
        'primary': scheme.primary,
        'primaryContainer': scheme.primaryContainer,
        'secondary': scheme.secondary,
        'secondaryContainer': scheme.secondaryContainer,
        'tertiary': scheme.tertiary,
        'surface': scheme.surface,
        'surfaceContainerHighest': scheme.surfaceContainerHighest,
        'outline': scheme.outline,
      };
      for (final MapEntry(:key, :value) in greys.entries) {
        expect(HSLColor.fromColor(value).saturation, 0, reason: key);
      }
    });

    test('${theme.name}: secondary text reads on the background', () {
      final muted = data.extension<GlassStyle>()!.muted;
      expect(contrast(muted, scheme.surface), greaterThanOrEqualTo(4.5));
    });

    test('${theme.name}: headings are mono, body text is not', () {
      expect(data.textTheme.titleLarge?.fontFamily, monoFont);
      expect(data.textTheme.labelSmall?.fontFamily, monoFont);
      expect(data.textTheme.bodyLarge?.fontFamily, isNot(monoFont));
    });
  }
}
