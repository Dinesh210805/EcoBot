# Model Card — EcoBot waste classifier

Following the [Model Cards for Model Reporting](https://arxiv.org/abs/1810.03993) structure.

> **Status: not yet trained.** This card documents the system as designed and the components that
> are measured today. Sections marked ⬜ are filled by running the notebook. Nothing here reports a
> number that has not been produced by a command in this repository.

---

## Model details

| | |
|---|---|
| **Developed by** | Dinesh Kumar C |
| **Model type** | Instruction-tuned decoder LLM, LoRA fine-tune, structured-JSON output |
| **Base model** | `google/gemma-4-E4B-it` (alternate: `E2B-it`) |
| **Fine-tuning** | QLoRA, r=32, α=32, dropout=0, `all-linear`; language layers only, vision tower frozen |
| **Training compute** | 1× T4 (free Colab), fp16, `max_seq_len` 1024, 3 epochs |
| **Deployment format** | `.litertlm` (LiteRT-LM), 4-bit quantised, runs on-device via `flutter_gemma` |
| **On-device footprint** | E4B ≈ 2.5 GB · E2B ≈ 1.1 GB |
| **Licence** | Inherits [Gemma Terms of Use](https://ai.google.dev/gemma/terms) |
| **Repo** | `fine_tuning/ecobot_gemma4_unsloth.ipynb`, `scripts/finetune/` |

### Why a fine-tune at all

Gemma 4 already knows that acrylic is PMMA and that a banana peel composts. Teaching it waste facts
would waste a training run. The fine-tune targets **behaviour** the base model does not have:

1. One JSON object, schema-exact, no prose or markdown fences.
2. Indian CPCB bin colours (the base model defaults to US/EU conventions).
3. **Refusing to guess** on ambiguous items and asking exactly one question instead.
4. Calibrated `confidence` on items that are empirically confusable.
5. Using retrieved RAG passages when relevant and **ignoring them when not**.
6. Indian and Hinglish waste vocabulary — *raddi*, *gattha*, *kulhad*, *thermocol*.

---

## Intended use

**Primary use.** Suggesting the correct municipal waste stream for a household item in India, with
preparation steps and a bin colour, fully offline on a phone.

**Users.** Indian household users segregating waste under ULB dry/wet/hazardous rules.

**Out of scope.**

- **Not** industrial, biomedical, or regulated-waste classification. Hospital sharps, laboratory
  reagents, and industrial effluent are governed by separate rules this model does not encode.
- **Not** a substitute for local municipal guidance. Bin colours and collection rules vary by ULB;
  the model encodes the CPCB national convention.
- **Not** a safety authority for hazardous materials. It routes items toward the correct facility;
  it does not advise on spills, exposure, or handling injuries.
- **Not** validated outside India. Training data is India-weighted by design.

---

## Factors

| Factor | Handling |
|---|---|
| **Language** | English + Hinglish/transliterated Hindi. 15 vernacular terms explicitly in training. Other Indian languages rely on Gemma 4's multilingual base and are **unevaluated**. |
| **Input phrasing** | Trained on 4 phrasings per ambiguous item plus a paraphrase bank with real typos ("plastik", "kisko dena hai"). |
| **Item ambiguity** | Explicit `unknown` category + `clarification_question`. |
| **Region** | Indian municipal practice. Bin colours will be wrong for other jurisdictions. |
| **Device class** | E2B targets mid-range Android; E4B needs a flagship. Latency varies with thermal state. |

---

## Metrics

Defined once in `scripts/eval/metrics.py`, mirrored in `lib/core/eval/on_device_eval.dart`.

| Metric | Why this one |
|---|---|
| **macro-F1** | Headline. Test split is 38 dry_waste vs 7 sanitary; accuracy alone flatters majority-class bias. |
| **critical misses** | hazardous/e-waste → general stream. **Counted, never averaged** — a percentage hides the event. |
| conservative errors | recyclable → hazardous. Wasteful, not dangerous. Tracked separately because the costs differ. |
| JSON / schema validity | The app hard-fails on unparseable output. |
| reliability table | Observed accuracy per stated confidence. Used instead of ECE — three ordinal levels are not probabilities. |
| clarify recall | Did it ask when it should have? |
| false confidence | Claimed `high` when gold was not. The dangerous direction. |
| latency p50/p95/p99 | On-device only. |

---

## Evaluation data

- **Source:** `data/finetuning/v2/test.jsonl` — 212 rows, group-split on normalised item name so
  no item name appears in both train and test.
- **Golden subset:** 40 rows (`assets/eval/golden.jsonl`), stratified across all 8 categories and
  all 3 confidence levels, for on-device runs.
- **Provenance:** Earth911 + CPCB scrapes, distilled into structured records, plus curated
  India-specific entries and 130 recorded misclassifications from an earlier model.

---

## Training data

**2060 rows** → 1679 train / 169 val / 212 test.

| family | rows | purpose |
|---|---|---|
| knowledge | ~1150 | item → category, repaired onto the canonical schema |
| RAG-grounded | 348 | context-present rows, incl. **distractor-only** so the model learns to ignore bad retrieval |
| correction | 128 | recorded misclassifications, trained at `medium` confidence for calibration |
| ambiguity | 97 | 15 items × 4 phrasings + resolved follow-up turns |
| vernacular | 15 | Hinglish anchoring |
| out-of-scope | 10 | non-waste input → `unknown` + redirect |

### Known data limitations

- **Class imbalance persists.** dry_waste ~334 vs sanitary ~68 in train (~5:1) after capping.
  Further balancing would mean discarding real data.
- **Synthetic paraphrases.** The augmentation bank was LLM-generated, not collected from users.
- **Two rows are known-mislabelled**, found by the guardrail audit (a charger labelled
  `dry_waste`). Documented in `docs/eval/guardrail_audit.json`, not yet corrected.
- **English-dominant.** Hinglish coverage is 15 terms, not a corpus.

---

## Quantitative analyses

### Measured today ✅

| Component | Result |
|---|---|
| Guardrail precision | 96.6% e-waste · 99.2% hazardous · 100% sanitary |
| Guardrail recall | 55.2% overall (of 777 gold hazard rows) |
| Costly false positives | 4 / 2060 = **0.19%** |
| Retrieval floor (BM25, leak-free alias ablation) | recall@3 **53.9%**, MRR 0.479 |
| Safety property tests | **835** (443 Python + 392 Dart) |

### ⬜ Awaiting the fine-tune

macro-F1, accuracy, JSON validity, critical misses, calibration monotonicity, clarify recall,
false-confidence rate — see [EVALUATION.md §4](EVALUATION.md) for the table and the commands.

---

## Ethical considerations

**Harm from a wrong answer is asymmetric.** Telling someone to put paper in the wrong bin wastes a
little material. Telling them to put a lithium cell in dry recycling can start a fire at a sorting
facility, where the people at risk are informal waste workers — a population with little recourse
and no say in this system's design.

That asymmetry drives three concrete decisions:

1. **`unknown` is a first-class answer.** The previous cascade defaulted every failure — offline,
   no provider, parse error — to `dry_waste`/blue. It told users holding unidentified batteries to
   use household recycling. An unknown item now looks unknown and asks a question.
2. **A deterministic guardrail sits after the model**, monotone toward caution, verified by 835
   property tests. Statistical systems get things wrong; the response to a known-asymmetric cost is
   a rule, not more training data.
3. **Interventions are disclosed.** `ClassificationResult.safetyOverride` surfaces in the UI. An
   override the user cannot see is one they cannot correct.

**Privacy.** Classification is fully on-device: no item text, image, or location leaves the phone.
Cloud providers and web search are opt-in, off by default, and require a user-supplied key.

**Environmental cost.** One QLoRA run on one T4. Inference is on-device, so per-classification
energy is the user's battery rather than a datacentre — the main reason the project moved off
hosted APIs.

---

## Caveats and recommendations

- **Do not ship without running the eval.** The notebook scores the base model *before* training;
  if stock Gemma 4 already meets the bar, skip the fine-tune.
- **Benchmark E2B before committing to E4B.** 2.5 GB vs 1.1 GB decides whether mid-range users can
  install at all. Bigger is not obviously better here.
- **Re-run the guardrail audit after any lexicon change.** Published precision/recall describes the
  shipped app only because the Dart copy is generated, not hand-written.
- **Quote numbers with n and device.** "macro-F1 0.81 on 40 held-out items, Pixel 7a, p95 3.1 s" —
  never a bare percentage.
- **Recheck bin colours against the target ULB.** The model encodes the CPCB national convention;
  municipalities vary.
