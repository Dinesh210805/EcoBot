# Handoff

> Overwritten at the end of every session (CLAUDE.md → Session protocol). The newest state only;
> history is in the README Progress list and `git log`.

**Updated:** 2026-11-29 10:58
**Phase / step:** Phase 1, P1.2 done (not yet committed). Phase 0 still waits on the phone
(P0.1 step 4 check, then step 5). Next in Phase 1: P1.3.
**Branch:** `main` · **Last commit:** `bfa8118`
**Uncommitted (all green, ready to commit):** `scripts/build_pack.py` (new),
`scripts/test_build_pack.py` (new), `data/pack/{keyword_rules.json,resolutions.json,pack_version.txt}` (new),
`ecobot_app/assets/pack/pack.json` (new, generated), `docs/specs/data/feature-data-pack.md` (new),
`data/facilities.csv`, `ecobot_app/pubspec.yaml`, `AGENTS.md`, `README.md`, `docs/FEATURES.md`,
`docs/HLD.md`, `docs/LLD.md`, `docs/HANDOFF.md`.

## Done this session
- Spec `docs/specs/data/feature-data-pack.md` written after interview, 2 spec-reviewer rounds
  (round-2 points folded in), all steps done.
- 47 Dart keyword rules ported once to `data/pack/keyword_rules.json` (order kept; check
  printed `47 47 True`). `bundled_classifier.dart` is untouched until P1.5 deletes it.
- `data/facilities.csv`: `verified` removed; `source`/`source_date` added to all 15 rows.
- `scripts/build_pack.py` merges four item sources, documents (via `retrieval_eval.build_corpus`)
  and facilities; fails on category conflicts unless `data/pack/resolutions.json` decides
  (6 entries: CFL/tube light/fluorescent → hazardous, `tablets` → dropped, gift cards →
  non_recyclable); later same-category rows fill an owner's empty reason/safety/steps; guards
  the version. All 15 old `_seedWasteItems` names and "raddi" resolve to the seed's category.
  Output: `pack v1: 187 items, 498 aliases, 459 keyword patterns, 226 documents, 15 facilities`
  (224 KB, byte-identical on rebuild).
- Checks: `pytest scripts/test_build_pack.py` 17 passed; `pytest scripts/eval/test_safety.py`
  443 passed; `flutter test` 427 passed.

## Next action
1. Commit P1.2 (stage the exact paths above).
2. Phase 0 phone work whenever the network allows (unchanged from last handoff):
   `flutter build apk --debug` (Gradle needs `androidx.work:work-runtime` 2.11.0), install,
   push `gemma-4-E2B-it.litertlm` to `/sdcard/Download/`, Settings shows "Gemma 4 E2B" → tick
   P0.1; then run the Evaluation screen (207 rows) → `docs/eval/runs/stock-e2b-nord4.txt`.
3. P1.3 (migration v2 → v3, `migration_test.dart`) needs a spec. PLAN names one spec for
   Phase 1 (`feature-data-pack.md`, now done for P1.2); P1.3–P1.5 get their own steps added
   there, or a new spec `docs/specs/data/feature-pack-loader.md`. Interview first.
4. Still don't touch P1.1 until the phone baseline is done.

## Open questions
- None blocking.

## Gotchas
- `data/processed/*.json` also feeds `scripts/finetune/build_dataset.py` (gold set). Fix pack data
  in `data/pack/` (rules, resolutions), never in `data/processed/`, or the baseline moves.
- `data/pack/keyword_rules.json` is now the edited source (it gained `raddi` and `old phone`);
  the one-time Dart port check from spec step 1 no longer applies.
- Merge rule: the first source to claim a name owns the item, and later same-category rows fill
  its empty `reason`/`safety_notes`/`steps`. 15 items still have no `reason` (CSV-only rows).
- `bundled_classifier.dart` has 47 entries; the 48th `_Entry(` grep hit is the constructor.
- `disposal_guides.json` has two same-name pairs (`Acrylic Plaques and Awards`, `Gift Cards`);
  their documents get `-2` ids. The hazardous gift-card passage is still a document.
- Git Bash mangles `/sdcard/...` paths in `adb shell`: prefix with `export MSYS_NO_PATHCONV=1`.
- Gemma 4 in Ollama thinks by default; `run_eval.py` sends `"think": False`.

## Prompt for the next session
```
Continue EcoBot. Read CLAUDE.md, then docs/HANDOFF.md, the README "Progress" list and
docs/PLAN.md (Phase 0 note and Phase 1). P1.2 (data pack builder) is done. If the phone and
network are ready, finish Phase 0 first (P0.1 step 4 check, then the 207-row Evaluation run).
Otherwise start P1.3: interview me for the pack-loader/migration spec (P1.3–P1.5), write it,
run spec-reviewer, then build it step by step without asking between steps. Don't touch P1.1
until the phone baseline (docs/specs/eval/feature-stock-gemma-baseline.md step 5) is done.
```
