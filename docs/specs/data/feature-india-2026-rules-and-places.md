> **Status:** done, except the phone check in step 5. **Written:** 2026-12-27. **Branch:** feat/india-2026.

# India's 2026 bins, and public waste places across India

## 1. Goal

The user wants EcoBot to give correct waste advice for **Chennai, Bengaluru, Hyderabad, Coimbatore
and Puducherry first, and all of India**, and to show places near the phone's current location
instead of a fixed, mostly e-waste list. This spec is the "textbook" the chatbot stands on. The how-to chat,
the Guides page and online content updates are later specs that read this data.

What is wrong today:
- **The bins are out of date.** The Solid Waste Management Rules, 2026 (S.O. 388(E), in force
  1 April 2026) need four streams at home: wet, dry, sanitary, special care (rule 5(1)(b)). The app
  says hazardous = red and sanitary = black. Every city whose 2026 colours were found says the
  reverse, so a battery or a diaper is sent to the wrong bin.
- **Nearby is thin.** 566 places, 554 of them e-waste only. Within 25 km of the centre it has 16 in
  Chennai, 47 in Bengaluru, 11 in Hyderabad, 3 in Coimbatore and 0 in Puducherry.
- **Location and the model download cannot work in the published APK.** `aapt dump permissions` on the
  v1.0.0-beta arm64 file lists neither `INTERNET` nor any location permission. Debug builds hide the
  first, because `src/debug/AndroidManifest.xml` adds it.

### Evidence for the bin colours

The rules text (reprinted in the Goa Gazette, 11 June 2026) sets the four streams and **no colours**.

| Place | Wet | Dry | Sanitary | Special care | Source |
|---|---|---|---|---|---|
| Chennai | green | blue | red | black | livechennai.com newsid=83020, 2026-09-12 |
| Coimbatore | green | blue | red | black | csrbrief.com, bins on the corporation's vehicles (search summary, page not opened) |
| Hyderabad area | green | blue | red | black | Deccan Chronicle, Malkajgiri corporation tender (search summary, page not opened). Nothing found for GHMC itself |
| Bengaluru | – | – | – | – | four streams confirmed (newskarnataka.com, 2026-04-22), no official colours found |
| Puducherry | – | – | – | – | no colours found |
| Thane, Nagpur, Chandigarh | green | blue | red | black | freepressjournal.in 2026-06-30; thelivenagpur.com 2026-04-02; Chandigarh administration newsletter |

So one national table fits every place with evidence, and the app says that colours can differ locally.

## 2. End product

- "used AA battery" → **Black bin · Special care**, in the chat, History and the "Wrong?" list.
- "diaper" → **Red bin · Sanitary**. "chips packet" → **Blue bin · Dry waste, not recyclable**.
  "broken tiles" → **Keep separate · Building waste**.
- Under the bin: "Bin colours can differ by city. Follow your local body if it says otherwise."
- In Coimbatore, opening Nearby asks for location once, then lists the closest dry-waste centres first.
  With location off, typing "Coimbatore" or "Oulgaret" filters the list. "Search in Maps" opens the maps
  app for "scrap dealer near me".

## 3. Out of scope

- **How-to answers, the Guides page, content updates without an app release, and replacing the
  Earth911-derived guides**: separate specs. They change the prompt, the screens and the pack's delivery.
- **A colour table per city.** No city was found that differs, so there is nothing to put in it. The first
  confirmed difference is what justifies it.
- **Collection days, timings and fines.** No source gave them reliably.
- **Google Places.** It needs a billed key inside the APK.

## 4. Steps

### - [x] 1. The release build can reach the internet and ask for location

**What changes**
- `ecobot_app/android/app/src/main/AndroidManifest.xml`: `INTERNET`, `ACCESS_COARSE_LOCATION`,
  `ACCESS_FINE_LOCATION`.
- `ecobot_app/test/android_manifest_test.dart` (new): reads that file and fails if one is missing.

**Logic:** the main manifest is the only one a release build uses, so the test reads that one.

**Done when**
- `flutter test test/android_manifest_test.dart` passes.
- `flutter build apk --release --split-per-abi`, then `aapt dump permissions` on the arm64 APK lists all three.
- Publishing a new APK is not part of this step; it needs the user's yes.

### - [x] 2. The four 2026 streams

**What changes**
- `scripts/finetune/schema.py`:
  - `BIN_TABLE`: `hazardous` → ("black", "Special Care Waste"); `e_waste` → ("black", "E-Waste");
    `sanitary` → ("red", "Sanitary Waste"); `non_recyclable` → ("blue", "Dry Waste, Not Recyclable");
    `construction` keeps "grey", which now means "no home bin".
  - `REPLY_TEMPLATES` and the category list in `SYSTEM_PROMPT`: the same colours.
