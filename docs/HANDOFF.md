# Handoff

> Overwritten at the end of every session (CLAUDE.md → Session protocol). The newest state only;
> history is in the README Progress list and `git log`.

**Updated:** 2026-12-06 12:31
**Phase / step:** Fast replies (`docs/specs/ai/feature-fast-replies.md`): R1–R4 done, **R5 (phone)
next, ask the user first**. Chat C4 still waits on the user (Open questions). Windows D2 and D4 open.
**Branch:** `main` · **Last commit:** `1565991` (this file is committed after it). Pushed with it.

**Standing instruction:** the user (South India, does not read Hindi) asked for a faster, more
efficient on-device model with **English replies only**, keeping **E4B** on the phone, and greetings
still answered by the model. Earlier: "complete the project, make it ready for my resume".
Pushing to GitHub is allowed. **No Android emulator.** Ask before any phone action (install, long
model run). **Never uninstall the app**: it deletes the 3.6 GB E4B download.

## Where things are
- **Prompt contract v4** (R1): the model writes 11 fields (`MODEL_FIELDS`); code adds the bin from
  the category. Rule 10 says English only for every text field, and the user turn ends with
  `Answer in English.` (`schema.build_user_turn`, `PromptContract.buildUserTurn`).
  `PromptContract.repair` drops any text in an Indian script (`hasIndicScript`).
- **Streaming** (R2, R3): `GemmaService.classify(onPartial:)` parses the JSON as it is written
  (`PartialAnswer`). The chat shows an early, guarded bin card once the category is closed and
  confidence is high, and the final answer replaces it. A cut-off keeps a decided category.
- **Laptop numbers** (`docs/eval/windows-benchmark.md` "Contract v4", i7-1360P CPU, E2B, n = 207):
  194/207, macro-F1 0.909, 0 critical misses, p50 20.1 s, p95 23.4 s, JSON 100%.
  Replies not in English: C4 199/207 (Hinglish) → first v4 run 21 → 0 with the English line.
  `python scripts/eval/language_check.py <predictions.jsonl>` makes that count.
- The chat transcript (with the Tamil-English "intha battery enga podanum") is all English.
- Checks at the handoff commit (after `1565991`):
  - `flutter test`: 659 passed;
  - `pytest scripts -q`: 490 passed;
  - `flutter analyze`: no issues;
  - `check_generated.sh`: exit 0.

