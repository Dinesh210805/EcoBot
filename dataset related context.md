# Dataset Related Context

This document contains all code and scripts related to data collection, preprocessing, database seeding, and dataset generation for fine-tuning in the EcoBot project.

---

## 1. Data Collection Scripts

### `scraping/crawl_earth911.py`
```python
"""
Crawl earth911 recycling guide articles using Crawl4AI.
Reads URL list from data/raw/earth911_urls.json, skips already-scraped pages,
and saves each article as data/raw/earth911/<slug>.md.

Run: python scraping/crawl_earth911.py
     python scraping/crawl_earth911.py --limit 50   # partial run
"""
import argparse
import asyncio
import json
import re
import sys
from pathlib import Path

from crawl4ai import AsyncWebCrawler, BrowserConfig, CrawlerRunConfig

URLS_FILE = Path(__file__).resolve().parents[1] / "data" / "raw" / "earth911_urls.json"
OUTPUT_DIR = Path(__file__).resolve().parents[1] / "data" / "raw" / "earth911"

BATCH_SIZE = 5
BATCH_DELAY = 2.0  # seconds between batches (polite crawling)


def url_to_slug(url: str) -> str:
    match = re.search(r"/how-to-recycle-([a-z0-9\-]+)/?$", url)
    return match.group(1) if match else re.sub(r"[^a-z0-9\-]", "-", url.split("/")[-1])


async def crawl_one(crawler: AsyncWebCrawler, url: str) -> str | None:
    config = CrawlerRunConfig(
        page_timeout=45000,
        remove_overlay_elements=True,
        excluded_tags=["nav", "footer", "header", "aside", "script", "style"],
        verbose=False,
    )
    result = await crawler.arun(url=url, config=config)
    if not result.success:
        print(f"  FAIL {url}: {result.error_message}")
        return None
    return result.markdown or result.cleaned_html or ""


async def crawl_batch(crawler: AsyncWebCrawler, batch: list[str]) -> dict[str, str]:
    tasks = [crawl_one(crawler, url) for url in batch]
    results = await asyncio.gather(*tasks, return_exceptions=True)
    return {url: res for url, res in zip(batch, results) if isinstance(res, str) and res}


async def main(limit: int | None = None) -> None:
    if not URLS_FILE.exists():
        print(f"URL list not found: {URLS_FILE}")
        print("Run scraping/get_earth911_urls.py first.")
        sys.exit(1)

    with open(URLS_FILE) as f:
        all_urls: list[str] = json.load(f)

    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    # Skip already-scraped slugs
    existing_slugs = {p.stem for p in OUTPUT_DIR.glob("*.md")}
    pending = [u for u in all_urls if url_to_slug(u) not in existing_slugs]

    if limit:
        pending = pending[:limit]

    print(f"URLs total: {len(all_urls)}  |  already scraped: {len(existing_slugs)}  |  pending: {len(pending)}")

    browser_cfg = BrowserConfig(headless=True, verbose=False)
    saved = 0
    failed = 0

    async with AsyncWebCrawler(config=browser_cfg) as crawler:
        for batch_start in range(0, len(pending), BATCH_SIZE):
            batch = pending[batch_start : batch_start + BATCH_SIZE]
            batch_num = batch_start // BATCH_SIZE + 1
            total_batches = (len(pending) + BATCH_SIZE - 1) // BATCH_SIZE
            print(f"Batch {batch_num}/{total_batches}  ({batch_start + 1}–{min(batch_start + BATCH_SIZE, len(pending))})")

            results = await crawl_batch(crawler, batch)

            for url, markdown in results.items():
                slug = url_to_slug(url)
                out_path = OUTPUT_DIR / f"{slug}.md"
                content = f"<!-- source: {url} -->\n\n{markdown}"
                out_path.write_text(content, encoding="utf-8")
                saved += 1

            failed += len(batch) - len(results)

            if batch_start + BATCH_SIZE < len(pending):
                await asyncio.sleep(BATCH_DELAY)

    print(f"\nDone — saved: {saved}  |  failed: {failed}")
    print(f"Output directory: {OUTPUT_DIR}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--limit", type=int, default=None, help="Max articles to scrape (for testing)")
    args = parser.parse_args()
    asyncio.run(main(limit=args.limit))
```

