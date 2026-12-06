"""Count answers in a replay file that are not in English (prompt rule 10).

Run:  python scripts/eval/language_check.py docs/eval/runs/v4-e2b-windows.predictions.jsonl

Prints, over every parsed answer:
- indian_script: an answer with letters U+0900-U+0DFF (Devanagari to Sinhala) in any
  text field. The app's `PromptContract.repair` drops such text, so on a run made
  after that guard this counts what slipped past it (expected 0).
- hinglish_reply: a reply in Latin letters with common Hindi words. A rough signal,
  read the rows it prints.
- template_reply / empty_reason: what the guard leaves when it drops a Hindi reply
  or reason. On a guarded run these count the model's own slips in those fields.
  A dropped step or safety note leaves no trace here.
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "finetune"))
from schema import REPLY_TEMPLATES  # noqa: E402

INDIAN_SCRIPT = re.compile("[ऀ-෿]")
HINGLISH = re.compile(
    r"\b(hai|hain|mein|daal\w*|sakte|kahan|karo|nahi|aap|yeh|wala|isko|ise)\b", re.I)
TEMPLATES = {line for lines in REPLY_TEMPLATES.values() for line in lines}
TEXT_FIELDS = ("reply", "reason", "safety_notes", "clarification_question")
LIST_FIELDS = ("preparation_steps", "quick_replies")


def answer_text(answer: dict) -> str:
    """Every text field of [answer], joined."""
    parts = [str(answer.get(k) or "") for k in TEXT_FIELDS]
    for key in LIST_FIELDS:
        parts += [str(s) for s in answer.get(key) or []]
    return " ".join(parts)


def count(rows: list[dict]) -> dict[str, int]:
    """The counts in the module docstring, over replay rows {item, raw, ...}."""
    counts = {"answers": 0, "indian_script": 0, "hinglish_reply": 0,
              "template_reply": 0, "empty_reason": 0}
    for row in rows:
        try:
            answer = json.loads(row["raw"])
        except (json.JSONDecodeError, TypeError):
            continue
        reply = str(answer.get("reply") or "")
        counts["answers"] += 1
        counts["indian_script"] += bool(INDIAN_SCRIPT.search(answer_text(answer)))
        counts["hinglish_reply"] += bool(HINGLISH.search(reply))
        counts["template_reply"] += reply in TEMPLATES
        counts["empty_reason"] += not str(answer.get("reason") or "").strip()
    return counts


def main(path: str) -> None:
    rows = [json.loads(line) for line in Path(path).read_text(encoding="utf-8").splitlines()]
    print(f"{path}: {len(rows)} rows")
    for key, value in count(rows).items():
        print(f"  {key:15} {value}")


if __name__ == "__main__":
    main(sys.argv[1])
