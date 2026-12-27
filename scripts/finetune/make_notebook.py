"""Generate `fine_tuning/ecobot_gemma4_unsloth.ipynb`.

The notebook is generated rather than hand-edited so it stays diffable and so
the eval harness can share constants with `schema.py` instead of drifting from
it — drift between training and inference is exactly what killed the previous
Llama-3 run.

Run:  python scripts/finetune/make_notebook.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))

from schema import MODEL_FIELDS  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "fine_tuning" / "ecobot_gemma4_unsloth.ipynb"

CELLS: list[tuple[str, str]] = []


def md(source: str) -> None:
    CELLS.append(("markdown", source.strip() + "\n"))


def code(source: str) -> None:
    CELLS.append(("code", source.strip() + "\n"))


# ---------------------------------------------------------------- 0. Intro ---
md("""
# EcoBot — Gemma 4 on-device fine-tune (E2B default, E4B optional)

**Target:** a single `.litertlm` file that runs fully offline on an Android phone and behaves like EcoBot.

### What this fine-tune is *for* — and what it is not for

Gemma 4 already knows that acrylic is PMMA and that a banana peel is compostable. Teaching it waste facts is
a waste of a training run. This fine-tune hardens **behaviour**:

| Goal | Why the base model fails at it |
|---|---|
| Emit one JSON object, schema-exact, no prose | Instruct models pad with explanation and markdown fences |
| Indian CPCB bin colours | Base model defaults to US/EU recycling conventions |
| Refuse to guess on ambiguous items, ask **one** question | Instruct models are trained to always answer |
| Calibrate `confidence` on historically-confusable items | No notion of which items are traps |
| Use retrieved RAG notes, ignore irrelevant ones | Untuned models parrot whatever is in the context block |
| Indian / Hinglish waste vocabulary (raddi, gattha, kulhad, thermocol) | Under-represented in the base distribution |

### Runtime: free Colab **T4** — and why the default is E2B

A T4 has no bf16. Unsloth refuses fp16 for Gemma 4 (numerically unstable) and falls back to
**float32**, which you will see in the load log:

```
Unsloth: Using float16 precision for gemma4 won't work! Using float32.
```

Then `patch_model_and_tokenizer` casts `embed_tokens` and `lm_head` to float32 and E4B dies
**at load time, before a single training step**:

```
OutOfMemoryError: CUDA out of memory. Tried to allocate 5.25 GiB.
GPU 0 has a total capacity of 14.56 GiB of which 2.91 GiB is free.
```

The trap worth internalising: **`load_in_4bit=True` does not quantise the embedding table or the
LM head.** Those two tensors stay full-precision, and at float32 they are the 5.25 GiB allocation.
Quantisation does not save you here.

### The memory ladder

Work down this list if you want E4B on a free T4. Each step is one flag in the config cell.

| # | change | effect |
|---|---|---|
| 1 | `OFFLOAD_EMBEDDING = True` | removes the 5.25 GiB float32 embedding cast — the direct fix |
| 2 | `TEXT_ONLY = True` | skips the vision tower, which this run freezes anyway |
| 3 | `PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True` | reclaims the 1.29 GiB "reserved but unallocated" fragmentation |
| 4 | `MAX_SEQ_LEN = 768` | shortens the KV cache; the corpus p99 still fits |
| 5 | `LORA_R = 16` | halves adapter memory and optimiser state |
| 6 | **`MODEL_ID = E2B`** | halves everything. The default. |

Steps 1–3 are already applied below.

### Honest note on E4B vs E2B

E4B is ~2.5 GB on device, E2B ~1.1 GB. On mid-range Indian Android phones — EcoBot's actual target
— **E2B is the better product decision regardless of whether E4B trains**: a 2.5 GB download plus
E4B's RAM headroom excludes a large share of users. The T4 constraint and the product constraint
point the same way, which is why E2B is the default rather than a fallback.

### Phases
1. Data + model load + **template parity guard**
2. Baseline eval (before training — this is the number the fine-tune must beat)
3. LoRA training
4. Post-training eval, same harness
5. Merge → push to Hub
6. **Restart runtime**, then export to `.litertlm` and smoke-test
""")

# ------------------------------------------------------------- 1. Install ---
md("## 1 · Install")

code("""
%%capture
# Unsloth pins its own compatible `trl` / `transformers` / `peft` versions.
# Do NOT reinstall trl with --no-deps afterwards: that clobbers the pin and
# reintroduces the SFTConfig class-identity PicklingError (unsloth #3852) that
# broke the previous run at checkpoint time.
!pip install --upgrade --no-cache-dir "unsloth[colab-new] @ git+https://github.com/unslothai/unsloth.git"
!pip install --no-deps --upgrade timm  # required by Gemma 4's vision tower
""")

code("""
import os