### `scraping/crawl_cpcb.py`
```python
"""
Fetch CPCB government documents using Crawl4AI (HTML pages) and pdfplumber (PDF URLs).
No API key required — fully open source.

Run: python scraping/crawl_cpcb.py
     python scraping/crawl_cpcb.py --source swm_rules_2016  # single source
Output: data/raw/cpcb_pdfs/<name>.md
"""
import argparse
import asyncio
import io
import sys
import time
from pathlib import Path

import httpx
import pdfplumber
from crawl4ai import AsyncWebCrawler, BrowserConfig, CrawlerRunConfig

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from scraping.cpcb_sources import CPCB_SOURCES

OUTPUT_DIR = Path(__file__).resolve().parents[1] / "data" / "raw" / "cpcb_pdfs"
REQUEST_DELAY = 3.0  # seconds between requests — polite crawling of gov sites
PDF_DOWNLOAD_TIMEOUT = 60  # seconds


def extract_pdf_text(pdf_bytes: bytes) -> str:
    """Extract plain text from PDF bytes using pdfplumber."""
    text_parts: list[str] = []
    with pdfplumber.open(io.BytesIO(pdf_bytes)) as pdf:
        for page in pdf.pages:
            page_text = page.extract_text()
            if page_text:
                text_parts.append(page_text)
    return "\n\n".join(text_parts)


def fetch_pdf(url: str) -> str | None:
    """Download a PDF and extract its text content."""
    try:
        with httpx.Client(follow_redirects=True, timeout=PDF_DOWNLOAD_TIMEOUT, verify=False) as client:
            resp = client.get(url, headers={"User-Agent": "Mozilla/5.0 (research bot)"})
            resp.raise_for_status()
            return extract_pdf_text(resp.content)
    except httpx.HTTPStatusError as e:
        print(f"  HTTP {e.response.status_code} fetching PDF: {url}")
        return None
    except Exception as e:
        print(f"  PDF extraction error: {e}")
        return None


async def fetch_html(url: str) -> str | None:
    """Scrape an HTML page using Crawl4AI."""
    config = CrawlerRunConfig(
        page_timeout=60000,
        remove_overlay_elements=True,
        excluded_tags=["nav", "footer", "header", "aside", "script", "style"],
        verbose=False,
    )
    browser_cfg = BrowserConfig(headless=True, verbose=False)
    async with AsyncWebCrawler(config=browser_cfg) as crawler:
        result = await crawler.arun(url=url, config=config)
        if not result.success:
            err = (result.error_message or "").encode("ascii", errors="replace").decode("ascii")
            print(f"  Crawl4AI error: {err}")
            return None
        return result.markdown or result.cleaned_html or ""


async def fetch_source(source: dict) -> str | None:
    if source["type"] == "pdf":
        return fetch_pdf(source["url"])
    return await fetch_html(source["url"])


async def main(only_source: str | None = None) -> None:
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    sources = CPCB_SOURCES
    if only_source:
        sources = [s for s in CPCB_SOURCES if s["name"] == only_source]
        if not sources:
            print(f"Source '{only_source}' not found in cpcb_sources.py")
            sys.exit(1)

    saved = skipped = failed = 0

    for i, source in enumerate(sources, 1):
        out_path = OUTPUT_DIR / f"{source['name']}.md"

        if out_path.exists():
            print(f"[{i}/{len(sources)}] SKIP {source['name']} (already exists)")
            skipped += 1
            continue

        print(f"[{i}/{len(sources)}] {source['name']} [{source['type']}] — {source['description']}")
        content = await fetch_source(source)

        if content and content.strip():
            header = (
                f"<!-- source: {source['url']} -->\n"
                f"<!-- type: {source['type']} -->\n"
                f"<!-- description: {source['description']} -->\n\n"
            )
            out_path.write_text(header + content, encoding="utf-8")
            print(f"  Saved {len(content):,} chars -> {out_path.name}")
            saved += 1
        else:
            print(f"  No content extracted — skipping")
            failed += 1

        if i < len(sources):
            await asyncio.sleep(REQUEST_DELAY)

    print(f"\nDone — saved: {saved}  |  skipped: {skipped}  |  failed: {failed}")
    print(f"Output directory: {OUTPUT_DIR}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", default=None, help="Fetch a single source by name")
    args = parser.parse_args()
    asyncio.run(main(only_source=args.source))
```

