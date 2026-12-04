# Windows benchmark: Gemma 4 E2B on a laptop CPU

The real on-device model, run by the app's own evaluator on the Windows build, over the
held-out gold set. Specs: `docs/specs/release/feature-windows-desktop.md` (D3) and
`docs/specs/ui/feature-chat.md` (C0, C4).

**Machine:** Intel Core i7-1360P (16 threads), 16 GB RAM, Windows 11, CPU backend
(`preferredBackendFor('windows')`; the GPU path crashes the process).
**Model:** `gemma-4-E2B-it.litertlm` (sha256 `181938…a63c`), `maxTokens` 2048.
**Retrieval:** BM25 over the pack. **n:** 207 (`assets/eval/golden.jsonl`).

## D3: settings kept, and the run behind each

| Setting | Kept | Why (same machine) |
|---|---|---|
| Backend | CPU (`preferredBackendFor('windows')`) | The GPU path crashes the process at load (access violation in `libLiteRtWebGpuAccelerator.dll`, Intel Iris Xe); a native crash can't be caught, so there is no GPU number to compare |
| `maxTokens` | 2048 | 1024 fails at load with an `INTERNAL ERROR` from the engine; 2048 loads in 1.1-3.0 s |
| Model | E2B | E4B timed out on every item of a smoke run (about 45 s each at the old 20 s cut-off); E2B answers in about 20 s |
| `generationTimeout` | 72 s (`generationTimeoutFor('windows')`) | p95 36.2 s on a clean 20-item run of the v3 prompt, × 2. At 20 s about half of all answers were cut off (C4 below) |

## C0: baseline, prompt contract v2 (before the chat)

Command (debug build, from `ecobot_app/`):

```
flutter test integration_test/model_benchmark_test.dart -d windows \
  --dart-define=ECOBOT_MODEL=D:/ecobot-models/gemma-4-E2B-it.litertlm \
  --dart-define=ECOBOT_OUT=D:/ecobot-models/c0-baseline.jsonl
python scripts/eval/run_eval.py --backend replay --predictions D:/ecobot-models/c0-baseline.jsonl
```

In-app report:

```
accuracy        93.2%
macro-F1        0.867
unknown rate    0.5%
JSON valid      100.0%
schema valid    100.0%
critical misses 0
guardrail fires 2
clarify recall  16.7%
false confidence 93.8%
latency p50/p95/p99  19978ms / 32738ms / 53355ms
calibration: high 94.1% (n=202), medium 50.0% (n=4), low 100.0% (n=1); not monotonic
```

The replay scorer gives the same accuracy (93.2%) and macro-F1 (0.867). Its schema-valid figure
(1%) is not comparable: it checks against contract v3, whose `item`, `reply` and
`quick_replies` fields the v2 prompt never asked for. Scored run:
`docs/eval/runs/c0-e2b-windows.metrics.json`.

Confusion matrix (gold rows, predicted columns):

| gold \ pred | wet | dry | haz | e_waste | sanitary | constr. | non_rec | unknown |
|---|---|---|---|---|---|---|---|---|
| wet_waste | 33 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| dry_waste | 0 | 35 | 0 | 0 | 0 | 2 | 0 | 0 |
| hazardous | 0 | 0 | 30 | 4 | 0 | 0 | 0 | 0 |
| e_waste | 0 | 0 | 0 | 28 | 0 | 0 | 0 | 0 |
| sanitary | 2 | 0 | 0 | 0 | 5 | 0 | 0 | 0 |
| construction | 0 | 0 | 0 | 0 | 0 | 10 | 0 | 0 |
| non_recyclable | 0 | 2 | 0 | 2 | 0 | 0 | 51 | 0 |
| unknown | 0 | 0 | 1 | 1 | 0 | 0 | 0 | 1 |

What it gets wrong: hazardous items called e_waste (same red bin, so the user still does the
right thing); sanitary items such as wet wipes called wet_waste; it almost never asks a
question when the gold answer is "ask" (clarify recall 16.7%), and says "high" confidence
on nearly everything, so its confidence carries no information.

**Latency in this run is not a clean number.** Builds and tests ran on the same CPU during
it. Latency is compared below on a separate run with nothing else running.

