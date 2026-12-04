import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/app/theme.dart';

void main() {
  const bundledFonts = {'ArchivoBlack', 'VT323', 'Righteous', 'CourierPrime'};

  test('every theme builds with its RetroStyle', () {
    for (final theme in AppTheme.values) {
      final data = themeFor(theme);
      expect(data.extension<RetroStyle>(), isNotNull, reason: theme.name);
    }
  });

  test('a missing or unknown saved name gives Poster', () {
    expect(AppTheme.fromName(null), AppTheme.poster);
    expect(AppTheme.fromName('nonsense'), AppTheme.poster);
    expect(AppTheme.fromName('night'), AppTheme.night);
  });

  test('retro themes use a bundled heading font; Modern keeps the default', () {
    for (final theme in AppTheme.values) {
      final heading = themeFor(theme).textTheme.titleLarge?.fontFamily;
      if (theme == AppTheme.modern) {
        expect(bundledFonts, isNot(contains(heading)));
      } else {
        expect(bundledFonts, contains(heading), reason: theme.name);
      }
    }
  });

  test('body text keeps the default font in every theme', () {
    final modernBody = themeFor(AppTheme.modern).textTheme.bodyLarge;
    for (final theme in AppTheme.values) {
      expect(
        themeFor(theme).textTheme.bodyLarge?.fontFamily,
        modernBody?.fontFamily,
        reason: theme.name,
      );
    }
  });

  test('only Night is dark', () {
    for (final theme in AppTheme.values) {
      expect(
        themeFor(theme).brightness,
        theme == AppTheme.night ? Brightness.dark : Brightness.light,
        reason: theme.name,
      );
    }
  });
}
