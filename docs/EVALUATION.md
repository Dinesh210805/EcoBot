# EcoBot — Evaluation & Safety

> **Status of the numbers below.** Everything marked ✅ is measured and reproducible today by
> running the command shown. The model-accuracy table is **empty on purpose**: the fine-tune has
> not been trained yet, and a placeholder number in an evaluation document is worse than a blank.
> Each empty cell has the command that fills it.

---

## 1. What is measured, and where

Three layers are evaluated independently, because they fail independently.

| Layer | Question it answers | Measured by | Needs a model? |
|---|---|---|---|
| **Safety guardrail** | If the model is wrong about a battery, does anything catch it? | `scripts/eval/audit_guardrail.py` | ✅ no |
| **Retrieval (RAG)** | Does the right knowledge-base passage reach the prompt? | `scripts/eval/retrieval_eval.py` | ✅ no |
| **Classification** | Is the answer right, well-formed, and honestly calibrated? | `scripts/eval/run_eval.py` | yes |
| **On-device reality** | What does it cost on an actual phone? | Evaluation tab in the app | yes + device |

A deliberate split: the offline harness owns **accuracy**, the in-app screen owns **latency,
thermal behaviour and quantisation loss** — the things no laptop can tell you. Both compute
metrics from the same definitions (`scripts/eval/metrics.py` and `lib/core/eval/on_device_eval.dart`
mirror each other), so where they disagree it is the model or the quantisation talking, never the
arithmetic.

---

## 2. Safety guardrail ✅ measured

```bash
python -m pytest scripts/eval/test_safety.py -q   # 443 property tests
python scripts/eval/audit_guardrail.py            # precision / recall vs gold
```

A 4-bit-quantised 4B model **will** occasionally get a battery wrong. That is a statistical
certainty, not a bug to train away. The cost is asymmetric — a lithium cell in a recycling bale
starts fires at the sorting facility — so the response is a deterministic check, not more data.

### The invariant

> **The guardrail may only move an answer toward caution.**
> It can promote `dry_waste` → `hazardous`. It can never demote `hazardous` → `dry_waste`, never
> set `recyclable: true`, and never raise confidence.

Asserted as a property over the **entire lexicon × every category**, on both sides:

| Suite | Tests |
|---|---|
| `scripts/eval/test_safety.py` (Python) | **443** |
| `ecobot_app/test/safety_guard_test.dart` (Dart) | **392** |

Both sides are generated from one source (`scripts/finetune/safety.py` →
`emit_dart_safety.py` → `safety_guard.dart`), so the measured artefact and the shipped artefact
cannot drift. The Dart suite pins the term count (133) so a hand-edit fails the build.

### Measured against 2060 gold-labelled rows

**Recall** — dangerous items the lexicon can rescue when the model errs:

| family | caught | gold n | recall |
|---|---|---|---|
| e_waste | 162 | 301 | 53.8% |
| hazardous | 231 | 394 | 58.6% |
| sanitary | 36 | 82 | 43.9% |
| **overall** | **429** | **777** | **55.2%** |

**Precision** — of what it flags, how much belongs there:

| family | precision |
|---|---|
| e_waste | 96.6% |
| hazardous | 99.2% |
| sanitary | 100.0% |

**Costly false positives** (clean waste diverted to a hazardous route): **4 / 2060 = 0.19%**

### How to read this

55% recall is not a weakness — it is the design. The guardrail is a **net under** the model, not a
replacement for it; the model handles the long tail, and the lexicon is tuned for *precision*
because a false positive costs a wasted trip and user trust. Ambiguous single words are
deliberately excluded: `cell` is a battery, a spreadsheet cell and biology; `monitor` is also a
verb. Only disambiguated phrases (`pencil cell`, `monitor screen`) are in the lexicon.

### Two findings the audit produced

1. **A lexicon bug.** A bare `needle` term matched *"pine needles and branches from the Christmas
   tree"* — garden waste routed to the sanitary bin. Fixed by requiring medical context
   (`syringe|injection|insulin|hypodermic needle`); sanitary precision went 97.2% → 100%.
2. **Mislabelled training data.** At 96–99% precision, a rule disagreeing with a gold label is
   evidence about the *label*. Two rows flagged: *"my old metal charger"* is labelled `dry_waste`,
   but a charger contains a circuit, which contradicts system-prompt rule 3. The safety layer
   doubles as a free label auditor.

---

## 3. Retrieval ✅ measured

