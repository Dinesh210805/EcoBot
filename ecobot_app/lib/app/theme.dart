import 'package:flutter/material.dart';

/// The looks a user can pick in Settings → Theme.
///
/// - Contract: [fromName] turns a stored name back into a theme; a missing or
///   unknown name gives [poster], the first-run look.
/// - Change together: the `themeName` select in `lib/l10n/app_en.arb`, and
///   [_specFor].
enum AppTheme {
  poster,
  pixel,
  seventies,
  typewriter,
  modern,
  night;

  static AppTheme fromName(String? name) {
    for (final theme in values) {
      if (theme.name == name) return theme;
    }
    return poster;
  }
}

/// Look values that `ThemeData` has no slot for, read by `RetroCard`.
///
/// - Contract: present in every theme built by [themeFor]; a zero
///   [borderWidth] or [shadowOffset] means "draw none".
@immutable
class RetroStyle extends ThemeExtension<RetroStyle> {
  const RetroStyle({
    required this.borderWidth,
    required this.shadowOffset,
    required this.radius,
    required this.ink,
  });

  final double borderWidth;
  final double shadowOffset;
  final double radius;

  /// Colour of outlines and hard shadows.
  final Color ink;

  /// The style of the nearest theme; a theme without one (not built by
  /// [themeFor]) gets a flat look: no outline, no shadow.
  static RetroStyle of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<RetroStyle>() ??
        RetroStyle(
          borderWidth: 0,
          shadowOffset: 0,
          radius: 12,
          ink: theme.colorScheme.outline,
        );
  }

  @override
  RetroStyle copyWith({
    double? borderWidth,
    double? shadowOffset,
    double? radius,
    Color? ink,
  }) {
    return RetroStyle(
      borderWidth: borderWidth ?? this.borderWidth,
      shadowOffset: shadowOffset ?? this.shadowOffset,
      radius: radius ?? this.radius,
      ink: ink ?? this.ink,
    );
  }

  @override
  RetroStyle lerp(RetroStyle? other, double t) {
    if (other == null) return this;
    return RetroStyle(
      borderWidth: _lerp(borderWidth, other.borderWidth, t),
      shadowOffset: _lerp(shadowOffset, other.shadowOffset, t),
      radius: _lerp(radius, other.radius, t),
      ink: Color.lerp(ink, other.ink, t) ?? ink,
    );
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
}

/// One theme's design values. The retro themes set every colour; Modern sets
/// only its seed and keeps Material's defaults.
class _ThemeSpec {
  const _ThemeSpec({
    required this.primary,
    this.onPrimary,
    this.background,
    this.surface,
    this.ink,
    this.headingFont,
    this.headingWeight = FontWeight.w400,
    this.headingScale = 1,
    this.brightness = Brightness.light,
    required this.radius,
    required this.borderWidth,
    required this.shadowOffset,
  });

  final Color primary;
  final Color? onPrimary;
  final Color? background;
  final Color? surface;
  final Color? ink;
  final String? headingFont;
  final FontWeight headingWeight;

  /// Pixel fonts read small at the same point size; this enlarges headings.
  final double headingScale;
  final Brightness brightness;
  final double radius;
  final double borderWidth;
  final double shadowOffset;

  bool get isRetro => ink != null;
}

/// The design values of [theme]. Every text pair passes 4.5:1 (see the table
/// in `docs/specs/ui/feature-retro-themes.md`).
_ThemeSpec _specFor(AppTheme theme) {
  return switch (theme) {
    AppTheme.poster => const _ThemeSpec(
      primary: Color(0xFF1B5E20),
      onPrimary: Color(0xFFFFFFFF),
      background: Color(0xFFF4EBD0),
      surface: Color(0xFFFFF8E7),
      ink: Color(0xFF1B1B1B),
      headingFont: 'ArchivoBlack',
      radius: 0,
      borderWidth: 2.5,
      shadowOffset: 4,
    ),
    AppTheme.pixel => const _ThemeSpec(
      primary: Color(0xFF000080),
      onPrimary: Color(0xFFFFFFFF),
      background: Color(0xFFD4D0C8),
      surface: Color(0xFFFFFFFF),
      ink: Color(0xFF000000),
      headingFont: 'VT323',
      headingScale: 1.3,
      radius: 0,
      borderWidth: 2,
      shadowOffset: 3,
    ),
    AppTheme.seventies => const _ThemeSpec(
      primary: Color(0xFF9C4416),
      onPrimary: Color(0xFFFFFFFF),
      background: Color(0xFFF3E3C3),
      surface: Color(0xFFFBF1DC),
      ink: Color(0xFF3B2314),
      headingFont: 'Righteous',
      radius: 18,
      borderWidth: 2,
      shadowOffset: 0,
    ),
    AppTheme.typewriter => const _ThemeSpec(
      primary: Color(0xFF8B1A1A),
      onPrimary: Color(0xFFFFFFFF),
      background: Color(0xFFF7F4EC),
      surface: Color(0xFFFFFFFF),
      ink: Color(0xFF222222),
      headingFont: 'CourierPrime',
      headingWeight: FontWeight.w700,
      radius: 2,
      borderWidth: 1.5,
      shadowOffset: 0,
    ),
    AppTheme.modern => const _ThemeSpec(
      primary: Color(0xFF2E7D32),
      radius: 12,
      borderWidth: 0,
      shadowOffset: 0,
    ),
    AppTheme.night => const _ThemeSpec(
      primary: Color(0xFF7CE38B),
      onPrimary: Color(0xFF0B0F0C),
      background: Color(0xFF0B0F0C),
      surface: Color(0xFF151C17),
      ink: Color(0xFFD8F3DC),
      headingFont: 'VT323',
      headingScale: 1.3,
      brightness: Brightness.dark,
      radius: 0,
      borderWidth: 1.5,
      shadowOffset: 0,
    ),
  };
}

