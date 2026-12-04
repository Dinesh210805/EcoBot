# Ask and correct: a cleaner cascade, one model call at a time, user corrections, and the clarify round-trip (P4.1–P4.3, F1, F3, F6)

> **Status:** done (service and tests; the UI is P5.2). **Written:** 2026-12-04. **Branch:** main.

## 1. Goal

The user asked for all remaining phases to be built without an interview. Defaults were chosen and the
spec was approved on that instruction.

Today the cascade in `ClassificationService` (`ecobot_app/lib/core/services/classification_service.dart`)
has four problems:

- **The model can be called twice at once, and has no time limit.** Two quick taps start two generations
  on the one LiteRT-LM model. A generation that never ends keeps the spinner up forever.
- **Each answer leaks a native session.** `GemmaService._generate` calls `model.createChat(...)`, which
  opens a session (`flutter_gemma_interface.dart:346`, `sessionCreator: () => createSession(...)`), and never
  closes it.
- **Exa web search is still wired in**, although FEATURES lists it as cut (offline promise, query leaves
  the phone, a snippet is not a classification).
- **There is no way to fix a wrong answer (F6)**, and **no way to answer the clarifying question (F3)**:
  the question is shown, but nothing sends the reply back through the cascade.

The user wants: one model call at a time with a timeout; Exa gone; corrections stored on the phone, used
first next time and still checked by the safety guard; and a reply to a question that goes back through
the same `classify()` path, at most twice.

Verified facts this spec relies on:
- `InferenceChat.stopGeneration()` exists (`flutter_gemma-1.5.2/lib/core/chat.dart:689`) and so does
  `close()` (line 691). So a timed-out generation can be stopped, and each chat can be closed.
- `PackLoader.ensureSeeded` deletes only `keywords`, `aliases`, `items`, `facilities`
  (`lib/core/data/pack_loader.dart`), so a new `corrections` table survives a re-seed.
- `SafetyGuard.guard(item, answer)` returns a `GuardResult` with `didOverride` and `override`
  (`lib/core/ai/safety_guard.dart:17-28, 137`).
- The pack has `AA battery` (hazardous) and `Tetrapak` / `Tetra Pak carton` (dry_waste) as items, and
  `battery` as a keyword (`assets/pack/pack.json`, version 1). `cell` alone matches nothing.
- Baseline before this work: `flutter test` 511 passing.

## 2. End product

- Typing "cell" with no model shows one question. Replying "AA battery" returns `hazardous` (red bin).
  A second unhelpful reply ends with `unknown` and the step "Take it to your local waste collection point
  and ask there", with no further question.
- Correcting "tetra pak" to dry waste, then asking "tetra pak" again, returns dry waste with the method
  `correction` (the result card in P5.2 shows it as "your correction").
- Correcting "AA battery" to dry waste is refused with the reason the guard gives.
- Two classifications started together run one after the other on the model; one that takes longer than
  20 s is stopped and the cascade moves on.

The screens for "Wrong?" and the reply box are built in P5.2 (the new Scan screen). This phase builds the
service calls they use and proves them with tests.

## 3. Out of scope

- **The UI for corrections and replies.** P5.2 replaces the chat screen (`eco_ai.dart`); building the UI
  twice would be waste.
- **Deleting the chat screen and `ChatService`.** Still used by `eco_ai.dart` until P5.2 deletes both.
- **Photo classification** (`classifyImageFile`). Phase 7.
- **Warm-up prompt and a measured timeout.** The timeout starts at the LLD's 20 s; it is set from the
  phone's p95 × 2 when P0.2 runs on a phone.

## 4. Steps

### - [x] P4.1a Drop Exa web search

**What changes**
- Delete `lib/core/search/exa_search.dart`.
- `lib/core/services/classification_service.dart`: drop `exaSearch`, `allowWebFallback`, `_webFallback`,
  `ClassificationResult.exaUrl`, and `web_reference` from the doc comment.
- `lib/providers.dart`: delete `exaSearchProvider`, `ApiConfig.exaApiKey`, and `exa_api_key` from
  `ApiConfig.secretKeys`, `save` and `load`. `ApiConfig.migrateSecrets` also deletes a stored `exa_api_key`
  from the keystore and from prefs.
- `lib/features/settings/settings_screen.dart`: delete `_buildExaCard`, its call, and the
  `exaSearchProvider` line.
- `lib/models/waste_classification.dart`: remove `ClassificationSource.exa` (old history rows already fall
  back to `local` through `orElse`).
