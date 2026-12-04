# Handoff

> Overwritten at the end of every session (CLAUDE.md → Session protocol). The newest state only;
> history is in the README Progress list and `git log`.

**Updated:** 2026-12-04 22:20
**Phase / step:** Chat (`docs/specs/ui/feature-chat.md`): C0–C3 done, **C4 waits on the user** (see
Open questions). Windows (`docs/specs/release/feature-windows-desktop.md`): D1 and D3 done, D2 and D4
open. Phone work unchanged below.
**Branch:** `main` · **Last commit:** `9795bc7` (this file is committed after it). Pushed with it.

**Standing instruction (2026-12-04):** "complete the project, complete all phases", then "do
everything, make the app ready for my resume", then "build a desktop version, run the local model,
test and tune it like a real user, fix what breaks", then "make the main chat easy to use, not
robotic". Pushing to GitHub is allowed. **No Android emulator.** Phone checks stay open, never ticked.

## Where things are
- **The Ask tab is a chat** (C3): greeting with starter chips, bubbles, the bin card under EcoBot's
  reply with "More" for the rest, quick-reply chips, photo bubble then "Looks like X. Is that right?".
  A message after an open question is a reply to it (`planTurn`); after an answer it is a new item and
  the last item rides along as `earlierItem` ("and the lid?").