# MUST be set before torch initialises its CUDA allocator, so this sits above
# the torch import rather than in the config cell. Reclaims the "reserved but
# unallocated" fragmentation that the OOM traceback reports (1.29 GiB in the
# failing E4B run) — worth roughly a gigabyte of headroom for free.
os.environ["PYTORCH_CUDA_ALLOC_CONF"] = "expandable_segments:True"

import json, re, gc, textwrap, random
from pathlib import Path

import torch

print("torch", torch.__version__, "| cuda", torch.cuda.is_available())
if torch.cuda.is_available():
    props = torch.cuda.get_device_properties(0)
    print(f"{props.name} | {props.total_memory / 1e9:.1f} GB | bf16={torch.cuda.is_bf16_supported()}")
""")

# --------------------------------------------------------------- 2. Data ----
md("""
## 2 · Dataset

Built by `scripts/finetune/build_dataset.py` in the EcoBot repo — it repairs the v1 corpus onto a canonical
schema, folds in `data/failure_set.json` as calibration data, and adds the behaviour rows (clarify /
vernacular / out-of-scope / RAG-grounded) that v1 lacked entirely.

Set `REPO_URL` to clone, or leave it blank and upload `train.jsonl`, `val.jsonl`, `test.jsonl` manually.
""")

code("""
REPO_URL = ""          # e.g. "https://github.com/<you>/EcoBot.git"
DATA_DIR = Path("/content/ecobot_data")
DATA_DIR.mkdir(parents=True, exist_ok=True)

def _have_all() -> bool:
    return all((DATA_DIR / f"{s}.jsonl").exists() for s in ("train", "val", "test"))

if not _have_all() and REPO_URL:
    !git clone --depth 1 {REPO_URL} /content/EcoBot
    src = Path("/content/EcoBot/data/finetuning/v2")
    for split in ("train", "val", "test"):
        (DATA_DIR / f"{split}.jsonl").write_bytes((src / f"{split}.jsonl").read_bytes())

if not _have_all():
    from google.colab import files
    print("Upload train.jsonl, val.jsonl and test.jsonl from data/finetuning/v2/ ...")
    for name, blob in files.upload().items():
        (DATA_DIR / name).write_bytes(blob)

assert _have_all(), "Missing one of train/val/test.jsonl"

def load_split(name):
    path = DATA_DIR / f"{name}.jsonl"
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]

TRAIN_ROWS, VAL_ROWS, TEST_ROWS = load_split("train"), load_split("val"), load_split("test")
print(f"train {len(TRAIN_ROWS)} | val {len(VAL_ROWS)} | test {len(TEST_ROWS)}")
print(json.dumps(TRAIN_ROWS[0], indent=2, ensure_ascii=False)[:900])
""")

# ------------------------------------------------------------- 3. Schema ----
md("""
## 3 · Schema + config

This block is a copy of `scripts/finetune/schema.py`. The eval harness below scores against it, so the
notebook grades the model on exactly the contract the Flutter app enforces at runtime.
""")

code("""
BIN_TABLE = {
    "wet_waste": ("green", "Wet Waste"),
    "dry_waste": ("blue", "Dry Recyclable"),
    "hazardous": ("black", "Special Care Waste"),
    "e_waste": ("black", "E-Waste"),
    "sanitary": ("red", "Sanitary Waste"),
    "construction": ("grey", "Building Waste"),
    "non_recyclable": ("blue", "Dry Waste, Not Recyclable"),
    "unknown": ("unknown", "Needs Clarification"),
}
CONFIDENCES = ("high", "medium", "low")
MODEL_FIELDS = __FIELDS__  # what the model writes; the app adds the bin

_JSON_RE = re.compile(r"\\{.*\\}", re.DOTALL)

def extract_json(raw: str):
    cleaned = raw.strip().removeprefix("```json").removeprefix("```").removesuffix("```")
    m = _JSON_RE.search(cleaned)
    if not m:
        return None
    try:
        parsed = json.loads(m.group(0))
    except json.JSONDecodeError:
        return None
    return parsed if isinstance(parsed, dict) else None

def validate(answer):
    errors = [f"missing:{k}" for k in MODEL_FIELDS if k not in answer]
    category = answer.get("category")
    if category not in BIN_TABLE:
        return errors + ["category_not_in_enum"]
    bin_color, bin_label = BIN_TABLE[category]
    if "bin_color" in answer and answer["bin_color"] != bin_color: errors.append("bin_color_mismatch")
    if "bin_label" in answer and answer["bin_label"] != bin_label: errors.append("bin_label_mismatch")
    if answer.get("confidence") not in CONFIDENCES: errors.append("confidence_not_in_enum")
    if not isinstance(answer.get("recyclable"), bool): errors.append("recyclable_not_bool")
    if not isinstance(answer.get("preparation_steps"), list): errors.append("steps_not_list")
    if answer.get("confidence") == "high" and answer.get("clarification_question"):
        errors.append("high_confidence_with_question")
    if category == "unknown" and not answer.get("clarification_question"):
        errors.append("unknown_without_question")
    if not str(answer.get("reply") or "").strip():
        errors.append("reply_empty")
    quick = answer.get("quick_replies")
    if not isinstance(quick, list) or (quick and not answer.get("clarification_question")):
        errors.append("quick_replies_mismatch")
    return errors
