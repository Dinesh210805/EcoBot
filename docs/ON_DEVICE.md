# EcoBot on-device architecture

Status: **the pipeline is wired and green; the fine-tuned model has not been trained yet.**
The app currently downloads Google's stock `gemma-4-E4B-it.litertlm`. Everything else — RAG,
prompt contract, cascade — is in place and works with the stock model.

> Note: `CLAUDE.md` still describes the earlier FastAPI + ChromaDB + Ollama + Llama-3 server
> architecture. That backend still exists in `backend/`, but it is no longer the direction.
> This document describes what the Flutter app actually does.

---

## The stack

| Concern | Was | Now |
|---|---|---|
| Classifier | Llama-3 8B via Ollama / Groq | Gemma 4 E4B via LiteRT-LM, on device |
| Vision | LLaMA 4 Scout on Groq | Cloud, for now — Gemma 4 E2B/E4B accept images natively, not yet wired |
| Voice | Gemini 2.0 Flash | Gemma 4 accepts audio natively — not yet wired |
| RAG store | ChromaDB (server) | EmbeddingGemma-300M + sqlite-vec, on device |
| Embeddings | all-MiniLM-L6-v2 (server) | EmbeddingGemma-300M, 768-dim, on device |
| Unknown items | Exa.ai web search | Ask the user a specific question. Web search is opt-in |

Runtime packages: `flutter_gemma` + `flutter_gemma_litertlm` (FFI over Google's LiteRT-LM C++
engine, GPU/NPU delegated), `flutter_gemma_embeddings`, `flutter_gemma_rag_sqlite`.

**This required Flutter ≥ 3.44 / Dart ≥ 3.12.** The project was on 3.41.7 and the whole
`flutter_gemma` family refuses to resolve below that. The SDK has been upgraded.

---

## The prompt contract — read this before changing any prompt

The previous fine-tune failed because the training prompt and the inference prompt were written
separately and drifted. The model ended up echoing its own system prompt instead of answering.

There is now exactly **one** source of truth: [`scripts/finetune/schema.py`](../scripts/finetune/schema.py).

```
schema.py  ──► build_dataset.py     ──► data/finetuning/v2/*.jsonl   (what the model trains on)
           ──► emit_dart_contract.py ──► lib/core/ai/prompt_contract.dart  (what the app sends)
           ──► make_notebook.py      ──► fine_tuning/*.ipynb          (what grades the model)
```

`emit_dart_contract.py` parses its own generated Dart back and asserts the system prompt is
byte-identical to the Python one. It will refuse to write a drifted file.

**To change the prompt:**

```bash
# 1. edit scripts/finetune/schema.py
python scripts/finetune/emit_dart_contract.py   # regenerate Dart, verifies parity
python scripts/finetune/build_dataset.py        # a prompt change invalidates the corpus
python scripts/finetune/make_notebook.py
# 2. retrain — an old model against a new prompt is off-distribution
```

Gemma has no `system` role: its chat template folds system content into the first user turn
separated by exactly `\n\n`. `PromptContract.singleTurnPrompt` reproduces that. Cell 5 of the
notebook prints the exact rendered training string — diff against it if quality looks off.

---

## Schema v2

Two changes from v1, both load-bearing:

1. **`clarification_question`** (`string | null`) — one specific question when the item cannot be
   routed confidently.
2. **`category: "unknown"`** — an eighth category with no bin colour.

Why: the old cascade defaulted *every* dead end — offline, no provider, parse failure, Exa miss —
to `category: 'dry_waste'`, `binColor: 'blue'`. It told users holding an unidentified battery or
medicine bottle to put it in household recycling. Unknown now looks unknown.

`PromptContract.repair()` re-derives `bin_color`/`bin_label` from `category` on every answer and
never trusts what the model emitted. See `test/prompt_contract_test.dart`.

---

## The corpus

`python scripts/finetune/build_dataset.py` → `data/finetuning/v2/{train,val,test}.jsonl` (~2060 rows).

What the v1 audit found, and what v2 does about it:

