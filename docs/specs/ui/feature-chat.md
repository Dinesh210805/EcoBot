> **Status:** in progress. **Written:** 2026-12-04. **Branch:** main.

# Chat with EcoBot

## Goal
The user tried the app on the laptop and found the Scan screen hard to use and robotic. Their
words: "it must not be like a pre-set robo chatbot, it must be something lively, like a real
human"; "I don't want flashy stuff, I need ease of use and clear understanding."

What goes wrong today (seen in the Windows build, 2026-12-04):
- "hi" gets "Please provide an item you wish to classify for waste disposal." and a form.
- A question from EcoBot opens a second text box with its own Answer button, under the first.
- Each new message wipes the last answer, so "and the lid?" has nothing to refer to.
- Every reply is one stiff sentence: the model is told "reason is one sentence", JSON only.
- The answer sits under a logo and a headline, so on a phone it starts below the fold.

From the interview: a chat thread; the model writes its own warm reply; small talk gets a
short friendly reply and a nudge back to waste; questions come with tap-able quick answers;
follow-ups remember the item being discussed; a fresh chat each launch; essentials in the
bubble and the rest behind "More"; a photo shows as a message, then EcoBot asks to confirm.

## End product
On the laptop or a phone, the Scan tab is a chat:

> **EcoBot:** Hi! I'm EcoBot. Tell me what you're throwing away, like "old phone charger" or
> "banana peel".
> **You:** pizza box with cheese stuck on it
> **EcoBot:** Ah, the cheesy ones can't be recycled, sadly. The grease ruins the paper.
> [grey badge: Non-Recyclable Reject · Grey bin] 1. Tear off the clean lid for the blue bin.
> 2. Put the greasy base in the grey bin. [More]
> **You:** and the lid?
> **EcoBot:** The clean lid is fine! It's just cardboard. [blue badge: Dry Recyclable · Blue bin]
> **You:** bottle
> **EcoBot:** Happy to help, but bottles vary a lot. What is it made of? [Plastic] [Glass]
> [Medicine bottle] [Not sure]
> **You:** thanks!
> **EcoBot:** Anytime! Send me the next thing whenever you like.

The bin badge always shows colour, icon and words; its bin comes from code, never the model.

## Out of scope
- Free chat about anything (jokes, weather): a small offline model says odd things off-topic.
  It answers warmly and steers back to waste.
- Keeping the chat after the app closes: History already keeps every answer.
- Whole-conversation memory: the prompt would grow each turn and every answer would slow
  down. Only the item being discussed carries over.
- Fine-tuning or swapping the model: the app runs stock Gemma 4 E2B. This changes the prompt.
- Animations, avatars, sounds, new themes.

## Steps

- [ ] **C0. Baseline on the current prompt**
  - What changes: nothing in code. Runs `integration_test/model_benchmark_test.dart` (from
    `docs/specs/release/feature-windows-desktop.md`) on E2B, CPU, all 207 golden cases.
  - Logic: measure before changing the prompt, so C1 has a bar to meet.
  - Done when: the report (accuracy, JSON valid, p50/p95, n = 207) is pasted into
    `docs/eval/windows-benchmark.md` (new) with the command and the machine.

