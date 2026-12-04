# Handoff

> Overwritten at the end of every session (CLAUDE.md → Session protocol). The newest state only;
> history is in the README Progress list and `git log`.

**Updated:** 2026-12-04 09:30
**Phase / step:** Phases 4 and 5 done on the laptop. Next is Phase 6 (CPCB facilities), starting
with the spec `docs/specs/data/feature-cpcb-facilities.md`.
**Branch:** `main` · **Last commit:** `29e9b46`. Working tree clean.

**Standing instruction (2026-12-04):** "complete the project, complete all phases". The user chose:
- treat each `⟂ new session` mark as a save point: update this file, commit, keep going;
- build the release **unsigned** (no upload key is created);
- **pushing to GitHub is allowed** (for the CI proof in P8.1);
- phone checks stay open and listed, never ticked as passed. No phone was connected.
- Specs are approved on that instruction without an interview; `spec-reviewer` still runs (≤ 2 rounds).

## Done this session
- Phase 4 (`docs/specs/ai/feature-ask-and-correct.md`, done): Exa removed (P4.1a); `InferenceGate`
  single flight + 20 s timeout, each chat closed (P4.1b); corrections with the guard, schema v4 (P4.2);
  `classify(item, replies:)` clarify round-trip (P4.3).
- Phase 5 (`docs/specs/ui/feature-simple-ui.md`, done on the laptop): theme + `BinStyle` + ARB strings (P5.1);
  `ResultCard` (P5.2a); `ScanScreen`, 3-tab `AppShell`, chat deleted (P5.2b); History search and delete (P5.3);
  `NearbyScreen` + `rankFacilities`, IP geolocation and Nominatim calls removed (P5.4); settings 289 lines,
  licences, onboarding deleted, `accessibility_test.dart` (P5.5).
- Checks at `29e9b46`: `flutter test` 556 passed; safety pytest 443 passed; `flutter analyze lib test` has no
  errors or warnings (older `avoid_print` / `use_super_parameters` infos in the cloud providers remain).

## Next action
Phase 6: write `docs/specs/data/feature-cpcb-facilities.md`, spec-review, then P6.1 (parse the CPCB authorised
e-waste recycler list to CSV with source and date) and P6.2 (geocode by pincode centroid; feed `build_pack.py`;
bump `data/pack/pack_version.txt`). Then Phase 7 (photo), Phase 8 (CI, export, release build).

## Open (needs the phone)
- P0.1–P0.3 baseline run; Phase 2 kill-mid-download check; P3 runs (off / BM25 / hybrid).
- Phase 5: ≤ 3 taps to a result; History search/delete; Nearby offline with location on and off; TalkBack labels.
- Generation timeout is 20 s from the LLD; set it to the phone's p95 × 2 once measured.

## Open questions
- **The `HF_TOKEN` in `.env` is dead** (401). EmbeddingGemma cannot install, so retrieval is BM25 only on the phone.
- Training/serving mismatch (`item: reason` note vs full pack document) belongs in a fine-tune spec.
- Safety line dropped from passages (66 of 226 sources have `safety_notes`).

## Gotchas
- **Generated l10n files:** never run `flutter gen-l10n` by hand. `flutter pub get` (also run by `flutter analyze`
  and `flutter test`) regenerates `lib/l10n/app_localizations*.dart` when the ARB changes, and a manual run
  confuses its output record so the next `pub get` deletes them. If they vanish: `git checkout ecobot_app/lib/l10n`.
- **Hook:** a Bash call containing `git commit` and any `-n` (even `grep -n`) is blocked. Commit in its own call with `git commit -F -`.
- **CRLF:** many files are CRLF on disk even when `grep -c $'\r'` says 0. Edit with helpers that normalise to LF
  and write the original ending back. Backslashes through a bash heredoc into Python get eaten: use the Edit tool.
- **`dart format` reflows unrelated code.** Format, `git diff`, and undo unrelated hunks.
- Widget tests: wrap screens in `MaterialApp` with `AppLocalizations` delegates; override `modelManagerProvider`
  with `NoModelManager`, `connectivityServiceProvider` with `FakeConnectivity`, `facilitiesProvider`,
  `packVersionProvider` (see `test/accessibility_test.dart`).
- Tests read shipped assets with paths relative to `ecobot_app/`; run `flutter test` there.

## Prompt for the next session
```
Continue EcoBot. Read CLAUDE.md, then docs/HANDOFF.md, the README "Progress" list, and docs/PLAN.md.
Phases 4 and 5 are done on the laptop. The standing instruction is to complete all phases without an
interview, committing at each save point. Start Phase 6: write docs/specs/data/feature-cpcb-facilities.md,
run spec-reviewer, then build P6.1–P6.2. Phone checks stay open and listed.
```
