> **Status:** in progress. **Written:** 2026-12-06. **Branch:** main.

# Fast, English replies from the on-device model

## Goal
On the phone (OnePlus CPH2661, Snapdragon 7+ Gen 3, 12 GB, Gemma 4 **E4B** on the GPU) every
answer takes about 15–17 s, and the user sees nothing until the end. Plain English also gets
Hinglish back: system-prompt rule 10 says "Hinglish in, Hinglish out", and the model copies it
("pizza box with cheese" → "Aap isko grey bin mein daal sakte hain…",
`docs/eval/windows-benchmark.md`). The user is from South India and does not read Hindi.

The user's words: make the on-device model faster and more efficient without losing accuracy,
and reply only in English. The user keeps the big model (E4B), and greetings still go to the
model.

What the phone log shows (`[FfiInferenceModelSession/perf]`, 2026-12-06, during an eval run):
- Prefill takes about 2.0 s.
- Decode takes 13–14.5 s for 139–156 chunks, at about 10.6 chunks/s.
- So about 85 % of the time goes on **writing** the 13-field JSON answer.
- The in-app eval showed many misses as "unparseable · ~20 000 ms". The phone's 20 s cut-off
  (`GemmaService.defaultGenerationTimeout`) stopped E4B mid-answer, so those count as wrong
  although the model may have been right.

## End product
The user types "old AA battery" in the Ask tab.
- About 5 s later, the red **Hazardous Waste** card shows.
- EcoBot's sentence then appears word by word as the model writes it: "Please don't put this
  in the regular bin; drop it at a hazardous waste collection point."
- The reason and steps fill in under "More" when the model finishes.

A Tamil-English message like "intha battery enga podanum" gets its reply in English.

## Out of scope
- **Switching the phone to E2B.** The user chose to keep E4B.
- **A fast path for greetings.** The user wants the model to answer them. Streaming makes the
  reply start sooner anyway.
- **Hybrid retrieval on the phone.** EmbeddingGemma cannot install while the `HF_TOKEN` is dead
  (HANDOFF), so the phone runs BM25. A new token is the user's step, not code.
- **Fine-tuning.** Contract v4 regenerates the corpus, but training stays its own spec.

## Steps

### 1. Contract v4: English replies, no bin fields from the model
- [x] done (2026-12-06 08:18: pytest 488 passed; flutter test 635 passed; analyze clean; generators reproduce the outputs byte for byte; 0 of 2074 rows changed category or user turn; answer characters 1,369,994 → 1,264,112, 7.7% shorter)

**What changes:**
- `scripts/finetune/schema.py`:
  - `SYSTEM_PROMPT`, rules 1 and 10, and the output schema line.
  - `MODEL_FIELDS` (new): `FIELDS` without `bin_color` and `bin_label`.
  - `dumps`
  - `repair`
  - `validate`
  - `make_answer` stays unchanged: it still builds the full 13-field answer.
- `scripts/finetune/make_notebook.py`: its own `validate` template (`:217-224`) requires
  `MODEL_FIELDS` and checks the bin keys only when present, the same rule as `schema.validate`.
- Regenerated with it: `ecobot_app/lib/core/ai/prompt_contract.dart` (`emit_dart_contract.py`),
  `data/finetuning/v2/*.jsonl` (`build_dataset.py`) and
  `fine_tuning/ecobot_gemma4_unsloth.ipynb` (`make_notebook.py`).
- Pinned tests:
  - `scripts/finetune/test_schema.py`: `validate` on `make_answer`. It gains
    `test_validate_accepts_model_fields_only` (new) and `test_corpus_has_no_bin_keys` (new),
    which reads `data/finetuning/v2/*.jsonl`.
  - `scripts/finetune/test_schema.py`: `test_notebook_validate_accepts_v4_answer` (new). It
    pulls the template's `validate` source from `make_notebook.py`. It runs the template's `validate`
    on an 11-field answer and expects `[]`.
  - `scripts/eval/test_safety.py:145`: still validates full answers, no change expected.
  - `ecobot_app/test/prompt_contract_test.dart:63-87`: the golden prompt text is updated to
    the new prompt.
  - `ecobot_app/test/safety_guard_test.dart`: no change, since the lexicon is untouched.

**Logic:**
- **Rule 10 becomes:** "reply is what you say to the person: one or two warm, plain sentences
  in simple English, whatever language they wrote in." The "Hinglish in, Hinglish out"
  example goes.