/// The `ThemeData` for [theme], with its [RetroStyle] registered.
///
/// - Contract: only headings change font; body and label text keep the
///   default, so reading stays easy. Bin colours are not part of the theme
///   (`bin_style.dart`).
ThemeData themeFor(AppTheme theme) {
  final spec = _specFor(theme);
  final scheme = _schemeFor(spec);
  final ink = spec.ink ?? scheme.outline;
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: spec.background ?? scheme.surface,
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    extensions: [
      RetroStyle(
        borderWidth: spec.borderWidth,
        shadowOffset: spec.shadowOffset,
        radius: spec.radius,
        ink: ink,
      ),
    ],
  );
  final themed = base.copyWith(textTheme: _headings(base.textTheme, spec));
  return spec.isRetro ? _retroComponents(themed, spec, ink) : themed;
}

/// Material's scheme from the seed, with the retro colours laid over it.
ColorScheme _schemeFor(_ThemeSpec spec) {
  final seeded = ColorScheme.fromSeed(
    seedColor: spec.primary,
    brightness: spec.brightness,
  );
  final surface = spec.surface;
  final ink = spec.ink;
  if (surface == null || ink == null) return seeded;
  return seeded.copyWith(
    primary: spec.primary,
    onPrimary: spec.onPrimary,
    surface: surface,
    onSurface: ink,
    surfaceContainerLowest: surface,
    surfaceContainerLow: surface,
    surfaceContainer: surface,
    surfaceContainerHigh: surface,
    surfaceContainerHighest: surface,
    outline: ink,
  );
}

/// [text] with the spec's heading font on display, headline and title sizes.
TextTheme _headings(TextTheme text, _ThemeSpec spec) {
  final font = spec.headingFont;
  if (font == null) return text;
  TextStyle? heading(TextStyle? style) => style?.copyWith(
    fontFamily: font,
    fontWeight: spec.headingWeight,
    fontSize: (style.fontSize ?? 14) * spec.headingScale,
  );
  return text.copyWith(
    displayLarge: heading(text.displayLarge),
    displayMedium: heading(text.displayMedium),
    displaySmall: heading(text.displaySmall),
    headlineLarge: heading(text.headlineLarge),
    headlineMedium: heading(text.headlineMedium),
    headlineSmall: heading(text.headlineSmall),
    titleLarge: heading(text.titleLarge),
    titleMedium: heading(text.titleMedium),
  );
}

/// Outlined cards, fields and buttons in the spec's ink, radius and width.
ThemeData _retroComponents(ThemeData theme, _ThemeSpec spec, Color ink) {
  final radius = BorderRadius.circular(spec.radius);
  final side = BorderSide(color: ink, width: spec.borderWidth);
  final shape = RoundedRectangleBorder(borderRadius: radius, side: side);
  final fieldBorder = OutlineInputBorder(
    borderRadius: radius,
    borderSide: side,
  );
  return theme.copyWith(
    cardTheme: CardThemeData(
      color: theme.colorScheme.surface,
      elevation: 0,
      shape: shape,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: theme.colorScheme.surface,
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: side.copyWith(
          color: theme.colorScheme.primary,
          width: spec.borderWidth + 1,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: shape),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(shape: shape, side: side),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: theme.colorScheme.surface,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: spec.background,
      foregroundColor: ink,
    ),
  );
}
