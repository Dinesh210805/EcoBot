# Handoff

> Overwritten at the end of every session (CLAUDE.md → Session protocol). The newest state only;
> history is in the README Progress list and `git log`.

**Updated:** 2026-11-29 10:20
**Phase / step:** Phase 0, P0.1 nearly done (spec steps 1–3 done, step 4 code done, phone check
pending). Phase 1 may start in parallel (PLAN, "Changed 2026-11-29").
**Branch:** `main` · **Last commit:** `31c55fc`
**Uncommitted (all green, ready to commit):** `docs/PLAN.md`, `docs/specs/eval/feature-stock-gemma-baseline.md` (new),
`docs/eval/runs/stock-e2b-ollama.*` (new), `scripts/eval/export_golden.py`, `scripts/eval/run_eval.py`,
`ecobot_app/assets/eval/golden.jsonl`, `ecobot_app/lib/core/eval/on_device_eval.dart`,
`ecobot_app/test/on_device_eval_test.dart` (new), `ecobot_app/lib/core/config/app_config.dart`,
`ecobot_app/lib/core/ai/model_source.dart`, `ecobot_app/lib/features/settings/settings_screen.dart`,
`ecobot_app/android/.gitignore`.

## Done this session
- Spec `docs/specs/eval/feature-stock-gemma-baseline.md` approved. Bar: accuracy ≥ 85%, 0 critical
  misses, JSON valid ≥ 98%. Device: OnePlus Nord 4 (CPH2661, SM7675, 12 GB, Android 16).
- Step 1: `EvalSummary.unknownRate` + `test/on_device_eval_test.dart` (11 tests). `flutter test`: 427 pass.
- Step 2: `export_golden.py` exports 207 rows (drops only the 5 multi-turn rows).
- Step 3: Ollama proxy, `run_eval.py --backend ollama --model gemma4:e2b --label stock-e2b-ollama`,
  n = 212, laptop (Q4_K_M, llama.cpp): **accuracy 67.9%, macro-F1 0.680, JSON parse 100%, schema
  valid 78.8%, 2 critical misses (copper wire scraps → dry), calibration not monotonic,
  p50 6.7 s.** Biggest confusions: non_recyclable → dry (19), hazardous → e_waste (11).
  A proxy only; the phone run decides.
- Step 4 (code): `AppConfig` → E2B (URL checked: 200, 2,588,147,712 bytes); Settings strings use
  `AppConfig.edgeModelLabel`.

## Next action
1. **Phone check for step 4 is blocked on two things:**
   - `flutter build apk --debug` fails: Gradle must download `androidx.work:work-runtime(-ktx):2.11.0`
     and the connection drops it. Retry when the network is steady. The app on the phone is the
     old 22:44 build (shows E4B).
   - E2B model download to the laptop scratchpad was in progress (resumable curl). If it is gone,
     download `gemma-4-E2B-it.litertlm` again with `curl -L -C -`.
2. Then: `adb install -r build/app/outputs/flutter-apk/app-debug.apk`,
   `adb push gemma-4-E2B-it.litertlm /sdcard/Download/`; Settings must show "Gemma 4 E2B" and ready.
   Tick step 4, tick P0.1 in README.
3. Step 5: user runs the Evaluation screen (207 rows, RAG on); save the shared report as
   `docs/eval/runs/stock-e2b-nord4.txt` with the hand-added `recorded on:` line. Step 6: HLD D4.
4. **Before P1.1** (runtime swap) the phone run must be done, or redone after.
5. Phase 1 can start now with P1.2 (spec `docs/specs/data/feature-data-pack.md`, interview first).

## Open questions
- None for Phase 0. The proxy suggests fine-tuning is likely; the phone number decides.

## Gotchas
- Git Bash mangles `/sdcard/...` paths in `adb shell`: prefix with `export MSYS_NO_PATHCONV=1`.
- The app pulls the embedder (~180 MB) from the network at startup (`GemmaService.installEmbedder`).
- Gemma 4 in Ollama thinks by default; `run_eval.py` now sends `"think": False`.
- `python` writing to a redirected file buffers output; the log looks empty until the run ends.
- 25 old `flutter analyze` infos remain (none in files touched this session).

## Prompt for the next session
```
Continue EcoBot. Read CLAUDE.md, then docs/HANDOFF.md, the README "Progress" list and
docs/PLAN.md (Phase 0 note and Phase 1). Phase 0 is waiting on a model download and a phone run;
Phase 1 runs alongside it. Start P1.2: interview me for docs/specs/data/feature-data-pack.md,
write it, run spec-reviewer, then build it step by step without asking between steps. Don't
touch P1.1 until the phone baseline (docs/specs/eval/feature-stock-gemma-baseline.md step 5) is done.
```