- **The model no longer writes `bin_color` or `bin_label`.** Code already re-derives both from
  the category (Dart `PromptContract.repair`, Python `repair`), and AGENTS.md says code owns
  them. Writing them costs 7.1 % of the assistant characters (n = 2074 rows in
  `data/finetuning/v2/{train,val,test}.jsonl`, measured with an inline Python count in the
  session that wrote this spec; step 1 re-runs it).
  - Rule 1 and the schema line drop the two keys.
  - `dumps` writes the assistant turn with `MODEL_FIELDS`.
  - `validate` requires the `MODEL_FIELDS` keys. It checks `bin_color`/`bin_label` only when
    present. Raw model output, which `scripts/eval/metrics.py:182` counts as `schema_valid`,
    and the notebook's copy (`make_notebook.py`) are scored the same way.
  - `repair` adds both fields back from `BIN_TABLE` and no longer reports a missing one as
    `bin_color_mismatch`. A present but wrong value is still overwritten.
- **The stored answer keeps all 13 fields.** That covers History, the gold set and the
  `WasteClassification.fromContract` callers, so nothing downstream changes.
- The training rows already reply in English (0 of 2074 replies match
  `\b(hai|mein|daal|kya|nahi|aap|yeh|karo|hain)\b`), so only
  the prompt text and the two keys change in the corpus.

**Done when:**
- `python -m pytest scripts -q` passes.
- `bash scripts/check_generated.sh` is clean.
- `cd ecobot_app && flutter test` passes.
- `test_corpus_has_no_bin_keys` passes.
- A one-off comparison of each row's assistant `category` with
  `git show HEAD:data/finetuning/v2/<split>.jsonl` prints 0 differences, run before the
  commit. The output is pasted as evidence.
- `ecobot_app/assets/eval/golden.jsonl` holds only item, category, confidence and
  expects_question, so it is unchanged (`git status` shows it clean).

### 2. Stream the answer, and keep a decided answer on timeout
- [x] done (2026-12-06 08:27: `flutter test` 650 passed, including `partial_answer_test.dart` (11) and the four `answerFrom` tests in `gemma_backend_test.dart`; analyze clean. The real-model stream is exercised by step 4.)

**What changes:**
- `ecobot_app/lib/core/ai/partial_answer.dart` (new): `PartialAnswer`,
  `PartialAnswer.parse(String prefix)` and `PartialAnswer.toAnswer()`.
- `ecobot_app/lib/core/ai/gemma_service.dart`:
  - `classify` gets `void Function(PartialAnswer)? onPartial`.
  - `_generateNow` uses `chat.generateChatResponseAsync()`.
  - `_Call` keeps the text so far.
  - `GemmaService.answerFrom(String? finished, String soFar)` (new, static, pure) decides what
    `classify` returns: `extractJson` + `repair` of `finished` when the model finished,
    else `PartialAnswer.parse(soFar).toAnswer()`.
- `ecobot_app/test/partial_answer_test.dart` (new).

**Logic:**
- `PartialAnswer.parse` reads a JSON **prefix** the model has written so far. It is a pure
  function, with no JSON library.
  - It returns `item`, `category` and `confidence` once each string value is closed.
  - It returns `replySoFar`, the `reply` value up to the last whole character, unescaped
    (`\"`, `\\`, `\n`, `\uXXXX`), even while the string is still open.
  - It returns null fields for anything not yet written.
  - It only reads; it never repairs.
  - Why our own parser: `dart:convert` rejects an unfinished document. `flutter_gemma`'s
    `FunctionCallParser` only detects where a function call starts, and no pub.dev package
    was found that returns the value of an unclosed string. The parser is one loop over
    characters that tracks depth, strings and escapes.
- `_generateNow` adds each `TextResponse` token to `call.text`, calls `onPartial` with
  `PartialAnswer.parse(call.text)` when a field changes, and returns the full text at the end.
  On Android the plugin filters stop tokens only on iOS (`flutter_gemma` `chat.dart:996-998`).
  With `ModelType.gemma4` it filters no thinking blocks either (`chat.dart:282-286`). So
  `PartialAnswer.parse` reads only up to the end of the top-level JSON object, and anything
  after it (a stop marker) is ignored, just as `PromptContract.extractJson` already does for
  the whole answer.
- **On timeout:** `classify` returns `PartialAnswer.parse(call.text).toAnswer()` instead of
  null.
  - `toAnswer()` is `PromptContract.repair` of what was parsed (item, category, confidence,
    the reply if closed).
  - It is null when no closed category from the table is there yet.
  - The person then gets the model's bin, not the weaker keyword guess.
  - `ClassificationService._withReply` writes a template reply when the model's reply was not
    finished.
- `describe` (photo naming) keeps the whole-answer call. Its answer is a few tokens.

**Done when:** `flutter test test/partial_answer_test.dart` passes. It covers:
- a prefix cut before `category` closes (null category);
- a prefix cut inside `reply` with an escaped quote and an emoji (`replySoFar` correct);
- a full v4 answer (all fields);
- a full answer followed by `<end_of_turn>` (the marker is ignored).