""".replace("__FIELDS__", repr(MODEL_FIELDS)))

code("""
# ---------------------------------------------------------------------------
# E2B is the default and that is deliberate — see "T4 memory" above.
# E4B OOMs at *load* on a free T4, before training starts.
# To attempt E4B anyway, set MODEL_ID below and work down the memory ladder.
# ---------------------------------------------------------------------------
MODEL_ID      = "unsloth/gemma-4-E2B-it"   # E4B: read the memory ladder first
MAX_SEQ_LEN   = 1024        # RAG rows are the long ones; 1024 covers p99 of this corpus

# --- T4 memory controls ----------------------------------------------------
# TEXT_ONLY: EcoBot's fine-tune touches language layers only; the vision tower
# is frozen either way. Skipping it entirely saves loading weights we never
# train. Gemma 4's image path still works on device — it comes from the base
# model, which is unchanged by a language-only LoRA.
TEXT_ONLY = True

# OFFLOAD_EMBEDDING: the single most effective flag here. `load_in_4bit` does
# NOT quantise `embed_tokens` / `lm_head`, and Unsloth casts them to float32 on
# T4 — that is the 5.25 GiB allocation in the OOM traceback. Keeping them off
# the GPU removes it.
OFFLOAD_EMBEDDING = True
LORA_R        = 32
LORA_ALPHA    = 32          # alpha == r, per Unsloth's Gemma 4 guidance
EPOCHS        = 3
LR            = 2e-4
BATCH_SIZE    = 1
GRAD_ACCUM    = 8           # effective batch 8
SEED          = 3407

HF_USERNAME   = ""          # <-- required for the merge/push step
ADAPTER_REPO  = f"{HF_USERNAME}/ecobot-gemma4-lora"
MERGED_REPO   = f"{HF_USERNAME}/ecobot-gemma4-merged"

random.seed(SEED)
torch.manual_seed(SEED)
""")

# ---------------------------------------------------------- 4. Load model ---
md("## 4 · Load base model (4-bit)")

code("""
from unsloth import FastModel

model, processor = FastModel.from_pretrained(
    model_name = MODEL_ID,
    max_seq_length = MAX_SEQ_LEN,
    load_in_4bit = True,            # QLoRA — but see OFFLOAD_EMBEDDING above:
                                    # 4-bit does NOT cover embed_tokens/lm_head
    full_finetuning = False,
    text_only = TEXT_ONLY,
    offload_embedding = OFFLOAD_EMBEDDING,
)

# `text_only=True` may return a bare tokenizer rather than a processor.
# Everything downstream goes through `to_text` / `tokenizer`, so normalise here
# instead of branching in five places.
print(type(model).__name__, "|", type(processor).__name__)
print(f"GPU allocated after load: "
      f"{torch.cuda.memory_allocated() / 1e9:.2f} GB / "
      f"{torch.cuda.get_device_properties(0).total_memory / 1e9:.1f} GB")
print(type(model).__name__, "|", type(processor).__name__)
""")

code("""
from unsloth.chat_templates import get_chat_template

# "gemma-4" (not "gemma-4-thinking"): EcoBot wants a deterministic JSON object,
# not a reasoning trace. A thinking template would emit <think> blocks that the
# Dart parser has to strip and that burn tokens on a phone CPU.
processor = get_chat_template(processor, "gemma-4")
tokenizer = getattr(processor, "tokenizer", processor)
print("eos:", repr(tokenizer.eos_token), "| pad:", repr(tokenizer.pad_token))
""")

# ------------------------------------------------------- 5. Parity guard ----
md("""
## 5 · Template parity guard  ⛔ do not skip

The previous fine-tune failed here and nobody noticed until after training. It hand-rolled a Llama-3 prompt
string for training and a *different* one for inference, so at eval time the model just echoed its own
system prompt back:

```
Raw output for old newspaper:
 for India.
Classify the given waste item and respond ONLY with valid JSON.
```

This cell asserts that the string used for training and the string used for generation are **byte-identical
up to the point where the model starts writing**. If it raises, stop and fix it — training on a mismatched
template produces a model that looks trained and is useless.
""")

code("""
def to_text(row, add_generation_prompt=False):
    \"\"\"Render a row through the tokenizer's own chat template.

    Everything — training, eval, and the parity check — goes through this one
    function. That is the entire mitigation for the v1 failure.
    \"\"\"
    messages = row["messages"]
    if add_generation_prompt:
        messages = [m for m in messages if m["role"] != "assistant"] \\
            if len(messages) <= 3 else messages[:-1]
    return processor.apply_chat_template(
        messages, tokenize=False, add_generation_prompt=add_generation_prompt,
    )

