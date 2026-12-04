# Handoff

> Overwritten at the end of every session (CLAUDE.md → Session protocol). The newest state only;
> history is in the README Progress list and `git log`.

**Updated:** 2026-12-04 16:20
**Phase / step:** Windows desktop (`docs/specs/release/feature-windows-desktop.md`): D1 done, D2–D4
in progress. Phone work (P0, phone checks, Phase 9) is unchanged below.
**Branch:** `main` · **Last commit:** `2d63653`. Not pushed yet.

**Standing instruction (2026-12-04):** "complete the project, complete all phases", then "do
everything, make the app ready for my resume", then "build a desktop version from the same codebase,
run the local model, test its performance, tune it, test it like a real user, fix what breaks".
- `⟂ new session` marks are save points: update this file, commit, keep going.
- Pushing to GitHub is allowed. **No Android emulator** (the user said so).
- Phone checks stay open and listed, never ticked as passed.

## Windows desktop (in progress)
- `flutter build windows --release` → `ecobot_app/build/windows/x64/runner/Release/ecobot_app.exe`.
  Needs Windows **Developer Mode** (on now) for plugin symlinks.
- Models on disk: `D:/ecobot-models/gemma-4-E2B-it.litertlm` (sha matches `models.json`), and the
  user's own E4B at `C:/Users/Dinesh/.litert-lm/models/gemma4-e4b/model.litertlm` (**never move or
  delete it**). The app's copy of E4B is in `%APPDATA%/com.ecobot/ecobot_app/models/`.
- Bugs found and fixed so far (each with a test): GPU crash on Windows (CPU backend now), import moved the
  user's file away, `clearTemporaryFiles` throws on Windows, RAM/space unreadable off Android,
  "not downloaded" shown while the model loads, window title/size/icon.
- Measured on i7-1360P, 16 GB, CPU backend (5- and 3-item smoke runs; the full run is pending):
  E2B ≈ 11.5 s per item (prefill ≈ 6 s, decode ≈ 18 tok/s), first item ≈ 19 s; E4B ≈ 45 s per item
  (prefill ≈ 27 s, 5.3 tok/s), so E4B never beats the 20 s timeout on this laptop. `maxTokens=1024`
  fails with `INTERNAL: ERROR`; 2048 stays.
- Benchmark: `flutter test integration_test/model_benchmark_test.dart -d windows
  --dart-define=ECOBOT_MODEL=<file> --dart-define=ECOBOT_OUT=<jsonl> [--dart-define=ECOBOT_LIMIT=n]`.

## Done
- Phase 4 (`docs/specs/ai/feature-ask-and-correct.md`): Exa removed, `InferenceGate` single flight + 20 s
  timeout, corrections (schema v4), the clarify round-trip.
- Phase 5 (`docs/specs/ui/feature-simple-ui.md`): theme, `ResultCard`, Scan / History / Nearby, settings,
  licences, `accessibility_test.dart`; IP geolocation and Nominatim calls removed.
- Phase 6 (`docs/specs/data/feature-cpcb-facilities.md`): 551 CPCB recyclers placed offline (87% within
  50 km on n=150), pack v2 with 566 facilities, Directions by name and address.
- Phase 7 (`docs/specs/ai/feature-on-device-photo.md`): `GemmaService.describe(image)`, `namePhoto`, and a
  confirm-the-name step before `classify()`.
- Phase 8 (`docs/specs/release/feature-release-v1.md`):
  - CI with a drift check, green on `main` and red on a hand-edit
    (runs 47260677484 / 47262930455);
  - Diagnostics **Export JSONL** in `run_eval.py --backend replay` format;
  - an unsigned 109.2 MB AAB with R8 on and no model inside.
- Checks at `73cd882`: `flutter test` 572 passed; `pytest scripts -q` 475 passed; `flutter analyze` reports no
  issues; `bash scripts/check_generated.sh` is clean.

## Retro themes (done on the laptop, 2026-12-04)
`docs/specs/ui/feature-retro-themes.md`, after an interview with the user:
- leftovers removed;
- a new logo, a bin with a face (`assets/images/ecobot_logo.svg`; render steps in `docs/design/logo/README.md`);
- four OFL heading fonts bundled;
- six themes in Settings → Theme (Poster default, Pixel, 70s, Typewriter, Modern, Night);
- `RetroCard` outlines and hard shadows.

`flutter test` 607 passed; CI green. Phone check open: the new launcher icon, and each theme on a real phone.

## Release v1.0.0-beta (2026-12-04)
- **GitHub release:** https://github.com/Dinesh210805/EcoBot/releases/tag/v1.0.0-beta (pre-release).
  - `app-arm64-v8a-release.apk`: 43.6 MB, with on-device AI.
  - `app-armeabi-v7a-release.apk`: 10.4 MB; LiteRT-LM is 64-bit only, so this build has no on-device AI.
  - `SHA256SUMS.txt`.
- **Signing:** an upload key was created at `ecobot_app/android/upload-keystore.jks`, with its passwords in
  `ecobot_app/android/key.properties`. Both are git-ignored and exist only on this laptop. **Back them up.**
  Without them no future update can install over this release. Certificate SHA-256: `78924e74…7815af`.
- **APK size:** `packaging.jniLibs.useLegacyPackaging = true` compresses the native libraries, which took
  arm64 from 111.8 MB to 43.6 MB.