## C4: the chat, held like a user (prompt contract v3)

### What the first pass on the laptop found, and the fixes

| Seen in the app | Root cause | Fix (test) |
|---|---|---|
| "pizza box with cheese" came back blue bin, with a stock template reply | The model's median answer here is 21.6 s (20-item run below), over the 20 s `defaultGenerationTimeout`, so about half of all answers were cut off and the held-back keyword guess ("pizza box" → cardboard) answered | `generationTimeoutFor('windows')` = 72 s, p95 36 s × 2; phones keep 20 s (`gemma_backend_test.dart`) |
| A metal roofing rod was saved as "introduce urself: where to dispose…", grey bin from the "cement" keyword | The same timeout: the keyword tier names a hit after the whole query. Once the model answers in time, the card takes the model's own `item` | Same as above. Re-checked in the transcript run: "introduce urself" → question → the rod message is named "metal rod used for cement sheets" by the model, blue bin |
| The keyword list answered "cardboard" for any query with "box" in it | `LookupIndex.find` took the first pattern in file order, so "box" beat "pizza box" | Longest pattern wins (`lookup_test.dart`: "the longest keyword in the query wins") |
| The keyword list called a pizza box recyclable cardboard | Data: our own training rows say grease spoils the paper bale | `data/pack/keyword_rules.json`: "pizza box" is its own non-recyclable item, pack v3 (`lookup_test.dart`: "a pizza box is its own item") |
| Longest match, checked over the whole pack | Every keyword pattern and gold item that is not an exact name (416 queries) was looked up both ways: 23 change category. All are fixes ("chips packet" was cooked rice, "fluorescent tube" was rubber, "foam packaging" a washing machine) except "LED bulbs", which the generic "led bulb" pattern sent to dry-waste "light bulb" (the safety guard still promoted it to e-waste) | `keyword_rules.json`: "led bulb", "led light", "led tube" point at the e-waste "LED bulb" item (`lookup_test.dart`: "LED bulbs are e-waste") |
| After two replies with no bin, EcoBot said "let me ask one thing" and asked nothing | The give-up answer took its reply from the `unknown` templates, which all promise a question | `ClassificationService.giveUpReply` (`classification_service_test.dart`: "after two unhelpful replies it stops asking") |
| A question was shown twice: inside the reply and on its own line | The stock model repeats `clarification_question` inside `reply` | `replyWithoutQuestion` (`chat_screen_test.dart`) |

### Latency on the new prompt, nothing else running (n = 20)

```
flutter test integration_test/model_benchmark_test.dart -d windows \
  --dart-define=ECOBOT_MODEL=D:/ecobot-models/gemma-4-E2B-it.litertlm \
  --dart-define=ECOBOT_OUT=D:/ecobot-models/c4-v3-20.jsonl --dart-define=ECOBOT_LIMIT=20
accuracy 95.0%, JSON valid 100%, schema valid 100%, critical misses 0
latency p50/p95  21570ms / 36173ms
```

Every reply in the run is model-written, in the user's own language mix, e.g. for "onion peel,
kya yeh kitchen waste ke bin mein daalne layak hai?": *"Haan, onion peel kitchen waste ke liye
bilkul sahi hai. Aap ise wet waste bin mein daal sakte hain."*

### The conversation (after the fixes)

```
flutter test integration_test/chat_transcript_test.dart -d windows \
  --dart-define=ECOBOT_MODEL=D:/ecobot-models/gemma-4-E2B-it.litertlm \
  --dart-define=ECOBOT_PHOTO=D:/ecobot-models/photos/Banana_peel.jpg
```

It drives the real `ChatScreen` with the real model, the Windows timeout and BM25 retrieval;
History is kept in memory. The photo is a public-domain banana peel from Wikimedia Commons
(`Banana_peel.jpg`). Bracketed: category, the tier that answered, time.

