# EcoBot — High-Level Design

> **Last reviewed:** 2026-11-29. Describes the v1 target from [FEATURES.md](FEATURES.md).
> Components are tagged **[built]**, **[partial]** or **[to build]** so the plan and the code
> can't be confused. Low-level detail is in [LLD.md](LLD.md).

## 1. Context

EcoBot is a single Android app. There is no EcoBot server. The phone talks to the outside world
only for three things, and two of them are optional.

```mermaid
flowchart LR
    U["User"] --> APP["EcoBot app on Android"]
    APP -- "once, on first run" --> HF["Model host: Hugging Face. LLM + embedder, ungated; token only for gated models"]
    APP -. "optional, user's own key" .-> LLM["Cloud LLM: Groq, Gemini, OpenAI-compatible"]
    APP -. "optional, when online" .-> OSM["Map tiles"]
    APP -- "Directions intent" --> MAPS["Phone's maps app"]
```

| External | When | If it is down |
|---|---|---|
| Model host | First run, and on model update | Lookup-only mode (F10). Download resumes later. |
| Cloud LLM | Only when the user added a key | Skipped. The on-device answer stands. |
| Map tiles | Map screen, online | The facility list still works offline. |

## 2. Quality goals

These are the measurable promises. "Target" numbers are budgets to be measured on a real
mid-range phone (F12), not results.

| Goal | Target | How it is checked |
|---|---|---|
| Offline | Every core feature (F1–F10) works in airplane mode once the model is downloaded | Manual airplane-mode run + test that no provider client exists without a key |
| Safety | No path returns a less cautious answer than the guard allows | Property tests over the whole lexicon × every category (443 Python + 392 Dart) |
| Honesty | Low confidence always carries a question; unknown is never shown as a bin | Contract validation on every answer (`PromptContract`) |
| Latency | Lookup p95 < 50 ms; on-device model p95 < 5 s (target) | Diagnostics → golden-set run, reported with `n` and device |
| Footprint | One model download (E2B 2.6 GB); app bundle stays under the store's base limit | Release build size; device check before download |
| Privacy | Nothing leaves the phone without opt-in; keys stay in the OS keystore | Code review + network log on a fresh install |
| Usability | A first-time, non-technical user gets an answer in ≤ 3 taps; works with TalkBack and 200% text | F14 checks, run by someone who has never seen the app |

## 3. Building blocks

Four layers. Arrows point in the direction of dependency, so a lower layer never imports a
higher one.

```mermaid
flowchart TB
    subgraph UI["Presentation: lib/features"]
        SCAN["Scan: text and photo"]
        RES["Result card + Why panel"]
        HIST["History"]
        MAP["Drop-off finder"]
        SET["Settings + Diagnostics"]
    end
    subgraph APPL["Application: lib/core/services"]
        CS["ClassificationService: cascade + guard"]
        HS["HistoryService"]
        MM["ModelManager"]
        PL["PackLoader"]
    end
    subgraph DOM["Domain: generated + models"]
        PC["PromptContract: schema, bin table"]
        SG["SafetyGuard: caution-only"]
        WC["WasteClassification"]
    end
    subgraph INFRA["Infrastructure"]
        DB[("SQLite: items, aliases, facilities, history, corrections")]
        LLM["GemmaService: LiteRT-LM, text + image"]
        RET["Retriever: BM25 + EmbeddingGemma 2, fused"]
        CLOUD["CloudClassifier: optional"]
        GEO["LocationService"]
        KS["Secure key store"]
    end
    UI --> APPL
    APPL --> DOM
    APPL --> INFRA
    INFRA --> DOM
```

