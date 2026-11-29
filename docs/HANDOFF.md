# Handoff

> Overwritten at the end of every session (CLAUDE.md → Session protocol). The newest state only;
> history is in the README Progress list and `git log`.

**Updated:** 2026-11-29 12:05
**Phase / step:** Phase 1: P1.2–P1.5 done. P1.1 still waits for the Phase 0 phone baseline.
Phase 0 still waits for the E2B model download.
**Branch:** `main` · **Last commit:** `8c9940d` (docs), plus this handoff fix
**Uncommitted:** nothing.

## Done this session
- Committed P1.2 (`07fc02c`).
- Spec `docs/specs/data/feature-pack-loader.md` (P1.3–P1.5): interview, 2 spec-reviewer rounds,
  all 4 steps done.
- P1.3 + P1.4 (`1c8c121`): schema v3. The migration drops the seeded/cut tables and only
  `ADD COLUMN`s to `history` (old Android SQLite has no RENAME/DROP COLUMN). `PackLoader`
  re-seeds items, aliases, keywords and facilities in one transaction when `pack.version`
  differs from `meta.pack_version`. History rows now store `input_kind`, `method`,
  `response_ms`, `safety_override`, `model_id`, `pack_version`. `models/facility.dart` deleted
  (dead).
- P1.5 (`7c3dcb8`): `LookupIndex` (`lib/core/data/lookup.dart`). An exact name or alias gives
  `high` / method `lookup`. A keyword substring hit is held back and returned as `medium` /
  `lookup_keyword` only after model, cloud and web gave nothing. Deleted
  `bundled_classifier.dart`, `classifier.dart`, `_searchLocalDb`, `searchWasteItems`.
- Docs: LLD §1/§3/§10, AGENTS cascade line + test count, FEATURES F1/F9.
- Checks: `flutter test` 442 passed; `pytest scripts/eval/test_safety.py
  scripts/test_build_pack.py` 460 passed. `flutter analyze`: no errors (2 old warnings in
  `map_screen.dart`, left for P5.4).

## Next action
1. **Phase 0 if the E2B model is available** (needs the 2.59 GB download; the phone, SDK 36,
   currently has only the E4B `model.litertlm`, 3.66 GB, in `/sdcard/Download/`). Do
   `flutter build apk --debug` (Gradle needs `androidx.work:work-runtime` 2.11.0) and install
   it. Push `gemma-4-E2B-it.litertlm`. Settings should show "Gemma 4 E2B": tick P0.1 step 4.
   Then run the Evaluation screen (207 rows) and save the output to
   `docs/eval/runs/stock-e2b-nord4.txt`. This install also gives the first real v2 → v3 upgrade
   on a phone: check that History survived.
2. Otherwise **Phase 2** (`docs/specs/ai/feature-model-manager.md`, not written yet): interview,
   spec, review. P2.1 (allowlist + `ModelManager` with a fake installer) doesn't depend on P1.1.
   P2.2 ports the `flutter_gemma` example screens, so check whether it must wait for P1.1's
   package rename before building it.
3. Don't touch P1.1 until the phone baseline is done.

## Open questions
- None blocking.

## Gotchas
- **Hook:** a Bash call that contains both `git commit` and any `-n` (even `grep -n`) is
  blocked as `--no-verify`. Commit in its own call; use `git commit -F -` with a heredoc.
- **`git add` with a path that is already staged as deleted** fails the whole add silently when
  stderr is filtered. Re-run without that path and check `git status --short`.
- **Timestamp ids collide on Windows** (and can on phones): two calls in the same clock tick
  got the same `microsecondsSinceEpoch`. `LookupHit.toClassification` adds a counter.
  `WasteClassification.fromContract` still uses the bare timestamp, so P4.1 should fix it the
  same way.
- Tests that need the shipped pack read `assets/pack/pack.json` relative to `ecobot_app/`, so
  run `flutter test` from there. `lookup_test.dart` exports `seededDatabase(dir)`, which
  `classification_service_test.dart` reuses.
- Keyword patterns include short ones (`ac`, `tv`, `box`, `rag`), which match inside other
  words ("packet" contains "ac"). That's why keyword hits are only `medium`. Word-boundary
  matching was left out on purpose (see the spec).
- `data/processed/*.json` also feeds `build_dataset.py` (the gold set). Fix pack data in
  `data/pack/`, never in `data/processed/`.
- The Phase 0 baseline is unaffected by the new `Lookup` tier: `OnDeviceEval` calls
  `GemmaService.classify` directly (`on_device_eval.dart:251`), not `ClassificationService`, so
  pack names that overlap the gold set are not scored by the lookup.
- `core.autocrlf=true` turns `pack.json` into CRLF on checkout. Harmless:
  `build_pack.check_version` compares parsed JSON, not bytes.
- Git Bash mangles `/sdcard/...` in `adb shell`: `export MSYS_NO_PATHCONV=1` first.

## Prompt for the next session
```
Continue EcoBot. Read CLAUDE.md, then docs/HANDOFF.md, the README "Progress" list and
docs/PLAN.md (Phase 0 note, Phase 1 and Phase 2). Phase 1 is done except P1.1. If the E2B model
file is on the laptop or phone and the network allows, finish Phase 0 first (P0.1 step 4 check
on the phone, then the 207-row Evaluation run; also confirm History survived the v2 → v3
upgrade). Otherwise start Phase 2: interview me for docs/specs/ai/feature-model-manager.md,
write it, run spec-reviewer, then build it step by step without asking between steps. Don't
touch P1.1 until the phone baseline (docs/specs/eval/feature-stock-gemma-baseline.md step 5)
is done.
```
