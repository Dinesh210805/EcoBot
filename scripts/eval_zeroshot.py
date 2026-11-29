"""
Zero-shot evaluation: batches items through gemma4-e4b via litert-lm server,
compares predicted category vs ground truth. Output: data/failure_set.json
"""
import json, sys, time
from pathlib import Path
import subprocess, atexit
import httpx

BASE = Path(__file__).resolve().parents[1]

CLASSIFIER_SYSTEM = """You are EcoBot, an expert waste classification assistant for India.
Classify the given waste items and respond ONLY with valid JSON array matching this schema:

[
  {
    "item": "<original item name>",
    "category": "<wet_waste|dry_waste|hazardous|e_waste|sanitary|construction|non_recyclable>",
    "bin_color": "<green|blue|red|black|grey>",
    "bin_label": "<string>",
    "recyclable": <true|false>,
    "confidence": "<high|medium|low>",
    "reason": "<one sentence explanation>",
    "preparation_steps": ["<step1>", "<step2>"],
    "safety_notes": "<string or null>",
    "special_facility_required": <true|false>
  }
]

Categories:
- wet_waste -> green bin (food scraps, garden waste, biodegradable)
- dry_waste -> blue bin (paper, plastic, metal, glass that is recyclable)
- hazardous -> red bin (batteries, chemicals, paint, medicines)
- e_waste -> red bin (electronics, cables, bulbs)
- sanitary -> black bin (diapers, sanitary pads, medical waste)
- construction -> grey bin (bricks, cement, tiles)
- non_recyclable -> grey bin (soiled food wrappers, broken crockery)

Return ONLY the JSON array, no markdown, no explanation."""

VALID_CATEGORIES = {"wet_waste", "dry_waste", "hazardous", "e_waste", "sanitary", "construction", "non_recyclable"}
LITERTLM_PATH = r"C:\Users\Dinesh\.local\bin\litert-lm.exe"
PORT = 9379
BASE_URL = f"http://127.0.0.1:{PORT}"
BATCH_SIZE = 15


def load_items() -> list[dict]:
    items = []
    for fname in ["disposal_guides.json", "india_specific.json"]:
        path = BASE / "data" / "processed" / fname
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        for entry in data:
            item_name = entry.get("item", "")
            category = entry.get("category", "")
            if item_name and category:
                items.append({"item": item_name, "category": category})
    print(f"Loaded {len(items)} items ({len([i for i in items if i['category']=='wet_waste'])} wet, {len([i for i in items if i['category']=='dry_waste'])} dry, {len([i for i in items if i['category']=='hazardous'])} haz, {len([i for i in items if i['category']=='e_waste'])} e, {len([i for i in items if i['category']=='sanitary'])} san, {len([i for i in items if i['category']=='construction'])} const, {len([i for i in items if i['category']=='non_recyclable'])} non-rec)")
    return items


def start_server() -> subprocess.Popen:
    subprocess.run(["taskkill", "/f", "/im", "litert-lm.exe"], capture_output=True)
    proc = subprocess.Popen(
        [LITERTLM_PATH, "serve", "--port", str(PORT), "--host", "127.0.0.1"],
    )
    atexit.register(lambda: proc.terminate())
    return proc


def wait_for_server(timeout: int = 180) -> bool:
    for i in range(timeout):
        try:
            r = httpx.get(f"{BASE_URL}/v1/models", timeout=3.0)
            if r.status_code == 200:
                print(f"Server ready after {i+1}s")
                return True
        except Exception:
            pass
        time.sleep(1)
    return False


def classify_batch(client: httpx.Client, items: list[dict], model_id: str) -> tuple[str, dict]:
    item_list = "\n".join(f"{i+1}. {entry['item']}" for i, entry in enumerate(items))
    user_prompt = f"Classify these waste items:\n{item_list}"
    payload = {
        "model": model_id,
        "messages": [
            {"role": "system", "content": CLASSIFIER_SYSTEM},
            {"role": "user", "content": user_prompt},
        ],
        "temperature": 0.0,
        "max_tokens": 4096,
    }
    t0 = time.time()
    resp = client.post(f"{BASE_URL}/v1/chat/completions", json=payload, timeout=600.0)
    t1 = time.time()
    resp.raise_for_status()
    body = resp.json()
    usage = body.get("usage", {})
    return body["choices"][0]["message"]["content"].strip(), {
        "elapsed": round(t1 - t0, 2),
        "prompt_tokens": usage.get("prompt_tokens", "?"),
        "completion_tokens": usage.get("completion_tokens", "?"),
        "total_tokens": usage.get("total_tokens", "?"),
    }


def parse_array_output(raw: str) -> list[dict] | None:
    text = raw.strip()
    if text.startswith("```"):
        lines = text.split("\n")
        text = "\n".join(lines[1:-1]) if len(lines) > 2 and lines[-1].strip() == "```" else "\n".join(lines[1:])
        text = text.strip()
    try:
        parsed = json.loads(text)
    except json.JSONDecodeError:
        return None
    if not isinstance(parsed, list):
        return None
    for entry in parsed:
        cat = entry.get("category", "")
        if cat not in VALID_CATEGORIES:
            return None
    return parsed