| Block | Responsibility | Status |
|---|---|---|
| `ClassificationService` | Runs the cascade (§4), applies `SafetyGuard` at the single exit, writes history | **[built]**, tiers to merge |
| `PromptContract` | The answer schema, the category → bin table, validation and repair of model output. Generated. | **[built]** |
| `SafetyGuard` | Deterministic lexicon check that can only raise caution. Generated. | **[built]** |
| `GemmaService` | Owns the on-device model: load, single-flight inference, timeout, text and image prompts | **[built]**: text and image (`describe`, P7.1); single flight + timeout of 20 s on a phone, 72 s on Windows (P4.1b, `InferenceGate`) |
| `ModelManager` | Allowlist, device check, file check, import, token, delete: a thin layer over the library's installer. Replaced `EdgeModelService` + `ModelSource` | built (P2.1–P2.2); phone check open |
| `Retriever` | Hybrid search over the 226 pack passages: BM25 in memory + EmbeddingGemma vectors in memory when an embedder is installed, fused by RRF. Replaces `KnowledgeBase` | built (P3.1–P3.2); phone check pending |
| `PackLoader` (new) | Loads the versioned data pack and re-seeds SQLite when the version changes | **[to build]** |
| `CorrectionStore` (new) | The user's corrections in SQLite, keyed by canonical item name; checked before lookup, still guarded | built (P4.2) |
| `CloudClassifier` | Optional provider adapter (Groq, Gemini, OpenAI-compatible) | **[partial]**: keys in plain prefs |
| SQLite | Durable local state | **[partial]**: dead tables to drop |
| `themeFor` / `RetroCard` | The look: six themes picked in Settings (Poster default), and outlined, hard-shadow cards from `RetroStyle`. Bin colours stay fixed | built (`docs/specs/ui/feature-retro-themes.md`) |

## 4. The classification pipeline

Cheapest and most certain first. A tier answers only if it is confident. Otherwise the item
falls through. **Every path leaves through the same guard**, so no tier can skip it.

```mermaid
flowchart TD
    IN["Item text, typed or confirmed from photo"] --> N["Normalise: trim, lowercase, alias map"]
    N --> C{"User correction for this item?"}
    C -- yes --> G
    C -- no --> L{"Lookup: exact name, alias, keyword rule"}
    L -- "high confidence" --> G
    L -- miss --> M{"On-device model ready?"}
    M -- yes --> R["Retrieve top 3 passages: BM25 + vectors, RRF"] --> LLM["Gemma 4: JSON answer"]
    LLM --> V{"Valid against PromptContract?"}
    V -- yes --> G
    V -- "no, after one repair" --> K
    M -- no --> K{"Cloud key set and online?"}
    K -- yes --> CL["Cloud LLM"] --> G
    K -- no --> Q["Unknown + one clarifying question"] --> G
    G["SafetyGuard: may only raise caution"] --> OUT["Result + source + passages"]
    OUT --> H[("History")]
```

Why this order:
- **Corrections first.** The user has told us the answer for this exact item. The guard still
  runs, so a correction can't make a battery "dry waste".
- **Lookup before the model.** Answers in under a millisecond, is curated, and works before the
  2.6 GB model exists.
- **One guard, at the exit.** A guard inside the model tier alone would leave lookup, cloud
  and corrections unprotected.
- **Ask, don't guess.** The dead end is a question, never a default bin. The old cascade ended
  in "dry waste, blue bin", which is the most dangerous possible default.

**Photo (F2)** is a front step, not a separate pipeline. Gemma names the item, the user confirms
or edits the name, and the confirmed text enters the same flowchart. One pipeline means one
guard and one set of tests.

## 5. What ships, and where it comes from

| Artifact | Size | Source | Delivered |
|---|---|---|---|
| App bundle (code, UI) | 109.2 MB AAB, of which 51.9 MB is never-downloaded symbols and the R8 mapping; arm64 code 43.2 MB compressed (`flutter build appbundle --release`, 2026-12-04, unsigned) | this repo | Play Store |
| Data pack (`assets/pack/pack.json`) | 442 KB (pack v2: 187 items, 566 facilities) | generated by `scripts/build_pack.py` from `data/processed/`, `data/waste_items.csv`, `data/pack/keyword_rules.json` + `data/facilities.csv` | inside the app |
| Gemma 4 E2B `.litertlm` | 2.59 GB | `litert-community/gemma-4-E2B-it-litert-lm` (public, no token) | downloaded on first run, SHA-256 pinned |
| Gemma 4 E4B `.litertlm` | 3.66 GB | `litert-community/gemma-4-E4B-it-litert-lm` | only if the device check allows, opt-in |
| EmbeddingGemma 2 Text 270M `.litertlm` | 165 MB | `litert-community/embeddinggemma-2-text-270m-litert-lm` (Apache-2.0, ungated) | downloaded with the LLM; BM25 works without it |
| Generated Dart (`prompt_contract.dart`, `safety_guard.dart`) | small | `scripts/finetune/` | compiled in |

Sizes were measured with `curl -sIL` on 2026-11-29.

## 6. Failure modes

