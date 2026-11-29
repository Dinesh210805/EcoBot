"""Measure the safety guardrail against gold labels.

Run:  python scripts/eval/audit_guardrail.py

The guardrail is a deterministic lexicon, so it can be evaluated on its own —
no model, no GPU, no API key. That makes it the one safety number available
before the fine-tune exists, and it is the number that matters most:

  * **Recall**    — of the items whose gold label is hazardous / e_waste /
                    sanitary, how many does the lexicon catch? This is the
                    fraction of dangerous items the guardrail can rescue when
                    the model gets them wrong.
  * **Precision** — of the items the lexicon flags, how many really are in that
                    family? A false positive sends a clean recyclable to a
                    hazardous facility: a wasted trip, and trust spent.

A lexicon does not need high recall to be worth having. It is a *net under* the
model, not a replacement for it. What it must not do is fire on ordinary waste.
"""

from __future__ import annotations

import json
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts" / "finetune"))

from safety import detect  # noqa: E402
from schema import extract_json  # noqa: E402

CORPUS = ROOT / "data" / "finetuning" / "v2"
HAZARD_FAMILIES = ("e_waste", "hazardous", "sanitary")

# Windows consoles default to cp1252, which cannot encode the report's tick and
# cross marks and would crash the run at print time rather than at compute time.
try:  # pragma: no cover - environment dependent
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except (AttributeError, ValueError):
    pass



def load_rows() -> list[tuple[str, str]]:
    """Return (item, gold_category) across every split."""
    rows: list[tuple[str, str]] = []
    for split in ("train", "val", "test"):
        path = CORPUS / f"{split}.jsonl"
        if not path.exists():
            continue
        for line in path.read_text(encoding="utf-8").splitlines():
            if not line.strip():
                continue
            entry = json.loads(line)
            messages = entry["messages"]
            user = messages[-2]["content"]
            # Strip any RAG context block; the guardrail only ever sees the item.
            item = user.rsplit("Item:", 1)[-1].strip()
            gold = extract_json(messages[-1]["content"]) or {}
            category = str(gold.get("category", ""))
            if item and category:
                rows.append((item, category))
    return rows


def main() -> None:
    rows = load_rows()
    if not rows:
        raise SystemExit("No corpus found — run scripts/finetune/build_dataset.py first")

    flagged_as: dict[str, Counter] = defaultdict(Counter)
    gold_totals: Counter = Counter()
    caught: Counter = Counter()
    false_positives: list[tuple[str, str, str]] = []

    for item, gold in rows:
        gold_totals[gold] += 1
        family = detect(item)
        if family is None:
            continue
        flagged_as[family][gold] += 1
        if family == gold:
            caught[gold] += 1
        elif gold in ("dry_waste", "wet_waste"):
            # The costly false positive: ordinary recyclable/compostable waste
            # diverted to a hazardous route.
            false_positives.append((item, gold, family))

    print("=" * 68)
    print(" SAFETY GUARDRAIL AUDIT  (lexicon vs gold labels, no model involved)")
    print("=" * 68)
    print(f" corpus rows: {len(rows)}")
    print()
    print(" RECALL — dangerous items the lexicon can rescue if the model errs")
    print(f"   {'family':<14}{'caught':>8}{'gold n':>8}{'recall':>9}")
    total_caught = total_gold = 0
    for family in HAZARD_FAMILIES:
        gold_n = gold_totals[family]
        hit = caught[family]
        total_caught += hit
        total_gold += gold_n
        recall = hit / gold_n if gold_n else 0.0
        print(f"   {family:<14}{hit:>8}{gold_n:>8}{recall:>8.1%}")
    overall = total_caught / total_gold if total_gold else 0.0
    print(f"   {'OVERALL':<14}{total_caught:>8}{total_gold:>8}{overall:>8.1%}")

    print()
    print(" PRECISION — of what the lexicon flags, how much really belongs there")
    print(f"   {'family':<14}{'correct':>8}{'flagged':>9}{'prec':>9}")
    for family in HAZARD_FAMILIES:
        counts = flagged_as[family]
        flagged_n = sum(counts.values())
        # A flag is "acceptable" when the gold label is any hazard family — the
        # user is still sent somewhere safe even if the exact family differs.
        acceptable = sum(counts[g] for g in HAZARD_FAMILIES)
        precision = acceptable / flagged_n if flagged_n else 0.0
        print(f"   {family:<14}{acceptable:>8}{flagged_n:>9}{precision:>8.1%}")

    print()
    print(" COSTLY FALSE POSITIVES — clean waste diverted to a hazardous route")
    if false_positives:
        print(f"   {len(false_positives)} of {len(rows)} rows "
              f"({len(false_positives) / len(rows):.2%})")
        for item, gold, family in false_positives[:12]:
            print(f"     · {item[:46]!r}  gold={gold}  flagged={family}")
        if len(false_positives) > 12:
            print(f"     ... and {len(false_positives) - 12} more")
    else:
        print("   0  ✓")

    # --- Label audit -------------------------------------------------------
    # A high-precision lexicon disagreeing with a gold label is evidence about
    # the *label*, not only about the lexicon. At 96-99% precision, a
    # disagreement is more likely a mislabelled row than a bad rule — so the
    # safety layer doubles as a free label auditor over the training corpus.
    suspected = [
        (item, gold, family)
        for item, gold, family in false_positives
        if family == "e_waste" or "medicine" in item.lower()
    ]
    print()
    print(" LABEL AUDIT — gold labels contradicted by a high-precision rule")
    if suspected:
        unique = sorted({(i.strip().lower(), g, f) for i, g, f in suspected})
        print(f"   {len(unique)} distinct rows to review by hand:")
        for item, gold, family in unique[:10]:
            print(f"     · {item[:46]!r}  labelled {gold}, rule says {family}")
        print("   e.g. a charger labelled dry_waste contradicts system-prompt")
        print("   rule 3 ('anything with a circuit is e_waste'). Review these")
        print("   before training — they teach the model the wrong boundary.")
    else:
        print("   0  ✓ no gold label contradicts the lexicon")

    print()
    print(" INTERPRETATION")
    print("   Recall is the share of dangerous items the guardrail can catch")
    print("   when the model is wrong. It is a net under the model, not a")
    print("   replacement — the model handles the long tail. Precision matters")
    print("   more: a false positive costs a wasted trip and user trust.")
    print("=" * 68)

    summary = {
        "corpus_rows": len(rows),
        "recall": {
            family: {
                "caught": caught[family],
                "gold_n": gold_totals[family],
                "recall": round(caught[family] / gold_totals[family], 4)
                if gold_totals[family] else None,
            }
            for family in HAZARD_FAMILIES
        },
        "overall_recall": round(overall, 4),
        "costly_false_positives": len(false_positives),
        "costly_false_positive_rate": round(len(false_positives) / len(rows), 4),
        "false_positive_examples": false_positives[:20],
    }
    out = ROOT / "docs" / "eval" / "guardrail_audit.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f" written to {out}")


if __name__ == "__main__":
    main()