sample = TRAIN_ROWS[0]
train_text  = to_text(sample, add_generation_prompt=False)
infer_text  = to_text(sample, add_generation_prompt=True)

print("--- TRAINING STRING ---"); print(train_text[:700]); print()
print("--- INFERENCE STRING ---"); print(infer_text[-400:]); print()

assert train_text.startswith(infer_text), (
    "TEMPLATE MISMATCH: the training string does not begin with the inference string.\\n"
    "The model would be trained on a prefix it never sees at generation time."
)
target = train_text[len(infer_text):]
print("--- WHAT THE MODEL MUST LEARN TO WRITE ---"); print(target[:400])
assert extract_json(target) is not None, "Target is not parseable JSON"

# ---------------------------------------------------------------------------
# Second parity check — this one is for the APP and for the loss mask, not for
# training text.
#
# Do NOT hard-code an assumption about the layout. Gemma 3 had no `system` role
# and folded system content into the first user turn; the "gemma-4" template
# emits a real system turn with its own markers. So probe the live template
# with sentinels, derive the exact control strings, and generate everything
# downstream from them. Whatever the template does, the app and the loss mask
# follow it instead of guessing.
SYS_SENTINEL, USR_SENTINEL = "@@ECOBOT_SYS@@", "@@ECOBOT_USR@@"
probe = processor.apply_chat_template(
    [{"role": "system", "content": SYS_SENTINEL},
     {"role": "user",   "content": USR_SENTINEL}],
    tokenize=False, add_generation_prompt=True,
)
assert probe.count(SYS_SENTINEL) == 1 and probe.count(USR_SENTINEL) == 1, (
    "The template repeated or escaped the probe text, so every offset below "
    f"would be wrong. Raw probe:{chr(10)}{probe}"
)
s0 = probe.index(SYS_SENTINEL); s1 = s0 + len(SYS_SENTINEL)
u0 = probe.index(USR_SENTINEL); u1 = u0 + len(USR_SENTINEL)
assert s1 <= u0, "Template rendered the user turn before the system turn."

HEAD = probe[:s0]     # bos + opener of the system turn
MID  = probe[s1:u0]   # closer of the system turn + opener of the user turn
TAIL = probe[u1:]     # closer of the user turn + the generation prompt

BOS = tokenizer.bos_token or ""
TEMPLATE_EMITS_BOS = bool(BOS) and HEAD.startswith(BOS)
HEAD_NO_BOS = HEAD[len(BOS):] if TEMPLATE_EMITS_BOS else HEAD

print("--- TEMPLATE CONTROL STRINGS ---")
for _name, _value in (("HEAD", HEAD), ("MID", MID), ("TAIL", TAIL)):
    print(f"  {_name:<4} {_value!r}")

# Rebuild the real rendered prompt out of the three pieces. If this holds, the
# decomposition is exact and everything derived from it below is trustworthy.
if len(sample["messages"]) == 3:
    rebuilt = (HEAD + sample["messages"][0]["content"] + MID
               + sample["messages"][1]["content"] + TAIL)
    assert rebuilt == infer_text, (
        "Sentinel decomposition does not reproduce the rendered prompt — the "
        "template treats real content differently from the probe."
        f"{chr(10)}--- rebuilt ---{chr(10)}{rebuilt[:400]}"
        f"{chr(10)}--- actual ---{chr(10)}{infer_text[:400]}"
    )

# `train_on_responses_only` (Cell 7) needs the two turn *openers*, without the
# turn-closer that precedes them.
#
# Do not try to split MID/TAIL with a common prefix: for the gemma-4 markers
# the shared prefix runs past the closer and into the opener
# ('<turn|>' + newline + '<|turn>'), which yields 'user' / 'model' instead of
# the full openers — a mask that matches the wrong bytes. Isolate them exactly
# by rendering the same single user turn with and without the generation
# prompt: the difference between the two IS the model opener, and what follows
# the sentinel in the shorter one IS the closer.
probe_no_gen = processor.apply_chat_template(
    [{"role": "user", "content": USR_SENTINEL}],
    tokenize=False, add_generation_prompt=False,
)
probe_gen = processor.apply_chat_template(
    [{"role": "user", "content": USR_SENTINEL}],
    tokenize=False, add_generation_prompt=True,
)
assert probe_gen.startswith(probe_no_gen), (
    "The generation prompt is not a pure suffix of the rendered turn; the "
    f"openers cannot be isolated this way.{chr(10)}{probe_no_gen!r}"
    f"{chr(10)}{probe_gen!r}"
)
_i = probe_no_gen.index(USR_SENTINEL)
_user_opener = probe_no_gen[:_i]
END_OF_TURN  = probe_no_gen[_i + len(USR_SENTINEL):]

INSTRUCTION_PART = (_user_opener[len(BOS):]
                    if TEMPLATE_EMITS_BOS and _user_opener.startswith(BOS)
                    else _user_opener)