- `scripts/finetune/safety.py`: needles, syringes, lancets and gauze move from the sanitary terms to the
  hazardous terms, because rule 3(1)(zx) lists "used or waste needles and syringes and contaminated gauge"
  as special care waste. Bandages and razors stay sanitary.
- `scripts/finetune/safety.py` (sanitary step "Place in the black sanitary bin") and
  `scripts/finetune/behaviours.py` (steps naming the grey or black bin).
- `scripts/finetune/make_notebook.py`: its own `BIN_TABLE` copy.
- Regenerated: `safety_guard.dart`, `prompt_contract.dart`, `data/finetuning/v2/*.jsonl`, the notebook.
- `ecobot_app/lib/core/config/app_config.dart`: the colour rules in `classificationPrompt`.
- `ecobot_app/lib/core/ui/bin_style.dart`: `binStyles` colours.
- Deleted: `binColorHex` in `waste_classification.dart` and `scripts/eval_zeroshot.py` (nothing used them).
- `ecobot_app/lib/l10n/app_en.arb` (then `flutter gen-l10n`): `binName`, `binColourName` (grey → "Keep separate"), and
  `binColourNote` (new), shown by `result_card.dart`.
- `ecobot_app/lib/features/scan/result_card.dart`: the colour words come from
  `PromptContract.binTable[category]`, not `classification.binColor`.
- `AGENTS.md`: the category table.

**Logic**
- The seven categories stay: they carry the handling advice. Only the bin they map to changes.
- E-waste and batteries have their own rules (rule 2 of the 2026 Rules), but homes store them with special
  care waste in the cities above, and the advice still sends them to a collector.
