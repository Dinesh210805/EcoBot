# Data pack builder (P1.2, F9)

> **Status:** done. **Written:** 2026-11-29. **Branch:** main.

## 1. Goal

The app's offline knowledge is spread over five places: 47 keyword rules hard-coded in
`ecobot_app/lib/core/ai/bundled_classifier.dart`, 15 items and 4 facilities hard-coded in
`AppDatabase._seedWasteItems` / `_seedFacilities`, `data/waste_items.csv`,
`data/facilities.csv`, and the four JSON files in `data/processed/`. They overlap and
sometimes disagree (a CFL bulb is `e_waste` in one row and `hazardous` in another). Adding an
item means editing Dart.

This step builds **one generated, versioned, validated file**, `ecobot_app/assets/pack/pack.json`,
from those sources with a Python script. A bad row fails the build on the laptop, never on the
phone. Loading the pack into SQLite (P1.4) and matching against it (P1.5) are later steps; this
spec only produces and checks the file.

Decisions from the interview (2026-11-29):
- The 47 Dart keyword rules are ported **once** to `data/pack/keyword_rules.json`, keeping their
  steps, reasons and safety notes. That JSON is the file we edit from then on.
- Two sources that give the same name or alias different categories **fail the build**, unless
  `data/pack/resolutions.json` says which one wins and why.
- `data/facilities.csv` gets `source` and `source_date` columns; its 15 rows stay, marked as
  hand-entered. The CPCB list replaces them in P6.
- `pack.version` is an integer in `data/pack/pack_version.txt`, bumped by hand. The build fails
  when the content changed but the number did not.

## 2. End product

```
$ python scripts/build_pack.py
pack v1: 236 items, 640 aliases, 260 keyword patterns, 226 documents, 15 facilities
wrote ecobot_app/assets/pack/pack.json
```
(the counts are illustrative; step 4 records the real ones.)

Change a row in `data/processed/india_specific.json` to `"category": "plastic"` and the same
command exits 1 with `india_specific: item 'agarbatti ash': category 'plastic' is not one of
wet_waste, dry_waste, ...`. Change a step without bumping `pack_version.txt` and it exits 1 with
`content changed but pack_version is still 1; bump data/pack/pack_version.txt`.

## 3. Out of scope

- Loading the pack on the phone, the migration and the `Lookup` tier: P1.3–P1.5.
- Deleting `bundled_classifier.dart` and the `AppDatabase` seed lists: P1.5 / P1.4, once nothing
  reads them.
- New facility data (CPCB list, geocoding): P6.
- Editing `data/processed/*.json`. Those files also feed `scripts/finetune/build_dataset.py`;
  changing them would change the gold set the Phase 0 baseline is measured on. Conflicts are
  resolved on the pack side instead.
- `AppDatabase._seedWasteItems` rows (15 items; `_seedFacilities` has 4; 19 `'name':` keys in
  `app_database.dart`): all 15 are common items already covered by the other
  sources, so they are not ported.

## 4. Steps

### Step 1. Port the Dart keyword rules to JSON
- [x] done

**What changes:** `data/pack/keyword_rules.json` (new).

**Logic:** a throw-away script in the session scratchpad (not committed; the Dart file is in git
history) reads the 47 `_Entry(...)` blocks (a 48th `_Entry(` match is the constructor) of `bundled_classifier.dart` and writes them, **in the
same order**, as:
```json
[{"patterns": ["newspaper", "news paper", "magazine"],
  "item": {"name": "newspaper", "category": "dry_waste", "recyclable": true,
           "reason": "Paper is fully recyclable. ...", "steps": ["..."],
           "safety_notes": null, "special_facility_required": false}}]
```
The item name is the entry's first keyword. Order matters: the old matcher returns the first
entry with a substring hit, and P1.5 keeps that rule. The `_unknown` fallback is not ported; a
miss is a miss. `bin_color`, `bin_label` and `confidence` are dropped: colour and label come from
the category in code (`prompt_contract.dart`), and confidence is the lookup tier's decision.

