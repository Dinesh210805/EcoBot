> **Status:** done (three phone checks open, see step 7). **Written:** 2026-12-27. **Branch:** feat/engine-ui.

# Show the engine: live model status, real metrics, tuning, and a monochrome look

## 1. Goal

The user opened the app, typed "hi" and got "the offline model is not ready yet". In their words: "show a clear UI element of
the model's technical stuff, like when it started inference; make the UI feel technical; remove so many unwanted themes, I need
simple two themes, black and white; use better icons; you are allowed to use glass cards; improve how you show the output;
customise the agent to produce good output; see the capabilities of the local model and give all the necessary features to tweak
that stuff, so I can show real-time metrics in a showcase from the app itself; remove unwanted stuff". They also asked how long the
model takes to start and what keeps the wait short.

Measured on their phone (OnePlus CPH2661, E2B, app log, 2026-12-27): 0.9 s from start to a failed embedder download (HTTP 401) that
the model load waits for, then 5.4 s to load. On a slow network the first part has no upper limit. "hi" pays for the whole
sorting prompt. `flutter_gemma` measures every run (`InferenceModelSession.getSessionMetrics`), and the app reads none of it.

The user has said not to ask questions for this project, so choices below are made here and stated.

## 2. End product

The app opens black, with one mono typeface for labels and numbers, thin line icons and frosted bars. Under the title a strip says
`LOADING · Gemma 4 E2B · 3.2 s`, then `READY · GPU · 5.4 s`. The person types "hi" while it loads: the message waits, then the model
answers in a sentence or two. They type "old AA battery": the strip shows `READING 1.1 s`, then `WRITING 41 tok · 11 tok/s`; the
answer shows the bin first, then the steps, then one line: `first word 1.9 s · 11.2 tok/s · 143 tok · 13.4 s · GPU`. Tapping the strip opens
**Engine**: speed now and for the last runs, memory, what the model is running on, and controls to tune it, with a speed test.

## 3. Out of scope

- **NPU.** It needs a model file compiled for one chip; the allowlisted files are not.
- **Thinking mode.** It adds seconds before the first word, and the prompt contract expects none.
- **`flutter_edge_ai` upgrade** (P1.1). It can change speed and behaviour, so it is measured in its own spec.
- **A prompt contract change.** It would invalidate the corpus and the benchmark.
- **Removing cloud or the accuracy test.** They are features F11 and F15; they move out of the way instead.

## 4. Steps

### - [x] 1. The model loads first, and questions wait for it

**What changes**
- `lib/core/ai/engine_status.dart` (new): `sealed class EngineStatus`: `EngineOff`, `EngineLoading(modelId, since)`,
  `EngineReady(modelId, backend, loadTime)`, `EngineFailed(message)`.
- `gemma_service.dart`: `ValueNotifier<EngineStatus> status`; `Future<void> settled()` completes when no load is
  running or queued. Loads and unloads run one after another; a load that was replaced or deleted while it ran is closed, not kept.
- `providers.dart` `bootstrapOnDeviceAi`: passages and `initialise()` only, so nothing on the network comes before the model.
  `main.dart` `_loadAfterBootstrap`: load the model, then start the embedder install without awaiting it, and only when
  `HfTokenStore` has a token. New log line `[GemmaService] load start` at the top of the load.
- `classification_service.dart` `_classifyOnDevice` and `GemmaService.explain`/`describe`: await `settled()` in the caller, before `_generate`, so the wait is
  outside `InferenceGate`'s time limit.

**Logic:** the status goes to loading as soon as `ModelManager` says ready, before any await, so a message typed at once waits.  Known items never wait: lookup runs first.

**Done when** `test/engine_status_test.dart` (new) passes: a question asked while loading gets the model's answer after it, a failed load
falls through to the cascade, a known item answers during loading; and on the phone `[GemmaService] load start` is logged under 1 s
after the activity starts (`am start -W` time against logcat).

### - [x] 2. Real metrics for every run

