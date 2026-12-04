# Simple UI: three tabs, a result card that puts the bin first, history, nearby drop-off points and a small settings screen (P5.1–P5.5, F14, F5, F6, F3, F7, F8)

> **Status:** done on the laptop; phone checks open (≤ 3 taps, search/delete, Nearby offline, TalkBack). **Written:** 2026-12-04. **Branch:** main.

## 1. Goal

The user asked for all remaining phases to be built without an interview. Defaults were chosen and the
spec was approved on that instruction. The product direction is unchanged: a simple, calm UI a layperson
can use, with no flashy features.

The app today is a chat screen (`lib/features/eco_ai/eco_ai.dart`, 976 lines) with four tabs (Eco AI,
Facilities, Evaluation, History), a cloud-provider switcher in the app bar, a four-screen onboarding, and
an 844-line settings screen. The result is a chat bubble. The safety override, the retrieved passages and
the answer's source are never shown. Phase 4 built `ClassificationService.correct()` and
`classify(item, replies:)`, but nothing on screen calls them. History has no search and no single delete.
The facilities screen needs a location and the network to be useful, and `LocationService._tryIpGeo` sends
the phone's IP to a geolocation service without asking, which breaks F11 ("no network call except model
download, map tiles and directions").

The user wants (FEATURES F14, LLD §8): three tabs (Scan, History, Nearby) and a settings gear; one input
"What are you throwing away?"; a result card with the bin first (colour, label and icon), then steps, a
safety note, a "Why?" panel, a "Wrong?" button, and a reply box when the app asks a question.

Verified facts this spec relies on:
- Flutter 3.44.9. `intl` 0.20.2 is already a dependency; `flutter_localizations` is part of the SDK.
- Built-in Material icons have a rounded variant for every category (for example `Icons.compost_rounded`,
  `Icons.recycling_rounded`, `Icons.battery_alert_rounded`, `Icons.devices_other_rounded`,
  `Icons.clean_hands_rounded`, `Icons.construction_rounded`, `Icons.delete_rounded`,
  `Icons.help_outline_rounded`), so no icon package or SVG asset is needed.
- `flutter_local_notifications`, `csv`, `uuid`, `image` and `cupertino_icons` are imported nowhere in `lib/`;
  `speech_to_text` only by `eco_ai.dart`; `eco_impact.dart` only by `eco_ai.dart` and `history_screen.dart`;
  `ChatService` and `CloudClassifier.chat` only by `eco_ai.dart`.
- `modelManagerProvider` (`lib/core/ai/model_manager.dart:32`) exposes the sealed `ModelState`
  (`ModelAbsent`, `ModelDownloading`, `ModelReady`, …) that the Scan banner reads.
- `THIRD_PARTY_NOTICES.md` exists at the repo root.
- Baseline: `flutter test` gave 532 passing at the end of Phase 4 (re-run before P5.1).

## 2. End product

Launch → Scan tab. If the model is not on the phone, a slim banner says "Offline model not downloaded.
Answers come from the built-in list." with a "Get it" button that opens the Models screen. Type "paint can",
tap the send arrow: a card shows a red block with a warning icon, "Hazardous" and "Red bin", a red-bordered
safety note, numbered steps, a "Find a drop-off point" button, and a footer "Fairly sure · Why? · Wrong?".
"Why?" shows "Answered by: built-in list" and the passages used. "Wrong?" lists the bins; picking "Dry
waste" on a battery shows "EcoBot kept this as Hazardous: …" and changes nothing. Typing "cell" shows the
question with a reply box; replying "AA battery" shows the red card.

History: a search field and a list; swipe a row to delete it; "Clear all" asks first; tapping a row shows
its result card again, without "Wrong?". Nearby: a list of
authorised drop-off points, nearest first when location is on, by city when it is off, each with
"Directions" (and "Call" when the row has a phone number, as today); a "Map" toggle appears only when online. Settings (gear): Offline model, Cloud provider (off
by default), Diagnostics, About and licences.

## 3. Out of scope

- **Photo → confirm flow (F2).** Phase 7. The camera button keeps today's path (`classifyImageFile`).
- **Hindi strings.** v1.1. This phase puts the new screens' strings in ARB so that is a translation only.
- **The Models and Diagnostics screens' own strings.** `models_screen.dart` (ported in P2.2) and
  `evaluation_screen.dart` keep their literals; moving them to ARB is part of the v1.1 translation work.