---

## 2. Preprocessing & Distillation

### `scraping/convert_to_json.py`
```python
"""
Convert raw scraped earth911 markdown files into structured disposal guide JSON.
Uses Groq LLaMA 3 8B (round-robin across up to 3 API keys) to distill each
article into a typed disposal guide entry.

Run: python scraping/convert_to_json.py
     python scraping/convert_to_json.py --limit 10  # test with a small batch
Output: data/processed/disposal_guides.json
"""
import argparse
import json
import re
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from groq import Groq
from backend.config import get_settings
from scraping.tracker import mark_done, mark_failed, completed_keys

INPUT_DIR = Path(__file__).resolve().parents[1] / "data" / "raw" / "earth911"
OUTPUT_FILE = Path(__file__).resolve().parents[1] / "data" / "processed" / "disposal_guides.json"

SLEEP_BETWEEN_CALLS = 1.0
MAX_RETRIES_PER_KEY = 4
MODEL = "meta-llama/llama-4-scout-17b-16e-instruct"
STAGE = "convert_to_json"

DISTILL_PROMPT = """You are a waste disposal data extraction expert. Given raw markdown scraped from an earth911.com recycling guide page, extract a structured disposal guide entry.

Return a JSON object with EXACTLY this schema:
{
  "item": "<primary name of the waste item>",
  "aliases": ["<alternative name 1>", "<alternative name 2>"],
  "category": "<one of: wet_waste | dry_waste | hazardous | e_waste | sanitary | construction | non_recyclable>",
  "bin_color": "<one of: green | blue | red | black | grey>",
  "bin_label": "<human-readable bin label, e.g. 'Wet Waste', 'Dry Recyclable', 'Hazardous Waste'>",
  "recyclable": true or false,
  "reason": "<1-2 sentence explanation of why it goes in that bin>",
  "preparation_steps": ["<step 1>", "<step 2>", "<step 3>"],
  "safety_notes": "<safety warning if hazardous, or null>",
  "special_facility_required": true or false
}

Category mapping:
- wet_waste -> green bin (food scraps, garden waste, organic)
- dry_waste -> blue bin (paper, cardboard, glass, clean plastic, metal)
- hazardous -> red bin (batteries, chemicals, paint, pesticides, motor oil)
- e_waste -> red bin (electronics, cables, appliances)
- sanitary -> black bin (diapers, sanitary pads, medical waste)
- construction -> grey bin (rubble, tiles, wood from demolition)
- non_recyclable -> grey bin (contaminated/multi-layer plastics, dirty packaging)

Rules:
- preparation_steps must have at least 1 step
- reason must be at least 15 characters
- Return ONLY valid JSON, no markdown fences, no extra text"""


def build_clients(settings) -> list[Groq]:
    """Build Groq clients for all configured API keys."""
    keys = [settings.groq_api_key]
    if settings.groq_api_key_2:
        keys.append(settings.groq_api_key_2)
    if settings.groq_api_key_3:
        keys.append(settings.groq_api_key_3)
    return [Groq(api_key=k) for k in keys]


def distill_file(clients: list[Groq], md_path: Path, key_index: int) -> tuple[dict | None, int]:
    """
    Distill a markdown file into a structured entry.
    Returns (entry_or_None, next_key_index).
    Rotates to next key on rate-limit; skips exhausted keys.
    """
    content = md_path.read_text(encoding="utf-8")[:3000]
    n = len(clients)

    for attempt in range(n * MAX_RETRIES_PER_KEY):
        client = clients[key_index % n]
        key_label = f"key{(key_index % n) + 1}"
        try:
            completion = client.chat.completions.create(
                model=MODEL,
                messages=[
                    {"role": "system", "content": DISTILL_PROMPT},
                    {"role": "user", "content": f"Source file: {md_path.name}\n\n{content}"},
                ],
                temperature=0.1,
                max_tokens=1024,
            )
            raw = completion.choices[0].message.content.strip()
            raw = raw.replace("```json", "").replace("```", "").strip()

            if not raw:
                # Empty response — rotate key and retry
                print(f"  [{key_label}] empty response, retrying with next key...", end=" ", flush=True)
                key_index = (key_index + 1) % n
                time.sleep(1)
                continue

            # Extract the first complete JSON object (handles trailing text)
            brace_match = re.search(r"\{[\s\S]*\}", raw)
            if brace_match:
                raw = brace_match.group(0)

            entry = json.loads(raw)
            entry["source_file"] = md_path.name
            return entry, (key_index + 1) % n
        except json.JSONDecodeError as e:
            # Malformed JSON — retry with next key once, then give up
            print(f"  JSON parse error ({e}) — retrying...", end=" ", flush=True)
            key_index = (key_index + 1) % n
            time.sleep(1)
            continue
        except Exception as e:
            err_str = str(e)
            wait_match = re.search(r"try again in ([0-9.]+)s", err_str)
            if wait_match:
                wait = float(wait_match.group(1)) + 1
                # Try switching to next key immediately instead of waiting
                next_key = (key_index + 1) % n
                if next_key != key_index % n:
                    print(f"  [{key_label}] rate limited — switching to key{next_key + 1}")
                    key_index = next_key
                    continue
                # All keys tried for this window — wait it out
                print(f"  All keys rate limited — waiting {wait:.0f}s...")
                time.sleep(wait)
                continue
            print(f"  [{key_label}] API error: {e}")
            return None, (key_index + 1) % n

    print("  Max retries exceeded across all keys")
    return None, (key_index + 1) % n


def main(limit: int | None = None) -> None:
    settings = get_settings()
    clients = build_clients(settings)
    print(f"Loaded {len(clients)} Groq API key(s) — round-robin enabled")

    if not INPUT_DIR.exists():
        print(f"Input directory not found: {INPUT_DIR}")
        print("Run scraping/crawl_earth911.py first.")
        sys.exit(1)

    md_files = sorted(INPUT_DIR.glob("*.md"))
    if not md_files:
        print(f"No markdown files in {INPUT_DIR}")
        sys.exit(1)

    done = completed_keys(STAGE)
    print(f"Tracker: {len(done)} already completed")

    existing: dict[str, dict] = {}
    if OUTPUT_FILE.exists():
        with open(OUTPUT_FILE) as f:
            for entry in json.load(f):
                if entry.get("source_file"):
                    existing[entry["source_file"]] = entry

    pending = [f for f in md_files if f.name not in done]
    if limit:
        pending = pending[:limit]

    print(f"Files total: {len(md_files)}  |  pending: {len(pending)}")

    all_entries = list(existing.values())
    errors = 0
    key_index = 0

    for i, path in enumerate(pending, 1):
        print(f"[{i}/{len(pending)}] {path.name}... ", end="", flush=True)
        entry, key_index = distill_file(clients, path, key_index)
        if entry:
            all_entries.append(entry)
            mark_done(STAGE, path.name, MODEL, item=entry.get("item", ""))
            print(f"OK -- {entry.get('item', '?')} ({entry.get('category', '?')})")
        else:
            mark_failed(STAGE, path.name, MODEL)
            errors += 1
            print("FAILED")

        OUTPUT_FILE.parent.mkdir(parents=True, exist_ok=True)
        with open(OUTPUT_FILE, "w", encoding="utf-8") as f:
            json.dump(all_entries, f, indent=2, ensure_ascii=False)

        if i < len(pending):
            time.sleep(SLEEP_BETWEEN_CALLS)

    print(f"\nDone -- {len(all_entries)} entries saved  |  {errors} errors")
    print(f"Output: {OUTPUT_FILE}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--limit", type=int, default=None, help="Process only N files (for testing)")
    args = parser.parse_args()
    main(limit=args.limit)
```

