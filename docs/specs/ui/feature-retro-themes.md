# Retro themes, a new logo, and the last UI leftovers

> **Status:** dropped. The six themes are replaced by black and white in `feature-engine-and-monochrome-ui.md`; the logo stays. **Written:** 2026-12-04. **Branch:** main.

## Goal
The app looks like a stock Android app: soft green, rounded cards. The user wants "a clear old school
retro style UI". In the interview they asked for several retro looks they can switch between ("why not
all, have a theme section"). They want text to stay clear, with retro as accents, and the official bin
colours unchanged. They also want a new logo, "simple and creative, not the current one which I hate",
and the unused UI leftovers removed. The user checks the result on their own phone.

## End product
- On first open, the app uses the **Poster** theme:
  - a cream paper background, thick black outlines and hard offset shadows on cards;
  - bold block headings over plain, easy body text;
  - the new EcoBot logo above "What are you throwing away?".
- A battery gives the same Red bin as before, in the exact red, inside a black-outlined block.
- **Settings → Theme** lists six choices, each with a small "Aa" sample in its own font and colours:
  Poster, Pixel, 70s, Typewriter, Modern (today's look) and Night (dark). Tapping Pixel restyles every
  screen at once, and the choice is still there after the app restarts.
- The launcher icon is the new logo the user picked.

## Out of scope
- **New screens, features or layout changes.** This is the look only.
- **A dark version of every theme.** The user chose one Night theme instead. Modern no longer follows
  the phone's dark mode, because Night is the dark choice.
- **A different logo per theme.** There is one logo.
- **Changing the bin colours.** The bins keep `bin_style.dart`'s colours in every theme.

## The six themes
Every text colour pair must pass WCAG AA, 4.5:1. That is the bar `textContrastGuideline` enforces in
`test/accessibility_test.dart`.

| Theme | Background | Surface | Ink (text, outlines) | Primary / on primary | Heading font | Radius | Border | Shadow |
|---|---|---|---|---|---|---|---|---|
| Poster | `#F4EBD0` | `#FFF8E7` | `#1B1B1B` | `#1B5E20` / `#FFFFFF` | Archivo Black | 0 | 2.5 | 4 |
| Pixel | `#D4D0C8` | `#FFFFFF` | `#000000` | `#000080` / `#FFFFFF` | VT323 | 0 | 2 | 3 |
| 70s | `#F3E3C3` | `#FBF1DC` | `#3B2314` | `#9C4416` / `#FFFFFF` | Righteous | 18 | 2 | 0 |
| Typewriter | `#F7F4EC` | `#FFFFFF` | `#222222` | `#8B1A1A` / `#FFFFFF` | Courier Prime | 2 | 1.5 | 0 |
| Modern | today's `ColorScheme.fromSeed(#2E7D32)`, light | | | | none | 12 | 0 | 0 |
| Night | `#0B0F0C` | `#151C17` | `#D8F3DC` | `#7CE38B` / `#0B0F0C` | VT323 | 0 | 1.5 | 0 |

The other colour roles (containers, error, outline variants) come from
`ColorScheme.fromSeed(seedColor: primary, brightness:)`. Then `primary`, `onPrimary`, `surface`,
`onSurface` (= ink) and `outline` (= ink) are overridden with the values above. The scaffold background
is the Background column.

## Steps

- [x] **R1 Remove the leftovers** (grep prints nothing; `flutter analyze` "No issues found!"; `flutter test` 572 passed)
  - **What changes:** delete `lib/core/ui/ecobot_logo.dart` and `lib/models/waste_item.dart`, which
    nothing imports. Remove `permission_handler` from `pubspec.yaml`, because nothing imports it and
    `geolocator` asks for location itself. The old `assets/images/ecobot_logo.svg` is replaced in R3,
    not here.
  - **Logic:** dead code goes (AGENTS.md "Before you commit").
  - **Done when:**
    - `grep -rn "ecobot_logo.dart\|waste_item.dart\|permission_handler" lib test pubspec.yaml` prints
      nothing;
    - `flutter analyze` reports no issues;
    - `flutter test` passes.

- [x] **R2 Three logo options; the user picks one**. Chosen: option A (bin with a face), 2026-12-04. B, C and `options.html` deleted.
  - **What changes:** `docs/design/logo/option-a.svg`, `option-b.svg` and `option-c.svg`, and
    `docs/design/logo/options.html`, which shows each at 256 px and at launcher size (48 px), on light
    and dark. They were drawn while this spec was written: a bin with a face, a leaf whose stem curls
    into a question mark, and an "e" drawn as one recycling loop. Each is flat, uses 3 colours with a
    thick outline, and sits on a 108×108 grid with the mark inside the adaptive-icon safe zone (the
    centre 66 units).
  - **Done when:** the user's choice is written here as "Chosen: option X". The two other SVGs are
    deleted, and `options.html` with them.

- [x] **R3 The chosen logo as the app icon and on Scan** ("Successfully generated launcher icons"; `scan_screen_test` 5 passed; `flutter test` 573 passed; phone check open)
  - **What changes:**
    - The chosen SVG is copied over `assets/images/ecobot_logo.svg`, replacing the old logo; it is the
      one source.
    - It is rendered with headless Edge to two PNGs:
      - `assets/images/ecobot_icon.png` (1024 px, with background);
      - `assets/images/ecobot_icon_foreground.png` (new; 1024 px, transparent, mark only).

      The exact commands go in `docs/design/logo/README.md` (new).
    - `pubspec.yaml` `flutter_launcher_icons`: `adaptive_icon_foreground` becomes the new foreground
      PNG, and `adaptive_icon_background` becomes the logo's background colour.
    - `dart run flutter_launcher_icons` regenerates `android/app/src/main/res/mipmap-*`. The output is
      committed.
    - `lib/features/scan/scan_screen.dart` shows `Image.asset('assets/images/ecobot_icon_foreground.png')`
      at 64 px above the question, with `semanticLabel: 'EcoBot'`.
  - **Reuse:** `flutter_launcher_icons` (already a dev dependency). No SVG package is added: the app
    only shows the PNG.
  - **Done when:**
    - `dart run flutter_launcher_icons` succeeds and `git status` shows the changed mipmaps;
    - `flutter test test/scan_screen_test.dart` passes with a new check:
      `find.bySemanticsLabel('EcoBot')` finds one widget;
    - phone (the user): the launcher shows the new icon.

- [x] **R4a Bundle the four fonts** (`notices_test` 2 passed; `flutter analyze` "No issues found!")
  - **What changes:**
    - `assets/fonts/` (new) holds the font files:
      - `ArchivoBlack-Regular.ttf`;
      - `VT323-Regular.ttf`;
      - `Righteous-Regular.ttf`;
      - `CourierPrime-Regular.ttf` and `CourierPrime-Bold.ttf`.

      All come from the google/fonts repository under SIL OFL 1.1, with one licence file per family:
      `OFL-ArchivoBlack.txt`, `OFL-VT323.txt`, `OFL-Righteous.txt` and `OFL-CourierPrime.txt`.
    - `pubspec.yaml` `flutter: fonts:` declares the families `ArchivoBlack`, `VT323`, `Righteous` and
      `CourierPrime`, and the folder is listed under `assets:`.
    - `lib/main.dart` `_thirdPartyNotices` also registers each OFL file with `LicenseRegistry`.
    - `THIRD_PARTY_NOTICES.md` and `assets/THIRD_PARTY_NOTICES.md` list the four fonts.
  - **Reuse:** the fonts' own files, bundled. The `google_fonts` package is not used, because it
    downloads fonts at run time and nothing may leave the phone by default.
  - **Done when:**
    - `flutter test test/notices_test.dart` passes with a new check: the licence page lists all four
      font families;
    - `flutter analyze` reports no issues.

- [x] **R4b Six themes from data, remembered across restarts** (`theme_test` 5 passed; `accessibility_test` 30 passed, 6 themes × 5 screens; `flutter test` 604 passed; analyze clean)
  - **What changes:**
    - `lib/app/theme.dart`:
      - `enum AppTheme` (new): `poster`, `pixel`, `seventies`, `typewriter`, `modern` and `night`.
        The display names live only in the `themeName` ARB select (R4c), so they are not repeated in
        Dart;
      - `class _ThemeSpec` (new), with one `const` spec per theme holding the table above;
      - `ThemeData themeFor(AppTheme theme)` (new) builds a theme from its spec, and registers the
        spec's `RetroStyle` in `ThemeData.extensions`;
      - `class RetroStyle extends ThemeExtension<RetroStyle>` (new) carries `borderWidth`,
        `shadowOffset`, `radius` and `ink`;
      - `buildTheme` and `seedGreen` are deleted. `seedGreen` becomes Modern's seed in its spec.
    - The heading font is set on `display*`, `headline*`, `titleLarge` and `titleMedium`. Body and label
      text keep the default font, so reading stays easy (the user chose "clear first, retro accents").
    - `CardTheme`, `FilledButtonTheme`, `OutlinedButtonTheme` and `InputDecorationTheme` take the spec's
      border width, radius and ink.
    - `lib/providers.dart`: `class AppThemeNotifier extends Notifier<AppTheme>` (new), with
      `appThemeProvider` (new). `select(theme)` sets the state and writes the prefs key `app_theme`
      (the enum name).
    - `AppTheme.fromName(String?)` (new) returns Poster for a missing or unknown name.
    - `lib/main.dart`:
      - reads `app_theme` from the `SharedPreferences` it already loads before `runApp`, and overrides
        `appThemeProvider` with `AppTheme.fromName(...)`, so the first frame has the right theme;
      - `EcoBotApp` watches the provider and sets `theme: themeFor(...)`;
      - `darkTheme` and `themeMode` go.
    - `test/accessibility_test.dart`: `app()` takes an `AppTheme` instead of calling `buildTheme`, and
      every existing check loops over `AppTheme.values`.
  - **Reuse:** Flutter's `ThemeExtension` for the values `ThemeData` has no slot for. Riverpod and
    `shared_preferences`, as `ApiConfig` already uses them.
  - **Logic:** the themes grow by data, so a seventh theme is one more enum value and one more spec.
    Screens read `Theme.of(context)`, so they follow the theme without edits (R5 handles the
    exceptions).
  - **Done when:**
    - `flutter test test/theme_test.dart` (new) passes. It checks that:
      - every `AppTheme` builds;
      - `AppTheme.fromName(null)` and `fromName('nonsense')` give Poster;
      - every theme except Modern has a heading `fontFamily` among the four declared in R4a;
      - only Night is dark;
      - every theme has a `RetroStyle` extension.
    - `flutter test test/accessibility_test.dart` passes for every theme: tap targets, labels, 4.5:1 text
      contrast on Scan, History, Nearby and Settings, and no overflow at 200% text.
    - The full `flutter test` passes, and `flutter analyze` reports no issues.

- [x] **R4c The Theme section in Settings** (`settings_theme_test` 1 passed; `flutter test` 605 passed, Settings accessible in all 6 themes; analyze clean)
  - **What changes:**
    - `lib/features/settings/settings_screen.dart`: a **Theme** section. It is a `RadioGroup<AppTheme>`
      (the SDK's replacement for the deprecated `RadioListTile.groupValue`) with one `RadioListTile` per
      `AppTheme`. Each shows the label and an "Aa" sample in that theme's heading font and colours.
      Choosing one calls `appThemeProvider.notifier.select`.
    - `lib/l10n/app_en.arb`: `themeSection` and a `themeName` select over the six names.
      `flutter pub get` regenerates `lib/l10n/app_localizations*.dart`, which are committed in the same
      step; `flutter gen-l10n` is never run by hand.
  - **Done when:** `flutter test test/settings_theme_test.dart` (new) passes. Tapping "Pixel" in
    Settings writes `app_theme = pixel` to the mock prefs, and the `MaterialApp`'s theme becomes
    `themeFor(AppTheme.pixel)`. The full suite and analyze stay green.

- [x] **R5 Retro surfaces: outlines and hard shadows** (`retro_card_test` 2 passed; no stock `Card` left in `lib/features`; `flutter test` 607 passed; analyze clean; phone check open)
  - **What changes:**
    - `lib/core/ui/retro_card.dart` (new) has `RetroCard({required child, Color? color, EdgeInsets?
      margin})`. It is a box drawn from the theme's `RetroStyle`:
      - fill: `color`, or `colorScheme.surface` when none is given;
      - a border of `borderWidth` in `ink`, and the corner `radius`;
      - a `BoxShadow` with `blurRadius: 0`, offset by `shadowOffset` in `ink` (none when 0).
    - `RetroCard` replaces every `Card` on the app's screens:
      - `result_card.dart`: the card, plus the outline of the bin block;
      - `scan_screen.dart`: `_QuestionBox`, and `_ModelBanner`, which passes
        `color: colorScheme.secondaryContainer` as today;
      - `nearby_screen.dart`: `_FacilityCard`;
      - `models_screen.dart:98` and `:279`.
    - `models_screen.dart:160,172`: `Colors.green` and `Colors.red.shade400` become the theme's
      `primary` and `error`.
  - **Built as:** the fill is a `Material`, as in `Card`, so list tiles and ink splashes inside have a
    surface to paint on. The outline is a foreground decoration, so the full-bleed bin block never
    covers it. `RetroStyle.of(context)` falls back to a flat style (no outline, no shadow) under a theme
    that `themeFor` did not build.
  - **Why a widget:** Flutter's `Card` draws only blurred elevation shadows. The hard offset shadow is
    the main mark of the Poster and Pixel looks, and it needs its own box.
  - **Logic:** the bin block keeps `binStyleFor(category).color` with white text in every theme. Only its
    outline and shadow follow the theme.
  - **Done when:**
    - `flutter test test/retro_card_test.dart` (new) passes. Under Poster, `RetroCard`'s `DecoratedBox`
      has a 2.5 border and one `BoxShadow` with `blurRadius` 0 at offset (4, 4). Under Modern it has no
      border and no shadow.
    - `grep -rnE "(^|[^A-Za-z_])Card\(" lib/features` prints nothing, so no stock Material `Card` is
      left. `RetroCard(`, `ResultCard(` and the private `_FacilityCard(`, `_ModelCard(` and `_TokenCard(`
      do not match.
    - `result_card_test` still finds the exact bin colour.
    - The full `flutter test` passes, and `accessibility_test` passes for every theme.
    - Phone (the user): the six themes look right on Scan with an answer, History, Nearby and Settings,
      and the text is easy to read.

- [x] **R6 Docs** (the three greps each print a line)
  - **What changes:**
    - `docs/FEATURES.md`: F14 mentions the themes and the logo.
    - `docs/LLD.md`: the UI section covers `themeFor`, `RetroStyle`, `RetroCard` and the `app_theme`
      pref.
    - `docs/HLD.md` §3 "Building blocks": a new row for `themeFor` / `RetroCard`, the themes chosen in
      Settings.
    - `README.md` "How it works": one line on themes.
  - **Done when:** `grep -n "RetroStyle\|app_theme" docs/LLD.md`, `grep -n "Poster" docs/FEATURES.md`
    and `grep -n "RetroCard" docs/HLD.md` each print at least one line. None of these terms is in the
    docs today.

## Left out on purpose
- **The `google_fonts` package.** It fetches fonts over the network at run time. Bundling the files
  keeps the app offline and private.
- **A retro body font.** The user chose "clear first, retro accents", so only headings change font.
- **Beveled 3D buttons and dashed borders.** Flutter has no dashed border, and bevels need custom
  painting on every button. Outlines and hard shadows carry the look for far less code.
- **An SVG rendering package.** The app shows one logo, and a PNG does it.
- **Following the phone's dark mode.** The user picked a single Night theme.