**Done when:** this command, run in Git Bash, prints `47 47 True`. It checks the entry count and
that every Dart keyword survived in order (keywords only; item fields were spot-checked by eye):
```
python -c "import json,re;d=json.load(open('data/pack/keyword_rules.json',encoding='utf-8'));s=open('ecobot_app/lib/core/ai/bundled_classifier.dart',encoding='utf-8').read();print(len(d),s.count('_Entry(\n'),[p for e in d for p in e['patterns']]==[k for b in re.findall(r'_Entry\(\s*\[(.*?)\]',s,re.S) for k in re.findall(r\"'([^']*)'\",b)])"
```

### Step 2. Give facilities a source
- [x] done

**What changes:** `data/facilities.csv`.

**Logic:** add `source` = `hand-entered, not yet checked against CPCB` and `source_date` =
`2026-05-05` (the file's first commit date:
`git log --diff-filter=A --format=%ad --date=short -- data/facilities.csv`) to all 15 rows. Remove the
`verified` column: every row says `1`, which no source backs. Nothing reads the CSV today
(`grep -r facilities.csv` finds only docs).

**Done when:** `python -c "import csv;r=list(csv.DictReader(open('data/facilities.csv',encoding='utf-8')));print(len(r),all(x['source'] and x['source_date'] for x in r),'verified' in r[0])"`
prints `15 True False`.

### Step 3a. Loaders and merge, test first
- [x] done

**What changes:** `scripts/build_pack.py` (new), `scripts/test_build_pack.py` (new),
`data/pack/resolutions.json` (new, `[]`).

**Logic.** Pure functions; file I/O only in the `load_*` functions and `main()`. Imports:
`sys.path` gets `scripts/finetune` and `scripts/eval` (the pattern of `emit_dart_safety.py`
line 21), then `from schema import CLASSIFIABLE` and `from retrieval_eval import build_corpus`.

`load_items()` reads the item sources in this fixed order and maps each row to
`{name, category, recyclable, reason, steps, safety_notes, special_facility_required, aliases, source}`:

| Source | name | steps | aliases | reason | other fields |
|---|---|---|---|---|---|
| `data/processed/india_specific.json` | `item` | `preparation_steps` | `aliases` | `reason` | same names; `bin_*` dropped |
| `data/waste_items.csv` | `name` | `json.loads(preparation_steps)` | `json.loads(aliases)` | `null` (no column) | `recyclable`, `special_facility_required` are `"0"/"1"` → bool; `safety_notes` `""` → `null`; `sub_category`, `hazardous`, `bin_*` dropped |
| `data/pack/keyword_rules.json` | `item.name` | `item.steps` | `patterns[1:]` are **not** aliases (they are substrings); `[]` | `item.reason` | as stored |
| `data/processed/disposal_guides.json` | `item` | `preparation_steps` | `aliases` | `reason` | `source_file`, `bin_*` dropped |

`merge_items(rows, resolutions) -> (items, aliases, errors)`: the key of a name or alias is
`key.strip().lower()`. For every key, collect the categories of the rows that claim it.
- One category: the first row (source order) that claims the key owns it. A later row whose
  name has the same key is merged into the owner: its aliases are added, and it fills the
  owner's empty `reason`, `safety_notes` or `steps` (first filler wins). Why: CSV rows have no
  reason, and without this the ported Dart rules lost 7 reasons and the bandage safety note.
- Several categories, and the key is in `resolutions.json` as
  `{"key": "tube light", "category": "hazardous", "why": "..."}`: the key goes to the first row
  with that category. `"category": null` drops the key (an ambiguous word like "tablets" then
  falls through to the model, which asks). A row whose own name loses is dropped from `items`.
- Several categories, no resolution: one error naming the key and each `source: name`.
- `aliases` = every remaining key that is not its owner's own name, as `{alias, item}`.

