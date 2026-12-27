import 'package:flutter/material.dart';

/// The two looks a user can pick in Settings → Theme.
///
/// - Contract: [fromName] turns a stored name back into a theme; a missing or
///   unknown name (also one of an older version) gives [black], the first-run
///   look.
/// - Change together: the `themeName` select in `lib/l10n/app_en.arb`.
enum AppTheme {
  black,
  white;

  static AppTheme fromName(String? name) => values.asNameMap()[name] ?? black;
}

/// The mono typeface for headings, labels and numbers.
const monoFont = 'JetBrainsMono';

/// The greys that `ThemeData` has no slot for, read by `GlassCard`, the bars
/// and the backdrop.
@immutable
class GlassStyle extends ThemeExtension<GlassStyle> {
  const GlassStyle({
    required this.fillTop,
    required this.fillBottom,
    required this.hairline,
    required this.glow,
    required this.bar,
    required this.muted,
  });

  /// A card's fill runs from [fillTop] to [fillBottom], like light on glass.
  final Color fillTop;
  final Color fillBottom;
  final Color hairline;

  /// The soft light and the dots behind everything.
  final Color glow;

  /// The tint over the blur of a fixed bar.
  final Color bar;

  /// Secondary text; at least 4.5:1 on every surface.
  final Color muted;

