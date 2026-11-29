# Pack loader, schema v3 and the Lookup tier (P1.3–P1.5, E3, F9, F1)

> **Status:** done. **Written:** 2026-11-29. **Branch:** main.

## 1. Goal

P1.2 produced `ecobot_app/assets/pack/pack.json` (187 items, 498 aliases, 459 keyword patterns,
15 facilities, version 1). The app still ignores it:

- `AppDatabase._seedWasteItems` / `_seedFacilities` seed 15 items and 4 facilities from Dart.
- `BundledClassifier` (1322 lines) carries the same keyword data again in Dart, and every hit
  answers at `high` confidence before the model runs, although it is a substring match ("pen"
  also hits "open jar").
- `_searchLocalDb` matches with `LIKE '%q%'`, so typing "bottle" or even "a" returns an item at
  `high` confidence.
- `history` does not record which tier, model or pack produced an answer, so a reported bad
  answer can't be reproduced.

The user wants: the pack loaded into SQLite on the phone, re-seeded once whenever its version
changes, without losing history; one `Lookup` tier that answers exact names and aliases with
confidence and treats keyword hits as a guess the model can overrule; and history rows that say
how each answer was made.

Decisions from the interview (2026-11-29):
- Exact name or alias → `high`, answered at once. Keyword hit → `medium`: the model (then cloud)
  answers first; with neither, the keyword answer is shown as a guess.
- Facilities take the LLD column names (`lat`, `lng`, `accepts_json`, `source`, …);
  `map_screen.dart` is patched to read them. The `verified` flag goes (every row is
  "not yet checked against CPCB" now).
- History gains `input_kind`, `method`, `response_ms`, `safety_override`, `model_id`,
  `pack_version`, and they are filled from this change on.
- No `corrections` table yet; P4.2 adds it with a v3 → v4 step.

## 2. End product

On a phone that had the old app with five history rows: after the update, the five rows are
still in History. With no model downloaded, typing "Newspaper" gives Dry waste (Blue) at high
confidence from the pack; typing "raddi" gives Dry waste at medium confidence, method
`lookup_keyword`; typing "a" gives the "what material is it" question, not a random item. A
new history row for "raddi" stores `method = lookup_keyword`, `input_kind = text`,
`pack_version = 1`. Shipping a pack with version 2 re-seeds items once on the next launch; the
history rows are untouched.

## 3. Out of scope

- **Documents in the pack.** `KnowledgeBase` keeps reading `assets/data/*.json` until P3 builds
  `Retriever` over `pack.documents`.
- **`corrections` table and the alias-normalising cascade cleanup**: P4.1/P4.2.
- **P1.1 runtime upgrade**: waits for the Phase 0 phone baseline.
- **The Nearby screen redesign**: P5.4. Only the column names in `map_screen.dart` change here.
- **A phone run.** All checks are `flutter test` on the laptop (sqflite_common_ffi). The phone
  upgrade path is exercised when P1.1 is installed.

## 4. Steps

Foundation first: schema, then data into it, then the tier that reads it. Each step leaves
`flutter test` green. Steps 1 and 2 are committed **together**: step 1 alone would ship an app
whose items and facilities tables are empty. Step 3 and step 4 are committed on their own.

### Step 1. Schema v3 and the v2 → v3 migration (P1.3)
- [x] done

**What changes:**
- `ecobot_app/lib/core/db/app_database.dart`: rewritten around one `openDatabase(path,
  version: 3, onCreate: createSchemaV3, onUpgrade: migrate)`. New public static functions
  `createSchemaV3(Database db)`, `migrate(Database db, int oldVersion, int newVersion)` and
  `openAt(String path)` (new) so tests open a file of their choosing. Deleted:
  `_copyDatabase` (its asset `assets/data/ecobot.db` does not exist, so it always fell into the
  catch), `_createEmptyDatabase`, `_seedWasteItems`, `_seedFacilities`, `seedFromAssets`,
  `_initialized`, `getAllWasteItems` (no callers).
- `AppDatabase.searchWasteItems`: re-pointed at v3 (`items` by name, then `aliases`), exact and
  case-insensitive, so `_searchLocalDb` keeps compiling until step 3 deletes both.
- `AppDatabase.getNearbyFacilities`: reads `lat`, `lng`, filters on `accepts_json`.
- `ecobot_app/lib/features/map/map_screen.dart`: reads `lat`, `lng`, `accepts_json`
  (decoded list joined with ", "); the `verified` colour branch is removed.