---

## 3. Dataset Generation for Fine-Tuning

### `scraping/augment_dataset.py`
```python
"""
Generate Alpaca-format fine-tuning dataset from disposal_guides.json + india_specific.json.
Uses LLaMA 3 8B to generate 4 phrasing variations per item, then splits 90/10 train/test.

Run: python scraping/augment_dataset.py
Output: data/finetuning/train.jsonl + data/finetuning/test.jsonl
"""
import json
import random
import re
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from groq import Groq
from backend.config import get_settings
from backend.prompts import CLASSIFIER_SYSTEM
from scraping.tracker import mark_done, mark_failed, completed_keys

DISPOSAL_GUIDES = Path(__file__).resolve().parents[1] / "data" / "processed" / "disposal_guides.json"
INDIA_SPECIFIC = Path(__file__).resolve().parents[1] / "data" / "processed" / "india_specific.json"
TRAIN_FILE = Path(__file__).resolve().parents[1] / "data" / "finetuning" / "train.jsonl"
TEST_FILE = Path(__file__).resolve().parents[1] / "data" / "finetuning" / "test.jsonl"
PARTIAL_FILE = Path(__file__).resolve().parents[1] / "data" / "finetuning" / "augment_partial.jsonl"

VARIATIONS_PER_ITEM = 4
VARIATION_MODEL = "meta-llama/llama-4-scout-17b-16e-instruct"
SLEEP_BETWEEN_CALLS = 1.0
RANDOM_SEED = 42
TEST_SPLIT = 0.10
STAGE = "augment_dataset"

VARIATION_PROMPT = """Generate {n} different ways a person might ask or describe this waste item: "{item}"

Mix formal and casual language. Include:
- Casual phrasing ("my old phone", "broken charger")
- Indian English ("paani ki bottle", "kadak carton")
- Common misspellings ("baterry", "plastik bag")
- Partial descriptions ("the foil thing from medicine pack")
- Context clues ("leftover paint from renovation")

Return ONLY a JSON array of strings, no extra text."""


def build_alpaca_entry(input_text: str, output: dict) -> dict:
    return {
        "instruction": CLASSIFIER_SYSTEM,
        "input": f"Classify this waste item: {input_text}",
        "output": output,  # dict, not a JSON string
    }


def guide_to_output(guide: dict) -> dict:
    return {
        "category": guide.get("category", ""),
        "bin_color": guide.get("bin_color", ""),
        "bin_label": guide.get("bin_label", ""),
        "recyclable": guide.get("recyclable", False),
        "confidence": "high",
        "reason": guide.get("reason", ""),
        "preparation_steps": guide.get("preparation_steps", []),
        "safety_notes": guide.get("safety_notes"),
        "special_facility_required": guide.get("special_facility_required", False),
    }


def build_clients(settings) -> list[Groq]:
    keys = [settings.groq_api_key]
    if settings.groq_api_key_2:
        keys.append(settings.groq_api_key_2)
    if settings.groq_api_key_3:
        keys.append(settings.groq_api_key_3)
    return [Groq(api_key=k) for k in keys]


def generate_variations(clients: list[Groq], item: str, key_index: int) -> tuple[list[str], int]:
    n = len(clients)
    for attempt in range(n * 3):
        client = clients[key_index % n]
        key_label = f"key{(key_index % n) + 1}"
        try:
            completion = client.chat.completions.create(
                model=VARIATION_MODEL,
                messages=[
                    {"role": "user", "content": VARIATION_PROMPT.format(item=item, n=VARIATIONS_PER_ITEM)},
                ],
                temperature=0.8,
                max_tokens=512,
            )
            raw = completion.choices[0].message.content.strip()
            raw = raw.replace("```json", "").replace("```", "").strip()
            variations = json.loads(raw)
            return [v for v in variations if isinstance(v, str)][:VARIATIONS_PER_ITEM], (key_index + 1) % n
        except Exception as e:
            err_str = str(e)
            wait_match = re.search(r"try again in ([0-9.]+)s", err_str)
            if wait_match:
                next_key = (key_index + 1) % n
                if next_key != key_index % n:
                    print(f"  [{key_label}] rate limited -- switching to key{next_key + 1}", end=" ", flush=True)
                    key_index = next_key
                    continue
                wait = float(wait_match.group(1)) + 1
                print(f"  All keys rate limited -- waiting {wait:.0f}s...", end=" ", flush=True)
                time.sleep(wait)
                continue
            print(f"  Variation error for '{item}': {e}")
            return [], (key_index + 1) % n
    return [], (key_index + 1) % n


def load_guides() -> list[dict]:
    guides = []
    for path in (DISPOSAL_GUIDES, INDIA_SPECIFIC):
        if path.exists():
            with open(path) as f:
                data = json.load(f)
                guides.extend(data)
                print(f"  Loaded {len(data)} entries from {path.name}")
        else:
            print(f"  WARNING: {path.name} not found — skipping")
    return guides


def main() -> None:
    settings = get_settings()
    clients = build_clients(settings)
    print(f"Loaded {len(clients)} Groq API key(s) -- round-robin enabled")

    print("Loading disposal guides...")
    guides = load_guides()
    if not guides:
        print("No guides loaded -- run convert_to_json.py first.")
        sys.exit(1)

    print(f"Total guides: {len(guides)}")

    TRAIN_FILE.parent.mkdir(parents=True, exist_ok=True)

    done = completed_keys(STAGE)
    print(f"Tracker: {len(done)} items already augmented")

    # Load previously saved partial entries
    all_entries: list[dict] = []
    if PARTIAL_FILE.exists():
        with open(PARTIAL_FILE, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line:
                    all_entries.append(json.loads(line))
        print(f"Resumed {len(all_entries)} partial entries from disk")

    key_index = 0
    pending = [g for g in guides if g.get("item") and g["item"] not in done]
    print(f"Pending: {len(pending)} items")

    with open(PARTIAL_FILE, "a", encoding="utf-8") as partial_f:
        for i, guide in enumerate(pending, 1):
            item_name = guide["item"]
            print(f"[{i}/{len(pending)}] {item_name}... ", end="", flush=True)
            output = guide_to_output(guide)

            item_entries: list[dict] = [build_alpaca_entry(item_name, output)]
            for alias in guide.get("aliases", []):
                if alias:
                    item_entries.append(build_alpaca_entry(alias, output))

            variations, key_index = generate_variations(clients, item_name, key_index)
            for v in variations:
                item_entries.append(build_alpaca_entry(v, output))

            for e in item_entries:
                partial_f.write(json.dumps(e, ensure_ascii=False) + "\n")
            partial_f.flush()

            all_entries.extend(item_entries)
            mark_done(STAGE, item_name, VARIATION_MODEL, variations=len(variations))
            print(f"{len(variations)} variations  (total so far: {len(all_entries)})")
            time.sleep(SLEEP_BETWEEN_CALLS)

    # Shuffle and split
    rng = random.Random(RANDOM_SEED)
    rng.shuffle(all_entries)

    split_idx = int(len(all_entries) * (1 - TEST_SPLIT))
    train_entries = all_entries[:split_idx]
    test_entries = all_entries[split_idx:]

    def write_jsonl(path: Path, entries: list[dict]) -> None:
        with open(path, "w", encoding="utf-8") as f:
            for entry in entries:
                f.write(json.dumps(entry, ensure_ascii=False) + "\n")

    write_jsonl(TRAIN_FILE, train_entries)
    write_jsonl(TEST_FILE, test_entries)

    print(f"\nDone!")
    print(f"  Train: {len(train_entries):,} examples -> {TRAIN_FILE}")
    print(f"  Test:  {len(test_entries):,} examples -> {TEST_FILE}")


if __name__ == "__main__":
    main()
```

