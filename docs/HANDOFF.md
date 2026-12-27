# Handoff

> Overwritten at the end of every session (CLAUDE.md → Session protocol). The newest state only;
> history is in `docs/PROGRESS.md` and `git log`.

**Updated:** 2026-12-27 16:15
**Phase / step:** Phase "India 2026" is done on the laptop: the four bins of the 2026 rules, 16 guides, how-to chat, 8,813 places
from the phone's location, and content updates. **Everything left needs the phone or the user's yes.**
**Branch:** `feat/india-2026`, merged into `main` and pushed when CI is green (check `git log origin/main -1`).

**Standing instructions from the user** (South India, does not read Hindi): simple, crisp wording. "You are allowed to change
everything … I only need the end result. Don't ask me any kind of question." English replies only. E4B stays on the phone.
Pushing to GitHub is allowed. **No Android emulator.** Ask before any phone action and before publishing or replacing an APK.
**Never uninstall the app**: it deletes the 3.6 GB E4B download.

## Where things are
- **Checks at this commit:** `flutter test` 740 passed; `pytest scripts -q` 577 passed; `flutter analyze` no issues;
  `check_generated.sh` clean.
- **Model on the laptop** (E2B, i7-1360P CPU, n = 207): 195/207, macro-F1 0.912, 0 critical misses, all English.
  Report and chat transcript: `docs/eval/windows-benchmark.md`, last section.
- **Pack 5:** 189 items, 498 aliases, 463 keyword patterns, 226 notes, 16 guides, 8,813 places. Sources: `data/README.md`.
- **Release APKs 1.1.0 (code 2)** are built and signed in `ecobot_app/build/app/outputs/flutter-apk/`, **not published and not
  tried on a phone**. arm64 is 44.7 MB. `aapt` shows INTERNET and both location permissions, and the label EcoBot.
- **The published v1.0.0-beta APK is broken**: no internet permission, so it can't download the model. The README warns about it.
- The app's "Check for new content" reads `assets/pack/pack.json` from `main`, so a pack on `main` is live for 1.1.0 users.

## Next action
1. **Ask the user** to try 1.1.0 on the phone. Compare signers first (`adb shell dumpsys package com.ecobot.ecobot_app | grep -A3
   -i signatures` against the APK's certificate, SHA-256 `78924e74…15af`). If they differ, the install would need an uninstall, which
   deletes the model: stop and offer to copy the model off first.
2. On the phone, check: model download starts, Nearby asks for location and lists the closest places, a how-to question, a photo,
   the old database upgrades to schema 5 with History kept, and "Check for new content".
3. **Ask the user**, then publish release `v1.1.0` with the APKs and `SHA256SUMS.txt`, and remove the README warning.
4. R5 of `docs/specs/ai/feature-fast-replies.md`: the E4B benchmark on the phone (about an hour, needs a yes), then set
   `generationTimeoutFor('android')` to p95 × 2 with a test in `gemma_backend_test.dart`, and write `docs/eval/phone-benchmark.md`.

## Open (needs the phone)
- Baseline runs P0.1–P0.3; kill-mid-download (Phase 2); retrieval runs (P3); TalkBack; Export JSONL; each theme on the device.
- Phone speed so far is only from logs: about 15–17 s per E4B answer on the OnePlus. No accuracy run exists.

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
- **Phone screen:** never send taps without asking.
- Signing key: `ecobot_app/android/upload-keystore.jks` + `key.properties`, git-ignored, only on this laptop. **Back them up.**

## Prompt for the next session
```
Continue EcoBot. Read CLAUDE.md, docs/HANDOFF.md and docs/PROGRESS.md. The India 2026 work is finished on the laptop and merged.
Next is the phone: ask me before installing, compare the app's signer first and never uninstall the app. Install the 1.1.0 release
APK, check the list in "Next action" step 2, then ask me before publishing v1.1.0. After that, run R5 of
docs/specs/ai/feature-fast-replies.md (E4B benchmark on the phone).
```