```bash
python scripts/eval/retrieval_eval.py
```

The app retrieves with EmbeddingGemma-300M, which cannot run in CI. This scores a **BM25 lexical
baseline** over the same 226 documents and the same 597 queries. It is a **floor, not a result**:
a neural retriever that does not beat BM25 is not earning the ~180 MB it costs to ship.

| metric | overall | alias-only |
|---|---|---|
| recall@1 | 88.4% | 87.7% |
| recall@3 | 98.3% | 98.2% |
| recall@5 | 99.2% | 99.1% |
| MRR | 0.933 | — |

**Those alias numbers are contaminated, and the run says so.** The indexed document text contains
`(also raddi, purana akhbaar)`, so an alias query string-matches the very document it should
retrieve. That measures a leak I introduced, not vocabulary mismatch. Re-indexing with the alias
line stripped gives the honest floor:

### Leak-free ablation — alias queries, alias text removed from the index

| metric | value |
|---|---|
| recall@1 | **37.5%** |
| recall@3 | **53.9%** |
| recall@5 | 61.4% |
| MRR | 0.479 |

**This is the number that matters.** Lexical retrieval solves roughly half of vocabulary-mismatch
queries — "raddi" → newspaper, "PMMA" → acrylic. The 44-point gap between 98.2% (leaked) and 53.9%
(honest) at k=3 is the space a semantic retriever has to earn its footprint in.

The in-app **retrieval ablation toggle** closes the loop: run the golden set with retrieval on and
off, and the accuracy delta is what RAG contributes end-to-end, measured rather than assumed.

---

## 4. Classification accuracy ⬜ awaiting the fine-tune

```bash
# Baseline — stock Gemma 4, fully local
python scripts/eval/run_eval.py --backend ollama --model gemma4:e4b --label baseline

# After fine-tuning, against the exported artefact (closest to on-device)
python scripts/eval/run_eval.py --backend litertlm --model model.litertlm --label tuned

# Re-score an old run after a metric change — no inference cost
python scripts/eval/run_eval.py --backend replay \
    --predictions docs/eval/runs/baseline.predictions.jsonl --label baseline-rescored
```

Test split: **212 held-out rows**, group-split on normalised item name so no item straddles train
and test.

| metric | stock Gemma 4 | fine-tuned | why it is here |
|---|---|---|---|
| macro-F1 | | | **headline.** Test split is 38 dry_waste vs 7 sanitary; accuracy alone flatters majority-class bias |
| accuracy | | | |
| JSON parseable | | | the app hard-fails below this |
| schema-valid | | | enums in range, bin colour consistent with category |
| **critical misses** | | | hazardous/e-waste → general stream. **Counted, never averaged** — "0.9%" hides that it happened |
| conservative errors | | | recyclable → hazardous. Wasteful, not dangerous. Tracked separately |
| clarify recall | | | asked a question where the gold answer asks one |
| false confidence | | | claimed `high` when gold was not. The dangerous direction |
| calibration monotonic | | | does accuracy fall as stated confidence falls? |

Every run writes `docs/eval/runs/<label>.predictions.jsonl` so a scoring change can be replayed
over old runs without paying for inference twice.

### On calibration — why a reliability table, not ECE

The model emits three ordinal confidence levels, not probabilities. Expected Calibration Error over
three bins, one of which holds ~90% of the mass, is close to meaningless. The useful property is
**monotonicity**: observed accuracy must fall strictly as stated confidence falls —
`acc(high) ≥ acc(medium) ≥ acc(low)` — and the harness reports the per-level counts so the reader
can see how much mass each level carries.

*(No numbers are shown here because no model has been evaluated yet. `run_eval.py` prints this
table and `metrics.is_monotonic` returns the verdict.)*

That property is what justifies the app's behaviour. `ClassificationService` treats a low-confidence
answer as a prompt to ask a question rather than as advice — which is only correct if accuracy
really does fall as stated confidence falls. If the table came back flat, the clarification
behaviour would be discarding correct answers for nothing, and the eval says so explicitly.

---

## 5. On-device evaluation ⬜ awaiting a device run

**Evaluation tab → Run evaluation.**

40 held-out items from `test.jsonl`, stratified so all 8 categories and all 3 confidence levels
appear (`python scripts/eval/export_golden.py`). Why 40 and not 212: at a few seconds per item on a
phone, 212 rows is a ten-minute run that thermally throttles — and throttling would corrupt the
very latency numbers the screen exists to measure.