  static GlassStyle of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<GlassStyle>() ??
        (theme.brightness == Brightness.dark ? _blackGlass : _whiteGlass);
  }

  @override
  GlassStyle copyWith() => this;

  @override
  GlassStyle lerp(GlassStyle? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

const _blackGlass = GlassStyle(
  fillTop: Color(0x1FFFFFFF),
  fillBottom: Color(0x0DFFFFFF),
  hairline: Color(0x2EFFFFFF),
  glow: Color(0x14FFFFFF),
  bar: Color(0xB30A0A0A),
  muted: Color(0xFFB0B0B0),
);

const _whiteGlass = GlassStyle(
  fillTop: Color(0xF2FFFFFF),
  fillBottom: Color(0xB3FFFFFF),
  hairline: Color(0x24000000),
  glow: Color(0x0F000000),
  bar: Color(0xCCFAFAFA),
  muted: Color(0xFF565656),
);

/// Black, white and greys. The only other colour is the danger note's red.
///
/// - Contract: bin colours are not part of the theme (`bin_style.dart`), so on
///   screen a colour always means a bin or a danger.
const _blackScheme = ColorScheme.dark(
  primary: Color(0xFFF5F5F5),
  onPrimary: Color(0xFF0A0A0A),
  primaryContainer: Color(0xFFF5F5F5),
  onPrimaryContainer: Color(0xFF0A0A0A),
  secondary: Color(0xFFD4D4D4),
  onSecondary: Color(0xFF0A0A0A),
  secondaryContainer: Color(0xFF2E2E2E),
  onSecondaryContainer: Color(0xFFF5F5F5),
  tertiary: Color(0xFFD4D4D4),
  onTertiary: Color(0xFF0A0A0A),
  error: Color(0xFFFF8A80),
  onError: Color(0xFF1A0504),
  errorContainer: Color(0xFF2B1210),
  onErrorContainer: Color(0xFFFFB4AB),
  surface: Color(0xFF0A0A0A),
  onSurface: Color(0xFFF5F5F5),
  onSurfaceVariant: Color(0xFFB0B0B0),
  surfaceContainerLowest: Color(0xFF050505),
  surfaceContainerLow: Color(0xFF141414),
  surfaceContainer: Color(0xFF181818),
  surfaceContainerHigh: Color(0xFF1E1E1E),
  surfaceContainerHighest: Color(0xFF262626),
  outline: Color(0xFF6E6E6E),
  outlineVariant: Color(0xFF333333),
  inverseSurface: Color(0xFFF5F5F5),
  onInverseSurface: Color(0xFF0A0A0A),
  inversePrimary: Color(0xFF0A0A0A),
);

const _whiteScheme = ColorScheme.light(
  primary: Color(0xFF0A0A0A),
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: Color(0xFF0A0A0A),
  onPrimaryContainer: Color(0xFFFFFFFF),
  secondary: Color(0xFF333333),
  onSecondary: Color(0xFFFFFFFF),
  secondaryContainer: Color(0xFFE4E4E4),
  onSecondaryContainer: Color(0xFF0A0A0A),
  tertiary: Color(0xFF333333),
  onTertiary: Color(0xFFFFFFFF),
  error: Color(0xFFB3261E),
  onError: Color(0xFFFFFFFF),
  errorContainer: Color(0xFFFDECEA),
  onErrorContainer: Color(0xFF7A1B14),
  surface: Color(0xFFF4F4F4),
  onSurface: Color(0xFF0A0A0A),
  onSurfaceVariant: Color(0xFF565656),
  surfaceContainerLowest: Color(0xFFFFFFFF),
  surfaceContainerLow: Color(0xFFFFFFFF),
  surfaceContainer: Color(0xFFFAFAFA),
  surfaceContainerHigh: Color(0xFFEFEFEF),
  surfaceContainerHighest: Color(0xFFE6E6E6),
  outline: Color(0xFF7A7A7A),
  outlineVariant: Color(0xFFD6D6D6),
  inverseSurface: Color(0xFF1E1E1E),
  onInverseSurface: Color(0xFFF5F5F5),
  inversePrimary: Color(0xFFF5F5F5),
);

/// The `ThemeData` for [theme], with its [GlassStyle] registered.
///
/// - Contract: headings and labels are mono; body text keeps the system font,
///   so reading stays easy.
ThemeData themeFor(AppTheme theme) {
  final black = theme == AppTheme.black;
  final scheme = black ? _blackScheme : _whiteScheme;
  final glass = black ? _blackGlass : _whiteGlass;
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    extensions: [glass],
  );
  final text = _monoHeadings(base.textTheme);
  final field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: glass.hairline),
  );
  final button = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  );
  final hairline = BorderSide(color: glass.hairline);
  return base.copyWith(
    textTheme: text,
    dividerTheme: DividerThemeData(color: glass.hairline, thickness: 1),
    // Expansion tiles draw their own lines; a card has its outline already.
    dividerColor: Colors.transparent,
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: glass.fillTop,
      hintStyle: TextStyle(color: glass.muted),
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: button, textStyle: text.labelLarge),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: button,
        side: hairline,
        textStyle: text.labelLarge,
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      side: hairline,
      shape: button,
      // Picked chips are filled, so the choice is plain without a tick.
      color: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? scheme.primary
            : scheme.surfaceContainerLow,
      ),
      showCheckmark: false,
      labelStyle: text.labelLarge?.copyWith(
        color: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.onPrimary
              : scheme.onSurface,
        ),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 68,
      indicatorColor: scheme.primary,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected)
              ? scheme.onPrimary
              : glass.muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelSmall?.copyWith(
          color: states.contains(WidgetState.selected)
              ? scheme.onSurface
              : glass.muted,
        ),
      ),
    ),
  );
}

TextTheme _monoHeadings(TextTheme text) {
  TextStyle? mono(TextStyle? style, FontWeight weight) =>
      style?.copyWith(fontFamily: monoFont, fontWeight: weight);
  const bold = FontWeight.w700;
  const regular = FontWeight.w400;
  return text.copyWith(
    displayLarge: mono(text.displayLarge, bold),
    displayMedium: mono(text.displayMedium, bold),
    displaySmall: mono(text.displaySmall, bold),
    headlineLarge: mono(text.headlineLarge, bold),
    headlineMedium: mono(text.headlineMedium, bold),
    headlineSmall: mono(text.headlineSmall, bold),
    titleLarge: mono(text.titleLarge, bold)?.copyWith(fontSize: 19),
    titleMedium: mono(text.titleMedium, bold)?.copyWith(fontSize: 15),
    titleSmall: mono(text.titleSmall, bold)?.copyWith(fontSize: 13),
    labelLarge: mono(text.labelLarge, regular)?.copyWith(fontSize: 13),
    labelMedium: mono(text.labelMedium, regular)?.copyWith(letterSpacing: 0),
    labelSmall: mono(text.labelSmall, regular)?.copyWith(letterSpacing: 0),
  );
}