- **Repo:** MIT `LICENSE`; the 61 scraped Earth911 articles are untracked (`data/raw/earth911/` is
  git-ignored) and Earth911 is credited in the notices; GitHub description and 20 topics set.
- **README screenshots** come from `flutter test tool/readme_screenshots_test.dart --update-goldens`, which
  renders the real widgets with real fonts. The file lives outside `test/` so CI does not compare images
  across operating systems.

## Next action
1. Windows D3: score the full E2B run (`D:/ecobot-models/e2b-cpu-full.jsonl`) with
   `python scripts/eval/run_eval.py --backend replay --predictions <file>`; set the Windows timeout
   from p95 × 2; write `docs/eval/windows-benchmark.md`.
2. Windows D4: import E2B in the app, then the real-user edge-case list in the spec; fix what breaks.
3. Phone work, when a phone is connected: P0.1–P0.3, then "Open (needs the phone)".

## Open (needs the phone)
- P0.1–P0.3 baseline run; Phase 2 kill-mid-download check; P3 runs (off / BM25 / hybrid).
- Phase 5: ≤ 3 taps to a result; History search/delete; Nearby offline with location on and off; TalkBack labels.
- Phase 6: Nearby → E-waste offline shows the CPCB recyclers.
- Phase 7, **first**: the model still loads. `loadFromFile` now loads with `supportImage: true`; if the phone
  rejects that, the whole on-device tier goes down, typed text included. Then: `describe` answers on the E2B
  model (vision encoder present); text p50 within 10% of the previous
  commit; airplane-mode bottle photo → editable name → result; time a photo against the 20 s timeout.
- Phase 8: Export JSONL from a real run scores on the laptop; the R8 release build classifies offline on a phone.
- Generation timeout is 20 s from the LLD; set it to the phone's p95 × 2 once measured.
- Not started, outside the phases built here: E5 (move to `flutter_edge_ai`), the F11 network-log check, and
  E3's dead tables.

## Open questions
- **The `HF_TOKEN` in `.env` is dead** (401). EmbeddingGemma cannot install, so retrieval is BM25 only on the phone.
- Training/serving mismatch (`item: reason` note vs full pack document) belongs in a fine-tune spec.
- Safety line dropped from passages (66 of 226 sources have `safety_notes`).

## Gotchas
- **Generated l10n files:** never run `flutter gen-l10n` by hand. `flutter pub get` (also run by `flutter analyze`
  and `flutter test`) regenerates `lib/l10n/app_localizations*.dart` when the ARB changes, and a manual run
  confuses its output record so the next `pub get` deletes them. If they vanish: run `flutter pub get` again (stale build-cache stamps in `.dart_tool/flutter_build` delete
  them now and then; a second run regenerates), or `git checkout ecobot_app/lib/l10n`.
- **Hook:** a Bash call containing `git commit` and any `-n` (even `grep -n`) is blocked. Commit in its own call with `git commit -F -`.
- **CRLF:** many files are CRLF on disk even when `grep -c $'\r'` says 0. Edit with helpers that normalise to LF
  and write the original ending back. Backslashes through a bash heredoc into Python get eaten: use the Edit tool.
- **`dart format` reflows unrelated code.** Format, `git diff`, and undo unrelated hunks.
- Widget tests: wrap screens in `MaterialApp` with `AppLocalizations` delegates; override `modelManagerProvider`
  with `NoModelManager`, `connectivityServiceProvider` with `FakeConnectivity`, `facilitiesProvider`,
  `packVersionProvider` (see `test/accessibility_test.dart`).
- Tests read shipped assets with paths relative to `ecobot_app/`; run `flutter test` there.
- **Model won't load on the phone?** Suspect `supportImage: true, maxNumImages: 1` in
  `GemmaService.loadFromFile` (P7.1) first; loading without them brings text back and loses photos.
- **Drift check:** `scripts/check_generated.sh` regenerates first, so an *unstaged* hand-edit is silently
  overwritten and passes. It catches staged or committed edits, which is what CI sees.
- **Push:** `git push` can print "RPC failed / connection reset" after the push actually landed. Check with
  `git status -sb` before retrying. `-c http.postBuffer=524288000` helps.
- **`flutter create` upgrades every package.** Adding the Windows runner rewrote `pubspec.lock`
  (flutter_gemma 1.5.2 → 1.11.4) and broke the build. `git checkout pubspec.lock`, then `flutter pub get`.
- **Windows integration tests:** a second `flutter test -d windows` run sometimes fails with C1083
  "cannot open source file ... cpp_client_wrapper"; rerunning works. Don't build and test at once.
- **Release build** takes about 11 minutes the first time. Gradle needs `dl.google.com`; a DNS blip fails it
  with "No such host is known".

## Prompt for the next session
```
Continue EcoBot. Read CLAUDE.md, then docs/HANDOFF.md, the README "Progress" list, and
docs/specs/release/feature-windows-desktop.md. Windows D1 is done; finish D2–D4 on this laptop
(no emulator): score the E2B benchmark, set the Windows timeout from its p95, write
docs/eval/windows-benchmark.md, then drive the Windows app through the spec's edge-case list and
fix what breaks, each fix with a test. Phone work (P0 and the phone checks) waits for a phone.
```