RESPONSE_PART = probe_gen[len(probe_no_gen):]
assert INSTRUCTION_PART and RESPONSE_PART, "Could not derive the turn markers."
assert train_text.count(RESPONSE_PART) == 1, (
    f"RESPONSE_PART {RESPONSE_PART!r} occurs "
    f"{train_text.count(RESPONSE_PART)} times in the training string, not "
    "once — the Cell 7 loss mask would land in the wrong place."
)
assert train_text.count(INSTRUCTION_PART) == 1, (
    f"INSTRUCTION_PART {INSTRUCTION_PART!r} occurs "
    f"{train_text.count(INSTRUCTION_PART)} times in the training string, not "
    "once."
)
print()
print(f"  END_OF_TURN      {END_OF_TURN!r}")
print(f"  INSTRUCTION_PART {INSTRUCTION_PART!r}   <- Cell 7 instruction_part")
print(f"  RESPONSE_PART    {RESPONSE_PART!r}   <- Cell 7 response_part")

# Does the template already emit bos? If it does, the eval tokenizer must not
# add a second one, or every eval prompt differs from every training prompt by
# one leading token — invisible in the metrics, real on the phone.
ADD_SPECIAL_TOKENS = not TEMPLATE_EMITS_BOS
_ids = tokenizer(infer_text, add_special_tokens=ADD_SPECIAL_TOKENS).input_ids
if tokenizer.bos_token_id is not None:
    assert _ids[:2] != [tokenizer.bos_token_id, tokenizer.bos_token_id], (
        "Double bos: the template and the tokenizer are both adding one."
    )
print(f"  template emits bos: {TEMPLATE_EMITS_BOS}  ->  eval tokenizer "
      f"add_special_tokens={ADD_SPECIAL_TOKENS}")

# Emit the Dart the app must ship. Built with chr() so this generator cell
# contains no backslashes of its own to mis-escape.
_DART_ESC = {chr(92): chr(92) * 2, "'": chr(92) + "'",
             "$": chr(92) + "$", chr(10): chr(92) + "n"}

def _dart_literal(text):
    \"\"\"Escape a Python string into a Dart single-quoted literal.\"\"\"
    return "'" + "".join(_DART_ESC.get(ch, ch) for ch in text) + "'"

SYSTEM_PROMPT = sample["messages"][0]["content"]
GOLDEN_PROMPT = HEAD_NO_BOS + SYSTEM_PROMPT + MID + "Item: old newspaper" + TAIL

print()
print("--- PASTE INTO ecobot_app/lib/core/ai/prompt_contract.dart ---")
print(f"  static const String turnHead = {_dart_literal(HEAD_NO_BOS)};")
print(f"  static const String turnMid  = {_dart_literal(MID)};")
print(f"  static const String turnTail = {_dart_literal(TAIL)};")
print()
print("--- GOLDEN for ecobot_app/test/prompt_contract_test.dart ---")
print(f"  const golden = {_dart_literal(GOLDEN_PROMPT)};")
print()
print("NOTE: turnHead has the leading bos stripped, because flutter_gemma / "
      "LiteRT-LM prepends bos itself. If on-device output degrades, that is "
      "the first thing to re-check.")
print()
print("✅ parity OK — training, inference and the Flutter app all agree")
""")

# ------------------------------------------------------------- 6. Eval ------
md("""
## 6 · Eval harness

Run against the **base** model first. Without a before-number, a good after-number tells you nothing —
it might just be Gemma 4 being competent on its own, in which case skip the fine-tune and save the GPU hours.

Metrics, in order of how much they matter to the app:

* **json_valid** — did we get one parseable object at all (the app hard-fails otherwise)
* **schema_valid** — all keys present, enums respected, `bin_color`/`bin_label` consistent with `category`
* **category_acc** — the actual classification
* **bin_consistency** — did colour/label match category (a wrong colour sends waste to the wrong bin)
* **clarify_recall** — on rows whose gold answer asks a question, did the model ask one instead of guessing
* **false_confidence** — gold says low/medium, model said high. This is the dangerous failure mode.
""")

code("""
from tqdm.auto import tqdm

@torch.inference_mode()
def generate(row, max_new_tokens=320):
    prompt = to_text(row, add_generation_prompt=True)
    # add_special_tokens comes from the Cell 5 probe. The chat template already
    # emits bos, so letting the tokenizer add another one would make every eval
    # prompt differ from every training prompt by a leading token.
    inputs = tokenizer(prompt, return_tensors="pt", truncation=True,
                       max_length=MAX_SEQ_LEN,
                       add_special_tokens=ADD_SPECIAL_TOKENS).to(model.device)
    out = model.generate(
        **inputs,
        max_new_tokens = max_new_tokens,
        do_sample = False,            # greedy: the app wants reproducible answers
        temperature = None, top_p = None, top_k = None,
        pad_token_id = tokenizer.pad_token_id or tokenizer.eos_token_id,
    )
    return tokenizer.decode(out[0][inputs["input_ids"].shape[1]:], skip_special_tokens=True)


