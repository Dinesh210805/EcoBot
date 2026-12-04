# CPCB facilities: the authorised e-waste recyclers, geocoded offline, in the data pack (P6.1–P6.2, F8)

> **Status:** done on the laptop; phone check open (Nearby → E-waste offline). **Written:** 2026-12-04. **Branch:** main.

## 1. Goal

The user asked for all remaining phases to be built without an interview. Defaults were chosen and the
spec was approved on that instruction.

Nearby (P5.4) lists drop-off points from the data pack, but the pack has only 15 hand-entered rows
(`data/facilities.csv`, source "hand-entered, not yet checked against CPCB"), almost all in four metros.
F8 promises "authorised facilities sorted by distance, … every facility carries its source and date".
The authorised list exists: the Central Pollution Control Board publishes the e-waste dismantlers and
recyclers that state boards have authorised. The user wants that list in the pack, with a location for
each row, so an e-waste answer offers a real authorised recycler, offline, in the states the list covers (22, counted from the P6.1 parse).

Verified facts this spec relies on:
- **The list:** "List of Dismantlers/Recyclers as per the authorisation issued by SPCBs/PCCs under E-Waste
  (Management) Rules (As on 08-06-2023)", 29 pages, hosted at
  `https://www.ndmc.gov.in/pdf/cpcb_approved_list_of_e-waste_recyclers_dismantler.pdf` (833 KB).
  `pdfplumber` (already in `requirements.txt`, used by `scraping/crawl_cpcb.py`) reads its table. An entry
  starts on a row whose per-state serial column is a number; name and address continue over the next rows;
  the state carries down. A prototype parse gives **569 entries**, matching the list's own total.
- **Locations:** only 178 entries carry a 6-digit pincode. The India Post pincode directory with
  latitude/longitude (157,126 offices, 19,278 pincodes, 732 districts) is republished under MIT by the
  `IndiaPIN` project (`https://github.com/harshvardhaniimi/IndiaPIN`, `data-raw/pincode.csv`, 23.8 MB; data
  from the Department of Posts). A prototype geocoder (pincode, then pincode prefix, then the district or
  town named in the address, within the entry's state) places **551 of 569 (96.8%)**; P6.2's script reproduces the count.
- `scripts/build_pack.py` `load_facilities()` reads only `data/facilities.csv`; `_validate_facility` already
  checks "inside India", a source, and an ISO date. `data/raw/` is not ignored by git.
- A district centroid can be tens of kilometres from the real site, so Nearby must not navigate to the
  pin when the address is known.

## 2. End product

With location on in Pune, Nearby → E-waste shows the nearest CPCB-authorised recyclers first, each "About
12.4 km away", with its address and "Source: CPCB authorised e-waste dismantlers/recyclers list, 2023-06-08".
"Directions" opens the maps app searching the facility's name and address. The 15 hand-entered rows stay.

## 3. Out of scope

- **Hazardous-waste and biomedical facilities.** CPCB publishes no single national list for them; a later
  spec can add state lists the same way.
- **Phone numbers and opening hours.** The CPCB list has neither.
- **A newer list.** The 2023 PDF is the newest national list found; a parliamentary answer of 2025 has a
  state-wise annexure, but not as a table. Replacing the PDF later is one URL and one date.
- **Live geocoding.** No geocoding web service is called: everything is derived from the directory, once,
  on the laptop.

## 4. Steps

### - [x] P6.1 Parse the CPCB list to CSV

**What changes**
- `scraping/parse_cpcb_recyclers.py` (new): downloads the PDF (if not cached) to
  `data/raw/cpcb/e_waste_recyclers_2023-06-08.pdf` and checks its SHA-256; parses it; writes
  `data/cpcb_recyclers.csv` (new): `name,address,state,pincode,source,source_date`.
- Pure functions: `entries_from_rows(rows)` (table rows → entries) and `split_name(text)` (first part up to
  the first comma, or up to "Ltd."/"Limited", without the "M/s." prefix; the rest is the address, with a
  trailing capacity number removed).
- `scripts/test_parse_cpcb.py` (new), with table rows copied from the real PDF as fixtures; imports the module
  with a `sys.path` insert of `scraping/`.
- `.gitignore`: `data/raw/cpcb/*.pdf` (a 833 KB binary we can re-download and verify by hash).

**Logic**
- `pincode` is the last 6-digit number (spaces allowed between the 3-digit halves) starting with 1–8, or empty.
- Before writing, the script asserts every entry has a name, a state and a source, and exits 1 naming the
  entry that does not.
- `source` = "CPCB authorised e-waste dismantlers/recyclers list", `source_date` = "2023-06-08".

**Done when**
- `python -m pytest scripts/test_parse_cpcb.py -q` passes: continuation rows join the entry; the state
  carries down; `split_name` handles "M/s. X, address", "X Pvt. Ltd.Plot No 1", and a trailing capacity.
- `python scraping/parse_cpcb_recyclers.py` prints `569 recyclers` (its assertion guarantees name, state and
  source on every row).

### - [x] P6.2 Geocode offline, and measure how close it lands

**What changes**
- `scraping/geocode_facilities.py` (new): downloads the directory (if not cached) to
  `data/raw/pincode/pincode.csv`, checks its SHA-256, and writes `data/facilities_cpcb.csv` (new) in the
  `data/facilities.csv` columns plus `geo_method`. Rows it cannot place are left out and counted.
  For each CPCB row: `accepted_categories` = `["e_waste"]` (the list is e-waste only), `operating_hours` and
  `contact` empty,
  `source` and `source_date` from P6.1. (`city` = the state; see Logic.)
- Pure `Gazetteer` (built from the directory rows) with `locate(address, state)` → `(lat, lng, method)` or None.
- `scripts/test_geocode.py` (new); imports the module with a `sys.path` insert of `scraping/`, as
  `scripts/test_parse_cpcb.py` does.
- `.gitignore`: `data/raw/pincode/`.

**Logic** (first rule that places the row wins; points are medians of the matching offices)
1. A pincode in the directory → its offices.
2. The pincode's first five digits → those offices.
3. The word after "Dist", "Distt", "District" fuzzily matched (difflib, cutoff 0.75) to a district of the
   entry's state.
4. A district of the entry's state named in the address (whole word; the longest wins).
5. A word of the address fuzzily matched (cutoff 0.85) to a district of the entry's state.
6. A renamed or English city name from a short alias table (`_CITY_ALIASES`: Bangalore → Bengaluru Urban,
   Gurgaon → Gurugram, …), which fuzzy matching cannot bridge.
7. A post-office town of the entry's state named in the address (at least 5 letters, not a generic word such
   as INDUSTRIAL, ESTATE, ROAD, NAGAR), only if that town's offices lie within 15 km of each other: town names
   repeat across districts (Gopalpur, Peenya), and the median of far-apart offices is nowhere.
