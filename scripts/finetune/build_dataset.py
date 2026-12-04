"""Build the v2 EcoBot fine-tuning corpus.

Run:  python scripts/finetune/build_dataset.py

What it does, and why each step exists
--------------------------------------
1. Repairs v1 rows onto the canonical schema. v1 used free-text bin labels that
   differed between rows for the same category — inconsistent targets teach a
   small model that the mapping is negotiable.
2. Injects behaviour data (ambiguity, clarify-then-resolve, vernacular,
   out-of-scope) from `behaviours.py`. v1 had none: all 972 rows were
   `confidence: "high"` and not one contained a clarification_question.
3. Turns `data/processed/*.json` into RAG-grounded rows so the prompt shape the
   app uses at runtime (retrieved notes + item) is in-distribution for training.
4. Converts `data/failure_set.json` — 130 recorded misclassifications with known
   ground truth — into corrective examples. This is the highest-signal data in
   the repo and was not being used at all.
5. Splits with leakage control on the normalised item name, so the eval numbers
   are honest.
"""

from __future__ import annotations

import json
import random
import sys
from collections import Counter, defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))

import behaviours  # noqa: E402
from schema import (  # noqa: E402
    BIN_TABLE,
    build_messages,
    extract_json,
    make_answer,
    normalise_item,
    repair,
    validate,
)

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "data"
OUT = DATA / "finetuning" / "v2"
SEED = 3407
VAL_FRACTION = 0.08
TEST_FRACTION = 0.10
MAX_PARAPHRASES = 2
# Never shrink a category below this. A floor-times-ratio cap collapsed the
# corpus from 1476 rows to 293 on the first run because one small family
# dragged the floor down; an absolute floor keeps balancing from eating the set.
MIN_PER_CATEGORY = 130

# Items handled explicitly by behaviours.AMBIGUOUS must not also appear as
# confident single-shot rows, or the model receives contradictory targets for
# the same input.
AMBIGUOUS_KEYS = {normalise_item(item) for item, *_ in behaviours.AMBIGUOUS}

# (normalised item key, training row, family). Family drives both the balancing
# exemptions and the stratified split.
Row = tuple[str, dict, str]
EXEMPT_FAMILIES = frozenset({"ask", "scope", "vernacular"})


def load_jsonl(path: Path) -> list[dict]:
    if not path.exists():
        return []
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line:
            rows.append(json.loads(line))
    return rows


def load_json(path: Path) -> list[dict]:
    if not path.exists():
        return []
    return json.loads(path.read_text(encoding="utf-8"))


# --- Stage 1: repair the v1 corpus ------------------------------------------

def v1_rows(stats: Counter) -> list[tuple[str, dict]]:
    """Yield (item, row) from train/test/augment, repaired onto the schema.

    Up to MAX_PARAPHRASES rows are kept per item. `augment_partial.jsonl` is a
    paraphrase bank — "the used coconut oil pouch from cooking, should it go in
    the plastik bag recycling?" for an item that also appears bare. That typo-
    laden, conversational phrasing is exactly what real users type, so keeping a
    couple of variants per item buys input robustness. Keeping all of them just
    re-weights the corpus toward whichever items got augmented most.
    """
    raw: list[dict] = []
    for name in ("train.jsonl", "test.jsonl", "augment_partial.jsonl"):
        raw += load_jsonl(DATA / "finetuning" / name)

    out: list[tuple[str, dict]] = []
    seen: Counter = Counter()
    for entry in raw:
        messages = entry.get("messages") or []
        user = next((m["content"] for m in messages if m["role"] == "user"), "")
        assistant = next((m["content"] for m in messages if m["role"] == "assistant"), "")
        item = user.replace("Classify this waste item:", "").strip()
        key = normalise_item(item)
        if not key or seen[key] >= MAX_PARAPHRASES:
            stats["v1_duplicate"] += 1
            continue
        if key in AMBIGUOUS_KEYS:
            stats["v1_dropped_ambiguous"] += 1
            continue

        parsed = extract_json(assistant)
        if parsed is None:
            stats["v1_unparseable"] += 1
            continue
        fixed, issues = repair(parsed)
        if not fixed:
            stats["v1_bad_category"] += 1
            continue
        for issue in issues:
            stats[f"repaired_{issue}"] += 1

        seen[key] += 1
        out.append((key, build_messages(item, fixed)))
    return out