- **More facility data.** Phase 6.
- **Dark-mode polish beyond Material 3 defaults.** Both themes come from one seed colour.

## 4. Steps

### - [x] P5.1 Theme, bin styles and ARB strings

**What changes**
- `lib/app/theme.dart` (new): `buildTheme(Brightness)` from one seed (`Color(0xFF2E7D32)`), Material 3.
  `main.dart` drops `_buildDarkTheme` (170 lines) and uses it for `theme` and `darkTheme`.
- `lib/core/ui/bin_style.dart` (new): `BinStyle` (`color`, `icon`) and `binStyleFor(category)`, one entry
  per category in `PromptContract.binTable`.
- `l10n.yaml` (new), `lib/l10n/app_en.arb` (new), `pubspec.yaml`: `flutter_localizations`, `generate: true`;
  remove the unused `flutter_local_notifications`, `csv`, `uuid`, `image`, `cupertino_icons`.
- `main.dart`: `localizationsDelegates` and `supportedLocales` from the generated `AppLocalizations`.
- `test/bin_style_test.dart` (new).

**Logic**
- Bin colours are the CPCB colours, darkened until white text on them reaches 4.5:1 (WCAG AA):
  green `0xFF2E7D32`, blue `0xFF1565C0`, red `0xFFC62828`, black `0xFF212121`, grey `0xFF616161`, unknown
  `0xFF6B6B6B`. Hazardous and e-waste are both red: the icon and the label tell them apart.
- ARB holds every string of the new screens, with ICU `select` for categories
  (`binName`: "Wet waste (kitchen)", "Dry waste (recyclable)", "Hazardous", "E-waste", "Sanitary",
  "Construction debris", "Reject (not recyclable)", "Not sure yet") and bins (`binColourName`: "Green bin", …).
- Confidence in plain words (`confidenceWords`): high "Sure", medium "Fairly sure", low "Not sure".

**Reuse:** Flutter's own `flutter gen-l10n` and `ColorScheme.fromSeed`; nothing ported.

**Done when**
- `flutter test test/bin_style_test.dart` passes: every category has a style; white text on each colour has a
  contrast ratio ≥ 4.5 (computed from `Color.computeLuminance`); icons are all different; `binName` labels are
  all different (so categories are told apart in greyscale).
- `flutter gen-l10n` exits 0, and `flutter test` (full) passes.

### - [x] P5.2a Result card: bin first, "Why?", "Wrong?"

**What changes**
- `lib/features/scan/result_card.dart` (new): `ResultCard(result, {onFindDropOff, onCorrect, readOnly})`:
  bin block, safety note, numbered steps, "Find a drop-off point", footer (confidence, "Why?", "Wrong?").
- `test/result_card_test.dart` (new).

**Logic**
- The bin block: `BinStyle` colour as background, icon, `binName`, `binColourName`. Never colour alone.
- "Why?" (an expansion tile): source in words (`lookup` "built-in list", `lookup_keyword` "built-in list (best
  guess)", `on_device` and `on_device_rag` "offline model", `cloud` "your cloud provider", `correction` "your
  correction"), the `safetyOverride` explained when set, and `retrievedNotes`.
- "Wrong?": a bottom sheet with the seven bins. The card calls `onCorrect(category)`, which returns the
  `CorrectionOutcome`. `CorrectionSaved` → snackbar "Saved. EcoBot will use this next time."
  `CorrectionRefused` → a dialog "EcoBot kept this as <keptCategory>" with the guard's reason.
- `readOnly` hides "Wrong?" (History uses it).

**Done when**
- `flutter test test/result_card_test.dart` passes: a hazardous result shows its icon, "Hazardous", "Red bin",
  the safety note and numbered steps; "Why?" shows the source words and the passages; "Wrong?" → "Dry waste"
  with a refused outcome shows the refusal reason; a saved outcome shows the snackbar; `readOnly` has no
  "Wrong?".

### - [x] P5.2b Scan screen, three tabs, delete the chat

**What changes**
- `lib/features/scan/scan_screen.dart` (new): model banner, input with send and camera buttons, recent three
  items as chips, the `ResultCard` or the question with a reply box.
