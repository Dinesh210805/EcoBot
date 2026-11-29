# Handoff

> Overwritten at the end of every session (CLAUDE.md → Session protocol). The newest state only;
> history is in the README Progress list and `git log`.

**Updated:** 2026-11-29 13:06
**Phase / step:** Phase 2 done on the laptop (P2.1–P2.3). Open: the spec's **Phone check**,
Phase 0 (both wait for the 2.59 GB E2B download on Wi-Fi), and P1.1 (waits for Phase 0).
**Branch:** `main` · **Last commit:** `3a2f7ee` (docs). Phase 2 is **not committed yet**.
**Uncommitted:** all of Phase 2 (see `git status`). Three deletions are already staged with
`git rm`: `ecobot_app/assets/model/README.txt`, `ecobot_app/lib/core/ai/edge_model_service.dart`,
`ecobot_app/lib/core/ai/model_source.dart`.

## Done this session
- No E2B file on the phone or laptop (the phone holds only stock E4B, `/sdcard/Download/model.litertlm`,
  3,659,530,240 bytes = the Hugging Face size), so Phase 0 was skipped.
- Spec `docs/specs/ai/feature-model-manager.md`: interview (sideload kept and SHA-checked;
  low RAM warns, doesn't block; allowlist E2B + E4B only; one model at a time; phone check later
  on Wi-Fi), 2 spec-reviewer rounds (REVISE with 11 points → PASS).
- Step 1: `assets/models.json` (sizes + LFS SHA-256s pinned) + `ModelCatalog`.
- Step 2: `ModelState` (sealed), `ModelInstaller` / `GemmaModelInstaller`, `ModelManager`
  (Riverpod `Notifier`), `HfTokenStore` (keystore, migrates prefs `hf_token`), `device` channel
  (`StatFs`) in `MainActivity.kt`, manifest entries for foreground downloads on API 34+.
- Step 3: `ModelsScreen` (ported layout), one Settings row, `main.dart` loads the model on
  `ModelReady` after the embedder bootstrap, `GemmaService.modelId`, `unload()` now closes the
  native model. Deleted `EdgeModelService`, `model_source.dart`, the dead LiteRT-LM channel in
  `MainActivity.kt`, the direct `litertlm-android` Gradle dependency, `AppConfig.edgeModel*`.
- Step 4: cloud keys in the keystore (`ApiConfig.secretKeys`, `migrateSecrets`), and
  `applyTo` builds no client without a key (`CloudClassifier.clearProvider`).
- Docs: LLD §1/§5, HLD module table, FEATURES F10/F11, PLAN Phase 2 (changed, with why),
  AGENTS test count, THIRD_PARTY_NOTICES.
- Checks: `flutter test` 471 passed; `pytest scripts/eval/test_safety.py scripts/test_build_pack.py`
  460 passed; `flutter analyze` no errors (old warnings in `map_screen.dart` left for P5.4);
  `flutter build apk --debug` built (before the final `unload`/bootstrap edit, which tests and
  analyze cover).

## Next action
1. **Commit Phase 2** (ask the user first; stage exact paths, never a folder).
2. The new app is **already installed** on the phone (2026-11-29 13:20); the History check passed.
   The user will download E2B on mobile data, maybe overnight. Then run the spec's "Phone check" section: download E2B → swipe the app away → reopen →
   Ready; "banana peel" answers with method `model`; Delete frees ~2.6 GB; "Use a model file"
   on `/sdcard/Download/model.litertlm` gives E4B Ready; History rows from before survived.
   Tick each box in the spec with the date.
3. With E2B on the phone, **finish Phase 0**: Evaluation screen, 207 rows, save to
   `docs/eval/runs/stock-e2b-nord4.txt`; then P0.3 (HLD D4 decision).
4. Then P1.1 (`flutter_edge_ai` upgrade), then Phase 3.

## Open questions
- **The `HF_TOKEN` in `.env` is dead**: `huggingface.co/api/whoami-v2` answers 401 with it. It
  was copied into the phone (now in the keystore), so EmbeddingGemma still gets 401 and
  retrieval is off. Fix: a new read token, after accepting the licence on
  `huggingface.co/litert-community/embeddinggemma-300m`; paste it on the Models screen and
  restart the app. E2B needs no token (HEAD returns 200 without one).

## Gotchas
- **`flutter_secure_storage` 11 doesn't resolve** next to `share_plus` 10 (`win32` 5 vs 6). It is
  pinned to `^10.0.0`; `setMockInitialValues` exists there. Bumping `share_plus` to 13 changes
  its API at three call sites, so leave that for its own change.
- **`dart format lib test` reformats files nobody touched.** Format only the files you changed.
- **`uninstallModel` keeps files registered through `fromFile`** (external). `GemmaService.loadFromFile`
  registers every model that way, so `GemmaModelInstaller.remove` also deletes the file itself.
- **`InferenceModel.close()` frees the native model.** Dropping the reference does not;
  `getActiveModel` closes the old one only when a different model is loaded.
- **`ModelManager.build` starts `_restore` in a microtask**: a `Future(...)` timer made the widget
  smoke test fail with "a Timer is still pending". `widget_test.dart` must override
  `modelCatalogProvider` (as `main` does), or the manager throws `UnimplementedError`.
- **Import on Android:** `file_picker` copies the picked file into the app cache first (3.66 GB for
  E4B, with no progress shown until "Checking the file…"), then `adopt` renames it into
  `<applicationSupport>/models/`. It needs that much free space.
- **The release manifest has no `INTERNET` permission**; only the debug manifest adds it (plugins
  may add it too). Check the merged release manifest in P8.3 before shipping.
- The token for the gated EmbeddingGemma-300M now lives on the Models screen (keystore); it
  takes effect on the next app start, because `FlutterGemma.initialize` runs once.
- adb lost the phone mid-session (`no devices`). Reconnect before the phone check.
- **Hook:** a Bash call that contains both `git commit` and any `-n` (even `grep -n`) is blocked
  as `--no-verify`. Commit in its own call; use `git commit -F -` with a heredoc.
- **`git add` with a path already staged as deleted** fails the whole add silently when stderr is
  filtered. The three `git rm` paths above are already staged; don't `git add` them again.
- Tests that need shipped assets (`assets/pack/pack.json`, `assets/models.json`) read them
  relative to `ecobot_app/`, so run `flutter test` from there.
- `core.autocrlf=true` turns checked-out files into CRLF. Harmless.
- Git Bash mangles `/sdcard/...` in `adb shell`: `export MSYS_NO_PATHCONV=1` first.

## Prompt for the next session
```
Continue EcoBot. Read CLAUDE.md, then docs/HANDOFF.md, the README "Progress" list,
docs/PLAN.md (Phase 0, Phase 1 P1.1, Phase 2 note) and docs/specs/ai/feature-model-manager.md
("Phone check"). Phase 2 is built, green on the laptop, and the new app is already installed on
the phone (History survived the v2 → v3 upgrade). If Phase 2 isn't committed, ask me to commit
it first. Then ask me whether E2B has finished downloading on the phone:
- If yes: run the rest of the spec's Phone check (it completed after the app was closed;
  "banana peel" answers with method `model`; Delete frees ~2.6 GB; import E4B from
  /sdcard/Download/model.litertlm), then finish Phase 0 (207-row Evaluation run → P0.3).
- If no: start the Phase 3 interview (docs/specs/rag/...) instead.
Don't touch P1.1 until the phone baseline is done. Ask me questions in plain words (CLAUDE.md).
```