# --- Stage 2: corrective rows from recorded failures ------------------------

def failure_rows(stats: Counter, taken: set[str]) -> list[tuple[str, dict]]:
    """Convert recorded misclassifications into correct-answer examples.

    `failure_set.json` stores {item, ground_truth, predicted, raw_output}. We
    keep the model's own reason/steps where they are still applicable but force
    the category and the derived bin fields to ground truth. Items that are
    genuinely ambiguous are skipped — those belong to the clarify path, and
    pinning them to a confident answer would contradict that training.
    """
    out: list[tuple[str, dict]] = []
    for record in load_json(DATA / "failure_set.json"):
        item = str(record.get("item", "")).strip()
        truth = str(record.get("ground_truth", "")).strip().lower()
        key = normalise_item(item)
        if not item or truth not in BIN_TABLE or key in AMBIGUOUS_KEYS:
            stats["failure_skipped"] += 1
            continue

        previous = extract_json(str(record.get("raw_output", ""))) or {}
        steps = previous.get("preparation_steps") or []
        # Calibration, not just correction. These are items where the obvious
        # surface reasoning ("acrylic is a plastic, so blue bin") leads to the
        # wrong answer — that is empirically why they are in the failure set.
        # Training them at "medium" teaches the model to be less certain on
        # exactly the inputs it has historically got wrong, which is what lets
        # the app surface the reason and offer a follow-up. v1 had no `medium`
        # rows at all, so `confidence` carried no information whatsoever.
        # The old reason argued for the wrong category, so it cannot be reused.
        answer = make_answer(
            truth,
            f"Commonly mistaken item: correct route is {BIN_TABLE[truth][1].lower()} "
            f"under Indian segregation rules.",
            confidence="medium",
            preparation_steps=[str(s) for s in steps][:4] if isinstance(steps, list) else [],
            safety_notes=previous.get("safety_notes") or behaviours._hazard_note(truth),
            special_facility_required=truth in ("e_waste", "hazardous", "construction"),
        )
        stats["failure_corrections"] += 1
        # Deliberately allowed to override a v1 row for the same item: the
        # failure set is ground truth, the v1 row is what got it wrong.
        taken.discard(key)
        out.append((key, build_messages(item, answer)))
    return out


# --- Stage 3: RAG-grounded rows ---------------------------------------------

def rag_rows(stats: Counter, rng: random.Random) -> list[tuple[str, dict]]:
    """Teach the model to consume retrieved notes in the runtime prompt shape.

    Three variants per knowledge-base entry family:
      * supportive  — the correct note is present among distractors
      * distractor  — only irrelevant notes; the model must ignore them
    Without the distractor variant a fine-tuned model learns to parrot whatever
    is in the context block, which turns a weak retrieval hit into a wrong
    answer with high confidence.
    """
    guides = load_json(DATA / "processed" / "disposal_guides.json")
    india = load_json(DATA / "processed" / "india_specific.json")
    entries = [e for e in guides + india
               if str(e.get("category", "")).lower() in BIN_TABLE and e.get("item")]
    facts = [f["text"] for f in load_json(DATA / "processed" / "env_facts.json") if f.get("text")]
    products = [p["text"] for p in load_json(DATA / "processed" / "product_kb.json") if p.get("text")]
    noise = facts + products
    if not entries:
        return []

    out: list[tuple[str, dict]] = []
    for entry in entries:
        item = str(entry["item"]).strip()
        key = normalise_item(item)
        if key in AMBIGUOUS_KEYS:
            continue
        category = str(entry["category"]).lower()
        answer = make_answer(
            category,
            str(entry.get("reason", "")) or f"Handled as {BIN_TABLE[category][1].lower()}.",
            recyclable=bool(entry.get("recyclable", category == "dry_waste")),
            confidence="high",
            preparation_steps=[str(s) for s in (entry.get("preparation_steps") or [])][:4],
            safety_notes=entry.get("safety_notes") or None,
            special_facility_required=bool(entry.get("special_facility_required", False)),
        )

        own_note = f"{item}: {entry.get('reason', '')}".strip()
        distractors = rng.sample(noise, k=min(2, len(noise))) if noise else []

        context = [own_note] + distractors
        rng.shuffle(context)
        out.append((key, build_messages(item, answer, context=context)))
        stats["rag_supportive"] += 1

        # Distractor-only: same item, same correct answer, useless notes.
        if noise and rng.random() < 0.45:
            only_noise = rng.sample(noise, k=min(3, len(noise)))
            out.append((key, build_messages(item, answer, context=only_noise)))
            stats["rag_distractor_only"] += 1

        # A query alias keeps retrieval-style phrasing in distribution.
        for alias in (entry.get("aliases") or [])[:1]:
            out.append((normalise_item(str(alias)),
                        build_messages(str(alias), answer, context=[own_note])))
            stats["rag_alias"] += 1
    return out