- `test/classification_service_test.dart`, `test/api_config_test.dart`: drop the Exa arguments; add
  "migrateSecrets deletes a stored exa_api_key".
- Docs: remove Exa from the cascade in `docs/HLD.md`, `docs/LLD.md` and `docs/PLAN.md`; FEATURES already
  lists it under Cut.

**Logic**: the cascade becomes lookup (exact) → on-device model → cloud (online and set up) → held-back
keyword guess → question.

**Done when**
- `grep -rniE "exa_search|exasearch|api\.exa\.ai|exaApiKey|exa_api_key|exaUrl|ClassificationSource\.exa|web_reference" ecobot_app/lib docs/HLD.md docs/LLD.md`
  prints only the `migrateSecrets` line that deletes the old key.
- `flutter test test/api_config_test.dart` passes, including the new case.
- Full `flutter test` and the safety pytest pass.

### - [x] P4.1b One model call at a time, with a timeout; close each chat

**What changes**
- `lib/core/ai/inference_gate.dart` (new): `InferenceGate` with `run<T>(action, {onTimeout})`.
- `lib/core/ai/gemma_service.dart`: `_generate` goes through one `InferenceGate`; closes each chat;
  `generationTimeout` (new, 20 s).
- `test/inference_gate_test.dart` (new). `test/classification_service_test.dart` gains fake tiers: test
  classes that extend `GemmaService`, `CloudClassifier` and `ConnectivityService` (overriding
  `isReady`, `classify`, `modelId`, `isAvailable`, `isOnline`, `sourceName`), and a real `Retriever()` (no
  passages).

**Logic**
- `InferenceGate` keeps a `_tail` future. `run` chains `action` after `_tail`, so only one action runs at
  a time. The caller's future is `started.timeout(timeout)`: on timeout it calls `onTimeout` and returns
  null at once. `_tail` still waits for the real action, so the native call is never entered twice.
- `GemmaService._generate` keeps a per-call holder (`_Call`: `timedOut` flag, `chat`). Inside the gate:
  return null if `timedOut`; create the chat and store it in the holder; return null if `timedOut` is now
  set (the timeout fired during `createChat`); generate; `close()` the chat in `finally`. `onTimeout` sets
  `timedOut` and calls `stopGeneration()` on the holder's chat if there is one.
- Ceiling, stated on purpose: if the native `stopGeneration` itself never returns, the gate stays held and
  every later model call times out to null, so the cascade answers from lookup, cloud or a question until
  the app restarts. The plugin gives no stronger cancel; a `ponytail:` comment in `inference_gate.dart`
  names this.

**Reuse:** nothing ported. A Future-chain lock is about 15 lines, and adding a package for it would be a new
dependency to keep current for no saving.

**Done when**
- `flutter test test/inference_gate_test.dart` passes:
  - two actions started together never overlap (the second starts after the first ends);
  - an action longer than the timeout returns null and calls `onTimeout`, and the next action does not
    start until the slow one has finished.
- `flutter test test/classification_service_test.dart` passes with the fake tiers:
  - an exact lookup hit answers and the model is not called;
  - a keyword hit is held back when the model answers;
  - a model low-confidence answer with a question is returned, not passed to the cloud;
  - model null → cloud answers when online and set up;
  - model null and offline → the keyword guess at `medium`.
- `docs/HLD.md` (`GemmaService` row) and `docs/LLD.md` §6 say single flight and timeout are built.
- Full `flutter test` and the safety pytest pass.

### - [x] P4.2 Corrections, still guarded (F6)

**What changes**
- `lib/core/db/app_database.dart`: `schemaVersion` 4; `createSchemaV3` is renamed `createSchema` (new name)
  and also creates `corrections (item TEXT PRIMARY KEY, category TEXT NOT NULL, created_at TEXT NOT NULL)`;
  `migrate` creates it for `oldVersion < 4`.
- `lib/core/data/lookup.dart`: `LookupIndex.canonicalKey(query)` (new): the item's normalised name when the
  query is an exact name or alias, otherwise the normalised query. So "dry cell" and "AA battery" share one key.
- `lib/core/data/correction_store.dart` (new): `CorrectionStore(open)` with `categoryFor(key)` and
  `save(key, category)` (insert or replace).
- `lib/core/services/classification_service.dart`: a `corrections` dependency; a correction tier before
  lookup; `correct(item, category)` (new) returning `CorrectionOutcome`, a sealed class with
  `CorrectionSaved` and `CorrectionRefused(keptCategory, reason)` (new).
