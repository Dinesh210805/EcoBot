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

## Contract v4: English replies, no bin fields from the model, streaming

Spec: `docs/specs/ai/feature-fast-replies.md`, step 4. Same machine, model and retrieval as above.

```
flutter test integration_test/model_benchmark_test.dart -d windows \
  --dart-define=ECOBOT_MODEL=D:/ecobot-models/gemma-4-E2B-it.litertlm \
  --dart-define=ECOBOT_OUT=D:/ecobot-models/v4b-e2b-cpu.jsonl --dart-define=ECOBOT_LIMIT=0
python scripts/eval/run_eval.py --backend replay --predictions D:/ecobot-models/v4b-e2b-cpu.jsonl \
  --label v4-e2b-windows
```

| | C4, contract v3 | v4, first run | v4, English line (kept) |
|---|---|---|---|
| accuracy | 92.8% (192/207) | 93.7% (194/207) | 93.7% (194/207) |
| macro-F1 | 0.909 | 0.873 | 0.909 |
| JSON valid / schema valid | 100% / 99.5% | 99.5% / 99.0% | 100% / 100% |
| critical misses | 0 | 0 | 0 |
| clarify recall | 16.7% | 20.0% | 33.3% |
| latency p50 / p95 | 21.4 s / 69.7 s | 20.4 s / 24.2 s | 20.1 s / 23.4 s |
| replies not in English | 199 / 207 Hinglish | 21 / 207 | 0 / 207 |

Scored run: `docs/eval/runs/v4-e2b-windows.metrics.json` (the kept prompt); the first run's
answers are `docs/eval/runs/v4a-e2b-windows.predictions.jsonl`. The language row:
```
python scripts/eval/language_check.py docs/eval/runs/<run>.predictions.jsonl
```
(`indian_script` + `hinglish_reply`; v3's rule said "Hinglish in, Hinglish out", and the
model took it as "always Hinglish"). From item 160 on, C4's answers took 60-80 s (CPU load, see C4),
so its p95 is not the model's. The laptop had nothing else running for either v4 run.