---

## 4. Database Seeding & Storage Scripts

### `scripts/seed_chromadb.py`
```python
"""
Embed processed JSON documents into ChromaDB collections.
Run: python -m scripts.seed_chromadb
     python -m scripts.seed_chromadb --clear

Disposal guide format (disposal_guides.json, india_specific.json):
  [{item, aliases, category, bin_color, bin_label, recyclable,
    reason, preparation_steps, safety_notes, special_facility_required}, ...]

Env facts / product KB format (env_facts.json, product_kb.json):
  [{id, text, metadata: {...}}, ...]
"""
import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from backend.db.chroma_db import upsert_documents, collection_count, get_collection, get_client, EMBED_FN
from backend.config import get_settings

settings = get_settings()
PROCESSED_DIR = Path(__file__).resolve().parents[1] / "data" / "processed"


# ---------------------------------------------------------------------------
# Transformers — convert each file's native format to {id, text, metadata}
# ---------------------------------------------------------------------------

def _disposal_guide_to_doc(entry: dict, idx: int) -> dict:
    item = entry.get("item", f"item_{idx}")
    reason = entry.get("reason", "")
    steps = entry.get("preparation_steps", [])
    safety = entry.get("safety_notes") or ""
    aliases = ", ".join(entry.get("aliases", []))

    parts = [f"Waste item: {item}."]
    if aliases:
        parts.append(f"Also known as: {aliases}.")
    parts.append(f"Category: {entry.get('category', '')}.")
    if reason:
        parts.append(reason)
    if steps:
        parts.append("How to dispose: " + " ".join(steps))
    if safety:
        parts.append(f"Safety note: {safety}")

    text = " ".join(parts)
    doc_id = f"disposal_{idx:04d}_{item.lower().replace(' ', '_')[:40]}"

    metadata = {
        "item": item,
        "category": entry.get("category", ""),
        "bin_color": entry.get("bin_color", ""),
        "bin_label": entry.get("bin_label", ""),
        "recyclable": str(entry.get("recyclable", False)),
        "special_facility_required": str(entry.get("special_facility_required", False)),
    }
    if entry.get("source_file"):
        metadata["source_file"] = entry["source_file"]

    return {"id": doc_id, "text": text, "metadata": metadata}


def _passthrough_doc(entry: dict, idx: int) -> dict:
    """For env_facts / product_kb which are already in {id, text, metadata} format."""
    if "id" not in entry or "text" not in entry:
        raise ValueError(f"Entry at index {idx} missing required 'id' or 'text' fields")
    return entry


# ---------------------------------------------------------------------------
# Seeding logic
# ---------------------------------------------------------------------------

def seed_disposal_guides() -> None:
    """Merge disposal_guides.json + india_specific.json → disposal_guides collection."""
    collection_name = settings.chroma_disposal_collection
    all_entries: list[dict] = []

    for filename in ("disposal_guides.json", "india_specific.json"):
        path = PROCESSED_DIR / filename
        if not path.exists():
            print(f"  [SKIP] {filename} not found")
            continue
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        print(f"  Loaded {len(data)} entries from {filename}")
        all_entries.extend(data)

    if not all_entries:
        print(f"[SKIP] No disposal guide files found — {collection_name} will be empty")
        return

    documents = [_disposal_guide_to_doc(e, i) for i, e in enumerate(all_entries)]

    batch_size = 100
    for i in range(0, len(documents), batch_size):
        upsert_documents(collection_name, documents[i : i + batch_size])
        print(f"  Upserted {min(i + batch_size, len(documents))}/{len(documents)}…")

    print(f"[OK] {collection_name}: {collection_count(collection_name)} total documents")


def seed_passthrough(filename: str, collection_name: str) -> None:
    """Seed files already in {id, text, metadata} format."""
    path = PROCESSED_DIR / filename
    if not path.exists():
        print(f"[SKIP] {filename} not found — {collection_name} will be empty")
        return

    with open(path, encoding="utf-8") as f:
        data = json.load(f)

    if not isinstance(data, list):
        print(f"[ERROR] {filename} must be a JSON array")
        return

    try:
        documents = [_passthrough_doc(e, i) for i, e in enumerate(data)]
    except ValueError as exc:
        print(f"[ERROR] {filename}: {exc}")
        return

    batch_size = 100
    for i in range(0, len(documents), batch_size):
        upsert_documents(collection_name, documents[i : i + batch_size])
        print(f"  Upserted {min(i + batch_size, len(documents))}/{len(documents)}…")

    print(f"[OK] {collection_name}: {collection_count(collection_name)} total documents")


def clear_all() -> None:
    client = get_client()
    for name in (
        settings.chroma_disposal_collection,
        settings.chroma_facts_collection,
        settings.chroma_products_collection,
    ):
        try:
            client.delete_collection(name)
            print(f"[CLEAR] Deleted {name}")
        except Exception:
            pass
        client.get_or_create_collection(
            name=name,
            embedding_function=EMBED_FN,
            metadata={"hnsw:space": "cosine"},
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--clear", action="store_true", help="Clear collections before seeding")
    args = parser.parse_args()

    if args.clear:
        clear_all()

    print("\nSeeding ChromaDB...")

    print(f"\n>> {settings.chroma_disposal_collection}")
    seed_disposal_guides()

    print(f"\n>> {settings.chroma_facts_collection}")
    seed_passthrough("env_facts.json", settings.chroma_facts_collection)

    print(f"\n>> {settings.chroma_products_collection}")
    seed_passthrough("product_kb.json", settings.chroma_products_collection)

    print("\nDone.")
```