def evaluate(rows, label, limit=None):
    rows = rows[:limit] if limit else rows
    n = len(rows)
    hits = dict(json_valid=0, schema_valid=0, category_acc=0, bin_consistency=0)
    clarify_total = clarify_hit = 0
    conf_total = false_confidence = 0
    failures = []

    for row in tqdm(rows, desc=label):
        gold = extract_json(row["messages"][-1]["content"]) or {}
        raw = generate(row)
        pred = extract_json(raw)

        if pred is None:
            failures.append((row["messages"][-2]["content"][:70], "unparseable", raw[:120]))
            continue
        hits["json_valid"] += 1
        if not validate(pred):
            hits["schema_valid"] += 1
        if pred.get("category") == gold.get("category"):
            hits["category_acc"] += 1
        else:
            failures.append((row["messages"][-2]["content"][:70],
                             f"{gold.get('category')} -> {pred.get('category')}", ""))
        expected_bin = BIN_TABLE.get(pred.get("category"), ("?", "?"))
        if (pred.get("bin_color"), pred.get("bin_label")) == expected_bin:
            hits["bin_consistency"] += 1

        if gold.get("clarification_question"):
            clarify_total += 1
            clarify_hit += bool(pred.get("clarification_question"))
        if gold.get("confidence") in ("low", "medium"):
            conf_total += 1
            false_confidence += pred.get("confidence") == "high"

    results = {k: v / n for k, v in hits.items()}
    results["clarify_recall"] = clarify_hit / clarify_total if clarify_total else float("nan")
    results["false_confidence"] = false_confidence / conf_total if conf_total else float("nan")

    print(f"\\n=== {label}  (n={n}) ===")
    for key, value in results.items():
        print(f"  {key:<18} {value:6.1%}")
    print("  --- sample failures ---")
    for item, kind, extra in failures[:6]:
        print(f"   · {item!r} : {kind} {extra}")
    return results
""")

code("""
def eval_subset(rows, n_ordinary=45):
    \"\"\"Every behaviour row, plus a sample of ordinary ones.

    A plain `rows[:60]` looks reasonable and quietly destroys the eval. The
    test split is shuffled and holds only ~6 clarify rows and ~16 low/medium
    confidence rows out of 212, so a random 60-row slice contains one or two of
    them — and `clarify_recall`, the single number that says whether this
    fine-tune achieved its purpose, comes back as noise or NaN.

    Taking all behaviour rows keeps the denominator meaningful; capping the
    ordinary rows keeps the wall-clock the same on a T4.
    \"\"\"
    def is_behaviour(row):
        gold = extract_json(row["messages"][-1]["content"]) or {}
        return bool(gold.get("clarification_question")) or \\
            gold.get("confidence") != "high"

    behaviour = [r for r in rows if is_behaviour(r)]
    ordinary = [r for r in rows if not is_behaviour(r)]
    subset = behaviour + ordinary[:n_ordinary]
    print(f"eval subset: {len(behaviour)} behaviour + "
          f"{len(subset) - len(behaviour)} ordinary = {len(subset)} rows")
    return subset

# One fixed subset, used for BOTH the base and the tuned run, so the delta
# compares like with like.
EVAL_ROWS = eval_subset(TEST_ROWS)
BASELINE = evaluate(EVAL_ROWS, "BASE (untuned)")
""")

# ------------------------------------------------------------ 7. Training ---
md("## 7 · LoRA")

code("""
model = FastModel.get_peft_model(
    model,
    r = LORA_R,
    lora_alpha = LORA_ALPHA,
    lora_dropout = 0,
    bias = "none",
    # Text-only run: EcoBot's image path stays on the base vision tower, which
    # is already good at "what object is this". Training vision layers on a
    # text-only corpus would degrade it for no gain, and on a T4 the fp16
    # attention-mask overflow bites hardest in the multimodal path.
    # Under TEXT_ONLY the vision tower is not loaded at all, so this flag is a
    # no-op; kept explicit so the intent survives if TEXT_ONLY is turned off.
    finetune_vision_layers = False,
    finetune_language_layers = True,
    finetune_attention_modules = True,
    finetune_mlp_modules = True,
    use_gradient_checkpointing = "unsloth",
    random_state = SEED,
)
model.print_trainable_parameters()
""")

code("""
from datasets import Dataset

def as_dataset(rows):
    return Dataset.from_list([{"text": to_text(r)} for r in rows])

train_ds, val_ds = as_dataset(TRAIN_ROWS), as_dataset(VAL_ROWS)
print(train_ds, "\\n")
print(train_ds[0]["text"][:600])
""")

code("""
from trl import SFTTrainer, SFTConfig