`ecobot_app/test/gemma_backend_test.dart` also gains the test `answerFrom keeps the closed
category when the cut-off fires`. With `finished: null` and a `soFar` cut inside
`reason`, it returns that category with its bin; with a `soFar` cut before `category`
closes, it returns null. `partial_answer_test.dart` also checks that `toAnswer()` on a prefix with a closed `category` gives that
category and its bin, and gives null before the category closes.

### 3. The early card in the chat
- [x] done (2026-12-06 08:36: `flutter test` 654 passed, including the three `early answer while the model writes` service tests and the chat test `an early card shows while EcoBot writes, then the final one takes its place`; analyze clean)

**What changes:**
- `ecobot_app/lib/core/services/classification_service.dart`:
  - `classify` (`:83`) and `_classifyInternal` get
    `void Function(ClassificationResult)? onEarly`.
  - `_classifyOnDevice` (`:305`) passes an `onPartial` to `gemma.classify`. It builds each
    early result (`_earlyResult`, new), then runs it through `_applyGuardrail`. It does not go through `_withReply`: a template line would show and then be replaced by the model's words.
- `ecobot_app/lib/core/ai/gemma_service.dart`: one
  `debugPrint('[GemmaService] early answer <ms> ms')` the first time a partial carries a
  closed category, for step 5 to read in logcat.
- `ecobot_app/lib/features/chat/chat_message.dart`: `bool provisional` (new field on the
  answer message, default false).
- `ecobot_app/lib/features/chat/chat_screen.dart` `_answer`: `onEarly` adds or replaces one
  provisional message. The final result replaces it by identity.
- Tests in `ecobot_app/test/classification_service_test.dart` and
  `ecobot_app/test/chat_screen_test.dart`, through the existing `FakeGemma`. Its `classify`
  override gains a list of scripted partial prefixes, which it feeds to `onPartial` before
  returning.

**Logic:**
- The service builds an early result from the partial answer **only when** all of these hold:
  - `category` is closed and is not `unknown`;
  - `confidence == "high"`. A low or medium answer will ask a question, so no bin flashes
    first.
- The early result goes through the same `_applyGuardrail(query, …)` as the final one, so no
  unguarded bin ever reaches the screen.
  - If the guard overrides, the early result carries the guard's reply and the model's reply
    is not streamed.
  - Otherwise each `onEarly` call carries the reply so far.
- The final result from `classify` always replaces the provisional message. History saves only
  the final one, as today.
- Any other path (correction, lookup, cloud, keyword) never calls `onEarly`, since those
  answer without waiting on a model stream.

**Done when:**
- `flutter test` passes, with these new tests:
  - a fake model streams `category: dry_waste, confidence: high` for "AA battery", and the
    first `onEarly` result is already `hazardous` (red);
  - a `confidence: low` stream gives no `onEarly`;
  - a chat test where the early card is blue and the final card is grey shows only the grey
    card at the end.
- `flutter analyze` reports no issues.

### 4. Laptop check: accuracy held, replies in English, fewer tokens
- [x] done (2026-12-06 12:25: `flutter test` 659 passed, `pytest scripts -q` 489 passed, analyze clean; E2B on the laptop CPU, n = 207: 194/207, 0 critical misses, p50 20.1 s, 0 of 207 replies not in English (21 before the English line); transcript all English, `docs/eval/windows-benchmark.md` "Contract v4")

**What changes:** `docs/eval/windows-benchmark.md` gets a "Contract v4" section.

**Found on the first run (2026-12-06), and fixed in this step:** the stock E2B scored
194/207 (0 critical misses) at p50 20.4 s, but 21 of the 207 replies were not English: 19
in Devanagari and 2 in Hinglish. Every one came from a Hindi or Hinglish question, and a few
reasons and steps were in Devanagari too. Rule 10 alone does not hold a small model to English
when the question is not in English. Four changes:
- `scripts/finetune/schema.py`: rule 10 names every text field (reply, reason,
  preparation_steps, safety_notes, clarification_question, quick_replies) and the languages
  (Hindi, Hinglish, Tamil). `build_user_turn` ends with the line `Answer in English.`,
  because a small model follows the last thing it read. The Dart mirror is
  `PromptContract.buildUserTurn` in `emit_dart_contract.py`. Then regenerate the contract,
  the corpus and the notebook.
- `PromptContract.repair` (from `emit_dart_contract.py`) drops text in an Indian script
  (U+0900–U+0DFF, Devanagari to Sinhala), using `PromptContract.hasIndicScript` (new):
  - the reply becomes the template line for the bin;
  - the reason becomes empty;
  - such steps and safety notes are dropped.
  Romanized Hinglish is left to the prompt; a word list would misfire on English.
- `ClassificationService._earlyResult` shows no streamed reply that has Indian script, so
  Hindi never flashes on the early card.
- `scripts/finetune/test_schema.py::test_corpus_replies_are_english` (new): no corpus answer
  has Indian script in any text field.

