# EcoBot Fine-Tuning Guide

Fine-tunes `meta-llama/Meta-Llama-3-8B-Instruct` with QLoRA into a fast, structured JSON waste classifier. The output is a GGUF model served locally via Ollama.

---

## Overview of the Pipeline

```
disposal_guides.json + india_specific.json
          │
          ▼
  augment_dataset.py          ← generates phrasing variations via Groq API
          │
          ▼
  train.jsonl + test.jsonl    ← Alpaca-format, 90/10 split
          │
          ▼
  Upload to Kaggle/Colab
          │
          ▼
  ecobot_finetune.ipynb       ← QLoRA training + GGUF conversion
          │
          ▼
  ecobot-classifier.Q4_K_M.gguf
          │
          ▼
  ollama create ecobot-classifier -f Modelfile
          │
          ▼
  backend runs with CLASSIFIER_MODE=ollama
```

---

## Step 1 — Prepare source data

The source data lives in two files:

| File | Items | Purpose |
|---|---|---|
| `data/processed/disposal_guides.json` | 122 | Global and general waste items |
| `data/processed/india_specific.json` | 18 | India-specific items (agarbatti, dahi pouch, etc.) |

**Before running the dataset generator, verify both files exist and have valid entries:**

```bash
python -c "
import json
from pathlib import Path
for f in ['disposal_guides.json', 'india_specific.json']:
    data = json.loads(Path('data/processed/' + f).read_text(encoding='utf-8'))
    print(f'{f}: {len(data)} items')
    # Spot-check required fields
    for entry in data:
        assert 'item' in entry, f'Missing item in {entry}'
        assert 'category' in entry, f'Missing category in {entry}'
        assert 'bin_color' in entry
"
```

**Each entry must have these fields:**

```json
{
  "item": "Glass Bottle",
  "aliases": ["glass jar", "kach ki botal"],
  "category": "dry_waste",
  "bin_color": "blue",
  "bin_label": "Dry Recyclable",
  "recyclable": true,
  "reason": "Glass is 100% recyclable and can be reused infinitely.",
  "preparation_steps": ["Rinse thoroughly", "Remove metal lids"],
  "safety_notes": null,
  "special_facility_required": false
}
```

Required: `item`, `category`, `bin_color`, `bin_label`, `recyclable`, `reason`  
Optional but strongly recommended: `aliases`, `preparation_steps`, `safety_notes`

**Category values** (must be exactly one of):
- `wet_waste` — biodegradable, food waste, garden waste
- `dry_waste` — recyclable paper, plastic, metal, glass
- `hazardous` — batteries, chemicals, paint, medicines
- `e_waste` — electronics, cables, bulbs, phones
- `sanitary` — diapers, pads, medical waste
- `construction` — bricks, tiles, cement, rubble
- `non_recyclable` — laminated packaging, soiled wrappers, broken crockery

**Bin color values** (must match category):
- `green` → wet_waste
- `blue` → dry_waste
- `red` → hazardous, e_waste
- `black` → sanitary
- `grey` → construction, non_recyclable

---

## Step 2 — Generate the augmented dataset

The script `scraping/augment_dataset.py` reads all source guides, generates 4 natural-language phrasing variations per item via Groq API (LLaMA 4 Scout), and writes Alpaca-format JSONL files.

### Current state check

```bash
python -c "
from pathlib import Path
from scraping.tracker import completed_keys

done = completed_keys('augment_dataset')
print(f'Already augmented: {len(done)} items')

import json
guides = []
for f in ['disposal_guides.json', 'india_specific.json']:
    p = Path('data/processed') / f
    if p.exists():
        guides.extend(json.loads(p.read_text(encoding='utf-8')))

pending = [g for g in guides if g.get('item') and g['item'] not in done]
print(f'Pending: {len(pending)} items')

partial = Path('data/finetuning/augment_partial.jsonl')
if partial.exists():
    lines = sum(1 for l in partial.open(encoding='utf-8') if l.strip())
    print(f'Partial file: {lines} examples already saved')
"
```

### Run the generator

The script is **resumable** — it reads the tracker and `augment_partial.jsonl` and skips items already completed. You can safely stop and restart it at any time.

```bash
# From the project root
python scraping/augment_dataset.py
```

Expected output per item:
```
[1/140] Glass Bottle... 4 variations  (total so far: 7)
[2/140] Battery... 4 variations  (total so far: 14)
```

**Rate limiting:** The script uses 3 Groq API keys in round-robin. If all keys hit the rate limit it will wait automatically and continue. On a full run of 140 items with 3 keys this takes about 10–15 minutes.