trainer = SFTTrainer(
    model = model,
    tokenizer = processor,
    train_dataset = train_ds,
    eval_dataset = val_ds,
    args = SFTConfig(
        dataset_text_field = "text",
        max_seq_length = MAX_SEQ_LEN,
        per_device_train_batch_size = BATCH_SIZE,
        gradient_accumulation_steps = GRAD_ACCUM,
        num_train_epochs = EPOCHS,
        learning_rate = LR,
        warmup_ratio = 0.05,
        lr_scheduler_type = "cosine",
        optim = "adamw_8bit",
        weight_decay = 0.01,
        fp16 = not torch.cuda.is_bf16_supported(),   # T4 -> fp16
        bf16 = torch.cuda.is_bf16_supported(),
        logging_steps = 10,
        eval_strategy = "epoch",
        save_strategy = "epoch",
        save_total_limit = 1,
        output_dir = "/content/outputs",
        report_to = "none",
        seed = SEED,
    ),
)
""")

code("""
from unsloth.chat_templates import train_on_responses_only

# Mask the loss to the assistant turn only. Without this, most of the gradient
# is spent teaching the model to reproduce its own (fixed) system prompt, and
# the JSON — the only part that matters — gets a small slice of the signal.
#
# The markers are NOT hard-coded. Gemma 3 used "<start_of_turn>user\\n"; the
# gemma-4 template uses different ones. Cell 5 derived the real strings from
# the live template, and passing anything else here silently produces a mask
# that matches nothing — every label stays -100 and the run learns zero.
print(f"instruction_part={INSTRUCTION_PART!r}  response_part={RESPONSE_PART!r}")
trainer = train_on_responses_only(
    trainer,
    instruction_part = INSTRUCTION_PART,
    response_part = RESPONSE_PART,
)

# Verify the mask: the decoded labels should be JSON and nothing else.
example = trainer.train_dataset[0]
masked = [t for t, l in zip(example["input_ids"], example["labels"]) if l != -100]
print("--- WHAT LOSS IS COMPUTED ON ---")
print(tokenizer.decode(masked)[:400])
assert extract_json(tokenizer.decode(masked)) is not None, \\
    "Response masking is wrong — loss is not landing on the JSON answer"
print("\\n✅ loss mask lands on the JSON only")
""")

code("""
stats = trainer.train()
print(stats.metrics)
""")

# --------------------------------------------------------- 8. Post eval -----
md("## 8 · Post-training eval — the before/after that decides whether to ship")

code("""
FastModel.for_inference(model)
TUNED = evaluate(EVAL_ROWS, "TUNED")

print("\\n" + "=" * 58)
print(f"{'metric':<20}{'base':>10}{'tuned':>10}{'delta':>12}")
print("=" * 58)
for key in BASELINE:
    before, after = BASELINE[key], TUNED[key]
    arrow = "" if before != before or after != after else ("  ▲" if after > before else ("  ▼" if after < before else "  ="))
    print(f"{key:<20}{before:>9.1%}{after:>10.1%}{after - before:>11.1%}{arrow}")
print("=" * 58)
print("Note: `false_confidence` is the one metric where DOWN is good.")
""")

code("""
# Spot-check the behaviours this fine-tune exists for.
PROBES = [
    "banana peel",                      # easy, should be high confidence
    "bottle",                           # ambiguous -> must ask, not guess
    "which bin for tube?",              # ambiguous, conversational phrasing
    "gattha",                           # Hinglish vocabulary
    "used sanitary pad",                # sanitary, safety note expected
    "old laptop battery",               # e_waste + special facility
    "what is the capital of france",    # out of scope -> unknown + redirect
]
for probe in PROBES:
    row = {"messages": [
        {"role": "system", "content": TRAIN_ROWS[0]["messages"][0]["content"]},
        {"role": "user", "content": f"Item: {probe}"},
        {"role": "assistant", "content": "{}"},
    ]}
    parsed = extract_json(generate(row)) or {}
    print(f"\\n· {probe!r}")
    print(f"   category={parsed.get('category')}  conf={parsed.get('confidence')}  "
          f"bin={parsed.get('bin_color')}")
    if parsed.get("clarification_question"):
        print(f"   asks: {parsed['clarification_question']}")
    print(f"   schema errors: {validate(parsed) or 'none'}")
""")

# ------------------------------------------------------------- 9. Merge -----
md("""
## 9 · Merge and push

`.litertlm` has **no runtime LoRA slot** for the published Gemma 4 exports — the adapter cannot be shipped
alongside the base model and applied on device. So the adapter must be merged into the weights and the
whole merged model exported. You will own and host a ~2.5 GB artifact (E4B) or ~1.1 GB (E2B).

Push the adapter first — it is 100 MB, it is the thing you cannot regenerate without another GPU hour, and
the merge step below is the one most likely to exhaust Colab's ~13 GB system RAM.
""")

code("""
from huggingface_hub import login
from google.colab import userdata

