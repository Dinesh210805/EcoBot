import 'package:flutter/material.dart';

/// The app's one accent colour: a calm green, also the wet-waste bin green.
const Color seedGreen = Color(0xFF2E7D32);

/// The Material 3 theme for [brightness], built from [seedGreen].
///
/// - Contract: light and dark differ only by brightness, so a screen that
///   reads the theme's roles looks right in both.
ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: seedGreen,
    brightness: brightness,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
    ),
  );
}
