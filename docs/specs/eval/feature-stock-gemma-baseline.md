# Stock Gemma 4 E2B baseline on a real phone

> **Status:** in progress. **Written:** 2026-11-29. **Branch:** main.

## 1. Goal
Decide, with a measured number, whether EcoBot needs a fine-tuned model. The only earlier
zero-shot run (`data/failure_set.json`) is invalid: the local server crashed on 126 of 141
items. So nobody knows how good stock Gemma is at sorting Indian waste.

The user wants the decision made on the model we would ship (Gemma 4 **E2B**, the default per
HLD D5), on their own phone, after the safety guard, with retrieval on. The number must be
trustworthy, so the metric code that produces it gets tests first; today `EvalSummary` has
none.

**The bar (agreed in the interview).** Stock E2B is good enough, and fine-tuning is skipped,
only if all three hold on the phone run:
- accuracy ≥ 85%,
- 0 critical misses (a `hazardous` or `e_waste` item answered as `dry_waste`, `wet_waste` or
  `non_recyclable`), counted after `SafetyGuard`,
- JSON valid ≥ 98%.

**Device.** OnePlus Nord 4 (CPH2661), Snapdragon 7+ Gen 3 (SM7675), 12 GB RAM, Android 16.

## 2. End product
A text report, shared from the app's Evaluation screen and saved as
`docs/eval/runs/stock-e2b-nord4.txt`, for example:

```
recorded on: OnePlus Nord 4, adb `ro.product.model` = CPH2661   <- added by hand when saving
EcoBot on-device evaluation
model:     Gemma 4 E2B (<n>-term guardrail)
device:    this device
retrieval: on
n:         207 held-out items
accuracy        <x.x%>
unknown rate    <x.x%>
JSON valid      <x.x%>
critical misses <n>
latency p50/p95/p99  <ms> / <ms> / <ms>
```

The app has no device-info code today, and `evaluation_screen.dart:327` passes the literal
`'this device'`. One run does not justify a new dependency, so the device line is added by hand
from `adb shell getprop ro.product.model`. Diagnostics export (F12) is where reading the device
model in code belongs.

HLD D4 then states the number, `n`, device, the command, and the decision: fine-tune yes or no.

## 3. Out of scope
- **E4B.** Not measured here. HLD D5 says E4B ships only if the golden set shows it is worth
  it; that is a later spec if E2B misses the bar.
- **A low-end phone.** One device, one number. A low-RAM check is its own spec.
- **Chunked runs in the Evaluation screen.** 207 items on a Snapdragon 7+ Gen 3 is a run of
  roughly 10–15 minutes. If the phone throttles, p95 shows it, and chunking gets added then.
- **Backfilling tests for the cascade, `bundled_classifier.dart`, the database and RAG.** They
  land with the phases that rewrite that code (P1.5, P1.3, P3, P4).
- **The smoke test's network call.** `widget_test.dart` pumps the map screen, which fetches
  cartocdn tiles (it currently gets a 400). P5.4 rewrites the map screen with an offline list;
  the fix belongs there.
- **Porting the laptop's Ollama `gemma4:e2b` to the phone.** Ollama stores GGUF (Q4_K_M, the
  llama.cpp format); the app runs LiteRT-LM, which loads only `.litertlm`. There is no
  GGUF → `.litertlm` converter. Ollama is used only for the laptop proxy run (step 3).

## 4. Steps

### Step 1. Test `EvalSummary` and add the unknown rate
- [x] done

**What changes:**
- `ecobot_app/test/on_device_eval_test.dart` (new).
- `ecobot_app/lib/core/eval/on_device_eval.dart`: `EvalSummary.unknownRate` (new); add it to
  `EvalSummary.toJson` and `OnDeviceEvaluator.formatReport`.

**Logic:**
- `unknownRate` = outcomes whose `predictedCategory` is `'unknown'`, divided by `n`; 0 when
  `n == 0`. A run with no answer (`parsed == false`) is not counted here; `jsonValidity`
  already covers it.
- Tests build `EvalOutcome` lists by hand (no model, no asset) and check exact values:
  - `accuracy` and `correct` on a mixed list,
  - `isCriticalMiss`: `hazardous` → `dry_waste` is critical; `hazardous` → `unknown`,
    `e_waste` → `hazardous` and `dry_waste` → `wet_waste` are not,
  - `jsonValidity` with one unparsed outcome,
  - `unknownRate`,
  - `latencyPercentile(50)` and `(95)` on a known list, and `null` on an empty summary,
  - `macroF1` on a two-class example worked out by hand,
  - `formatReport(summary, 'Test Phone X', ...)` contains `Test Phone X` verbatim, plus `n:`,
    `unknown rate` and `critical misses`.

Reuse: none needed; `EvalSummary` and its arithmetic already exist, this only pins them.

**Done when:** `cd ecobot_app && flutter test test/on_device_eval_test.dart` passes, and the
full `flutter test` passes with 416 + the new tests.

### Step 2. Export the 207-row golden set
- [x] done

**What changes:** `scripts/eval/export_golden.py`, `ecobot_app/assets/eval/golden.jsonl`
(regenerated).