try:
    login(userdata.get("HF_TOKEN"))
except Exception:
    login()  # falls back to an interactive token prompt

assert HF_USERNAME, "Set HF_USERNAME in the config cell"
model.push_to_hub(ADAPTER_REPO, private=True)
processor.push_to_hub(ADAPTER_REPO, private=True)
print("adapter ->", ADAPTER_REPO)
""")

code("""
# ---- Vision-tower check BEFORE the merge  ⛔ do not skip ----
# TEXT_ONLY=True may never load the vision weights. If they are absent from the
# merged checkpoint, `litert-torch export_hf` produces a TEXT-ONLY .litertlm and
# the app's image path silently stops working — the model answers fine, photos
# just never classify. Cheap to check now; expensive to discover after pushing
# a gigabyte.
has_vision = any(
    ("vision" in name) or ("patch_embedding" in name)
    for name, _ in model.named_modules()
)
print(f"vision tower present in the loaded model: {has_vision}")

if not has_vision:
    print(
        "\\n⚠  The merged export will be TEXT-ONLY.\\n"
        "   Fine if you only ship text classification (EcoBot's image path\\n"
        "   currently routes to a cloud provider anyway).\\n"
        "   To keep image support, re-run this notebook with TEXT_ONLY = False\\n"
        "   — which costs GPU memory, so pair it with MODEL_ID = E2B.\\n"
    )
""")

code("""
# Merge to 16-bit. This is the RAM-hungry step; if the runtime dies here,
# restart and run ONLY this cell plus the login cell — the adapter is safe on
# the Hub, so nothing is lost.
model.push_to_hub_merged(MERGED_REPO, processor, save_method="merged_16bit", private=True)
print("merged ->", MERGED_REPO)
""")

# ------------------------------------------------------------ 10. Export ----
md("""
## 10 · Export to `.litertlm`

> **Restart the runtime before this section** (`Runtime → Restart session`). The conversion tool needs the
> GPU memory and a clean Python environment; it does not need Unsloth.

`--externalize_embedder` keeps the (large) embedding table out of the main graph, which is what makes the
per-layer-embedding trick in E2B/E4B pay off on a phone. Without it the on-device footprint balloons.
""")

code("""
# --- run after a runtime restart ---
!pip install -q uv
!uv tool install litert-torch-nightly
!uv tool install litert-lm
""")

code("""
HF_USERNAME = ""   # re-declare after the restart
MERGED_REPO = f"{HF_USERNAME}/ecobot-gemma4-merged"
OUT_DIR = "/content/ecobot_litertlm"

!litert-torch export_hf \\
    --model={MERGED_REPO} \\
    --output_dir={OUT_DIR} \\
    --externalize_embedder

!ls -lh {OUT_DIR}
""")

code("""
# Smoke test on CPU before you spend bandwidth pushing 2.5 GB to a phone.
# A model that answers here will answer on device; the runtime is the same C++ engine.
!litert-lm run {OUT_DIR}/model.litertlm \\
  --prompt="Item: old laptop battery"
""")

code("""
from huggingface_hub import HfApi

MODEL_REPO = f"{HF_USERNAME}/ecobot-gemma4-litertlm"
api = HfApi()
api.create_repo(MODEL_REPO, repo_type="model", exist_ok=True)
api.upload_file(
    path_or_fileobj=f"{OUT_DIR}/model.litertlm",
    path_in_repo="ecobot-gemma4.litertlm",
    repo_id=MODEL_REPO,
)

print(textwrap.dedent(f'''
    Done. Now update ecobot_app/lib/core/config/app_config.dart:

      static const String edgeModelFileName = 'ecobot-gemma4.litertlm';
      static const String edgeModelUrl =
          'https://huggingface.co/{MODEL_REPO}/resolve/main/ecobot-gemma4.litertlm';
      static const String edgeModelLabel = 'EcoBot Gemma 4 (fine-tuned)';

    The repo must be PUBLIC for the app's unauthenticated download to work,
    or the app needs to send an HF token on the request.
'''))
""")


def main() -> None:
    notebook = {
        "cells": [
            {
                "cell_type": kind,
                "metadata": {},
                "source": source.splitlines(keepends=True),
                **({"outputs": [], "execution_count": None} if kind == "code" else {}),
            }
            for kind, source in CELLS
        ],
        "metadata": {
            "accelerator": "GPU",
            "colab": {"provenance": [], "gpuType": "T4"},
            "kernelspec": {"display_name": "Python 3", "name": "python3"},
            "language_info": {"name": "python"},
        },
        "nbformat": 4,
        "nbformat_minor": 0,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(notebook, indent=1, ensure_ascii=False), encoding="utf-8")
    codes = sum(1 for k, _ in CELLS if k == "code")
    print(f"wrote {OUT}  ({len(CELLS)} cells: {codes} code, {len(CELLS) - codes} markdown)")


if __name__ == "__main__":
    main()