Reported: macro-F1 · accuracy · JSON validity · schema validity · **critical misses** · guardrail
overrides · latency p50/p95/p99 · process RSS · reliability table + monotonicity · clarify recall ·
false confidence · retrieval coverage. Per-item misses are listed, not just a headline — an eval
screen that reports only a score is a scoreboard, not a diagnostic.

The evaluator calls `GemmaService.classify` and `SafetyGuard.guard` — **the same code path the
Classify tab uses**. An evaluator with its own prompt-building or parsing would measure a system
that is not the one shipped, which is the most common way an impressive-looking eval ends up
meaningless.

Quote results as: *"macro-F1 0.81 on 40 held-out items, Pixel 7a, p95 3.1 s"* — never a bare
percentage with no n and no device.

---

## 6. Dataset ✅ measured

```bash
python scripts/finetune/build_dataset.py
```

**2060 rows** → train 1679 / val 169 / test 212.

| property | value |
|---|---|
| split method | group-split on normalised item name (no item straddles splits) |
| categories | all 8 present in every split |
| confidence levels | all 3 present in every split |
| clarify rows | 59 train / 5 val / 6 test |
| RAG-grounded rows | 244 train / 25 val / 30 test |
| multi-turn rows | 28 train / 4 val / 5 test |

Behaviour rows are **stratified into val and test** deliberately: the first build put all of them
in train by chance, producing an eval that structurally could not measure the headline behaviour.

### What the v1 audit found

| defect | v2 |
|---|---|
| `confidence: "high"` on **all 972** rows | 3 levels; `medium` on historically-confusable items |
| **zero** `clarification_question` examples | 97 ambiguity rows (15 items × 4 phrasings) + resolved follow-ups |
| 395 inconsistent `bin_label`s for one category | all re-derived from the canonical table |
| `failure_set.json` (130 real misclassifications) unused | folded in as calibration data; supersedes the v1 row that got them wrong |
| no RAG-shaped rows | 348, including **distractor-only** rows so the model learns to ignore bad retrieval |
| 5 test items leaked into train | 0 |
| dry_waste 299 vs sanitary 30 | capped at 1.2× median; behaviour rows exempt |

---

## 7. Test suite ✅ measured

```bash
python -m pytest scripts/eval/test_safety.py -q     # 443
cd ecobot_app && flutter test                        # 411
```

| suite | count | what it protects |
|---|---|---|
| Python safety properties | 443 | guardrail monotonicity, lexicon hygiene |
| Dart safety properties | 392 | same invariant, in the shipped implementation |
| Dart contract tests | 18 | prompt parity, JSON repair, `unknown` never becomes a bin |
| Dart widget/smoke | 1 | app boots |
| **total** | **854** | |

Two generators self-verify rather than trusting review:
`emit_dart_contract.py` parses its own emitted Dart back and asserts the system prompt is
byte-identical to the Python one; `emit_dart_safety.py` asserts the lexicon term count survives.

---

## 8. Reproducing everything

```bash
# Deterministic — no model, no API key, no GPU. Runs in seconds.
python scripts/finetune/build_dataset.py
python -m pytest scripts/eval/test_safety.py -q
python scripts/eval/audit_guardrail.py
python scripts/eval/retrieval_eval.py
python scripts/eval/export_golden.py
cd ecobot_app && flutter test

# Needs a model
python scripts/eval/run_eval.py --backend ollama --model gemma4:e4b --label baseline
```

Machine-readable outputs land in `docs/eval/`:
`guardrail_audit.json`, `retrieval_baseline.json`, `runs/<label>.metrics.json`.

---

## 9. Known limits — stated, not hidden

- **No model accuracy numbers yet.** Nothing in this document claims the classifier is good; it
  claims the *scaffolding to find out* is in place and the safety layer is measured.
- **Guardrail recall is 55%.** By design (precision-tuned), but it means ~45% of hazardous items
  depend entirely on the model being right.
- **Retrieval is measured lexically, not neurally.** EmbeddingGemma's actual recall is unmeasured
  until it runs on a device; only the floor it must beat is established.
- **The golden set is 40 rows.** Small. Adequate for latency and for catching gross regressions;
  not adequate for fine-grained per-class accuracy — that is the 212-row offline split's job.
- **Image and voice paths are unevaluated.** Image classification still routes to a cloud provider;
  Gemma 4's native vision and audio are not wired up yet.
- **Single-device latency.** p50/p95 from one phone is one data point, not a distribution across
  the Android fleet.