**What changes**
- `lib/core/ai/inference_run.dart` (new): immutable `InferenceRun` (kind, startedAt, promptTokens, outputTokens, firstTokenMs,
  tokensPerSecond, totalMs, backend, cutOff) and `LiveRun` (kind, phase reading or writing, startedAt, pieces).
- `gemma_service.dart` `_generateNow`: publishes `ValueNotifier<LiveRun?> live`; before `chat.close()` reads
  `chat.session.getSessionMetrics()` and adds an `InferenceRun` to `ValueNotifier<List<InferenceRun>> runs` (newest first, last 20,
  memory only).
- `ClassificationResult`: `run` (`InferenceRun?`), `lookupMs`, `retrievalMs`. `BotGuide` carries `run` too.

**Logic:** token counts and speed come from the engine. If it gives none, the streamed pieces and the clock are used, and the run says so
(`estimated`), so the UI shows "~". Never a made-up number.

**Done when** `test/inference_run_test.dart` (new) covers engine numbers, the fallback and a cut-off run, and the laptop transcript
prints a run with non-zero prompt and output tokens for every model answer.

### - [x] 3. Small talk gets a small prompt

**What changes**
- `lib/core/ai/small_talk.dart` (new): `isSmallTalk(message)`, and `SmallTalk.answer` on `GemmaService.explain` with its own short
  system prompt. `explain` gets a `maxOutputTokens` parameter, passed to `createChat`; small talk uses 80.
- `chat_screen.dart` `_send`: small talk before guide and item, unless EcoBot waits for a reply. `NoteKind.smallTalk`; the note carries its `run`.

**Logic:** the whole message must be small talk (hi, thanks, who are you, what can you do…), so "hi, where does a battery go" is still an
item. The model writes the reply, as the user asked on 2026-12-06. No model: a fixed line.

**Done when** `test/small_talk_test.dart` (new) passes, with no item of `assets/eval/golden.jsonl` and no word `SafetyGuard.detect`
fires on taken away; and on the laptop "hi" uses under 150 prompt tokens.

### - [x] 4. Engine settings, safe to play with

**What changes**
- `lib/core/ai/engine_settings.dart` (new): immutable `EngineSettings` in prefs (`engine_settings`, JSON): `backend` (auto, GPU, CPU),
  `speculative` (default, on, off), `contextTokens` (2048, 4096), `notes` (0–5, default 3), `temperature` (0–1, default 0 = always the likeliest word, sent as `topK` 1),
  `topK` (1–64, default 40), `topP` (0.1–1, default 0.95).
- `gemma_service.dart` `loadFromFile` and `createChat` take them; `retriever.retrieve` takes `notes`.
- `providers.dart`: `engineSettingsProvider`. A change to backend, speculative or context reloads the model.

**Logic:** the sampling settings apply to how-to and small-talk answers only. Bin answers pass `topK` 1 explicitly at every setting (what the benchmark
ran; with one candidate the temperature changes nothing), so tuning
can't make a dangerous item land in another bin by chance. On Windows the backend is fixed to CPU (the GPU path crashes the process).
A native crash can't be caught, so `engine_loading` is written to prefs before a load with changed settings and removed after; if it is
still there at the next start, the settings go back to the defaults. `speculative` starts as the file's own default (null); step 7 may change that.

**Done when** `test/engine_settings_test.dart` (new) passes: JSON round trip, out-of-range values clamped, reset after an unfinished load,
bin answers greedy at any temperature, Windows always CPU.

### - [x] 5. Two themes, one typeface, line icons, glass

**What changes**
- `lib/app/theme.dart`: `AppTheme { black, white }`; `night` and `black` read as black, any other saved name as black, the first-run look;
  `GlassStyle` replaces `RetroStyle`. `lib/core/ui/glass_card.dart` (new) replaces `retro_card.dart`.