def main():
    t_start = time.time()
    items = load_items()

    model_id = "gemma4-e4b"
    print(f"Using model: {model_id}")
    print(f"Batch size:  {BATCH_SIZE}")
    print(f"Total items: {len(items)}")

    print("Starting litert-lm server...")
    proc = start_server()
    if not wait_for_server():
        print("ERROR: server did not start")
        proc.terminate()
        sys.exit(1)

    output_path = BASE / "data" / "failure_set.json"

    def flush_failures():
        with open(output_path, "w", encoding="utf-8") as f:
            json.dump(failures, f, indent=2, ensure_ascii=False)

    failures = []
    cat_errors = 0
    fmt_errors = 0
    total = len(items)
    batch_times = []

    print("\n" + "=" * 80)

    try:
        with httpx.Client(base_url=BASE_URL) as client:
            batch_num = 0
            for start_idx in range(0, total, BATCH_SIZE):
                batch = items[start_idx:start_idx + BATCH_SIZE]
                batch_num += 1
                first = start_idx + 1
                last = start_idx + len(batch)
                print(f"\nBatch {batch_num}/{((total + BATCH_SIZE - 1)//BATCH_SIZE)} [{first}-{last}/{total}]")

                try:
                    raw, info = classify_batch(client, batch, model_id)
                except Exception as e:
                    rt = round(time.time() - t_start, 1)
                    print(f"  [t={rt}s] REQUEST FAILED: {e}")
                    for entry in batch:
                        fmt_errors += 1
                        failures.append({
                            "item": entry["item"],
                            "ground_truth": entry["category"],
                            "predicted": None,
                            "error_type": "format_error",
                            "raw_output": f"<request failed: {e}>",
                        })
                    flush_failures()
                    continue

                rt = round(time.time() - t_start, 1)
                elapsed = info["elapsed"]
                batch_times.append(elapsed)
                pts = info["prompt_tokens"]
                cts = info["completion_tokens"]
                tps = f"{round(pts/elapsed, 1)}" if isinstance(pts, int) and elapsed > 0 else "?"
                print(f"  inference: {elapsed}s | {pts}in/{cts}out tok | {tps} tok/s in")
                print(f"  cumulative elapsed: {rt}s")

                parsed = parse_array_output(raw)
                if parsed is None:
                    print(f"  PARSE FAILED — raw output preview: {raw[:200]}...")
                    for entry in batch:
                        fmt_errors += 1
                        failures.append({
                            "item": entry["item"],
                            "ground_truth": entry["category"],
                            "predicted": None,
                            "error_type": "format_error",
                            "raw_output": raw,
                        })
                    flush_failures()
                    continue

                batch_ok = 0
                batch_cat = 0
                batch_fmt = 0

                for i, entry in enumerate(batch):
                    truth = entry["category"]
                    if i >= len(parsed):
                        batch_fmt += 1
                        failures.append({
                            "item": entry["item"],
                            "ground_truth": truth,
                            "predicted": None,
                            "error_type": "format_error",
                            "raw_output": raw,
                        })
                        continue
                    predicted = parsed[i].get("category", "")
                    if predicted not in VALID_CATEGORIES:
                        batch_fmt += 1
                        failures.append({
                            "item": entry["item"],
                            "ground_truth": truth,
                            "predicted": predicted,
                            "error_type": "format_error",
                            "raw_output": json.dumps(parsed[i], ensure_ascii=False),
                        })
                        continue
                    if predicted != truth:
                        batch_cat += 1
                        failures.append({
                            "item": entry["item"],
                            "ground_truth": truth,
                            "predicted": predicted,
                            "error_type": "category_error",
                            "raw_output": json.dumps(parsed[i], ensure_ascii=False),
                        })
                    else:
                        batch_ok += 1

                cat_errors += batch_cat
                fmt_errors += batch_fmt
                per_item = round(elapsed / len(batch), 2)
                print(f"  results: {batch_ok} ok, {batch_cat} cat-err, {batch_fmt} fmt-err | {per_item}s/item avg")
                flush_failures()

    finally:
        proc.terminate()
        proc.wait(timeout=10)

    t_total = round(time.time() - t_start, 1)
    avg_batch = round(sum(batch_times) / len(batch_times), 2) if batch_times else 0

    output_path = BASE / "data" / "failure_set.json"

    print(f"\n{'=' * 60}")
    print(f"  TOTAL ITEMS:         {total}")
    print(f"  OK:                  {total - cat_errors - fmt_errors} ({(total - cat_errors - fmt_errors)/total*100:.1f}%)")
    print(f"  CATEGORY ERRORS:     {cat_errors} ({cat_errors/total*100:.1f}%)")
    print(f"  FORMAT ERRORS:       {fmt_errors} ({fmt_errors/total*100:.1f}%)")
    print(f"  TOTAL FAILURES:      {cat_errors + fmt_errors} ({(cat_errors + fmt_errors)/total*100:.1f}%)")
    print(f"  TOTAL WALL TIME:     {t_total}s")
    print(f"  AVG BATCH INFERENCE: {avg_batch}s")
    print(f"  FAILURE SET:         {output_path}")
    print(f"{'=' * 60}")
    print()

    # Category-level breakdown
    truth_counts = {}
    for entry in items:
        c = entry["category"]
        truth_counts.setdefault(c, {"total": 0, "cat_err": 0, "fmt_err": 0})
        truth_counts[c]["total"] += 1
    for f in failures:
        c = f["ground_truth"]
        if f["error_type"] == "category_error":
            truth_counts[c]["cat_err"] += 1
        else:
            truth_counts[c]["fmt_err"] += 1
    print("Breakdown by category:")
    for cat in sorted(truth_counts.keys()):
        tc = truth_counts[cat]
        ok = tc["total"] - tc["cat_err"] - tc["fmt_err"]
        print(f"  {cat:20s}  {tc['total']:3d} total  {ok:3d} ok  {tc['cat_err']:3d} cat-err  {tc['fmt_err']:3d} fmt-err  ({ok/tc['total']*100:.0f}% ok)")


if __name__ == "__main__":
    main()