| v1 defect | v2 |
|---|---|
| `confidence: "high"` on **all 972** rows | 3-level distribution; `medium` on historically-confusable items |
| **Zero** `clarification_question` examples | 97 ambiguity rows across 15 items × 4 phrasings, plus resolved follow-ups |
| 395 inconsistent `bin_label` values for the same category | all re-derived from the canonical table |
| `data/failure_set.json` (130 recorded misclassifications) unused | folded in as calibration data, and it supersedes the v1 row that got them wrong |
| No RAG-shaped rows | 348 grounded rows, including distractor-only rows so the model learns to *ignore* bad retrieval |
| 5 test items leaked into train | group-split on normalised item name |
| dry_waste 299 vs sanitary 30 | capped at 1.2× median, behaviour rows exempt |
| No vernacular, no out-of-scope | 15 Hinglish terms, 10 out-of-scope redirects |

Behaviour rows are stratified into val **and** test — the first build put all of them in train,
producing an eval that structurally could not measure the headline behaviour.

---

## Training and export

`fine_tuning/ecobot_gemma4_unsloth.ipynb` (regenerate with `make_notebook.py`).

Free Colab T4, fp16 only. Two guard cells that must not be skipped:
- **Cell 5** asserts the training string starts with the inference string.
- The `train_on_responses_only` cell asserts the loss mask decodes to JSON only.

Baseline eval runs **before** `get_peft_model`. If stock Gemma 4 already scores well on the
schema, skip the training run.

Export path — note there is **no runtime LoRA slot** in the published `.litertlm` exports, so the
adapter must be merged and you host the whole artifact:

```
LoRA → push adapter to HF → merge_and_unload → push merged
     → litert-torch export_hf --externalize_embedder
     → litert-lm run  (smoke test on CPU)
     → upload .litertlm → repoint AppConfig.edgeModelUrl
```

### E4B vs E2B — decide with numbers, not defaults

|  | on-device size | Colab T4 |
|---|---|---|
| E4B | ~2.5 GB | tight; may OOM at LoRA |
| E2B | ~1.1 GB | comfortable |

For mid-range Indian Android phones — EcoBot's actual target — **E2B is probably the better
product decision**. A 2.5 GB download plus E4B's RAM headroom excludes a lot of users.
Flip `MODEL_ID` in the notebook's config cell; nothing else changes.

---

## Runtime flow

`bootstrapOnDeviceAi()` in `lib/providers.dart`, fired unawaited from `main.dart`:

1. `FlutterGemma.initialize` — LiteRT-LM engine, embedding backend, sqlite vector store
2. `installEmbedder()` — EmbeddingGemma-300M (~180 MB). **Must precede the seed**, or every
   `addDocument` fails and the index ends up silently empty
3. `KnowledgeBase.seed()` — embeds `assets/data/*.json` (~226 docs), version-gated
4. `loadFromFile()` — the `.litertlm`, if downloaded

Each stage degrades independently. No model → cascade still runs on SQLite + bundled tiers.

### Cascade (`ClassificationService`)

1. SQLite exact lookup — sub-ms, curated
2. Bundled keyword table — ships in the binary, works before any download
3. **On-device Gemma 4 + RAG** — the real classifier
4. Cloud provider — only if configured *and* online
5. Web search — **opt-in, off by default**
6. `unknown` + one specific question

A low-confidence answer carrying a clarification question is a **success**, not a failure — it is
returned, not passed down the cascade. That is what the fine-tune exists to produce.

### Why Exa is demoted rather than replaced

Free keyless search APIs are weak (DDG scraping breaks constantly); the good ones need a key and a
monthly quota, which defeats "completely on device". With a hardened model plus local RAG, an
unresolved item is rare — and when it happens, a targeted question is a better answer than a
scraped snippet the user has to interpret. Web search also leaks the query off-device.

`ExaSearch` is kept and enables itself only when a key is present. Its result is attached as
*evidence* on an `unknown` answer; it never invents a bin colour from a page it did not understand.

---

## Safety layer

A second, independent layer sits after `PromptContract.repair`:

| layer | enforces | file |
|---|---|---|
| `PromptContract.repair` | **internal consistency** — bin colour matches category, enums in range | `prompt_contract.dart` (generated) |
| `SafetyGuard.guard` | **external safety** — a lithium cell is e-waste however confidently the model called it plastic | `safety_guard.dart` (generated) |

`repair` cannot catch the dangerous case: `dry_waste` + blue bin is perfectly self-consistent and
completely wrong for a battery.