### `scripts/init_db.py`
```python
"""
Initialize SQLite database and seed waste_items + facilities from CSV files.
Run: python -m scripts.init_db
"""
import csv
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from backend.db.sqlite_db import init_schema, insert_facility, insert_waste_item, get_db

DATA_DIR = Path(__file__).resolve().parents[1] / "data"


def seed_facilities():
    csv_path = DATA_DIR / "facilities.csv"
    if not csv_path.exists():
        print(f"[SKIP] {csv_path} not found")
        return

    with open(csv_path, newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        count = 0
        for row in reader:
            row["accepted_categories"] = json.loads(row.get("accepted_categories", "[]"))
            row["latitude"] = float(row["latitude"]) if row.get("latitude") else None
            row["longitude"] = float(row["longitude"]) if row.get("longitude") else None
            row["verified"] = row.get("verified", "0") in ("1", "true", "True")
            insert_facility(row)
            count += 1
    print(f"[OK] Seeded {count} facilities")


def seed_waste_items():
    csv_path = DATA_DIR / "waste_items.csv"
    if not csv_path.exists():
        print(f"[SKIP] {csv_path} not found")
        return

    with open(csv_path, newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        count = 0
        for row in reader:
            row["aliases"] = json.loads(row.get("aliases", "[]"))
            row["preparation_steps"] = json.loads(row.get("preparation_steps", "[]"))
            row["hazardous"] = row.get("hazardous", "0") in ("1", "true", "True")
            row["recyclable"] = row.get("recyclable", "0") in ("1", "true", "True")
            row["special_facility_required"] = row.get("special_facility_required", "0") in ("1", "true", "True")
            insert_waste_item(row)
            count += 1
    print(f"[OK] Seeded {count} waste items")


def verify():
    with get_db() as conn:
        facilities = conn.execute("SELECT COUNT(*) FROM facilities").fetchone()[0]
        items = conn.execute("SELECT COUNT(*) FROM waste_items").fetchone()[0]
        bins = conn.execute("SELECT COUNT(*) FROM bin_colors").fetchone()[0]
    print(f"[DB] facilities={facilities}, waste_items={items}, bin_colors={bins}")


if __name__ == "__main__":
    print("Initializing EcoBot database...")
    init_schema()
    seed_facilities()
    seed_waste_items()
    verify()
    print("Done.")
```