- [x] **C1. Prompt contract v3: `item`, `reply`, `quick_replies`**
  - What changes:
    - `scripts/finetune/schema.py`:
      - `FIELDS` gains `item` (first), `reply` (after `confidence`) and `quick_replies`
        (last).
      - `SYSTEM_PROMPT` explains the three fields and adds rules:
        - `reply` is one or two warm, plain sentences spoken to the user, in their
          language mix (Hinglish in, Hinglish out), never naming a bin other than
          `category`'s;
        - `quick_replies` holds 2–4 short answers to `clarification_question`, else `[]`;
        - `item` names the thing being answered ("pizza box lid");
        - small talk gets category `unknown`, a friendly `reply`, and a question back to
          waste.
      - `REPLY_TEMPLATES` (new): 3–4 warm lines per category.
      - `default_reply(category, seed)` (new): picks one template by a stable hash of
        `seed`. It is the single source of every reply no model wrote. Seeds: the dataset
        uses the row's item; the app uses the answer's `itemName`. The same item gets the
        same line in both.
      - `make_answer` gains `item=""`, `reply=None` (→ `default_reply(category, item or
        reason)`)
        and `quick_replies=()`. So `safety.py`'s override answer, which calls
        `make_answer`, automatically speaks for the *new* bin, and
        `test_safety.py`'s `validate(guarded) == []` stays true without edits.
      - `repair` keeps and cleans the three fields.
      - `validate` adds `reply_empty` and `quick_replies_mismatch` (quick replies with no
        question). A question without them stays valid: the person can always type. `item` may be empty: the app falls back to the user's words.
      - `build_user_turn(item, context, earlier_item=None)` adds `Earlier item: <name>`
        above `Item:` when set.
    - `scripts/finetune/emit_dart_contract.py`: the emitted `repair`, `validate` and
      `buildUserTurn` (with `earlierItem`) follow the Python ones. It also emits
      `PromptContract.fallbackReply(category, seed)` from `REPLY_TEMPLATES`, using the same
      hash as Python (FNV-1a over UTF-8).
    - `scripts/finetune/make_notebook.py`: the notebook's hand-copied `FIELDS`/`validate`
      are written from `schema.FIELDS` and the new rules, so the notebook eval scores the
      same contract.
    - `scripts/finetune/behaviours.py`:
      - `OUT_OF_SCOPE` answers are rewritten warm;
      - ambiguity rows get `quick_replies` from their resolutions;
      - `FOLLOW_UPS` (new, about 12 hand-written rows, e.g. "pizza box" → "and the lid?")
        teaches the `Earlier item` line. They form their own family.
    - `scripts/finetune/build_dataset.py`: every row's reply comes from `make_answer`'s
      default. `split` keeps the `follow_up` family in train and val only. A bare
      "and the lid?" can't be scored alone, so it never reaches `test.jsonl` or the golden
      file.
    - Regenerated in the same commit:
      - `prompt_contract.dart` (`emit_dart_contract.py`);
      - `data/finetuning/v2/*.jsonl` (`build_dataset.py`);
      - the notebook (`make_notebook.py`);
      - `assets/eval/golden.jsonl` (`scripts/eval/export_golden.py`).
  - Logic: the model writes the warm line itself (the user's choice), in the same JSON it
    already returns, so the cascade, the guard and the parser stay one path.
    `schema_valid` in replay scoring now includes the new rules; `json_valid` and accuracy
    do not change.
  - Deliberate shortcut: training-corpus replies come from templates. A later fine-tune on
    them would learn a narrower voice than the stock model has, so a fine-tune spec decides
    whether an LLM rewrites them first.
  - Done when:
    - `python -m pytest scripts -q` passes, including the unchanged
      `scripts/eval/test_safety.py` and `scripts/eval/test_replay_export.py`;
    - `scripts/finetune/test_schema.py` (new) passes. It uses the same `sys.path` setup as
      `test_safety.py` and covers: the three fields; `Earlier item`; the default reply on an
      override; Python and Dart picking the same template for the same seed (a pinned
      example);
    - `test/prompt_contract_test.dart` passes with new cases: `repair` keeps `reply` and
      `quick_replies`; `fallbackReply` matches the pinned example;
    - `bash scripts/check_generated.sh` is clean; `flutter test` passes.

- [x] **C2. The service speaks: replies on every path, follow-ups, the guard**
  - What changes:
    - `lib/models/waste_classification.dart`: `reply` and `quickReplies`, read from and
      written to the contract. They are not stored: `toJson`/`fromLocalJson` and the
      history table stay as they are, and History shows the bin card without the chat line.
    - `ClassificationService.classify(text, {replies, earlierItem})`:
      - passes `earlierItem` to `GemmaService.classify` and on to
        `PromptContract.buildUserTurn`;
      - `_classifyOnDevice` sets `itemName` from the model's `item` when non-empty, else
        the user's words;
      - `_applyGuardrail(query, result)` checks `query` plus that `itemName`, so a hazard
        named by the user or by the model is caught.
    - `_applyGuardrail`, on the rebuilt branch: an override sets `reply` to
      `PromptContract.fallbackReply(newCategory, item)`, so the words never point at a bin
      the badge overrules. An annotation (safety note only) copies the original `reply` and
      `quickReplies`.
    - After `_applyGuardrail` (in `classify`, so every tier passes it, including the early
      return): an empty `reply` is filled with `fallbackReply`. This covers lookup,
      correction, keyword guess, dead end and give-up; cloud answers take it too, and the
      cloud prompts do not change.
    - Dead-end answers get the fixed quick replies `Plastic`, `Metal`, `Paper or card`,
      `Glass`, `Not sure` (a const in `ClassificationService`).
  - Logic: the model's words where it spoke, code's words where it didn't, code always wins
    on the bin.
  - Done when: new tests in `test/classification_service_test.dart` pass:
    - a lookup answer has a non-empty reply;
    - a guard override replaces a model reply that named the blue bin;
    - an annotation keeps the model's reply;
    - `earlierItem` reaches the model (`FakeGemma`, which already extends `GemmaService`,
      records it);
    - the model's `item` becomes `itemName` and the guard sees it;
    - a dead end has quick replies.

- [ ] **C3. The chat screen**
  - What changes:
    - `lib/features/chat/chat_screen.dart` (new) replaces `ScanScreen` in `app_shell.dart`
      (tab label "Ask"); `lib/features/chat/chat_message.dart` (new: a `sealed class
      ChatMessage` — user text, user photo, bot answer, bot note).
    - Layout: the model banner (unchanged) on top, the thread, one input bar at the bottom
      (text, photo, send). A greeting from code opens each launch, with three starter chips.
      "EcoBot is thinking…" shows while busy; send is disabled meanwhile.
    - A bot answer bubble: the `reply`, then `ResultCard` with a new `compact` flag
      (default `false`, so History is unchanged). Compact shows the bin badge, the safety
      note (always) and the steps. "Why", "Wrong bin?" and "Find a drop-off" sit under
      "More". `onFindDropOff` and `onCorrect` pass through as today. Quick replies show as
      chips under the latest bot bubble only.
    - After a question, the next message (typed or tapped) is a reply to it (`replies`, as
      today). Otherwise it is a new item, with the last answer's `item` as `earlierItem`.
    - Photo: the photo shows as a user bubble; EcoBot answers "Looks like <name>. Right?"
      with chips [Yes] [No, it's something else]; Yes classifies the name.
    - `scan_screen.dart` and its `_QuestionBox` are deleted; its tests move to
      `test/chat_screen_test.dart` (new). History, corrections and `inputKind` keep working.
    - The shared test fakes in `scan_screen_test.dart` (`NoModelManager`,
      `FakeClassificationService`) move to `test/fakes.dart` (new). These change to match:
      - `settings_theme_test.dart`: imports `test/fakes.dart`;
      - `accessibility_test.dart`: pumps `ChatScreen`;
      - `tool/readme_screenshots_test.dart`: imports `test/fakes.dart` and shoots the chat.
  - Done when: `test/chat_screen_test.dart` passes for: greeting shown; a typed item shows a
    reply and a bin badge; a question shows quick replies and tapping one sends it; a
    follow-up sends `earlierItem`; a photo shows a confirm bubble; send is disabled while
    busy. `accessibility_test.dart` (now on `ChatScreen`) passes on every theme,
    `history_screen_test.dart` and `settings_theme_test.dart` pass unchanged in substance. `flutter analyze` clean.

- [ ] **C4. Check it on the laptop, like a user**
  - What changes: `docs/eval/windows-benchmark.md` gains the chat transcript and the new
    numbers; bugs found are fixed, each with a test.
  - Logic: the Windows build with E2B. Conversation: hi; pizza box with cheese; and the
    lid?; bottle → tap a quick reply; purana phone charger kahan daalun; my kid broke a
    thermometer; used insulin syringe; diwali wet wipes; dead rat; asdfgh; a pasted paragraph;
    thanks; a photo from a file. Then the full golden benchmark on the new prompt.
  - Done when: every reply in the transcript reads as a person and its badge is the right
    bin (or a question); benchmark accuracy on n = 207 is not below C0's; p50 latency is
    within 4 s of C0's.

## Left out on purpose
- A separate "chat" model call before the JSON call: twice the latency on a phone.
- Templates instead of model-written replies: the user chose the model; templates remain
  only where no model spoke.
- Keeping the old Scan screen alongside: two ways to ask is the confusion we are removing.
- `friendly_reply.dart` in Dart: the fallback lines are generated from `schema.py`, so the
  training data and the app say the same things and cannot drift.
- A message limit or paging in the thread: one launch's chat is short; History holds the rest.
