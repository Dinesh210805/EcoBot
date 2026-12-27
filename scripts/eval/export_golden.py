"""Export the golden set for the in-app evaluation screen.

Run:  python scripts/eval/export_golden.py

Writes every single-turn row of `test.jsonl` as a bare item plus its gold answer.
- Multi-turn rows are skipped: the in-app runner sends one turn, so a
  conversation row would be scored against a prompt it never saw.
- Rows with baked-in `Reference notes:` are kept as the bare item: on device the
  notes come from live retrieval, and `rsplit("Item:")` drops the baked ones.

These rows are held out: `build_dataset.py` group-splits by item name, so none
of them appears in training.
"""

from __future__ import annotations

import json
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts" / "finetune"))

from schema import extract_json  # noqa: E402

TEST = ROOT / "data" / "finetuning" / "v2" / "test.jsonl"
OUT = ROOT / "ecobot_app" / "assets" / "eval" / "golden.jsonl"


def main() -> None:
    rows = [json.loads(line) for line in
            TEST.read_text(encoding="utf-8").splitlines() if line.strip()]

    golden = []
    for row in rows:
        if len(row["messages"]) > 3:
            continue
        gold = extract_json(row["messages"][-1]["content"]) or {}
        item = row["messages"][-2]["content"].rsplit("Item:", 1)[-1]
        item = item.removesuffix("Answer in English.").strip()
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

    categories = Counter(str(entry["category"]) for entry in golden)
    confidences = Counter(str(entry["confidence"]) for entry in golden)
    print(f"wrote {OUT}  ({len(golden)} rows, held out from test.jsonl)")
    print(f"  categories  {dict(sorted(categories.items()))}")
    print(f"  confidence  {dict(sorted(confidences.items()))}")
    print(f"  expects a question: {sum(e['expects_question'] for e in golden)}")


if __name__ == "__main__":
    main()