**Logic:**
- Run the E2B benchmark on Windows, n = 207, with nothing else running (HANDOFF gotcha):
  ```
  flutter test integration_test/model_benchmark_test.dart -d windows \
    --dart-define=ECOBOT_MODEL=D:/ecobot-models/gemma-4-E2B-it.litertlm \
    --dart-define=ECOBOT_OUT=D:/ecobot-models/v4-e2b-cpu.jsonl --dart-define=ECOBOT_LIMIT=0
  python scripts/eval/run_eval.py --backend replay --predictions D:/ecobot-models/v4-e2b-cpu.jsonl
  ```
  The baseline is `docs/eval/runs/c4-v3-e2b-windows.metrics.json` (n = 207, 192 correct).
- Then run `integration_test/chat_transcript_test.dart`.
- E2B is the laptop's model; the contract change is what is under test.

**Done when:** `flutter test` and `pytest scripts -q` pass, with tests for the script check
in `repair` and on the early card. The doc records the command, n and the device, and shows:
- the count of non-English replies the model wrote (from the predictions file), and that
  the app showed none in Indian script;
- accuracy ≥ 191/207 (C4 was 192) with 0 critical misses;
- p50 total time below C4's 21.4 s (`latency_ms.p50` = 21401 in
  `docs/eval/runs/c4-v3-e2b-windows.metrics.json`);
- the transcript, pasted into the doc and read by hand (the test only prints it), with an
  English reply for every message, including "pizza box with cheese",
  "purana phone charger kahan daalun" and the Tamil-English "intha battery enga podanum"
  (added to the transcript's messages).

### 5. Phone: measure on a cool phone, set the phone's wait from it
- [ ] done

**Ask the user before this step.** It installs a test build on the phone and runs the model for
about an hour.

**What changes:**
- `ecobot_app/lib/core/ai/gemma_service.dart` `generationTimeoutFor`: Android gets the measured
  p95 × 2. Today it is `GemmaService.defaultGenerationTimeout`, 20 s.
- `ecobot_app/test/gemma_backend_test.dart`: a test pinning the Android value (new test in the
  existing file).
- `docs/eval/phone-benchmark.md` (new).

**Logic:**
- The in-app Evaluation can't measure this. It uses `gemmaServiceProvider`, which caps every
  answer at the 20 s Android cut-off (`providers.dart:84-86`), so a p95 measured there is
  censored. Instead, run the existing benchmark test **on the phone**. It already uses a
  3-minute cut-off (`model_benchmark_test.dart:36`) and writes the replay JSONL:
  ```
  flutter test integration_test/model_benchmark_test.dart -d 9ee29a6b \
    --dart-define=ECOBOT_MODEL=/data/user/0/com.ecobot.ecobot_app/files/models/gemma-4-E4B-it.litertlm \
    --dart-define=ECOBOT_OUT=/data/user/0/com.ecobot.ecobot_app/files/v4-e4b-phone.jsonl \
    --dart-define=ECOBOT_LIMIT=0
  adb shell run-as com.ecobot.ecobot_app cat files/v4-e4b-phone.jsonl > docs/eval/runs/v4-e4b-phone.jsonl
  python scripts/eval/run_eval.py --backend replay --predictions docs/eval/runs/v4-e4b-phone.jsonl
  ```
- **Never uninstall the app to get past an install error.** Uninstalling deletes the 3.6 GB
  E4B download. Before installing, compare the phone's signer
  (`adb shell dumpsys package com.ecobot.ecobot_app | grep -A3 -i signatures`) with the
  laptop's debug key. On a mismatch, stop and ask; offer to copy the model off the phone first.
- Start cool: GPU below 50 °C in `adb shell dumpsys thermalservice`, nothing else running.
- Time to the early card: the `[GemmaService] early answer` logcat lines from five chat
  messages typed in the app afterwards.

**Done when:** the doc has the commands, n, the device, p50/p95 total time, time to the early
card, accuracy, and `python scripts/eval/language_check.py` on the phone's predictions file
(E4B is the model the user runs; the laptop check was E2B). `generationTimeoutFor('android')` returns p95 × 2, and its test passes.

## Left out on purpose
- **KV-cache reuse of the system prompt.** Prefill is about 2 s of about 16 s; decode is the
  cost.
- **Smaller `maxTokens` or CPU instead of GPU.** Neither is measured to help. If step 5's
  numbers suggest it, it gets its own spec.
- **Speculative decoding or a smaller quant.** LiteRT-LM through `flutter_gemma` exposes
  neither, and a model swap needs the gold-set bar first.
- **Removing more fields** (`special_facility_required`, `recyclable`). These are not derivable
  from the category, so the model must still decide them.
- **A test-only cut-off setting in the app.** The benchmark test already sets its own, so
  production code keeps no setting for it.