- `lib/models/waste_classification.dart`: `ClassificationSource.correction` (new).
- `lib/providers.dart`: `correctionStoreProvider` (new), passed into the service.
- Tests: `test/correction_test.dart` (new); `test/migration_test.dart` gains a frozen v3 schema
  (`_v3Schema`, new) and the v3 → v4 case; `test/pack_loader_test.dart` checks corrections survive a
  re-seed; `test/lookup_test.dart` checks `canonicalKey`.
- Docs: `docs/LLD.md` (schema section: v4 and `corrections`), `docs/HLD.md` (`CorrectionStore` row),
  `docs/FEATURES.md` (F6 status).

**Logic**
- `correct(item, category)`: build the correction answer (below) and run `SafetyGuard.guard(item, answer)`.
  If the guard would override it, return `CorrectionRefused` with the guard's category and note, and save
  nothing. Otherwise save under `canonicalKey(item)` and return `CorrectionSaved`.
- The correction answer: the category, bin colour and label from `PromptContract.binTable`, confidence
  `high`, reason "You marked this as <bin label>.", no steps, `recyclable` false (the guard may never set it
  true, and the user's pick does not tell us), special facility true for `hazardous` and `e_waste`.
- In `_classifyInternal`, after the empty check: look up `categoryFor(canonicalKey(query))`. A hit returns
  that answer with method `correction` and source `correction`. `classify()` still applies the guard on the
  way out, so a lexicon change later still wins over an old correction.
- `correction` joins `ClassificationResult.offlineMethods`.

**Done when**
- `flutter test test/correction_test.dart` passes:
  - `correct("tetra pak", "dry_waste")` → `CorrectionSaved`; `classify("tetra pak")` → `dry_waste`, method
    `correction`;
  - `correct("AA battery", "dry_waste")` → `CorrectionRefused`, kept category `hazardous`; nothing saved;
  - a correction saved for "AA battery" (hazardous → e_waste, allowed) is found when asking "dry cell"
    (alias of the same item).
- `flutter test test/migration_test.dart` passes with a v3 file upgraded to v4 (history kept,
  `corrections` present) and the fresh v4 schema equal to the migrated one.
- `flutter test test/pack_loader_test.dart` passes with a correction surviving a pack version bump.
- `flutter test test/lookup_test.dart` passes: `canonicalKey("dry cell") == canonicalKey("AA battery")`,
  and an unknown query keys to its normalised text.

### - [x] P4.3 Clarify round-trip, at most two replies (F3)

**What changes**
- `lib/core/services/classification_service.dart`: `classify(item, {replies = const []})`; `maxReplies`
  (new, 2); the give-up answer.
- Tests: `test/classification_service_test.dart` gains the round-trip cases.

**Logic**
- The query is the item and the replies joined with ": " ("cell: AA battery"). `classify` passes this
  joined query both to the cascade and to `_applyGuardrail`, so the guard sees "battery" in a reply too.
- With `maxReplies` replies given and the answer still `unknown`, return the give-up answer instead of a new
  question: category `unknown`, no question, one step "Take it to your local waste collection point and ask
  there.", method `clarify_exhausted`.
- More than `maxReplies` replies is a caller bug: only the first `maxReplies` are used.

**Done when**
- `flutter test test/classification_service_test.dart` passes:
  - `classify("cell")` → `unknown` with a question;
  - `classify("cell", replies: ["AA battery"])` → `hazardous` or `e_waste`;
  - `classify("zzqx", replies: ["qqq", "www"])` → `unknown`, no question, method `clarify_exhausted`;
  - the guard sees the reply: with a fake model that answers `dry_waste` for anything,
    `classify("thing", replies: ["it has a lithium battery"])` comes back `hazardous` or `e_waste` with a
    `safetyOverride`.
- `docs/FEATURES.md` F3 status says the service round-trip is built and the reply box arrives with P5.2.

## 5. Left out on purpose

- **A result cache.** Lookup and corrections already answer repeats at once (LLD §6).
- **Deleting a correction.** Correcting again replaces it. A list of corrections can come with Diagnostics
  export (P8.2) if a need shows up.
- **Steps for a corrected item.** The pack's steps belong to the pack's category; reusing them under a
  different category would give wrong advice. The guard still adds a safety note where one applies.
- **Running the reply alone through lookup.** "cell: AA battery" already reaches the battery keyword, and
  the model sees both words; a second lookup rule would be one more path to test for no gain.