**Invariant: the guardrail may only move an answer toward caution.** Verified by 835 property tests
(443 Python, 392 Dart) across the whole lexicon × every category. Measured precision 96.6–100%,
recall 55.2%, costly false positives 0.19% — see [EVALUATION.md](EVALUATION.md).

Applied at **one choke point** — `ClassificationService.classify` — not inside each classifier, so
no tier (SQLite, bundled table, on-device model, cloud) can bypass it.

```bash
python -m pytest scripts/eval/test_safety.py -q   # 443 property tests
python scripts/eval/audit_guardrail.py            # precision / recall vs gold
python scripts/finetune/emit_dart_safety.py       # regenerate the Dart copy
```

## Feature triage

Five features were removed because they presented fabricated data as real, which is worse than
absent in an app whose claim is measured, honest output:

| removed | why |
|---|---|
| Grove, My Page | badge counts, "community forest", challenge progress — all cosmetic |
| Collection calendar | hardcoded `defaultSchedule` shown as a real ward timetable |
| Complaints | logged to a local table nothing read; no civic backend exists |
| Scrap rates | hardcoded `defaultRates` displayed as live market prices |
| Facilities screen | duplicate of the map, orphaned once My Page went |

Navigation is now **Classify · Facilities · Evaluation · History**, Settings in the app bar.
Evaluation takes a first-class slot rather than hiding in Settings: measuring the model on the
device it runs on is the product.

The `complaints`, `gamification` and `collection_schedule` SQLite tables are deliberately left in
place — an unused table costs nothing, a migration is a new failure mode.

## Model source: bundled or downloaded

This is a **sideloaded personal build**, not a Play Store app, so a large APK is fine and no store
size limit applies.

`AppConfig.modelSource` defaults to **`auto`**, which needs no decision:

| build | behaviour |
|---|---|
| `assets/model/ecobot.litertlm` present | ships inside the APK; offline from first launch, no Hugging Face account |
| asset absent | downloads on first use, or picks up a side-loaded file |

Same source tree, both outcomes — only whether the file exists. `bundledAsset` and `download` force
one or the other.

**To ship the model inside the app:**

```bash
cp path/to/ecobot.litertlm ecobot_app/assets/model/
flutter build apk --release --split-per-abi
```

One constraint worth knowing: **storage is ~2× the model.** LiteRT-LM memory-maps the file, so it
needs a real filesystem path; Flutter assets are compressed inside the APK and `rootBundle`
materialises them in memory. The asset is therefore streamed to disk in 8 MB chunks on first
launch — and the APK's copy cannot be freed. E2B (1.1 GB) → ~2.2 GB. E4B (2.5 GB) → ~5 GB.
**Bundle E2B.**

Measured: `flutter build apk --debug` succeeds at **311 MB** with no bundled model (all ABIs plus
debug symbols; `--release --split-per-abi` is far smaller).

## Hugging Face token — required, not optional

EmbeddingGemma-300M is a **gated** repo. Without a token the embedder download fails with HTTP 401
and on-device retrieval never starts:

```
[GemmaService] embedder install failed: DownloadException: Authentication required (HTTP 401).
```

Fix: accept the licence at `huggingface.co/litert-community/embeddinggemma-300m`, create a
read-only token at `huggingface.co/settings/tokens`, paste it into **Settings → Hugging Face
token**, restart. It is persisted and passed to `FlutterGemma.initialize(huggingFaceToken: ...)`.

Classification still works without it — only knowledge-base retrieval is disabled, and
`GemmaService.lastError` carries the actionable message rather than a stack trace.

## Not done yet

- [ ] Train the model — nothing here is validated against a fine-tuned checkpoint
- [ ] Benchmark E4B vs E2B on a real mid-range device (latency, RAM, download abandonment)
- [ ] Route image classification through Gemma 4's native vision instead of the cloud
- [ ] Route voice through Gemma 4's native audio instead of Gemini
- [ ] Surface `clarificationQuestion` in the UI — the model and service produce it, the result
      screen still renders a bin card. `WasteClassification.needsClarification` is the hook
- [ ] Show `ClassificationResult.retrievedNotes` and `.safetyOverride` in a "why?" panel — makes
      on-device answers auditable rather than a black box
- [ ] Fill the accuracy table in [EVALUATION.md](EVALUATION.md) — every other section is measured
- [ ] Delete or archive `backend/` once the app is fully on-device