# --- Stage 4: assemble, balance, split --------------------------------------

def category_of(row: dict) -> str:
    assistant = row["messages"][-1]["content"]
    parsed = extract_json(assistant) or {}
    return str(parsed.get("category", "unknown"))


def balance(rows: list[Row], rng: random.Random, cap_ratio: float = 1.2) -> list[Row]:
    """Cap over-represented categories so the model does not learn 'if unsure, blue'.

    v1 was 299 dry_waste against 30 sanitary — a 10x skew toward exactly the
    category a lazy model defaults to. The cap is driven off the *median*
    category size, not the smallest, and is floored at MIN_PER_CATEGORY.
    Behaviour rows (`ask`, `scope`, `vernacular`) are exempt: they are scarce by
    construction and they are the entire point of the v2 corpus.
    """
    exempt = [r for r in rows if r[2] in EXEMPT_FAMILIES]
    capped_input = [r for r in rows if r[2] not in EXEMPT_FAMILIES]

    by_category: dict[str, list[Row]] = defaultdict(list)
    for row in capped_input:
        by_category[category_of(row[1])].append(row)
    if not by_category:
        return rows

    sizes = sorted(len(v) for v in by_category.values())
    median = sizes[len(sizes) // 2]
    cap = max(int(median * cap_ratio), MIN_PER_CATEGORY)

    kept: list[Row] = []
    for bucket in by_category.values():
        rng.shuffle(bucket)
        kept += bucket[:cap]
    kept += exempt
    rng.shuffle(kept)
    return kept


def split(rows: list[Row], rng: random.Random) -> tuple[list[dict], list[dict], list[dict]]:
    """Group-split by normalised item, stratified by family.

    Two independent requirements:
      * No item name may straddle two splits, or the eval is measuring recall of
        something it saw in training. v1's test set shared 5 items with train.
      * Every family must appear in val and test. The first run put all 15
        ambiguity items in train by chance, leaving a test set with zero
        clarification rows — an eval that structurally could not detect whether
        the headline behaviour of this fine-tune actually works.
    """
    train: list[dict] = []
    val: list[dict] = []
    test: list[dict] = []

    by_family: dict[str, list[Row]] = defaultdict(list)
    for row in rows:
        by_family[row[2]].append(row)

    for family in sorted(by_family):
        groups: dict[str, list[dict]] = defaultdict(list)
        for key, row, _ in by_family[family]:
            groups[key].append(row)
        keys = sorted(groups)
        rng.shuffle(keys)

        n = len(keys)
        # `ceil` on small families guarantees at least one held-out item each.
        n_test = max(1, round(n * TEST_FRACTION)) if n >= 4 else 0
        n_val = max(1, round(n * VAL_FRACTION)) if n >= 8 else 0
        test += [r for k in keys[:n_test] for r in groups[k]]
        val += [r for k in keys[n_test:n_test + n_val] for r in groups[k]]
        train += [r for k in keys[n_test + n_val:] for r in groups[k]]

    for bucket in (train, val, test):
        rng.shuffle(bucket)
    return train, val, test


def write(path: Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as handle:
        for row in rows:
            handle.write(json.dumps(row, ensure_ascii=False) + "\n")


def main() -> None:
    rng = random.Random(SEED)
    stats: Counter = Counter()

    base = v1_rows(stats)
    corrections = failure_rows(stats, set())
    # The failure set is ground truth for these items; the v1 row is the answer
    # that got them wrong. Drop the v1 version rather than training on both.
    corrected_keys = {key for key, _ in corrections}
    dropped = sum(1 for key, _ in base if key in corrected_keys)
    stats["v1_superseded_by_failure_set"] = dropped
    base = [(key, row) for key, row in base if key not in corrected_keys]

    def tag(rows_iter, family: str) -> list[Row]:
        tagged = [(normalise_item(r["messages"][-2]["content"]), r, family) for r in rows_iter]
        stats[f"family_{family}"] = len(tagged)
        return tagged

    everything: list[Row] = (
        [(k, r, "knowledge") for k, r in base]
        + [(k, r, "correction") for k, r in corrections]
        + [(k, r, "rag") for k, r in rag_rows(stats, rng)]
        + tag(behaviours.ambiguity_rows(rng), "ask")
        + tag(behaviours.vernacular_rows(), "vernacular")
        + tag(behaviours.out_of_scope_rows(), "scope")
    )
    stats["family_knowledge"] = len(base)
    stats["family_correction"] = len(corrections)

    invalid = [r for _, r, _ in everything
               if validate(extract_json(r["messages"][-1]["content"]) or {})]
    if invalid:
        sample = validate(extract_json(invalid[0]["messages"][-1]["content"]) or {})
        raise SystemExit(f"FATAL: {len(invalid)} rows fail schema validation, e.g. {sample}")

    balanced = balance(everything, rng)
    train, val, test = split(balanced, rng)
    # Chat rows join train after the split, so they never shift which items
    # land in test: the golden set stays comparable across prompt versions.
    follow_ups = list(behaviours.chat_rows())
    invalid_follow = [r for r in follow_ups
                      if validate(extract_json(r["messages"][-1]["content"]) or {})]
    if invalid_follow:
        raise SystemExit(f"FATAL: {len(invalid_follow)} follow-up rows fail schema validation")
    stats["family_chat"] = len(follow_ups)
    train = train + follow_ups
    random.Random(SEED + 1).shuffle(train)

    write(OUT / "train.jsonl", train)
    write(OUT / "val.jsonl", val)
    write(OUT / "test.jsonl", test)

    report(stats, everything, balanced, train, val, test)


def report(stats: Counter, everything: list, balanced: list,
           train: list[dict], val: list[dict], test: list[dict]) -> None:
    print("=" * 62)
    print("EcoBot fine-tuning corpus v2")
    print("=" * 62)
    for key in sorted(stats):
        print(f"  {key:<32} {stats[key]}")
    print("-" * 62)
    print(f"  assembled                        {len(everything)}")
    print(f"  after category balancing         {len(balanced)}")
    print(f"  train / val / test               {len(train)} / {len(val)} / {len(test)}")
    print("-" * 62)

    for label, rows in (("train", train), ("val", val), ("test", test)):
        categories = Counter(category_of(r) for r in rows)
        confidences = Counter(
            str((extract_json(r["messages"][-1]["content"]) or {}).get("confidence")) for r in rows
        )
        asks = sum(
            1 for r in rows
            if (extract_json(r["messages"][-1]["content"]) or {}).get("clarification_question")
        )
        multiturn = sum(1 for r in rows if len(r["messages"]) > 3)
        grounded = sum(1 for r in rows if "Reference notes:" in r["messages"][-2]["content"])
        print(f"  [{label}] categories   {dict(sorted(categories.items()))}")
        print(f"  [{label}] confidence   {dict(sorted(confidences.items()))}")
        print(f"  [{label}] asks a question {asks} | multi-turn {multiturn} | RAG-grounded {grounded}")
    print("=" * 62)
    print(f"  written to {OUT}")


if __name__ == "__main__":
    main()