- Fonts: `assets/fonts/JetBrainsMono-{Regular,Bold}.ttf` (new, OFL) for headings, labels and numbers; the four retro fonts and licences go. Body text keeps the system font.
- Lucide icons (ISC) replace Material icons in `lib/`: `assets/fonts/EcoIcons.ttf` (new, 17 KB) holds only the ones used, named in
  `lib/core/ui/eco_icons.dart` (new). No package is added, because the whole set is far larger. Notices in `THIRD_PARTY_NOTICES.md` and its
  copy `ecobot_app/assets/THIRD_PARTY_NOTICES.md`.
- `docs/specs/ui/feature-retro-themes.md` is marked as replaced by this spec.

**Logic:** black, white and greys everywhere; the only colours are the four bins and the danger note, so colour always means something.
Blur (`BackdropFilter`) is used on the fixed bars only. Cards in the scrolling chat are a translucent fill with a hairline, because blur is
redrawn on every scroll frame by the same GPU that runs the model.

**Done when** `theme_test.dart` and `glass_card_test.dart` pass, `accessibility_test.dart` passes on both themes (contrast, tap size,
labels, 200 % text), and `rg -w "Icons\.\w+" lib` finds nothing.

### - [x] 6a. The strip and the run line

- `lib/features/engine/engine_strip.dart` (new) replaces `ModelBanner` (`chat_bubbles.dart`): off, loading with a clock, ready, reading, writing, failed; tap
  opens Engine.
- `lib/features/engine/run_line.dart` (new): the one-line metrics under an answer; a known item says `built-in list · 2 ms`.

**Done when** `test/engine_strip_test.dart` (new) covers each state and the run line.

### - [x] 6b. The Engine screen

- `lib/features/engine/engine_screen.dart` (new) and `engine_controls.dart` (new): status, tokens per second, a small bar chart of the last
  runs, memory (`ProcessInfo.currentRss`), the last run in detail, the settings of step 4, a speed test with a fixed prompt, and links to
  the model files and the accuracy test.
- `settings_screen.dart`: engine, theme, cloud (closed until opened), content, about.

**Done when** `test/engine_screen_test.dart` (new) covers it and `accessibility_test.dart` includes it.

### - [x] 6c. The answer itself

- `result_card.dart`: bin, steps, note, run line, then "Trace": each stage that ran with its time (list, notes, model, safety check).
  The safety note always shows. A step whose text is already in the note is not listed again.
- `guide_chat.dart`: the prompt asks for one sentence, then up to 4 lines starting with "- "; the chat shows them as numbered steps.

**Logic:** the strip rebuilds alone (`ValueListenableBuilder`), so counting tokens does not rebuild the chat. The clock ticks 5 times a
second, only while loading or running. The memory reading runs only while Engine is open.

**Done when** `result_card_test.dart` proves the note is never dropped, `guide_chat_test.dart` covers steps and a cut-off step, and the laptop transcript shows how-to answers as steps.

### - [x] 7. Measure on the phone, then choose the default

**What changes:** the default of `speculative`; `docs/eval/phone-engine.md` (new); README; `docs/screenshots/`; FEATURES, HLD, LLD.

**Logic:** the speed test, 5 runs each with speculative off and on, phone below 40 °C. On becomes the default only if the median tokens per
second rises by 10 % or more and the 207-item check on the laptop stays at 192 or better with 0 critical misses.

**Done when** the phone table is in the doc with the device, `n` and settings, and the phone shows the end product above.

**Result (2026-12-27):** speculative decoding was 15 % slower on the speed test, so the default stays off and the 207-item run was not needed.
The phone showed that the first answer after a load waited up to 4.5 s for the GPU to prepare itself, so `GemmaService.warmUp` was added to
the load, shown as `WARMING UP`. Still to look at on the phone: the `WARMING UP` label, the round map markers, and "hi" typed during the
warm-up. The builds with them were made while the phone was in use.

## 5. Left out on purpose

- **Keeping the sorting prompt warm between questions.** The plugin has no call to reuse a processed prompt; `conversation_clone` exists in the
  native library but is not exposed.
- **An answer-length slider for bins.** A cut answer is broken JSON.
- **Saving metrics across restarts.** The showcase needs the current session; History already keeps the answers.
- **Charts package.** Twenty bars are a `Row` of boxes.