- Reading the colour from the category at display time also fixes saved History rows (stored with the
  old colours) and cloud answers (which carry the provider's own `bin_color`).

**Done when**
- `python -m pytest scripts -q` and `flutter test` pass, with colour expectations updated in
  `scripts/eval/test_safety.py`, `scripts/finetune/test_schema.py`, `prompt_contract_test.dart`,
  `safety_guard_test.dart` and `result_card_test.dart`.
- New test in `result_card_test.dart`: a `hazardous` answer carrying `binColor: 'red'` shows "Black bin".
- The item and gold category of every `data/finetuning/v2/test.jsonl` row are unchanged against `git show HEAD:`.
- After the commit, `bash scripts/check_generated.sh` exits 0.

### - [x] 3. The knowledge text agrees with the new bins

**What changes**
- `scripts/eval/retrieval_eval.py` `build_corpus`: the bin comes from `BIN_TABLE[category]`, not the
  entry's `bin_color`. `construction` reads "is kept separate as construction."
- Colour words and the 2016 rule facts in `data/processed/{india_specific,disposal_guides,env_facts,product_kb}.json`,
  `data/waste_items.csv` and `data/pack/keyword_rules.json`. Rule facts are rewritten from the 2026 text,
  with the rule number in their `source`.
- `scripts/build_pack.py`: `_validate_bin_words(pack)` (new): an item whose steps, reason or safety note
  names a bin colour other than its category's fails the build.
- `data/pack/pack_version.txt` 3 → 4; `pack.json` regenerated, and
  `ecobot_app/test/fixtures/retrieval_parity.json` with
  `python scripts/eval/retrieval_eval.py --parity-fixture ecobot_app/test/fixtures/retrieval_parity.json`.

**Logic:** the model repeats what the notes say, so a note with an old colour would contradict the bin
card. No row is added or removed, because new rows reshuffle the gold set.

**Done when**
- `scripts/test_build_pack.py` has a case where "Dispose in black bin" on a `sanitary` item fails the build.
- `python scripts/build_pack.py` prints `pack v4` with 188 items and 226 documents.
- `grep -c "Rules 2016" data/processed/env_facts.json` counts only E-Waste Rules lines still in force, or 0.
- `flutter test test/retriever_test.dart` passes.

### - [x] 4. Public waste places for all of India

**What changes**
- `scraping/build_sbm_places.py` (new): downloads the parquet file of
  `huggingface.co/datasets/therajasekhar/india-public-waste-management` to `data/raw/sbm/`, checks its SHA-256
  (`0f5fe11f…8705`), and writes `data/facilities_sbm.csv` (new) in the `data/facilities.csv` columns.
- `scripts/test_sbm_places.py` (new). `requirements.txt`: `duckdb`, because nothing
  already listed reads parquet.
- `scripts/build_pack.py` `FACILITY_FILES`: the new CSV. `pack_version.txt` → 5.
- `THIRD_PARTY_NOTICES.md` and its copy `ecobot_app/assets/THIRD_PARTY_NOTICES.md`: Swachh Bharat Mission
  Urban (sbmurban.org), DataMeet and `ramSeraph/indian_facilities` (CC0 1.0, attribution asked).

**Logic**
- Keep three kinds; drop the rest (dumpsites, hotels, housing societies are not places to take waste):

  | `site_type` | `accepts` | Name when the row's own name says nothing |
  |---|---|---|
  | Material Recovery Facility | `dry_waste` | Dry waste centre |
  | C & D Collection Points | `construction` | Building waste collection point |
  | Domestic Hazardous/Sanitary | `hazardous`, `sanitary` | Hazardous and sanitary waste site |

- Drop rows whose remark says rejected or duplicate, and rows outside India. Rows of one kind within four
  decimal places (about 11 m) are one place.
- A row's own name is kept only if it contains a facility word (mrf, dwcc, rrc, centre, collection…) and says
  more than that. "Material Recovery Facility-1", and the names of people or streets, become the kind's name.
- These rows carry the site's own GPS point (`exact` in the pack and in `facilities`, schema version 5), so Directions goes to
  the point. CPCB rows are placed by district, so Directions still searches their address.
- `address` = ward, town, district, state. `city` = town. `source_date` = 2026-11-19, the dataset's build date.
- Reuse: the CSV shape and the hash-checked download follow `scraping/geocode_facilities.py`.

**Done when**
- `python -m pytest scripts/test_sbm_places.py -q` passes: kinds, dropped remarks, duplicates, name rule,
  and at least this many places within 25 km: Chennai 200, Bengaluru 100, Hyderabad 120, Coimbatore 35, Puducherry 15.
- `python scripts/build_pack.py` prints `pack v5` with more than 8,000 facilities. Measured: 8,813, and `pack.json` is 3.1 MB.

### - [x] 5. Nearby starts from where the phone is

**What changes**
- `ecobot_app/lib/features/nearby/nearby_screen.dart`:
  - `active` (new) parameter, set by `app_shell.dart` when the tab is selected. The first time it is true,
    the screen calls `LocationService.current()`; the button stays for a refresh.
  - A search box (it finds a town, an area or a name) filtering by name, address or city.
  - `_FacilityMap` gets the first 100 ranked places.
  - A line above the list: "Not every site takes waste from the public. Check before you go."
  - "Search in Maps".
- `ecobot_app/lib/core/geo/directions.dart`: `nearbySearchUrl(category)` (new), a Google Maps search link.
- `ecobot_app/lib/core/geo/facility_ranking.dart`: `matchesPlace(row, query)` (new), pure.
- Strings in `app_en.arb`.

**Logic**
- `initState` already calls `_load()`, which reads the list and the saved location; that stays.
  `didUpdateWidget` sees `active` turn true and asks for the location.
- `AppShell` builds every tab at launch (`IndexedStack`), so asking in `initState` would show the location
  prompt before the user opens Nearby. Hence `active`.
- Denied or no fix in 8 s: the last saved location, else the list by city with the search box.
- The app sends no location. The maps app finds "near me" itself.

**Done when**
- `nearby_screen_test.dart` (new): location is not requested while `active` is false, is requested once when
  it turns true, a denied request still shows the list, and "Oulgaret" filters it.
- `directions_url_test.dart` and `facility_ranking_test.dart` cover the new functions; `accessibility_test.dart` passes.
- **Open:** on the phone, with the user's OK: Nearby opens with the closest place first (`docs/HANDOFF.md`, next action 2).

### - [x] 6. The model still answers well with the new prompt

**What changes:** nothing in code. `docs/eval/windows-benchmark.md` gets the run.

**Logic:** step 2 changes the prompt, so the model is measured again on the same 207 items.

**The bar:** contract v4 scored 194/207 and the contract before it 192/207 on the same items and PC, so
192 is the lowest result already accepted.

**Done when** `integration_test/model_benchmark_test.dart` on E2B (Windows, CPU, n = 207), scored with
`run_eval.py --backend replay`, gives at least 192/207 with 0 critical misses, and `language_check.py` finds 0 replies
not in English. Below that, stop and show the user the failing items.

## 5. Left out on purpose

- **Merging the categories into the four streams.** It would lose the different advice for a phone, a
  paint tin and a tile, and invalidate the gold set, for no gain on screen.
- **OpenStreetMap as the source.** 416 recycling places in all of India (Overpass count, 2026-12-27).
- **OpenCity's Bengaluru centre map.** The site refused automated download, and the national data already has
  about 125 centres there.
- **A "verified" flag per place.** Nothing has been verified, so every row would say the same thing; one line on
  the screen says it.