`keyword_patterns(rules, items, aliases)`: `[{"pattern": p, "item": ...}]` for every pattern, in
file order. The item is the merged item that now owns the rule's name key (so a rule whose item
lost a resolution follows the key to the winner). If a resolution dropped the key, the keyword
points nowhere and `validate` fails the build: fix the resolution.

**Done when:** `python -m pytest scripts/test_build_pack.py -q -k "merge or resolution or conflict"`
passes: `test_same_category_duplicates_merge`, `test_conflict_without_resolution_fails`,
`test_resolution_picks_category`, `test_resolution_drops_losing_item`,
`test_resolution_null_drops_key`, `test_stale_resolution_fails`,
`test_keyword_follows_resolution_to_winning_item`, `test_merge_fills_missing_fields`.

Implemented together with 3b in one change (the test file imports both halves).

### Step 3b. Documents, facilities, validation, version guard, `main()`
- [x] done

**What changes:** `scripts/build_pack.py`, `scripts/test_build_pack.py`,
`data/pack/pack_version.txt` (new, `1`).

**Logic.**
- `load_documents()`: `ids, texts, _ = build_corpus()` → `[{"id": i, "text": t}]`. This includes
  the item passages of `india_specific`/`disposal_guides` **and** the context passages of
  `env_facts.json` and `product_kb.json` (226; step 4's count line confirms it), the same text the Python BM25 baseline
  scores (P3.1 depends on that). `disposal_guides.json` has two pairs of same-name rows with
  different text (`Acrylic Plaques and Awards`, `Gift Cards`), so a repeated id gets `-2`, `-3`.
- `load_facilities()`: `data/facilities.csv` → `name`, `address`, `city`, `pincode`,
  `lat` = `float(latitude)`, `lng` = `float(longitude)`, `accepts` =
  `json.loads(accepted_categories)`, `hours` = `operating_hours`, `phone` = `contact`, `source`,
  `source_date`.
- `validate(pack) -> list[str]`: every item category is in `CLASSIFIABLE`; item names are unique
  (case-insensitive); `steps` is a list of non-empty strings; every alias and keyword points to
  an existing item; patterns are non-empty and lower case; document ids are unique and texts
  non-empty; each facility has `lat` in 6–38 and `lng` in 68–98 (India), non-empty
  `accepts` ⊆ `CLASSIFIABLE`, non-empty `source`, and an ISO `source_date`.
- `check_version(new, old) -> str | None`: `old` is the current `pack.json` or `None`. Error if
  `new["version"] < old["version"]`, or the content (everything except `version`) differs and the
  versions are equal.
- `main()`: build, collect every error (not just the first), print them and exit 1; else write
  `pack.json` (`sort_keys`, 1-space indent, UTF-8, `\n` line ends: deterministic, so an unchanged
  build gives an empty `git diff`) and print the count line from section 2.

Output shape (replaces the sketch in `docs/LLD.md` §9):
```json
{"version": 1,
 "items": [{"name": "newspaper", "category": "dry_waste", "recyclable": true, "reason": "...",
            "steps": ["..."], "safety_notes": null, "special_facility_required": false}],
 "aliases": [{"alias": "raddi", "item": "newspaper"}],
 "keywords": [{"pattern": "news paper", "item": "newspaper"}],
 "documents": [{"id": "india_specific-agarbatti ash", "text": "..."}],
 "facilities": [{"name": "...", "lat": 12.97, "lng": 77.59, "accepts": ["e_waste"],
                 "address": "...", "city": "...", "pincode": "...", "hours": "...",
                 "phone": "...", "source": "...", "source_date": "2026-05-05"}]}
```
No `built_at`: a timestamp would make every build differ.

Reuse: nothing outside the repo fits a repo-specific merge. Reused inside it: `schema.CLASSIFIABLE`,
`retrieval_eval.build_corpus`, and the `sys.path` import pattern of `emit_dart_safety.py`.

**Done when:** `python -m pytest scripts/test_build_pack.py -q` passes, adding
`test_bad_category_fails`, `test_dangling_alias_fails`, `test_facility_without_source_fails`,
`test_facility_outside_india_fails`, `test_valid_pack_passes` (all call `validate`), and
`test_content_change_without_bump_fails`, `test_version_going_down_fails`,
`test_first_build_has_no_old_pack` (all call `check_version`), and
`test_keyword_of_dropped_key_fails`. Result: `17 passed`.

### Step 4. Resolve the real conflicts and write the pack
- [x] done

**What changes:** `data/pack/resolutions.json`, `ecobot_app/assets/pack/pack.json` (new,
generated), `ecobot_app/pubspec.yaml` (add `assets/pack/`).

**Logic:** run the build; it lists the conflicts. Known today (6 keys): `cfl bulb`,
`energy saving bulb`, `tube light`, `fluorescent lamp` → `hazardous` (mercury; the safety guard
already treats these as hazardous); `tablets` → `null` (medicine vs. device); `gift cards` →
`non_recyclable` (plastic card, nothing hazardous in it). Plus whatever the ported keyword
rules add, each with a one-line `why`; the final list is recorded here when the step is ticked.
Then run it again.

**Done when:** `python scripts/build_pack.py` exits 0 and prints the count line; running it a
second time leaves `git status --short ecobot_app/assets/pack/` unchanged; `flutter test` is
still green (the asset is declared but not read yet).

**Seed coverage:** the 14 of the 15 `AppDatabase._seedWasteItems` names that the pack already
matched (exact, alias or first keyword) got the seed's category; "Old Phone" matched nothing, so
`old phone` was added to the `mobile phone` rule, and `raddi` to the `newspaper` rule (PLAN P1.5
checks it). `keyword_rules.json` is the edited source from here on, so step 1's check no longer
applies.

**Result (2026-11-29):** the build listed exactly the 6 known conflicts; the ported keyword rules
added none (their `cfl bulb` errors were knock-ons of the same conflict). `resolutions.json` has
those 6. Output: `pack v1: 187 items, 498 aliases, 459 keyword patterns, 226 documents,
15 facilities`, 224 KB; two runs give the same md5; `flutter test`: 427 passed.

### Step 5. Docs
- [x] done

**What changes:** `docs/LLD.md` §9 (actual schema, sources, resolutions, version rule),
`docs/HLD.md` §5 (drop `(new)` after `scripts/build_pack.py`; list all four pack sources),
`AGENTS.md` "Generated files" table (new row: `data/pack/*`, `data/processed/*`,
`data/facilities.csv`, `data/waste_items.csv` → `python scripts/build_pack.py` →
`ecobot_app/assets/pack/pack.json`) and "Build and test" (the pytest command), `docs/FEATURES.md`
F9 status → `partial: pack built and validated; not loaded yet (P1.4)`.

**Done when:** `grep -n "build_pack.py" AGENTS.md docs/LLD.md docs/FEATURES.md docs/HLD.md` shows
the new AGENTS table row, the LLD §9 schema without `built_at`, F9 as `partial`, and no
`build_pack.py (new)` left in HLD.

## 5. Left out on purpose

- **A JSON Schema file / `jsonschema` dependency:** `validate()` is ~40 lines with better error
  messages; one consumer.
- **Content-hash version:** `history.pack_version` is an integer in the LLD schema, and a
  human-readable number is easier to talk about. The guard catches a forgotten bump.
- **Priority order instead of failing on conflicts:** it would silently pick e.g. `e_waste` over
  `hazardous` for a mercury lamp. Six explicit lines are cheaper than one wrong bin.
- **Per-keyword confidence (LLD sketch):** every ported rule was `high`; the tier decides
  confidence by match kind in P1.5.
- **Parsing the Dart on every build:** the Dart file is deleted in P1.5.