---

## Explanation: How it's wired together

The dataset pipeline follows a linear "Collect → Distill → Augment → Seed" flow.

1. **Collection (`crawl_earth911.py` / `crawl_cpcb.py`)**: These scripts are run first. They scrape public recycling data from the web and government PDFs. The raw text is saved as markdown files in `data/raw/`.

2. **Distillation (`convert_to_json.py`)**: The raw markdown is too messy for an LLM. This script sends each file to the Groq API, which extracts a structured JSON object (item name, category, bin color, etc.). These are saved as the "Ground Truth" knowledge base in `data/processed/`.

3. **Augmentation (`augment_dataset.py`)**: To fine-tune the local model, we need training data in a specific format. This script takes the structured JSON, uses an LLM to generate 4-5 different ways a user might ask about an item (including Indian English and common typos), and saves them as JSONL files in `data/finetuning/`.

4. **Storage/Ingestion (`seed_chromadb.py` / `init_db.py`)**: These are the final "wiring" steps that move processed data into the databases used by the live application:
    - `seed_chromadb.py` converts the JSON into vectors and saves them in **ChromaDB** for semantic search (RAG).
    - `init_db.py` reads CSV seed data and populates **SQLite** for fast, exact lookups (like bin colors and facility locations).

**How to get advice:**
When you give this to an AI agent, ask it to look at the `DISTILL_PROMPT` in `convert_to_json.py` and the `VARIATION_PROMPT` in `augment_dataset.py` to see if the logic matches your current needs for waste classification.