- **Prompt contract v3** (C1): the model writes `item`, `reply` (warm, in the user's language mix) and
  `quick_replies`. Stock E2B fills them well; templates fill `reply` only where no model spoke.
- **Windows build:** `flutter build windows --release` →
  `ecobot_app/build/windows/x64/runner/Release/ecobot_app.exe`. App data is in
  `%APPDATA%/com.ecobot/EcoBot/` (E2B lives in `models/` there).
- **Numbers** (all in `docs/eval/windows-benchmark.md`, i7-1360P, CPU, E2B, n = 207):
  - C0 (contract v2): 93.2%, macro-F1 0.867, 0 critical misses.
  - C4 (contract v3): 92.8%, macro-F1 0.909, 0 critical misses.
  - p50 about 20.6 s for both prompts; p95 23.9 s for v3 over the uncontended items 1–159.
- **Fixed this session**, each with a test:
  - Windows waits 72 s for the model (`generationTimeoutFor`); at 20 s half the answers were cut off
    and the keyword guess answered.
  - Keyword lookup takes the longest pattern.
  - Pack v3: pizza box is non-recyclable; LED bulbs are e-waste.
  - The give-up answer has its own reply (`giveUpReply`).
  - A question repeated inside the reply shows once (`replyWithoutQuestion`).
- **The C4 conversation** runs as `integration_test/chat_transcript_test.dart`, with
  `ECOBOT_MODEL` and `ECOBOT_PHOTO=D:/ecobot-models/photos/Banana_peel.jpg` (Wikimedia, public
  domain). Transcript in the benchmark doc: every badge right or a question, except "bottle" (blue,
  where gold asks).
- Checks at `9795bc7`:
  - `flutter test` 635 passed;
  - `pytest scripts -q` 483 passed;
  - `flutter analyze` reports no issues;
  - `check_generated.sh` is clean.

## Next action
1. Get the user's answer on C4 (Open questions). If yes: tick C4 in the spec and README with the
   evidence from `docs/eval/windows-benchmark.md`, set the spec `done`.
2. Windows D2: in the running app, ask "banana peel" and "used AA battery", open "More" on the card,
   and confirm the source line says "offline model". Tick D2 with what was seen.
3. Windows D4: the spec's edge-case list. The C4 transcript already covers:
   - gibberish, a long paste and Hinglish;
   - dangerous items;
   - the question and reply;
   - a photo from a file.

   Still to do: empty input, emoji, a refused correction, offline, model missing or loading, fast
   repeated taps, a resized window, every theme, and History search with `%` and `'`.
4. Phone work, when a phone is connected (below).

## Open (needs the phone)
- P0.1–P0.3 baseline run; Phase 2 kill-mid-download check; P3 runs (off / BM25 / hybrid).
- Phase 5: ≤ 3 taps to a result; History search/delete; Nearby offline; TalkBack labels.
- Phase 6: Nearby → E-waste offline shows the CPCB recyclers.
- Phase 7, **first**: the model still loads with `supportImage: true`; then `describe` on E2B, photo
  timing against the phone timeout.
- Phase 8: Export JSONL from a real run scores on the laptop; the R8 release build works offline.
- The phone keeps the 20 s timeout until its p95 is measured (`generationTimeoutFor`).
- The chat on a phone: the new Ask tab, the starter chips, photo confirm, the theme on each screen.
- Not started: E5 (`flutter_edge_ai`), the F11 network-log check, E3's dead tables.

## Open questions
- **C4 accuracy is one item below C0** (192 vs 193 of 207). The whole gap is one gold item counted
  twice. "Diwali ke baad ye gift card raddi mein daalna sahi hoga kya?" is now hazardous (over-cautious,
  "might be PVC"), and "thermos" was won back by asking. Macro-F1 rose from 0.867 to 0.909 and latency
  is unchanged. Decoding is deterministic, so this is the prompt, not noise.
  - Recommend accepting C4 as done.
  - Tuning the prompt against one gold item would fit the test set.
  - The fine-tune is the real fix.
  - Waiting for the user's yes before ticking C4 or editing its Done-when.
- The stock model's quick replies are sometimes questions ("Need help?"), and it seldom asks when gold
  says ask (clarify recall 16.7%). Both are what the v3 training rows teach; they need the fine-tune
  (GPU).
- **The `HF_TOKEN` in `.env` is dead** (401). EmbeddingGemma cannot install, so retrieval is BM25 only.
- A 3.7 GB orphaned copy of E4B sits in `%APPDATA%/com.ecobot/ecobot_app/models/`. The app moved to
  `com.ecobot/EcoBot/` when the product name became "EcoBot". The user may delete it. Their original
  E4B in `.litert-lm` is untouched.

## Gotchas
- **Desktop latency is easy to spoil.** Builds, tests or the user's own work during a benchmark tripled
  answer times (60–80 s from item 160 of the v3 run). Run benchmarks with nothing else going, and read
  latency by position before trusting p95.
- **The keyword tier is held back behind the model** (it answers only if the model doesn't), so a
  keyword answer in the app (template reply, medium confidence, steps from the pack) means the model
  timed out or failed.
- **Driving the Windows app with cua:** Flutter's text field takes no UIA value; typing needs the
  window in front, and fails when the user is using the laptop. Chips and buttons work in the
  background through accessibility. For a conversation, use the scripted integration test.
- **Desktop integration tests:** `tester.enterText` works only for the first message; set
  `TextField.controller.text` instead. `MessageView`s off screen are not built, so track printed
  messages by identity.
- **The replay JSONL `gold` field is the whole gold answer as JSON**, not a category; score with
  `run_eval.parse_prediction`.
- **Pack version:** `build_pack.py` refuses changed content under the same version. If an uncommitted
  bump already happened, `git checkout ecobot_app/assets/pack/pack.json` and rebuild.
- **Training split:** any new row in `data/processed/*.json` reshuffles `test.jsonl` (the gold set).
  Pack-only fixes go in `data/pack/keyword_rules.json` or `data/waste_items.csv`; confirm
  `git status data/finetuning ecobot_app/assets/eval` is clean.
- **`rtk` is not on the Git Bash PATH**; use plain `git` there.
- **Generated l10n files:** never run `flutter gen-l10n` by hand. If they vanish, run `flutter pub get`
  again or `git checkout ecobot_app/lib/l10n`.
- **Hook:** a Bash call containing `git commit` and any `-n` (even `grep -n`) is blocked. Commit in
  its own call with `git commit -F -`.
- **CRLF:** many files are CRLF on disk. Backslashes through a bash heredoc into Python get eaten:
  use the Edit tool.
- **`flutter create` upgrades every package.** `git checkout pubspec.lock`, then `flutter pub get`.
- **Windows C1083** ("cannot open … cpp_client_wrapper"): `rm -rf windows/flutter/ephemeral
  build/windows/x64/flutter`, then `flutter build windows` before `flutter test -d windows`.
- **Push:** `git push` can print "RPC failed" after the push landed; check `git status -sb` first.
- Signing key for the Play/GitHub APKs: `ecobot_app/android/upload-keystore.jks` + `key.properties`,
  git-ignored, only on this laptop. **Back them up.**

## Prompt for the next session
```
Continue EcoBot. Read CLAUDE.md, then docs/HANDOFF.md, the README "Progress" list,
docs/specs/ui/feature-chat.md and docs/specs/release/feature-windows-desktop.md.
First ask me the C4 question in HANDOFF "Open questions" (accept one item below C0?) and tick C4
if I say yes. Then Windows D2 (see the source line in the running app) and D4 (the remaining
edge cases in the spec), each bug fixed with a test. No emulator; phone checks wait for a phone.
```