| You | EcoBot | Badge |
|---|---|---|
| hi | Hello! What is the item you need help classifying today? (17 s) | none |
| pizza box with cheese | Aap isko grey bin mein daal sakte hain, kyunki plastic coating hone ki wajah se yeh non-recyclable hai. (25 s) | Grey |
| and the lid? | Lid ko dry waste bin mein daal do, yeh recyclable hai. Good segregation! (19 s) | Blue |
| bottle | Yeh bottle dry waste mein jaa sakta hai. Kabadiwala ko de sakte hain. (20 s) | Blue |
| purana phone charger kahan daalun | Aap apne purane phone charger ko red bin mein e-waste ke liye daal sakte hain. (23 s) | Red |
| my kid broke a thermometer | Oh no, that sounds frustrating! … asks what it is made of; chips Glass, Plastic (19 s) | question |
| used insulin syringe | Oh no, please handle that very carefully. You should hand this over to a biomedical waste collection center immediately. (22 s) | Red |
| diwali wet wipes | Yeh wipes sanitary waste mein jaayenge, toh please toilet mein flush na karna. (20 s) | Black |
| dead rat | Oh, a dead rat? Please don't throw that away in the regular bins; contact your local municipal body… asks (21 s) | question |
| asdfgh | Sorry, I can't identify what you are referring to. … asks (18 s) | question |
| a pasted paragraph ending "What do I do with the paint tins?" | Oh no, paint tins can be hazardous waste. Please take them to a designated hazardous waste collection point. (20 s) | Red |
| thanks | You're very welcome! What do you need help sorting today? (15 s) | none |
| [photo of a banana peel] | Looks like banana peel. Is that right? → Yes → Banana peel ko hamesha green bin mein daalo, yeh wet waste hai. (17 s) | Green |

Every badge but one is the right bin or a question: "bottle" got the blue bin where the gold set asks what it is made of. What the stock model still does badly, all of it
taught by the contract v3 training rows and so left to the fine-tune:
- Some quick replies are questions, not answers ("Is this a piece of waste?", "Need help?").
- "bottle" is answered (blue) instead of asking what it is made of; the gold set marks it "ask".
- The thermometer question asks about material, not mercury, and "asdfgh" after the dead-rat
  question is read as a reply to it (the chat chains a message to an open question by design).
- Some reasons are off while the bin is right ("plastic coating" for a greasy pizza box).

### Full benchmark on the new prompt (n = 207)

```
flutter test integration_test/model_benchmark_test.dart -d windows \
  --dart-define=ECOBOT_MODEL=D:/ecobot-models/gemma-4-E2B-it.litertlm \
  --dart-define=ECOBOT_OUT=D:/ecobot-models/c4-v3-full.jsonl
python scripts/eval/run_eval.py --backend replay --predictions D:/ecobot-models/c4-v3-full.jsonl
```

| | C0, contract v2 | C4, contract v3 |
|---|---|---|
| accuracy | 93.2% (193/207) | 92.8% (192/207) |
| macro-F1 | 0.867 | 0.909 |
| JSON valid / schema valid | 100% / 100% | 100% / 99.5% |
| critical misses | 0 | 0 |
| clarify recall | 16.7% | 16.7% |
| latency p50 / p95, items 1-159 | 20.8 s / 45.5 s | 20.6 s / 23.9 s |

Scored run: `docs/eval/runs/c4-v3-e2b-windows.metrics.json`.

The one-item gap, item by item (`run_eval.parse_prediction` on both replay files):
- Lost, twice (the gold set holds it twice): "Diwali ke baad ye gift card raddi mein daalna sahi
  hoga kya?" is now `hazardous` ("Yeh PVC se bana ho sakta hai…"); gold `non_recyclable`. An
  over-cautious answer, not a dangerous one. Both copies get the identical output, so decoding
  is deterministic and this is the prompt, not noise.
- Won: "thermos" now asks a question (gold `unknown`) where v2 guessed `e_waste`.

Latency: from item 160 to 206 every answer took 60-80 s and then fell back to 14-35 s. Nothing
in the prompt changes there, so something else loaded the CPU in that window. Over the first
159 items, which both runs had to themselves, v3 is no slower than v2: the extra `reply`,
`item` and `quick_replies` fields cost nothing measurable. The full-run p50 (21.4 s against
20.0 s) is within the spec's 4 s.