- Deleted: `ecobot_app/lib/models/facility.dart` (no file imports it; it still maps the v2
  `verified` column).
- `ecobot_app/lib/main.dart`: drops the `seedFromAssets()` call (step 2 puts the pack load there).
- `ecobot_app/lib/core/services/history_service.dart`: `saveClassification(ClassificationResult
  result, {required String inputKind})` (the whole result, not the inner
  `WasteClassification`) writes the old columns from `result.classification` and the new ones
  from the result.
- `ecobot_app/lib/core/services/classification_service.dart`: `ClassificationResult` gains
  `final String? modelId` (set by `_classifyOnDevice` to `AppConfig.edgeModelFileName` and by
  the cloud tier to `cloudClassifier.sourceName`).
- `ecobot_app/lib/features/eco_ai/eco_ai.dart:243,298`: `saveClassification(c)` becomes
  `saveClassification(classResult, inputKind: 'text')` and `saveClassification(result,
  inputKind: 'photo')`.
- `ecobot_app/test/migration_test.dart` (new).

**Logic:**

v3 tables (`items`, `aliases`, `keywords`, `facilities` are owned by the pack and replaced
wholesale; `history` and `meta` belong to the phone):
```sql
meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)
items(id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE, category TEXT NOT NULL,
      reason TEXT, recyclable INTEGER NOT NULL, safety_notes TEXT, steps_json TEXT NOT NULL,
      special_facility INTEGER NOT NULL)
aliases(alias TEXT PRIMARY KEY COLLATE NOCASE, item_id INTEGER NOT NULL REFERENCES items(id))
keywords(id INTEGER PRIMARY KEY, pattern TEXT NOT NULL, item_id INTEGER NOT NULL REFERENCES items(id))
facilities(id INTEGER PRIMARY KEY, name TEXT NOT NULL, lat REAL NOT NULL, lng REAL NOT NULL,
           accepts_json TEXT NOT NULL, address TEXT, city TEXT, pincode TEXT, hours TEXT,
           phone TEXT, source TEXT NOT NULL, source_date TEXT NOT NULL)
history(<the 13 v2 columns unchanged>, input_kind TEXT, method TEXT, response_ms INTEGER,
        safety_override TEXT, model_id TEXT, pack_version INTEGER)
```
`keywords.id` keeps the pack order, and the first pattern hit wins, so reads are `ORDER BY id`.
`safety_override` is TEXT because `ClassificationResult.safetyOverride` is a string like
`dry_waste->e_waste`; NULL means the guard did not change the answer.

`migrate(db, 2, 3)`, in this order:
1. `DROP TABLE IF EXISTS` `waste_items`, `facilities`, `complaints`, `gamification`,
   `collection_schedule`. The first two held only seeded rows; the pack refills them.
2. Create `meta`, `items`, `aliases`, `keywords`, `facilities` with the v3 DDL above (the same
   statements `createSchemaV3` runs, one shared list).
3. For each new history column, `ALTER TABLE history ADD COLUMN` only if `PRAGMA
   table_info(history)` doesn't already list it.

Why no `RENAME`: Android's system SQLite on older API levels lacks `RENAME COLUMN` (3.25) and
`DROP COLUMN` (3.35); the laptop's ffi SQLite has both, so a test would pass while a phone fails.
`ADD COLUMN`, `CREATE` and `DROP TABLE` work on every version. The old `bin_color` /
`bin_label NOT NULL` history columns stay and are still written.