8. For a state less than 120 km across (Delhi, Goa), the state's centre.
- The point must lie inside the state's box, built from the 1st–99th percentile of its offices (a few offices
  carry coordinates in the wrong state, which stretched min/max boxes to 2,500+ km).
- State names are normalised ("Orissa" → "ODISHA", "&" → "AND"). `city` is the CPCB row's state (the list has
  no city column; the address shows the town).
- **Accuracy check, printed by the script:** every row with a pincode is located again with the pincode
  removed from its address (rules 3–6 only), and the distance to its pincode point is measured. The script
  prints `n`, the median distance and the share within 50 km. It is a proxy: the held-out rows are the ones
  that happen to print a pincode, which may not be typical of the rows that do not; the printout says so.

**Done when**
- `python -m pytest scripts/test_geocode.py -q` passes: an exact pincode wins over a district; "Distt; Mehsana"
  finds MAHESANA; "Industrial Area" alone places nothing; a point outside the state's box is refused; an
  address with nothing known returns None.
- `python scraping/geocode_facilities.py` prints at least 90% placed (expected 551 of 569) and the accuracy
  check with at least 80% of the held-out rows within 50 km. The numbers go into this spec with their `n`.
- **Result (2026-12-04, laptop):** `placed 551 of 569 = 96.8%`; accuracy check `n=150, placed 140, median
  17.4 km, within 50 km 131/150 = 87%`. A first version (min/max boxes, town before fuzzy district, no
  spread check) gave 79%.

### - [x] P6.3 Add to the pack; directions by address

**What changes**
- `scripts/build_pack.py`: `load_facilities()` reads `data/facilities.csv` and `data/facilities_cpcb.csv`.
  `data/pack/pack_version.txt` 1 → 2; `ecobot_app/assets/pack/pack.json` rebuilt.
- `ecobot_app/lib/core/geo/directions.dart` (new): `directionsUrl(row)`, pure: a maps search for
  "<name>, <address>" when the row has an address, the coordinates otherwise. `nearby_screen.dart` uses it.
- `ecobot_app/lib/l10n/app_en.arb`: `distanceKm` becomes "About {km} km away"; the generated
  `app_localizations*.dart` are regenerated by `flutter pub get` (never by hand) and committed.
- `ecobot_app/test/directions_url_test.dart` (new).
- `THIRD_PARTY_NOTICES.md` and `ecobot_app/assets/THIRD_PARTY_NOTICES.md`: add IndiaPIN (MIT), the India Post
  directory, the CPCB list and OpenStreetMap tiles; remove Material Symbols and Fluent Emoji (not used, see the
  Phase 5 spec).

**Done when**
- `python scripts/build_pack.py` succeeds and prints the new facility count (15 + placed);
  `python -m pytest scripts/test_build_pack.py -q` passes.
- `flutter test test/directions_url_test.dart` passes: name plus address when present, coordinates otherwise,
  both URL-encoded. Full `flutter test` passes (`pack_loader_test.dart` seeds the rebuilt pack).
- Phone check: Nearby → E-waste in airplane mode lists CPCB recyclers with their source and date.

## 5. Left out on purpose

- **Calling Nominatim or Google to geocode.** It sends 569 addresses to a third party for a one-off result
  that the directory already gives at pincode or district level.
- **Showing how exact each location is.** "About … km" and address-based directions cover it; a per-row
  precision label is noise for a layperson. `geo_method` stays in the CSV for audit.
- **Committing the raw downloads.** Both are pinned by URL and SHA-256 and re-downloaded on demand.