- `lib/app_shell.dart`: rewritten as a `NavigationBar` with Scan, History and Nearby (still today's
  `MapScreen` until P5.4) and an app bar with a settings gear. The provider switcher goes: the existing
  Settings screen already selects the provider.
- `lib/features/settings/settings_screen.dart`: one "Diagnostics" row that opens `EvaluationScreen`, so the
  evaluation stays reachable once it leaves the tab bar.
- Delete `lib/features/eco_ai/eco_ai.dart`, `lib/core/services/chat_service.dart`, `chatServiceProvider`,
  `AppConfig.chatPrompt`, `CloudClassifier.chat` and the `chat` methods of `CloudProvider`, `GeminiProvider`,
  `OpenAIProvider`; remove `speech_to_text` from `pubspec.yaml` and the microphone permission from the
  Android manifest if present.
- `test/scan_screen_test.dart` (new) with `FakeClassificationService` (test class that extends
  `ClassificationService`, overriding `classify` and `correct`), injected with
  `classificationServiceProvider.overrideWithValue`; `historyServiceProvider` is overridden with a fake that
  records saves.

**Logic**
- Scan keeps `item`, `replies`, `result` and `busy` in its state. Send: `classify(item)`. When the result
  has a `clarificationQuestion`, the card is replaced by the question and a reply box; a reply calls
  `classify(item, replies: [...replies, reply])`. A new item clears `replies`.
- A result whose category is not `unknown` is saved to history (`inputKind` `text` or `photo`).
- `onCorrect` calls `correct(item, category)`; after `CorrectionSaved` the item is classified again.
- "Find a drop-off point" switches to the Nearby tab (P5.4 adds the category filter).
- Banner: shown for every `ModelState` except `ModelReady`; "Get it" pushes `ModelsScreen`.

**Done when**
- `flutter test test/scan_screen_test.dart` passes: type "cell", tap send → the question and a reply box;
  reply "AA battery" → the red card; the answer is saved once to history. One tap after typing gets an answer.
- `grep -rn "eco_ai\|ChatService\|chatPrompt\|speech_to_text" ecobot_app/lib ecobot_app/pubspec.yaml` prints nothing.
- Full `flutter test` passes.
- Phone check: on first launch, type "paint can" and tap send: a red Hazardous card is on screen after at most
  3 taps from launch.

### - [x] P5.3 History: search, swipe to delete, clear all (F7)

**What changes**
- `lib/core/services/history_service.dart`: `getHistory({String query = '', int limit = 50})` filters by
  item name (`LIKE`, case-insensitive); `deleteEntry(id)` (new).
- `lib/features/history/history_screen.dart`: rewritten: search field, rows (bin icon, item, colour dot and
  `binName`, date), swipe to delete, "Clear all" with a confirm dialog, tap opens the result card read-only.
  The CSV share goes (Diagnostics export, P8.2, replaces it).
- Delete `lib/core/eco/eco_impact.dart` (CO₂ numbers are on the Cut list).
- `test/history_service_test.dart` (new), `test/history_screen_test.dart` (new).

**Done when**
- `flutter test test/history_service_test.dart` passes: with "plastic bottle", "glass bottle" and "banana
  peel" saved, a search for "bottle" returns the two bottles; `deleteEntry` of one bottle leaves the other two.
- `flutter test test/history_screen_test.dart` passes: swiping a row removes only that row.
- Phone check: on the phone, searching "bottle" shows only bottle rows, and swiping one away removes only it.

### - [x] P5.4 Nearby: offline list, map toggle, Directions (F8)

**What changes**
- `lib/core/geo/facility_ranking.dart` (new): `rankFacilities(rows, {LatLng? from})`, pure; distance from
  the existing `haversineDistance` (`lib/core/geo/haversine.dart`).
- `lib/providers.dart`: `nearbyCategoryProvider` (new, `StateProvider<String?>`): the category "Find a
  drop-off point" asks Nearby to filter by; Scan sets it before switching tabs.
- `lib/core/db/app_database.dart`: `getNearbyFacilities` becomes `facilities({String? category})` (all rows
  with `accepts`, unsorted); ranking moves to `rankFacilities`.