### Final output

After the run completes, you will have:

| File | Expected size |
|---|---|
| `data/finetuning/train.jsonl` | ~1,100–1,300 examples |
| `data/finetuning/test.jsonl` | ~120–150 examples |
| `data/finetuning/augment_partial.jsonl` | Same total (intermediate, can delete after) |

The split is 90% train / 10% test, shuffled with seed 42 for reproducibility.

### What each example looks like

```json
{
  "instruction": "You are EcoBot, an expert waste classification assistant for India.\nClassify the given waste item and respond ONLY with valid JSON...",
  "input": "Classify this waste item: that old glass botal I found",
  "output": {
    "category": "dry_waste",
    "bin_color": "blue",
    "bin_label": "Dry Recyclable",
    "recyclable": true,
    "confidence": "high",
    "reason": "Glass is 100% recyclable...",
    "preparation_steps": ["Rinse thoroughly", "Remove metal lids"],
    "safety_notes": null,
    "special_facility_required": false
  }
}
```

The `input` field is the varied phrasing (casual, Indian English, misspelled, context clues). The `output` is always the ground-truth structured JSON from the source guide.

### Validate the dataset before uploading

```bash
python scraping/augment_dataset.py --validate
```

This checks every line in both JSONL files without making any API calls.

---

## Step 3 — Upload dataset to Kaggle

The notebook expects the files at a specific Kaggle dataset path.