| What fails | What the user sees | Design that handles it |
|---|---|---|
| Model not downloaded yet | Answers from lookup; unknown items get a question plus "download the model for better answers" | Cascade falls through; F10 lookup-only mode |
| Download interrupted or corrupted | Download restarts and finishes; a bad file is deleted and re-fetched | Library foreground service with retry and backoff (HF's CDN can't resume) + size and SHA-256 check before load |
| Gated model, no or wrong token | "Accept the licence on Hugging Face, then paste your token" with a link | Typed 401/403 `DownloadException` from the library |
| Embedder missing | Retrieval silently uses BM25 only | `Retriever` fuses only the lists it has |
| Phone too small for the model | Told before downloading; lookup-only mode | Device check (RAM, free storage) in `ModelManager` |
| Model returns invalid JSON | Nothing odd: one repair attempt, then fall through | `PromptContract.validate` / repair |
| Model is slow or the phone is hot | Spinner, then fall through after the timeout | Single-flight inference with a timeout |
| Model is confidently wrong about a battery | Corrected to hazardous with a safety note | `SafetyGuard` at the exit |
| Item not known anywhere | One specific question | Unknown + `clarification_question` |
| No location permission | Facility list sorted by city instead of distance | `LocationService` fallback |
| Cloud key invalid or quota hit | On-device answer, small notice | Cloud is the last optional tier, never required |
| Data pack update with a bad row | The build fails, not the phone | `build_pack.py` validates every row and refuses a content change without a version bump |

## 7. Scaling: what grows, and what absorbs it

| Grows | Absorbed by | Code change? |
|---|---|---|
| More items and aliases | Rows in the data pack | No |
| More cities' facilities | Rows in the pack (CPCB authorised-recycler list → `scraping/crawl_cpcb.py`) | No |
| A better or fine-tuned model | New `.litertlm` + SHA in `ModelManager`'s model table; must beat the old one on the golden set | One constant |
| Knowledge base past ~10k documents | Move BM25 from memory to SQLite FTS5 and truncate vectors with MRL (down to 128 dimensions) behind the same `retrieve()` call | One class |
| City-specific bin rules | `region` column on the bin table in the pack | Small, only when a city differs |
| A new language | ARB strings; aliases in the pack | Translations only |

Two habits keep this cheap. **Data lives in the pack, not in Dart.** **Contracts are generated
from one Python source**, so the model, the app and the eval can't drift apart.

## 8. Decisions and evidence

**D1. On-device first, cloud optional.** Waste questions happen at the bin, often offline, and
the answer is small. A server adds cost, an outage mode and a privacy question, and no accuracy.

**D2. A deterministic safety guard instead of training safety into the model.** A 4-bit 2B–4B
model *will* sometimes get a battery wrong; the cost of that is a fire at the sorting plant.
Measured on 2060 gold rows (`python scripts/eval/audit_guardrail.py`):

| family | precision | recall |
|---|---|---|
| e_waste | 96.6% | 53.8% |
| hazardous | 99.2% | 58.6% |
| sanitary | 100.0% | 43.9% |

Costly false positives (clean waste sent to a hazardous route): 4 / 2060 = 0.19%. Recall is
deliberately partial: the guard is a precise net *under* the model, not a replacement for it.
The audit also found a lexicon bug ("pine needles" → sanitary) and two mislabelled training rows.

**D3. Hybrid retrieval: BM25 + EmbeddingGemma 2, fused by reciprocal rank fusion.** Keywords
and vectors fail differently. BM25 nails exact names ("PET bottle") and misses vocabulary it
never saw. Vectors catch meaning ("woh thermocol wala dabba") and blur exact names. The measured
BM25 floor (`python scripts/eval/retrieval_eval.py`) is recall@3 98.3% overall but **53.9% on
alias queries with the alias text removed from the index**. That 44-point gap is exactly what
vectors are for.
- **Model:** EmbeddingGemma 2 Text 270M (165 MB, 100+ languages including Hindi, Apache-2.0,
  ungated). It replaces EmbeddingGemma-300M, which is gated (`curl` returns `GatedRepo`) and
  older.
- **Fusion:** RRF, `score = Σ 1 / (60 + rank)`. It needs no score calibration between BM25 and
  cosine, and it's ~15 lines of code.
- **Degrades gracefully:** with no embedder, BM25 alone answers.
- **Kept only if it wins:** hybrid must beat BM25 on the leak-free set, and RAG-on must beat
  RAG-off on the golden set. Both runs are in Diagnostics (F12).
