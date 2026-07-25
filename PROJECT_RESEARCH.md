# EcoBot — Engineering Archaeology

*What was actually hard here, and the evidence it happened. Written by reading the code, the
CHANGELOG, the data files, and the fine-tuning notebook — not the README.*

---

## The one-sentence version

EcoBot is a waste-classification assistant whose entire real constraint is **do this on a zero-dollar
budget**: no paid inference, no managed vector DB, no paid data-labeling. Almost every non-obvious
decision in the repo is a direct consequence of that constraint — including one where the author
tore out the exact framework the project's own `CLAUDE.md` still advertises.

---

## 1. The hardest constraint: schema-strict classification with no per-call budget

The product promises something deceptively expensive: **every** classification must return a strict,
machine-parseable JSON object — category, bin color, recyclability, confidence, prep steps, safety
notes — conforming to a fixed schema ([backend/prompts.py:1-30](backend/prompts.py#L1-L30)), for
Indian waste vocabulary ("paani ki bottle", "kadak carton"), on infrastructure that costs nothing per
request.

The obvious approaches both break:

- **"Just call a big model (LLaMA 3 70B) on every classification."** Correct, but it makes the single
  most frequent operation in the app depend on a metered cloud endpoint. Groq's free tier is
  aggressively rate-limited (see §4), so at any real volume this is either slow or 429-throttled — and
  it's the hot path, not a fallback.
- **"Use a LangChain agent with structured output."** This is literally what `CLAUDE.md` still
  describes ("LangChain Agent (session memory per session_id)"). The author tried it and **removed it.**

The place this constraint lives in code is [backend/tools/classify_tool.py](backend/tools/classify_tool.py)
and [backend/agent.py](backend/agent.py) — and the story of *why* is written in the CHANGELOG.

---

## 2. What the author actually built

Two concrete, nameable techniques, not just "a tech stack":

**(a) A locally-hosted, task-specialized classifier via QLoRA — so the hot path is free.**
Rather than pay 70B-per-request, the author fine-tuned `meta-llama/Meta-Llama-3-8B-Instruct` with
**QLoRA** (4-bit base + LoRA adapters), then quantized the merged model to **GGUF Q4_K_M** and serves
it through **Ollama** locally. Exact hyperparameters, from [fine_tuning/ecobot_finetune.ipynb](fine_tuning/ecobot_finetune.ipynb)
Cell 3 / Cell 7:

| Param | Value |
|---|---|
| LoRA rank `r` | 16 |
| LoRA alpha | 32 |
| LoRA dropout | 0.05 |
| Learning rate | 2e-4 |
| Epochs | 3 |
| Max seq length | 1024 |
| Base | Meta-Llama-3-8B-Instruct (4-bit) |
| Export | merge → GGUF Q4_K_M → Ollama Modelfile |
| Runtime | free T4 GPU (Colab/Kaggle) |

Why this beats the naive path: an 8B model is small enough to run on a laptop/Docker box at zero
marginal cost, and fine-tuning teaches it to emit *this exact schema* reliably at temperature 0.1 —
so you don't need a 70B general model to get structured output. The 70B Groq model is kept only as a
**fallback / serverless mode** ([classify_tool.py:18-24](backend/tools/classify_tool.py#L18-L24),
`CLASSIFIER_MODE` in [config.py:16-19](backend/config.py#L16-L19)).

**(b) A hand-rolled deterministic pipeline that replaced the LangChain agent.**
[backend/agent.py:1-5](backend/agent.py#L1-L5) opens with the decision in plain text:

> *"Does NOT use LangChain Agent (too much overhead for structured JSON). Instead uses a deterministic
> pipeline: classify → RAG/Exa → response generation."*

`run_classification()` ([agent.py:27-81](backend/agent.py#L27-L81)) is a fixed five-step sequence —
classify, RAG-or-Exa for disposal context, environmental fact, facility lookup, then a final 70B
response-generation call. No tool-selection LLM loop, no agent scratchpad. For a task whose output
shape is known in advance, a deterministic DAG is faster, cheaper, and far easier to keep
schema-valid than letting an agent decide which tool to call. The parsing is defensive rather than
trusting: [classify_tool.py:64-70](backend/tools/classify_tool.py#L64-L70) strips markdown fences, and
the data pipeline's parser ([scraping/convert_to_json.py:104-109](scraping/convert_to_json.py#L104-L109))
regex-extracts the first `{...}` block to salvage JSON from models that add trailing prose.

---

## 3. Tradeoffs the author made — with evidence

- **Ripped out LangChain entirely.** Not just "didn't use the agent" — the CHANGELOG's "Removed"
  section records deleting `langchain`, `langchain-groq`, `langchain-community`, and `langchain-core`
  from `requirements.txt` because they were "listed as dependencies but not imported anywhere in the
  production codebase." Confirmed: a repo-wide grep for `langchain` returns only the *comment in
  agent.py saying it isn't used*, and [requirements.txt](requirements.txt) contains none of the four.
  The `CLAUDE.md` architecture diagram was never updated — it still sells a LangChain agent that no
  longer exists. That gap between documented and actual architecture is the single clearest
  archaeological fingerprint in the repo.
- **Silent classifier fallback.** [classify_tool.py:27-47](backend/tools/classify_tool.py#L27-L47)
  wraps the whole Ollama call in `except Exception: return None`, which then falls through to Groq.
  Chosen for resilience (a dev without Ollama still gets answers), but it means a broken local model
  degrades to the paid path invisibly (see §5).
- **RAG fallback is threshold-gated, then empty-checked.** The `rag_similarity_threshold: 0.70`
  ([config.py:36](backend/config.py#L36)) is genuinely applied in
  [chroma_db.py:64-78](backend/db/chroma_db.py#L64-L78) (cosine distance → `1 - dist`, keep if
  `≥ 0.70`). When everything falls below threshold the retrieval returns empty, and the agent then
  reaches for Exa live search ([agent.py:40-47](backend/agent.py#L40-L47)). So the "similarity < 0.7 →
  Exa" behavior from `CLAUDE.md` *is* implemented — just split across two files rather than one
  explicit branch.
- **Exact lookups go to SQLite, not the vector DB.** Bin colors and facilities are seeded relational
  data ([sqlite_db.py:24-82](backend/db/sqlite_db.py#L24-L82)), a deliberate "don't use embeddings for
  things that are exact" choice.
- **Free-tier data generation over paid labeling** (see §4) — the biggest tradeoff, and the one with
  the most code behind it.

---

## 4. Concrete evidence it works — and where it doesn't

**The data pipeline is the most battle-tested part of the repo, because free-tier rate limits forced
it to be.** Building a fine-tuning set by calling a rate-limited free API thousands of times is the
sub-problem where the naive loop (one key, one call each, crash = lose everything) genuinely breaks.
The author's answer, in both [scraping/convert_to_json.py:72-137](scraping/convert_to_json.py#L72-L137)
and [scraping/augment_dataset.py:78-111](scraping/augment_dataset.py#L78-L111):

- **Round-robin across up to 3 Groq API keys** (`groq_api_key`, `_2`, `_3` in
  [config.py:9-11](backend/config.py#L9-L11)); on a 429, rotate to the next key *before* sleeping.
- **Parse Groq's own back-off hint** — `re.search(r"try again in ([0-9.]+)s", err_str)` — and only
  actually sleep once *all* keys are exhausted for the window.
- **Resumable by construction:** a per-item JSON tracker ([scraping/tracker.py](scraping/tracker.py),
  persisted to `data/pipeline_tracker.json`) records `completed`/`failed` per stage, and
  `augment_dataset.py` streams entries to an append-only `augment_partial.jsonl` and flushes after
  every item ([augment_dataset.py:159-181](scraping/augment_dataset.py#L159-L181)). A crash mid-run
  resumes exactly where it stopped.

**Real, locatable numbers:**

| Thing | Number | Source |
|---|---|---|
| Source disposal guides distilled | 70 | `data/processed/disposal_guides.json` (counted) |
| India-specific guides | 18 | `data/processed/india_specific.json` (counted) |
| Raw earth911 pages scraped | 61 | `data/raw/earth911/*.md` (counted) |
| Fine-tuning **train** examples | 641 | `wc -l data/finetuning/train.jsonl` |
| Fine-tuning **test** examples | 72 | `wc -l data/finetuning/test.jsonl` |
| **Total generated dataset** | **713** | train + test; matches `augment_partial.jsonl` = 713 lines |
| Variations per source item | 4 | `VARIATIONS_PER_ITEM` ([augment_dataset.py:28](scraping/augment_dataset.py#L28)) |
| Tests **defined** in suite | 22 | counted in [tests/test_classification.py](tests/test_classification.py); also the CHANGELOG's claim |
| Bugs fixed with file-level writeups | 6 | [CHANGELOG.md](CHANGELOG.md) "Unreleased — 2026-05-31" |

**Honest correction to the README.** `CLAUDE.md` claims "~1800 instruction pairs" and "200 held-out
examples." The actual dataset on disk is **713 examples (641 train / 72 test)** — roughly 40% of the
advertised size. The `data/finetuning/train.jsonl` in the working tree is modified but uncommitted, so
this is the current real number, not a stale artifact.

**What the tests actually cover — and the load-bearing caveat.** The 22 tests
([tests/test_classification.py](tests/test_classification.py)) hit real endpoints through FastAPI's
`TestClient`: health schema, 6 parametrized common-item classifications, response-schema validation,
batch limits (rejects >20 items), facility search, and multi-turn chat. But line 12 sets
`os.environ.setdefault("CLASSIFIER_MODE", "groq")` with the comment *"no Ollama needed for CI."* That
means **all 22 tests exercise the Groq 70B fallback path — none of them ever run the fine-tuned 8B
model**, which is the project's most-invested artifact. I did not execute the suite; "22 tests" is a
count of what's defined, and the CHANGELOG's "all 22 tests pass" is the author's claim, not something
verified here.

**What has no evidence at all: the fine-tuned model's accuracy.** I looked specifically for a
held-out accuracy number and there isn't one in the repo. The notebook's Cell 7 passes `eval_data` to
the trainer with `evaluation_strategy='steps'` — that produces training-time `eval_loss`, not
classification accuracy. Worse, `load_best_model_at_end=True` selects the checkpoint *on that same
eval set*, so `test.jsonl` is effectively a **validation set, not a clean held-out test set**. Cell 11
is a single manual `test_classify("...")` spot-check, not a scored pass over the 72 examples. **There
is no in-repo measurement of how accurately the fine-tuned classifier labels waste.** For a project
whose thesis is "a small fine-tuned model is good enough to replace the big one," that's the most
important missing number, and it's simply absent.

---

## 5. The most surprising decision

**The component the author invested the most in is the one the codebase exercises the least — and its
failure is invisible.**

Everything about the project's shape says the fine-tuned local classifier is the crown jewel: a whole
QLoRA notebook, a bespoke 713-example dataset built through an elaborate rate-limit-dodging pipeline,
GGUF quantization, an Ollama Modelfile. It's the reason the architecture exists. Yet:

1. The test suite pins `CLASSIFIER_MODE=groq` ([test_classification.py:12](tests/test_classification.py#L12)),
   so **CI never touches the fine-tuned model** — it validates the fallback.
2. There is **no accuracy metric** for the fine-tuned model anywhere in the repo (§4).
3. `_classify_ollama` catches *all* exceptions and returns `None`
   ([classify_tool.py:27-47](backend/tools/classify_tool.py#L27-L47)), so if Ollama is down,
   misconfigured, or slow, every classification **silently** switches to the paid 70B path with no log
   line, no metric, no operator signal.

Put together: a reviewer scanning the stack would assume the fine-tuned classifier is the tested,
measured heart of the system. In reality it is unmeasured, untested by the suite, and can fail open
into the exact cloud dependency it was built to avoid — without anyone noticing. That inversion
between where the effort went and where the verification went is the least-guessable thing in the
codebase.

---

### Sources at a glance
- Architecture-vs-reality gap: [backend/agent.py:1-5](backend/agent.py#L1-L5), [CHANGELOG.md](CHANGELOG.md) "Removed" section, [requirements.txt](requirements.txt)
- Fine-tuning: [fine_tuning/ecobot_finetune.ipynb](fine_tuning/ecobot_finetune.ipynb) (Cells 0, 3, 7, 11)
- Rate-limit engineering: [scraping/convert_to_json.py](scraping/convert_to_json.py), [scraping/augment_dataset.py](scraping/augment_dataset.py), [scraping/tracker.py](scraping/tracker.py)
- Classifier hot path + fallback: [backend/tools/classify_tool.py](backend/tools/classify_tool.py), [backend/config.py](backend/config.py)
- RAG threshold: [backend/db/chroma_db.py:64-78](backend/db/chroma_db.py#L64-L78)
- Tests: [tests/test_classification.py](tests/test_classification.py)
- Dataset sizes: `data/finetuning/*.jsonl`, `data/processed/*.json` (line/entry counts)