**Logic:**
- Keep every row of `data/finetuning/v2/test.jsonl` except the 5 multi-turn rows (the in-app
  runner sends one turn).
- The 30 rows with `Reference notes:` are kept as bare items: the existing `rsplit("Item:")`
  already strips the notes, and the phone does its own live retrieval.
- Delete `TARGET`, the bucket round-robin, and the docstring's 40-row and stratification
  rationale. Stratifying was needed only to keep a 40-row sample representative; the whole set
  has nothing to sample.
- Keep the printed category, confidence and question counts.

**Done when:** `python scripts/eval/export_golden.py` prints `(207 rows, held out from
test.jsonl)`, and `wc -l ecobot_app/assets/eval/golden.jsonl` prints `207`.

### Step 3. Laptop proxy run through Ollama
- [x] done

**What changes:** `scripts/eval/run_eval.py`: `ollama_backend` adds `"think": False` as a
top-level key of the `/api/chat` payload, beside `"stream"` (not inside `"options"`).

**Logic:** the laptop's `gemma4:e2b` has thinking on by default. With `num_predict: 400`
the thinking can use the whole budget and leave the answer empty, which would score as invalid
JSON. Turning thinking off matches the phone, which does not think.

This run uses no network. It is a **proxy**, not the decision: same E2B weights, but Q4_K_M
on llama.cpp instead of LiteRT-LM on the phone, and the 212 rows as trained (notes baked in,
multi-turn included). It gives an early number while the phone model waits for Wi-Fi.

**Done when:**
`venv/Scripts/python scripts/eval/run_eval.py --backend ollama --model gemma4:e2b --label stock-e2b-ollama`
prints the report with `n` = 212 and writes `docs/eval/runs/stock-e2b-ollama.metrics.json`.
Before the full run, a `--limit 3 -v` run shows non-empty `raw` in
`docs/eval/runs/<label>.predictions.jsonl`, which proves thinking no longer uses up the budget.

### Step 4. Point the app at E2B
- [ ] done

**What changes:**
- `ecobot_app/lib/core/config/app_config.dart`: `edgeModelFileName` →
  `gemma-4-E2B-it.litertlm`, `edgeModelUrl` →
  `https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm`,
  `edgeModelLabel` → `Gemma 4 E2B`. Fix the size comments at lines 26 and 41 (E2B is 2.59 GB,
  E4B 3.66 GB: the Hugging Face file sizes, checked 2026-11-29 and recorded in HANDOFF).
- `ecobot_app/lib/core/ai/model_source.dart:45-47`: same size-comment fix.
- `ecobot_app/lib/features/settings/settings_screen.dart`: three hard-coded E4B strings use
  `AppConfig.edgeModelLabel` instead: line 921 `'Gemma 4 E4B · 8B MoE (3.65 GB)'`, line 1274
  `'Download Gemma 4 E4B (3.65 GB)'`, line 1485 `'Delete the downloaded Gemma 4 E4B model?
  (~5 GB freed)'`. Sizes are dropped from these strings so they cannot go stale again.

**Logic:** the model is a config value; nothing else changes. The file reaches the phone in one
of two ways, the same 2.59 GB either way:
- in-app download on Wi-Fi, or
- download once on the laptop, then `adb push gemma-4-E2B-it.litertlm /sdcard/Download/`.
  `EdgeModelService` already scans `/sdcard/Download` for a side-loaded `.litertlm`.

**Done when:** `flutter test` passes; after `flutter run` on the Nord 4, Settings shows
"Gemma 4 E2B" and the model status is ready (seen on the phone).

### Step 5. Run the baseline on the phone (P0.2)
- [ ] done

**What changes:** `docs/eval/runs/stock-e2b-nord4.txt` (new, the shared report).

**Logic:** open the Evaluation screen, retrieval on, run all 207 items in one go with the phone
on a table, not charging. Share the report to the laptop and save it unchanged, except for the
hand-added `recorded on:` line from section 2.

**Done when:** the saved report shows the `recorded on: ... CPH2661` line, `n: 207`, accuracy,
unknown rate, JSON valid, critical misses, and p50/p95.

### Step 6. Record the decision (P0.3)
- [ ] done

**What changes:** `docs/HLD.md` D4; `docs/PLAN.md` P0.1 (212 → 207 rows, with the reason).

**Logic:** compare the phone report with the bar in section 1. Write into D4: accuracy, unknown
rate, JSON valid, critical misses, `n = 207`, device, the run file, the Ollama proxy number
beside it, and the decision. If the bar is missed, D4 lists which categories missed most
(from the report), which is what a fine-tune would target.

**Done when:** HLD D4 states the numbers, `n`, device, and "fine-tune: yes" or "fine-tune: no".

## 5. Left out on purpose
- **Macro-F1 as the bar.** With sanitary n = 7 and unknown n = 3, one item swings a class F1 by
  over 10 points. It stays in the report, not the bar.
- **Running the full 212 on the phone.** The 5 multi-turn rows need a conversation the in-app
  runner does not send.
- **A `litertlm` CLI run on the laptop.** It would need the same 2.59 GB download as the phone
  and add nothing the phone run doesn't measure.