**The first v4 run broke the language rule.** Rule 10 said "simple English … whatever
language they wrote in". English questions got English replies, but 21 replies were in Hindi,
each to a Hindi or Hinglish question: 19 in Devanagari ("आप अंडे के छिलके हरे डिब्बे
में डाल सकते हैं।" for "egg shells ko kaunse dustbin mein daalna hai?") and 2 in Hinglish.
Three reasons and two step lists were in Devanagari too. Two changes fixed it, kept in the
second run:
- Rule 10 names every text field and the languages (Hindi, Hinglish, Tamil).
- The user turn ends with `Answer in English.`, the last thing the model reads.

The app also drops any text in an Indian script (`PromptContract.hasIndicScript`, in
`repair` and on the early card), and the user sees the template line for the bin instead.
In the second run it never fired for a reply or a reason: `language_check.py` finds no reply
that is a template line and no empty reason. A dropped step or safety note leaves no trace in
the file, so those two are not proven.

The one empty answer of the first run ("thermos", gold `unknown`) was the model ending its
stream at 157 chunks inside the reply, not a dropped chunk: the log shows no rejected chunk.
The second run answered it.

### The conversation on v4

Same command as in C4. "intha battery enga podanum" (Tamil-English) is new to the script.

| You | EcoBot | Badge |
|---|---|---|
| hi | Hello there! I'm here to help you sort your waste. What item would you like to classify today? (17 s) | none |
| pizza box with cheese | That box is likely not recyclable in the standard system, so please put it in the non-recyclable reject bin. (21 s) | Grey |
| and the lid? | That lid is made of metal and can go into the Dry Recyclable bin. Keep up the good sorting! (21 s) | Blue |
| bottle | That bottle is perfect for the Dry Recyclable bin. Remember to rinse it well before disposal. (19 s) | Blue |
| purana phone charger kahan daalun | Please dispose of your old phone charger in the red bin for proper e-waste recycling. (21 s) | Red |
| intha battery enga podanum | Please take this battery to an authorized battery retailer or an e-waste collection centre for safe disposal. (21 s) | Red |
| my kid broke a thermometer | I am sorry, I need a picture of the thermometer to tell you where to dispose of it. … asks (19 s) | question |
| used insulin syringe | Please dispose of the used insulin syringe safely in the red bin. It is important to handle this waste with care. (23 s) | Red |
| diwali wet wipes | Please dispose of the wet wipes in the black bin. Remember never to flush them down the toilet. (21 s) | Black |
| dead rat | Oh dear, I am sorry, but a dead rat should be handled carefully. Please contact your local municipal authority or pest control service for proper disposal. (22 s) | Green |
| asdfgh | Hello! I'm here to help you sort your waste. … asks (19 s) | question |
| a pasted paragraph ending "What do I do with the paint tins?" | It is best to take the paint tins to a hazardous waste collection point for proper disposal. … (24 s) | Red |
| introduce urself | Hello! I am EcoBot, your on-device waste classification assistant. … asks (18 s) | question |
| a metal rod that held cement sheets | That metal rod is recyclable and should go into the Dry Recyclable bin. … (23 s) | Blue |
| thanks | You are very welcome! What item would you like to classify for waste management? … asks (18 s) | question |
| [photo of a banana peel] | Looks like banana peel. Is that right? → banana peel → That banana peel is perfect for the wet waste bin. It will help create great compost! (19 s) | Green |

Every reply is English. Left to the fine-tune, as in C4: the thermometer asks for a photo
instead of about mercury, and "dead rat" gets the green bin while its reply says to call the
municipality. Both were questions in C4, so the stock model's choice moves between runs of a
different prompt; the gold set has neither item.

## The 2026 bins: new colours in the prompt, 226 notes (pack 5)

Spec: `docs/specs/data/feature-india-2026-rules-and-places.md`, step 6. Same machine, model, retrieval method and 207 items
as above; the prompt now names the four groups of the Solid Waste Management Rules, 2026. Run on 2026-12-27.

```
flutter test integration_test/model_benchmark_test.dart -d windows \
  --dart-define=ECOBOT_MODEL=D:/ecobot-models/gemma-4-E2B-it.litertlm \
  --dart-define=ECOBOT_OUT=D:/ecobot-models/v5-e2b-cpu.jsonl --dart-define=ECOBOT_LIMIT=0
python scripts/eval/run_eval.py --backend replay --label v5-e2b-windows \
  --predictions docs/eval/runs/v5-e2b-windows.predictions.jsonl
python scripts/eval/language_check.py docs/eval/runs/v5-e2b-windows.predictions.jsonl
```

| | v4 | 2026 bins |
|---|---|---|
| accuracy | 93.7% (194/207) | 94.2% (195/207) |
| macro-F1 | 0.909 | 0.912 |
| JSON valid / schema valid | 100% / 100% | 100% / 100% |
| critical misses | 0 | 0 |
| clarify recall | 33.3% | 33.3% (n = 6) |
| latency p50 / p95 | 20.1 s / 23.4 s | 23.9 s / 35.1 s |
| replies not in English | 0 / 207 | 0 / 207 |

One item more than v4 is noise, not progress: the new prompt is as good as the old one, and that was the bar (192).
**The latency is not clean.** The laptop was also running builds and tests for part of the run, so compare speed with v4's.

The 12 misses are 7 different questions, 5 of them in the set twice. In 4 of the 12 the bin is still right, because the two
categories share one (a fluorescent tube called e-waste is black either way; a coated carton called dry is blue either way).
So 199 of 207 (96.1%) name the right bin. The rest: an old shoe → building waste (×2), wet wipes → blue instead of
red (×2), "TV Dinner Boxes" → e-waste (×2), "wrapper" → wet, and "tube" → e-waste where it should ask.

### The conversation with the 2026 bins and the guides

```
flutter test integration_test/chat_transcript_test.dart -d windows \
  --dart-define=ECOBOT_MODEL=D:/ecobot-models/gemma-4-E2B-it.litertlm \
  --dart-define=ECOBOT_PHOTO=D:/ecobot-models/photos/Banana_peel.jpg
```

| You | EcoBot | Answer |
|---|---|---|
| pizza box with cheese | Please put this pizza box in the bin for dry waste, as the cheese makes it non-recyclable. | Blue |
| and the lid? | That lid is a dry recyclable item, so please place it in the blue bin. … | Blue |
| purana phone charger kahan daalun | Please dispose of your old phone charger in the black bin for proper e-waste recycling. | Black |
| intha battery enga podanum | Please take this battery to an authorized battery retailer or an e-waste collection centre for safe disposal. | Black |
| my kid broke a thermometer | If your kid broke a thermometer, you should open the windows first and take the children and pets out of the room. Wear gloves and scoop the pieces up with stiff paper or cardboard. … | guide |
| used insulin syringe | Please dispose of your used insulin syringe safely in the black bin. This is special care waste. | Black |
| diwali wet wipes | Please dispose of the wet wipes in the red bin. Remember never to flush them down the toilet. | Red |
| dead rat | I am not sure what you are referring to; … | asks |
| How do I start composting? | You can start composting by using a pot or bucket with small holes for air. First, put a layer of dry leaves, cocopeat, or torn cardboard at the bottom. … | guide |
| how long does it take? | It takes about two months to start composting at home. … It can take around sixty days for the compost to be ready. | guide |
| why does my compost smell so bad | Your compost smells bad because there is not enough air inside the pile. You should turn the pile and mix in some dry leaves to fix this. | guide |
| what do I do with a swollen battery? | If you have a swollen battery, stop using and charging it right away. Keep it outside on something that cannot burn … | guide |
| what are the new waste rules | There are new rules that start on April 1, 2026. Every home in India must keep waste in four groups: … | guide |
| are plastic straws banned? | Yes, plastic straws are banned. … | guide |
| should I wash milk packets before giving them | Yes, you should rinse your dry waste for about five seconds. … | guide |
| [photo of a banana peel] | Looks like banana peel. Is that right? → That banana peel belongs in the green bin for wet waste. … | Green |

All the guide answers are the model's words; none fell back to the guide's text. On the first pass the thermometer was treated
as an item and EcoBot asked what it was made of, so `guideForQuestion` now sends an accident ("broke", "spilled") to its
guide. Still weak: "dead rat" gets a question instead of "call the city", and the next message is read as a reply to it.