1. Go to [kaggle.com/datasets](https://www.kaggle.com/datasets) → **New Dataset**
2. Name it `ecobot-qlora-finetune-dataset`
3. Upload both files:
   - `data/finetuning/train.jsonl`
   - `data/finetuning/test.jsonl`
4. Set visibility to **Private**
5. Note your Kaggle username (default in notebook: `dinesh210805`)

If your username differs, update this line in Cell 3 of the notebook:

```python
TRAIN_DATA_PATH = '/kaggle/input/datasets/YOUR_USERNAME/ecobot-qlora-finetune-dataset/train.jsonl'
TEST_DATA_PATH  = '/kaggle/input/datasets/YOUR_USERNAME/ecobot-qlora-finetune-dataset/test.jsonl'
```

---

## Step 4 — Run the fine-tuning notebook

Open `fine_tuning/ecobot_finetune.ipynb` in Kaggle or Google Colab.

### Kaggle setup

1. Go to [kaggle.com/code](https://www.kaggle.com/code) → **New Notebook** → **Import** → upload `ecobot_finetune.ipynb`
2. **Settings → Accelerator → GPU T4 x2** (free tier, ~30 GPU hours/week)
3. **Settings → Secrets** → add secret named `HF_TOKEN` with your Hugging Face token
   - Get token at: [huggingface.co/settings/tokens](https://huggingface.co/settings/tokens) — needs **read** access to `meta-llama/Meta-Llama-3-8B-Instruct`
   - You must accept the Meta LLaMA 3 license on HuggingFace before the token works
4. **Data → Add Dataset** → search for your `ecobot-qlora-finetune-dataset` and add it
5. **Run All**

### Google Colab setup

1. Upload the notebook to Colab
2. **Runtime → Change runtime type → GPU (T4)**
3. In Cell 3, change the data paths:
   ```python
   TRAIN_DATA_PATH = '/content/train.jsonl'
   TEST_DATA_PATH  = '/content/test.jsonl'
   ```
4. In a cell before Cell 3, upload your files:
   ```python
   from google.colab import files
   uploaded = files.upload()  # select train.jsonl and test.jsonl
   ```
5. Set your HF token:
   ```python
   import os
   os.environ['HF_TOKEN'] = 'hf_...'  # paste your token
   ```
6. **Run All** — skip Cell 12 (Kaggle download) if on Colab; use Cell 12 to download instead

### What the notebook does

| Cell | Action | Time |
|---|---|---|
| 1 | Install dependencies | 3–5 min |
| 2 | GPU check | instant |
| 3 | Set configuration | instant |
| 4 | Load LLaMA 3 8B in 4-bit | 5–8 min |
| 5 | Apply LoRA adapters | instant |
| 6 | Load + format dataset | 1–2 min |
| 7 | **Train (3 epochs)** | **45–90 min** |
| 8 | Merge LoRA into base model | 10–15 min |
| 9 | Convert to GGUF + quantize Q4_K_M | 15–20 min |
| 10 | Write Modelfile | instant |
| 11 | Inference test | 2–3 min |
| 12 | Download GGUF + Modelfile | varies |

**Total: ~2–3 hours on a free T4 GPU**

### Key hyperparameters (Cell 3)

| Parameter | Value | Notes |
|---|---|---|
| `LORA_R` | 16 | Adapter rank; increase to 32 for more capacity, but slower |
| `LORA_ALPHA` | 32 | Scaling factor (typically 2× rank) |
| `LORA_DROPOUT` | 0.05 | Regularization |
| `EPOCHS` | 3 | 3 is good for ~1,200 examples; increase to 5 if eval loss is still dropping |
| `LEARNING_RATE` | 2e-4 | Standard for QLoRA |
| `MAX_SEQ_LEN` | 1024 | Covers all examples in the dataset |
| `BATCH_SIZE` | 4 | Per-device batch size |
| `GRAD_ACCUM` | 4 | Effective batch = 16 |

**Watch the eval loss** in the training logs. It should decrease steadily. If it plateaus after epoch 1 with a high value (>0.5), the dataset may be too small — add more items to the source guides and regenerate.

---

## Step 5 — Download and register with Ollama

After the notebook completes:

1. Download from Kaggle output: `ecobot-classifier.Q4_K_M.gguf` and `Modelfile`
   - Kaggle: output panel → download
   - Colab: Cell 12 downloads automatically

2. Place both files in a local directory, e.g. `~/ecobot-model/`

3. Register with Ollama:

```bash
# Make sure Ollama is running
ollama serve

# Register the model (edit path in Modelfile if needed)
ollama create ecobot-classifier -f ~/ecobot-model/Modelfile

# Test it
ollama run ecobot-classifier "Classify this waste item: old newspaper"
```

Expected output:
```json
{"category": "dry_waste", "bin_color": "blue", "bin_label": "Dry Recyclable", "recyclable": true, "confidence": "high", ...}
```

4. Switch EcoBot to use the local model:

```bash
# In .env
CLASSIFIER_MODE=ollama
OLLAMA_BASE_URL=http://localhost:11434
OLLAMA_MODEL=ecobot-classifier
```

5. Restart the server and run tests:

```bash
uvicorn backend.main:app --reload
pytest tests/ -v
```

---

## Troubleshooting

### `augment_dataset.py` fails mid-run

The script is resumable. Just re-run it. The tracker (`data/pipeline_tracker.json`) records which items completed, and `augment_partial.jsonl` stores their examples. Already-done items are skipped automatically.

If the tracker is out of sync with `augment_partial.jsonl` (e.g., you deleted the tracker), delete `augment_partial.jsonl` and the tracker entry for `augment_dataset`, then re-run from scratch.

### Groq rate limit errors

The script rotates across 3 API keys and waits automatically. If you see repeated wait messages, the keys are all rate-limited simultaneously. Wait 1–2 minutes and restart the script — it will resume from where it stopped.

### CUDA out of memory during training

Reduce `BATCH_SIZE` from 4 to 2 and increase `GRAD_ACCUM` from 4 to 8 (same effective batch size). If it still fails, reduce `MAX_SEQ_LEN` to 768.

### `convert_hf_to_gguf.py` not found

The GGUF conversion script name changed in newer llama.cpp versions. Cell 9 uses `convert_hf_to_gguf.py`. If it fails, run:
```bash
ls /kaggle/working/llama.cpp/
```
and update the script name in Cell 9 to match what's there (may be `convert.py` in older versions).

### Ollama model produces malformed JSON

The model outputs raw JSON — if it adds markdown fences or prose, the temperature is too high. The Modelfile sets `temperature 0.1` which is correct. If you're testing via `ollama run` interactively, add `--temperature 0.1` explicitly.

### `CLASSIFIER_MODE=ollama` but Ollama isn't running

The backend falls back to Groq automatically if Ollama is unreachable. Check `backend/tools/classify_tool.py` — it catches connection errors and switches mode.

---

## File reference

| File | Purpose |
|---|---|
| `data/processed/disposal_guides.json` | Source of truth for item → category mapping |
| `data/processed/india_specific.json` | India-specific additions |
| `data/finetuning/train.jsonl` | Training set (Alpaca format) |
| `data/finetuning/test.jsonl` | Held-out eval set |
| `data/finetuning/augment_partial.jsonl` | Resume checkpoint (intermediate) |
| `data/pipeline_tracker.json` | Tracks which items were augmented |
| `scraping/augment_dataset.py` | Dataset generator script |
| `fine_tuning/ecobot_finetune.ipynb` | QLoRA training notebook |