## Next action
1. **Ask the user** before R5. It installs a test build on the phone and runs E4B for about an hour.
2. Before installing, compare signers:
   - on the phone: `adb shell dumpsys package com.ecobot.ecobot_app | grep -A3 -i signatures`;
   - on the laptop: the debug keystore fingerprint (`keytool -list -v -keystore
     %USERPROFILE%/.android/debug.keystore -storepass android`).

   On a mismatch, stop and ask. Offer to copy the model off first (`run-as … cat` to
   `/sdcard`, then `adb pull`, both with the user's OK).
3. Cool the phone: GPU below 50 °C (`adb shell dumpsys thermalservice`), nothing else running.
4. R5 commands as in the spec (device `9ee29a6b`):
   ```
   cd ecobot_app && flutter test integration_test/model_benchmark_test.dart -d 9ee29a6b \
     --dart-define=ECOBOT_MODEL=/data/user/0/com.ecobot.ecobot_app/files/models/gemma-4-E4B-it.litertlm \
     --dart-define=ECOBOT_OUT=/data/user/0/com.ecobot.ecobot_app/files/v4-e4b-phone.jsonl \
     --dart-define=ECOBOT_LIMIT=0
   adb shell run-as com.ecobot.ecobot_app cat files/v4-e4b-phone.jsonl > docs/eval/runs/v4-e4b-phone.jsonl
   python scripts/eval/run_eval.py --backend replay --predictions docs/eval/runs/v4-e4b-phone.jsonl
   python scripts/eval/language_check.py docs/eval/runs/v4-e4b-phone.jsonl
   ```
   Set `generationTimeoutFor('android')` to p95 × 2 with a test in `gemma_backend_test.dart`. Read
   the time to the early card from the logcat `[GemmaService] early answer <ms> ms` lines of five
   chat messages typed in the app. Write `docs/eval/phone-benchmark.md` (new).
5. After R5: set the spec `done`, tick R5 in the README, and update `docs/FEATURES.md` if it
   describes reply language or speed.

## Open (needs the phone)
- R5 above. The phone keeps the 20 s timeout until then, so E4B answers longer than 20 s are cut.
  A cut-off now keeps a decided category.
- P0.1–P0.3 baseline run; Phase 2 kill-mid-download check; P3 runs (off / BM25 / hybrid).
- Phase 5: ≤ 3 taps to a result; History search/delete; Nearby offline; TalkBack labels.
- Phase 6: Nearby → E-waste offline shows the CPCB recyclers.
- Phase 7, **first**: the model still loads with `supportImage: true`; then `describe` on E4B,
  photo timing against the phone timeout.
- Phase 8: Export JSONL from a real run scores on the laptop; the R8 release build works offline.
- The chat on a phone: Ask tab, starter chips, photo confirm, the early card, each theme.
- Not started: E5 (`flutter_edge_ai`), the F11 network-log check, E3's dead tables.

## Open questions
- **C4 accuracy was one item below C0** (192 vs 193 of 207, one gold item counted twice). Contract
  v4 now scores 194/207 on the same set. Recommend ticking C4 as done, with the v4 numbers as the
  evidence; waiting for the user's yes.
- The stock model still asks too seldom (clarify recall 33%) and gets two chat items wrong in
  content: the broken thermometer asks for a photo instead of about mercury, and "dead rat" gets the
  green bin. That is for the fine-tune (GPU), not the prompt.
- **The `HF_TOKEN` in `.env` is dead** (401). EmbeddingGemma cannot install, so "hybrid" runs as
  BM25 only.
- A 3.7 GB orphaned E4B copy sits in `%APPDATA%/com.ecobot/ecobot_app/models/`; the user may
  delete it.

## Gotchas
- **A small model answers in the language it read last.** Stock E2B answered every Hindi question
  in Hindi (often Devanagari) despite an English-only system rule, until the user turn ended with
  `Answer in English.`. Any prompt change: rerun `language_check.py`.
- **`check_generated.sh` compares against git**, so it exits 1 until the regenerated files are
  committed. Prove it after the commit.
- **`Generation cancelled` appears in the log on every call**; it is not an error. An unfinished
  answer logs `[GemmaService] unfinished output`.
- **Replay `raw` is the answer after `repair`** (it has `bin_color`), not the model's text.
- **Desktop latency is easy to spoil.** Run benchmarks with nothing else going; a 207-item E2B run
  takes about 70 min.
- **The keyword tier is held back behind the model**, so a keyword answer in the app means the
  model timed out or failed.
- **Desktop integration tests:** `tester.enterText` works only for the first message; set
  `TextField.controller.text` instead. Off-screen `MessageView`s are not built; track printed
  messages by identity.
- **The replay JSONL `gold` field is the whole gold answer as JSON**; score with
  `run_eval.parse_prediction`.
- **Pack version:** `build_pack.py` refuses changed content under the same version.
- **Training split:** any new row in `data/processed/*.json` reshuffles `test.jsonl` (the gold set).
- **`rtk` is not on the Git Bash PATH**; use plain `git` there.
- **`dart format lib test` reformats 8 unrelated files** (cloud_classifier, model_manager, lookup,
  app_database and four tests). Format only the files you touched.
- **Hook:** a Bash call containing `git commit` and any `-n` (even `grep -n`) is blocked. Commit in
  its own call with `git commit -F -`.
- **CRLF and backslashes:** a bash heredoc into Python eats backslashes, and sed inserts LF into
  CRLF files. Use the Edit tool, or `chr(92)` in a script file.
- **Generated l10n files:** never run `flutter gen-l10n` by hand.
- **`flutter create` upgrades every package.** `git checkout pubspec.lock`, then `flutter pub get`.
- **Windows C1083:** `rm -rf windows/flutter/ephemeral build/windows/x64/flutter`, then
  `flutter build windows` before `flutter test -d windows`.
- **Push:** `git push` can print "RPC failed" after the push landed; check `git status -sb`.
- **Phone screen:** never send taps or swipes without asking; the user may be in another app.
- Signing key for the Play/GitHub APKs: `ecobot_app/android/upload-keystore.jks` + `key.properties`,
  git-ignored, only on this laptop. **Back them up.**

## Prompt for the next session
```
Continue EcoBot. Read CLAUDE.md, then docs/HANDOFF.md, the README "Progress" list and
docs/specs/ai/feature-fast-replies.md (R1–R4 done). Next is R5 on the phone (OnePlus, E4B):
ask me before installing anything, check the app's signer first and never uninstall the app.
Then run the phone benchmark, set the Android timeout from its p95 with a test, and write
docs/eval/phone-benchmark.md, including the language_check count. Also ask me the C4 question in
"Open questions".