No `meta.schema_version`: `PRAGMA user_version` (sqflite's `getVersion()`) already is it.
`meta` holds only `pack_version`.

History `pack_version`: `saveClassification` reads `meta.pack_version` (one indexed query) and
writes it as an int, or NULL before the first seed, never a guess.

**Done when:** `cd ecobot_app && flutter test test/migration_test.dart` passes with:
- *upgrade keeps history*: the test builds a v2 file from a frozen copy of the v2 DDL (the
  current `_createEmptyDatabase` statements, pasted into the test), inserts 3 history rows and
  2 `waste_items` rows, opens it with `AppDatabase.openAt`; then `getVersion() == 3`, the 3
  history rows read back equal, the new columns are NULL on them, and `waste_items`,
  `complaints`, `gamification`, `collection_schedule` are gone.
- *fresh equals migrated*: `PRAGMA table_info` for every table of a fresh v3 file equals that
  of the migrated file (same column names in the same order).
- *history writes the new columns*: `HistoryService.saveClassification(result, inputKind:
  'text')` on a v3 file stores `method`, `response_ms`, `input_kind`.
And the full `flutter test` stays green.

### Step 2. `PackLoader` seeds SQLite on version change (P1.4)
- [x] done

**What changes:**
- `ecobot_app/lib/core/data/pack_loader.dart` (new): `PackLoader.ensureSeeded(Database db,
  String packJson) → Future<int?>` (the version it seeded, or null when already current).
- `ecobot_app/lib/main.dart`: after the database opens, `await PackLoader.ensureSeeded(db,
  await rootBundle.loadString('assets/pack/pack.json'))`, in a `try` that logs the error with
  `debugPrint` and continues.
- `ecobot_app/test/pack_loader_test.dart` (new).

**Logic:**
```
ensureSeeded(db, packJson):
  pack = jsonDecode(packJson)                 // validated at build time by build_pack.py
  current = SELECT value FROM meta WHERE key = 'pack_version'
  if current == pack.version: return null
  transaction:
    DELETE FROM keywords; aliases; items; facilities
    insert every item, remembering name.toLowerCase() → id
    insert aliases and keywords, resolving item names through that map
    insert facilities (accepts → jsonEncode)
    INSERT OR REPLACE meta('pack_version', pack.version)
  return pack.version
```
Inserts go through one `Batch` inside the transaction (≈1.2 k rows). `history` is never
touched. A version lower than the stored one also re-seeds: the shipped pack is the truth.

**Fails:** a bad pack (unparseable, an alias naming no item) throws inside the transaction,
which rolls back; the old rows and old `pack_version` stay, `main` logs it, and the next launch
tries again. The cascade still has the model. This can only happen if `build_pack.py`'s
validation is bypassed.

**Done when:** `flutter test test/pack_loader_test.dart` passes with:
- *first seed*: on a fresh v3 file with the real `assets/pack/pack.json`, returns the pack's
  `version`; the four table counts equal the lengths of the decoded pack's `items`, `aliases`,
  `keywords`, `facilities` lists (today 187 / 498 / 459 / 15).
- *same version is a no-op*: a second call returns null and the row counts are unchanged.
- *bump re-seeds once and keeps history*: insert a history row, call with the pack's `version`
  set to 2 and its first item renamed; returns 2, the renamed item is present, the old name is
  gone, the history row is still there; a third call returns null.
- *bad pack rolls back*: a pack with an alias pointing at a missing item throws, and items and
  `pack_version` are unchanged.

### Step 3. `Lookup` tier replaces the bundled classifier (P1.5)
- [x] done

**What changes:**
- `ecobot_app/lib/core/data/lookup.dart` (new): `LookupIndex` (immutable, in memory) with
  `static Future<LookupIndex> load(Database db)` and a pure `LookupHit? find(String query)`;
  `LookupHit` holds the item fields and `LookupMatch match` (`enum LookupMatch { name, alias,
  keyword }`). `toClassification(String itemName)` builds the `WasteClassification` with colour
  and label from `PromptContract.binTable[category]`, confidence `high` for name/alias and
  `medium` for keyword, and a fresh timestamp id (the old code reused the `waste_items` row id,
  which made a second save of the same item hit the history primary key).
- `ecobot_app/lib/core/services/classification_service.dart`: `ClassificationService` takes
  `required Future<LookupIndex> Function() lookup` in place of `BundledClassifier?`. Deleted:
  `_searchLocalDb`, the `bundled` / `bundled_uncertain` branches. New `method` values `lookup`
  (high) and `lookup_keyword` (the medium guess, returned only after model, cloud and web gave
  nothing). `isFullyOffline` lists `lookup`, `lookup_keyword`, `on_device`, `on_device_rag`.
- `ecobot_app/lib/providers.dart`: `bundledClassifierProvider` replaced by
  `lookupIndexProvider` (a `FutureProvider` that loads once from `AppDatabase.database`);
  `classificationServiceProvider` passes `() => ref.read(lookupIndexProvider.future)`.
- `ecobot_app/lib/features/eco_ai/eco_ai.dart:218,274,475`: the three `'local_db' ||
  'local_model'` tests become `isFullyOffline` on the result. `_ChatMessage` (line 969) keeps
  `method`, so line 475 tests `const {'lookup', 'lookup_keyword', 'on_device',
  'on_device_rag'}.contains(msg.method)` through `static const Set<String> offlineMethods` (new) on
  `ClassificationResult` in `classification_service.dart`, which `isFullyOffline` also uses.
- Deleted: `ecobot_app/lib/core/ai/bundled_classifier.dart`, `AppDatabase.searchWasteItems`,
  and `ecobot_app/lib/core/ai/classifier.dart` (its last implementation after this is
  `CloudClassifier`; drop its `classifier.dart` import at `cloud_classifier.dart:2`,
  `implements Classifier` and the `@override`s there).
- `ecobot_app/test/lookup_test.dart` (new), `ecobot_app/test/classification_service_test.dart`
  (new).

**Logic:**
```
normalise(q) = q.trim().toLowerCase() with runs of whitespace collapsed to one space
             // build_pack.norm is strip().lower(); pack keys contain no double spaces

find(query):
  q = normalise(query); if q is empty: return null
  if byName[q]  → hit(name)
  if byAlias[q] → hit(alias)
  for (pattern, item) in keywords (pack order): if q.contains(pattern) → hit(keyword)
  return null
```
Same substring direction as `BundledClassifier` (`item.contains(keyword)`). The index is loaded
once per process; a re-seed only happens at startup before it loads, so it can't go stale.

Cascade (`_classifyInternal`):
```
hit = (await lookup()).find(query)
if hit is name/alias → return it, method 'lookup'
on-device → cloud → web, as today
if hit is keyword → return it, method 'lookup_keyword'
ask the clarifying question
```

**Done when:** `flutter test` is green, including:
- `lookup_test.dart` against the real pack seeded into an ffi database: "Newspaper" and
  " NEWSPAPER " → `name`, dry_waste; "raddi" → `keyword`, dry_waste; "incense stick ash" →
  `alias`, wet_waste; "a" → null; "" → null; "bottle" → not a `name` hit.
- `classification_service_test.dart` with a not-ready `GemmaService()`, a never-initialised
  `KnowledgeBase()` (only read when the model is ready), `ExaSearch(apiKey: '')`, offline
  `ConnectivityService()` (offline until `init()`), `CloudClassifier()` with no provider, and
  `lookup` returning a `LookupIndex` loaded from an ffi database seeded by `PackLoader`: `classify('raddi')` → dry_waste,
  confidence `medium`, method `lookup_keyword`; `classify('newspaper')` → confidence `high`,
  method `lookup`; `classify('zzqx')` → `unknown` with a clarification question.
- `grep -rn "BundledClassifier\|bundled_classifier\|searchWasteItems\|local_db\|local_model\|implements Classifier\|core/ai/classifier.dart" ecobot_app/lib ecobot_app/test`
  prints nothing.

### Step 4. Docs
- [x] done

**What changes:** `docs/LLD.md` §1 and §9–§10 (v3 DDL as built: drop-and-recreate instead of
rename, `keywords(id, pattern, item_id)`, no `meta.schema_version`, no `corrections` until
P4.2, history `safety_override` as TEXT); `docs/FEATURES.md` F1/F9 status; `AGENTS.md` cascade
line ("bundled lookup" → `Lookup`) and test count; README Progress P1.3–P1.5.

**Done when:** `grep -n "schema_version\|Rename\|bundled lookup\|CORRECTIONS" docs/LLD.md AGENTS.md`
prints nothing, `grep -n "waste_items" docs/LLD.md AGENTS.md | grep -v -i "drop\|waste_items.csv"` prints
nothing (the CSV source file keeps its name; only the table is gone), and `grep -c "lookup_keyword" docs/LLD.md` prints at least 1.

## 5. Left out on purpose

- **`RENAME TABLE waste_items → items`** (LLD's first plan): its rows are seed data the pack
  replaces; drop and create is simpler and safe on old SQLite.
- **Word-boundary keyword matching**: would change which items match versus today; keyword
  hits are already demoted to `medium`, which limits the harm. Revisit with corrections data.
- **Storing documents in SQLite**: retrieval reads them from the pack in memory (P3).
- **A background isolate for seeding**: ≈1.2 k rows in one batch, once per pack version.