- **Measured, laptop, BM25 only** (`python scripts/eval/retrieval_eval.py`, 2026-11-29, n = 597: 141 canonical, 456 alias;
  leak-free alias n = 456):

  ```
  recall@1 88.4%  recall@3 98.3%  recall@5 99.2%  MRR 0.933   (overall)
  leak-free alias: recall@1 37.5%  recall@3 53.9%  recall@5 61.4%  MRR 0.479
  ```
- **Pending, phone:** off vs BM25 vs hybrid on the golden set. Hybrid needs a working EmbeddingGemma download (the Hugging
  Face token on the phone is dead), so until then the hybrid column is not measured. The HLD keeps "hybrid vs BM25: pending"
  until those runs exist, and the default stays hybrid, which falls back to BM25 without vectors.

**D4. Fine-tuning is not decided yet.** The only zero-shot run (`data/failure_set.json`) is
invalid: 126 of 141 items got no answer because the local server crashed (`WinError 10054`),
not because the model was wrong. Several reasons once given for fine-tuning are already solved
in code: JSON shape (`PromptContract` validates and repairs), Indian bin colours (set from the
category in code), dangerous items (D2). **Rule:** run stock Gemma 4 E2B on
`data/finetuning/v2/test.jsonl` (212 rows), one item per call, on a real phone. Set the bar
first. Fine-tune only if stock misses it, and then on what it misses (clarification, calibrated
confidence, Hinglish).

**D5. E2B by default.** 2.6 GB vs 3.7 GB, and mid-range phones are the users. E4B only when the
device check allows it *and* the golden set shows it is worth the extra 1.1 GB.

**D6. Photo becomes text before classification.** Vision names the item. The user confirms it.
Then one text pipeline answers. This gives one guard, one test suite, and the user fixes a
misread photo before it can mislead.

**D7. One generated source of truth.** `scripts/finetune/` generates the Dart prompt contract,
the Dart safety guard, the training data and the notebook. The pack builder joins it.
Hand-edits fail tests (the lexicon term count is pinned).

**D8. Model distribution, now and at launch.** v1's models (Gemma 4 E2B/E4B, EmbeddingGemma 2)
are ungated, so no login is needed. Gated models are still handled: an optional Hugging Face
token is kept in the keystore and sent only to `huggingface.co`, and a typed 401/403 explains
the fix. For a public launch there are three options:

| Option | Trade-off |
|---|---|
| Paste a token (v1) | Fine for developers and testers, too hard for the public |
| HF OAuth "Sign in with Hugging Face" (Edge Gallery's pattern) | One tap for users; needs an OAuth app registration |
| Re-host files under the model's licence (Gemma Terms / Apache-2.0) | No login at all; we pay for hosting and keep it in sync |

Decide at launch, from which models are gated then.

**D9. Reuse before writing.** Every part that someone has already built well is ported, not
re-invented (§9). Our own code is the part that is specific to waste: the cascade, the guard,
the contract, the data pack, the eval.

## 9. Built on

| Part | Taken from | Licence | How |
|---|---|---|---|
| LLM + embedding runtime, downloads (foreground service, retry, typed errors), vector store | `flutter_edge_ai` family (formerly `flutter_gemma`), Sasha Denisov | MIT | dependency |
| Model download screen, downloaded-models screen, token service, embedding download service | `flutter_gemma` example app (`example/lib/model_download_screen.dart`, `downloaded_models_screen.dart`, `services/auth_token_service.dart`, `services/embedding_download_service.dart`) | MIT | copy and adapt, keep the header |
| Model allowlist schema (`sizeInBytes`, `minDeviceMemoryInGb`, `llmSupportImage`, `defaultConfig`), download gating, HF OAuth flow | Google AI Edge Gallery (`model_allowlists/*.json`, `ModelDownloadGates.kt`, `ModelManagerViewModel.kt`) | Apache-2.0 | port the pattern from Kotlin to Dart; note the changes |
| UI icons | Material Symbols (Google) | Apache-2.0 | `material_symbols_icons` package |
| Item and category illustrations | Fluent Emoji (Microsoft), flat style | MIT | bundled SVGs, only those used |
| LLM and embedder weights | Gemma 4 (Gemma Terms), EmbeddingGemma 2 (Apache-2.0) | as listed | downloaded at runtime |

Every entry is listed in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).
