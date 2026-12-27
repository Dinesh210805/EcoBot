# Handoff

> Overwritten at the end of every session (CLAUDE.md → Session protocol). The newest state only;
> history is in `docs/PROGRESS.md` and `git log`.

**Updated:** 2026-12-27 19:01
**Phase / step:** the engine and black-and-white UI spec is built and measured on the phone; E8 (a last look on the phone) is open.
**Branch:** `feat/engine-ui`, merged into `main` when CI is green (check `git log origin/main -1`).

**Standing instructions from the user** (South India, does not read Hindi): simple, crisp wording. "You are allowed to change
everything … I only need the end result. Don't ask me any kind of question." English replies only. Pushing to GitHub is allowed.
**No Android emulator.** Ask before publishing or replacing an APK. **Never uninstall the app**: it deletes the model and History.

## Where things are
- **Checks at this commit:** `flutter test` 787 passed; `pytest scripts -q` 577 passed; `flutter analyze` no issues;
  `check_generated.sh` clean; `chat_transcript_test.dart` with the real model passed on the laptop.
- **Accuracy** (laptop, n = 207): 195/207, 0 critical misses. The sorting prompt has not changed since, so this still holds.
- **Speed on the phone:** `docs/eval/phone-engine.md`. 17.9 tok/s; ready about 10 s after opening; first word 0.9 to 1.3 s.
- **On the phone** (OnePlus CPH2661, Android 16): 1.2.0, **signed with the debug key**. Code 2006 is this commit; 2005 lacks only the fix for
  a load that breaks. Check with `adb shell dumpsys package com.ecobot.ecobot_app | grep versionCode`. Update with a debug-signed copy and
  `adb install -r`.
- **The published v1.0.0-beta APK is broken**: no internet permission. The README warns about it.
- The app's "Check for new content" reads `assets/pack/pack.json` from `main`, so a pack on `main` is live for users.

## Next action
1. E8: open the app on the phone and look at the `WARMING UP` label, the round map markers, and "hi" sent during the warm-up.
2. Still to check on the phone, by the user: a photo, a model download from zero, and flight mode.
3. **Ask the user**, then publish release `v1.2.0` with the APKs and `SHA256SUMS.txt`, and remove the README warning. The phone's copy has
   the debug key, so moving it to the published APK needs an uninstall (deletes the model and History): ask first.
4. R5 of `docs/specs/ai/feature-fast-replies.md`: the 207-item benchmark on the phone (needs a yes), then set `generationTimeoutFor('android')`.

## Open (needs the phone)
- Baseline runs P0.1–P0.3; kill-mid-download (Phase 2); retrieval runs (P3); TalkBack; Export JSONL; both themes on the device.
- No accuracy run exists for the phone.

## Open questions
- Nobody has visited the places. The government list has no phone numbers or hours; the app says "Check before you go".
- No official bin colours found for Bengaluru, Greater Hyderabad or Puducherry.
- The stock model asks too seldom (2 of 6), and "dead rat" gets a question instead of "call the city". A sourced item or a guide
  would fix the second; a fine-tune (GPU) the first.
- **The `HF_TOKEN` in `.env` is dead** (401), so EmbeddingGemma can't install and search is BM25 only.
- The pack is not signed; the reason is in `docs/specs/ui/feature-guides-and-how-to-chat.md`.

## Gotchas
- **A small model answers in the language it read last.** Any prompt change: rerun `language_check.py`.
- **`build_pack.py` refuses changed content under the same version.** Bump `data/pack/pack_version.txt`.
- **A new row in `data/processed/*.json` reshuffles the gold set** (`test.jsonl`).
- **`check_generated.sh` compares against git**, so run it after the commit.
- **`flutter build` rewrites `lib/l10n/app_localizations*.dart` unformatted.** Restore them with `git checkout -- ecobot_app/lib/l10n`,
  or run `dart format` on them after an ARB edit and `flutter gen-l10n`.
- **`dart format lib test` reformats files you did not touch.** Format only your own.
- **Hook:** a Bash call containing `git commit` and any `-n` (even `sed -n`) or `--no-edit` is blocked. Commit in its own call.
- **`Generation cancelled` in the log is normal**, and so is "bootstrap failed: type 'Null'" in `widget_test.dart` (no plugin there).
- **Benchmarks need a quiet laptop.** 207 items take 70–80 minutes; the result file appears only at the end.
- **Windows C1083:** `rm -rf windows/flutter/ephemeral build/windows/x64/flutter`, then `flutter build windows`.
- **Desktop integration tests:** set `TextField.controller.text`; `enterText` works only once.
- **`.serena/project.yml` changes by itself.** Don't stage it. `rtk` is not on the Git Bash PATH.
- **The phone may be in use.** `dumpsys input` shows fresh TOUCHSCREEN events; then don't tap, install or take screenshots.
- **`flutter build apk --target-platform android-arm64` fails** in Gradle; use `--split-per-abi`.
- **A new icon** must be added to `EcoIcons.ttf` (a subset of Lucide), not only to `eco_icons.dart`.
- **Phone screen:** never send taps without asking, and check that EcoBot is in front before each one. On the phone, Enter from adb adds
  a line; use the send button.
- Signing key: `ecobot_app/android/upload-keystore.jks` + `key.properties`, git-ignored, only on this laptop. **Back them up.**

## Prompt for the next session
```
Continue EcoBot. Read CLAUDE.md, docs/HANDOFF.md and docs/PROGRESS.md. The engine screen and the black-and-white UI are done and merged.
1.2.0 is on my phone; do E8 (never uninstall the app). Then ask me before publishing v1.2.0.
```
