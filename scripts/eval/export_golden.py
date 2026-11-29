"""Export a stratified golden set for the in-app evaluation screen.

Run:  python scripts/eval/export_golden.py

Why a separate small set rather than the full test split
--------------------------------------------------------
The in-app evaluator runs real inference on a phone. At a few seconds per item,
212 rows is a ten-minute run that drains battery and thermally throttles — and
throttling would corrupt the very latency numbers the screen exists to measure.
40 rows takes about two minutes and stays inside the thermal budget.

Stratification is what keeps 40 rows meaningful: every category and every
confidence level must appear, or the on-device accuracy number describes a
different distribution than the offline one and the two will disagree for
reasons that have nothing to do with the model.

These rows are held out — they come from `test.jsonl`, which the group-split in
`build_dataset.py` guarantees shares no item name with training.
"""

from __future__ import annotations

import json
import random
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts" / "finetune"))

from schema import extract_json  # noqa: E402

TEST = ROOT / "data" / "finetuning" / "v2" / "test.jsonl"
OUT = ROOT / "ecobot_app" / "assets" / "eval" / "golden.jsonl"
TARGET = 40
SEED = 3407


def main() -> None:
    rows = [json.loads(line) for line in
            TEST.read_text(encoding="utf-8").splitlines() if line.strip()]
    rng = random.Random(SEED)

    by_bucket: dict[tuple[str, str], list[dict]] = defaultdict(list)
    for row in rows:
        gold = extract_json(row["messages"][-1]["content"]) or {}
        # Skip multi-turn rows: the in-app runner issues a single turn, so a
        # conversation row would be scored against a prompt it never saw.
        if len(row["messages"]) > 3:
            continue
        # Skip RAG-grounded rows: on device the notes come from live retrieval,
        # not from the file, so baking them in would measure the wrong thing.
        if "Reference notes:" in row["messages"][-2]["content"]:
            continue
        by_bucket[(str(gold.get("category")), str(gold.get("confidence")))].append(row)

    # Round-robin across buckets so scarce ones (sanitary, unknown, low) are
    # represented before common ones fill the quota.
    buckets = sorted(by_bucket)
    for bucket in buckets:
        rng.shuffle(by_bucket[bucket])

    selected: list[dict] = []
    index = 0
    while len(selected) < TARGET and any(by_bucket[b] for b in buckets):
        bucket = buckets[index % len(buckets)]
        if by_bucket[bucket]:
            selected.append(by_bucket[bucket].pop())
        index += 1

    golden = []
    for row in selected:
        gold = extract_json(row["messages"][-1]["content"]) or {}
        item = row["messages"][-2]["content"].rsplit("Item:", 1)[-1].strip()
        golden.append({
            "item": item,
            "category": gold.get("category"),
            "confidence": gold.get("confidence"),
            "expects_question": bool(gold.get("clarification_question")),
        })

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(
        "\n".join(json.dumps(entry, ensure_ascii=False) for entry in golden) + "\n",
        encoding="utf-8",
    )

    categories: dict[str, int] = defaultdict(int)
    confidences: dict[str, int] = defaultdict(int)
    for entry in golden:
        categories[str(entry["category"])] += 1
        confidences[str(entry["confidence"])] += 1

    print(f"wrote {OUT}  ({len(golden)} rows, held out from test.jsonl)")
    print(f"  categories  {dict(sorted(categories.items()))}")
    print(f"  confidence  {dict(sorted(confidences.items()))}")
    print(f"  expects a question: {sum(e['expects_question'] for e in golden)}")


if __name__ == "__main__":
    main()