- `lib/features/nearby/nearby_screen.dart` (new) replaces `lib/features/map/map_screen.dart` (deleted):
  category chips (All, E-waste, Hazardous, …) preset from `nearbyCategoryProvider`; the list; a "Map" toggle
  shown only when `ConnectivityService.isOnline`; each row has "Directions"
  (`https://www.google.com/maps/dir/?api=1&destination=<lat>,<lng>`, opened externally, so the maps app
  handles it) and "Call" when a phone number exists; each row shows its source and date.
- `lib/core/geo/location_service.dart`: delete `_tryIpGeo` and its `dio` import (the package stays; the
  cloud providers use it). Also delete `_reverseGeocode` (found while building: it sent every GPS fix to
  `nominatim.openstreetmap.org` for a city name nobody needs, the same F11 breach). What is left:
  `saved()` (no prompt) and `current()` (GPS, saved for next time).
- Opening Nearby uses only the saved location, so the app never asks for location at launch (all three
  tabs are built at start); "Use my location" asks.
- `test/facility_ranking_test.dart` (new).

**Logic**
- With a location: every row gets `distance_km` (haversine) and the list is nearest first.
- Without one: rows have no distance and are sorted by city, then name; the screen says "Turn on location to
  sort by distance".

**Done when**
- `flutter test test/facility_ranking_test.dart` passes: from a point in Bengaluru, a Bengaluru facility comes
  before a Delhi one and has a distance; with no point, rows are ordered by city then name and have no distance.
- `grep -rn "ip-api\|ipapi\|_tryIpGeo\|nominatim" ecobot_app/lib` prints nothing.
- Phone check: in airplane mode with location on, the nearest facility is first and shows a distance; with
  location off, the list is by city and says "Turn on location to sort by distance".

### - [x] P5.5 Settings shrink, licences, delete onboarding; accessibility checks

**What changes**
- `lib/features/settings/settings_screen.dart`: rewritten under 400 lines with four sections: Offline model
  (opens `ModelsScreen`), Cloud provider (off by default: provider, key, model name, Save; the sampling
  sliders go), Diagnostics (opens `EvaluationScreen`), About (app version from `package_info_plus`
  (new dependency, added to `pubspec.yaml`, the Flutter team's plugin for it), pack version, model id, and "Licences" →
  `showLicensePage`). Under 400 lines (AGENTS.md file budget).
- `ecobot_app/assets/THIRD_PARTY_NOTICES.md` (new): a copy of the root file, listed in `pubspec.yaml` assets.
- `lib/main.dart`: `LicenseRegistry.addLicense` reads that asset; the onboarding and `/setup` route go;
  `setupComplete` goes.
- Delete `lib/features/onboarding/` (4 files).
- `test/accessibility_test.dart` (new), `test/notices_test.dart` (new).

**Logic**
- First run needs no onboarding: the Scan banner (P5.2) is the one first-run card.
- The bundled notices copy must equal the root file, so it cannot drift.

**Done when**
- `flutter test test/accessibility_test.dart` passes: Scan (with a result card), History, Nearby (list) and
  Settings each meet `androidTapTargetGuideline`, `labeledTapTargetGuideline` and `textContrastGuideline`,
  and Scan with a result card shows no overflow at text scale 2.0.
- `flutter test test/notices_test.dart` passes: it reads both files and fails when the bundled copy differs
  from `../THIRD_PARTY_NOTICES.md`.
- Full `flutter test` passes; `docs/FEATURES.md` F5, F7, F8, F14 statuses and `docs/LLD.md` §8 updated.
- Phone check: with TalkBack on, every control on Scan, the result card, History, Nearby and Settings
  announces a label (no "button" or "unlabelled"), and a result can be reached by touch exploration alone.

## 5. Left out on purpose

- **`material_symbols_icons` and Fluent Emoji SVGs** (planned in LLD §8): the built-in rounded Material icons
  cover every category, so two dependencies and an asset folder would add nothing the user sees.
- **Golden image tests** (PLAN P5.1): they differ across machines and fonts; the contrast and distinctness
  checks test what matters (readable, told apart without colour).
- **A Riverpod notifier for the Scan state:** one screen owns it; a `StatefulWidget` is enough.
- **Suggested-answer chips on the question:** the model does not return suggestions in the contract today.
- **Sampling sliders for the cloud provider:** defaults suit classification; nobody needs to tune them.
