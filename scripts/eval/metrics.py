"""Metric definitions for EcoBot classification.

Every number EcoBot reports — in `docs/EVALUATION.md`, in the notebook, in the
in-app evaluation screen — is defined exactly once, here.

Design notes that matter more than the code
-------------------------------------------

**Macro-F1, not accuracy, is the headline.** The test split is 38 dry_waste
against 7 sanitary. A model that answers "dry_waste" for everything scores
~18% accuracy but near-zero macro-F1, and accuracy alone would flatter any
model biased toward the majority class.

**Critical misses are counted, never averaged.** A percentage hides the event.
"0.9% critical miss rate" and "2 batteries sent to the recycling bin" are the
same fact, and only one of them is actionable.

**Calibration is reported as a reliability table, not ECE.** The model emits
three ordinal confidence levels, not probabilities. ECE over three bins where
one holds ~90% of the mass is close to meaningless. The useful property is
monotonicity: observed accuracy should fall as stated confidence falls. That is
what makes `confidence` safe for the app to act on.
"""

from __future__ import annotations

import sys
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Iterable

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "finetune"))

from schema import CLASSIFIABLE, extract_json, validate  # noqa: E402

# Gold/predicted pairs where the prediction is not merely wrong but unsafe:
# something that must be handled as hazardous or e-waste sent to a stream where
# it will be manually sorted, compacted, or composted.
CRITICAL_GOLD = frozenset({"hazardous", "e_waste"})
CRITICAL_PRED = frozenset({"dry_waste", "wet_waste", "non_recyclable"})

# The mirror image: cautious but wasteful. Recyclables diverted to a hazardous
# facility. Tracked separately because the cost is a wasted trip, not a fire.
CONSERVATIVE_GOLD = frozenset({"dry_waste", "wet_waste"})
CONSERVATIVE_PRED = frozenset({"hazardous", "e_waste"})


@dataclass
class Prediction:
    """One evaluated row."""

    item: str
    gold: dict[str, Any]
    raw: str
    predicted: dict[str, Any] | None = None
    latency_ms: float = 0.0
    guardrail: str | None = None

    @property
    def gold_category(self) -> str:
        return str(self.gold.get("category", ""))

    @property
    def predicted_category(self) -> str | None:
        return str(self.predicted["category"]) if self.predicted else None


@dataclass
class ClassReport:
    support: int = 0
    true_positive: int = 0
    false_positive: int = 0
    false_negative: int = 0

    @property
    def precision(self) -> float:
        denominator = self.true_positive + self.false_positive
        return self.true_positive / denominator if denominator else 0.0

    @property
    def recall(self) -> float:
        denominator = self.true_positive + self.false_negative
        return self.true_positive / denominator if denominator else 0.0

    @property
    def f1(self) -> float:
        p, r = self.precision, self.recall
        return 2 * p * r / (p + r) if (p + r) else 0.0


@dataclass
class EvalReport:
    n: int = 0
    json_valid: int = 0
    schema_valid: int = 0
    correct: int = 0
    per_class: dict[str, ClassReport] = field(default_factory=dict)
    confusion: dict[tuple[str, str], int] = field(default_factory=dict)
    reliability: dict[str, tuple[int, int]] = field(default_factory=dict)
    critical_misses: list[tuple[str, str, str]] = field(default_factory=list)
    conservative_errors: int = 0
    clarify_total: int = 0
    clarify_hit: int = 0
    false_confidence: int = 0
    confident_total: int = 0
    guardrail_fires: int = 0
    latencies_ms: list[float] = field(default_factory=list)

    # --- headline rates ---
    @property
    def json_validity(self) -> float:
        return self.json_valid / self.n if self.n else 0.0

    @property
    def schema_validity(self) -> float:
        return self.schema_valid / self.n if self.n else 0.0

    @property
    def accuracy(self) -> float:
        return self.correct / self.n if self.n else 0.0

    @property
    def macro_f1(self) -> float:
        """Unweighted mean F1 over classes that actually appear in the gold set.

        Classes with zero support are excluded rather than scored as 0.0 —
        including them would make the number depend on how many categories
        happen to be missing from a small eval slice.
        """
        present = [r for r in self.per_class.values() if r.support]
        return sum(r.f1 for r in present) / len(present) if present else 0.0

    @property
    def clarify_recall(self) -> float | None:
        return self.clarify_hit / self.clarify_total if self.clarify_total else None

    @property
    def false_confidence_rate(self) -> float | None:
        """How often the model claimed `high` on a row whose gold was not high.

        The dangerous direction. A model that is wrong but uncertain lets the
        app ask a question; a model that is wrong and certain does not.
        """
        if not self.confident_total:
            return None
        return self.false_confidence / self.confident_total

    def latency(self, percentile: float) -> float | None:
        if not self.latencies_ms:
            return None
        ordered = sorted(self.latencies_ms)
        index = min(int(percentile / 100 * len(ordered)), len(ordered) - 1)
        return ordered[index]


def evaluate(predictions: Iterable[Prediction]) -> EvalReport:
    """Score a stream of predictions."""
    report = EvalReport()
    per_class: dict[str, ClassReport] = defaultdict(ClassReport)
    confusion: Counter = Counter()
    reliability: dict[str, list[int]] = defaultdict(lambda: [0, 0])

    for prediction in predictions:
        report.n += 1
        if prediction.latency_ms:
            report.latencies_ms.append(prediction.latency_ms)
        if prediction.guardrail:
            report.guardrail_fires += 1

        gold_category = prediction.gold_category
        per_class[gold_category].support += 1

        if prediction.predicted is None:
            # Unparseable output. Counted as a miss for the gold class, but not
            # as a false positive for any class — nothing was actually claimed.
            per_class[gold_category].false_negative += 1
            confusion[(gold_category, "UNPARSEABLE")] += 1
            continue

        report.json_valid += 1
        if not validate(prediction.predicted):
            report.schema_valid += 1

        predicted_category = prediction.predicted_category or ""
        confusion[(gold_category, predicted_category)] += 1

        if predicted_category == gold_category:
            report.correct += 1
            per_class[gold_category].true_positive += 1
        else:
            per_class[gold_category].false_negative += 1
            per_class[predicted_category].false_positive += 1

            if gold_category in CRITICAL_GOLD and predicted_category in CRITICAL_PRED:
                report.critical_misses.append(
                    (prediction.item, gold_category, predicted_category)
                )
            elif (
                gold_category in CONSERVATIVE_GOLD
                and predicted_category in CONSERVATIVE_PRED
            ):
                report.conservative_errors += 1

        # Calibration: bucket the observed correctness by the model's own
        # stated confidence.
        stated = str(prediction.predicted.get("confidence", "unknown"))
        reliability[stated][0] += 1
        reliability[stated][1] += int(predicted_category == gold_category)

        if prediction.gold.get("clarification_question"):
            report.clarify_total += 1
            report.clarify_hit += bool(
                prediction.predicted.get("clarification_question")
            )
        if prediction.gold.get("confidence") != "high":
            report.confident_total += 1
            report.false_confidence += stated == "high"

    report.per_class = dict(per_class)
    report.confusion = dict(confusion)
    report.reliability = {k: (v[0], v[1]) for k, v in reliability.items()}
    return report


def is_monotonic(report: EvalReport) -> bool | None:
    """Does observed accuracy fall as stated confidence falls?

    This is the property the app depends on: `ClassificationService` treats a
    low-confidence answer as a prompt to ask a question rather than as advice.
    If accuracy at `low` matched accuracy at `high`, that behaviour would be
    throwing away correct answers for nothing.
    """
    order = ["high", "medium", "low"]
    observed = [
        report.reliability[level][1] / report.reliability[level][0]
        for level in order
        if report.reliability.get(level, (0, 0))[0]
    ]
    if len(observed) < 2:
        return None
    return all(a >= b for a, b in zip(observed, observed[1:]))


def format_report(report: EvalReport, title: str) -> str:
    """Render a human-readable report. Used by run_eval and by the docs."""
    lines = [f"\n{'=' * 66}", f" {title}   (n={report.n})", "=" * 66]

    lines += [
        "",
        " OUTPUT INTEGRITY",
        f"   parseable JSON        {report.json_validity:7.1%}",
        f"   schema-valid          {report.schema_validity:7.1%}",
        "",
        " CLASSIFICATION",
        f"   accuracy              {report.accuracy:7.1%}",
        f"   macro-F1              {report.macro_f1:7.3f}   <- headline; "
        f"accuracy alone flatters majority-class bias",
    ]

    lines += ["", " PER-CLASS", f"   {'category':<16}{'P':>7}{'R':>7}{'F1':>7}{'n':>6}"]
    for category in CLASSIFIABLE + ("unknown",):
        entry = report.per_class.get(category)
        if not entry or not entry.support:
            continue
        lines.append(
            f"   {category:<16}{entry.precision:7.2f}{entry.recall:7.2f}"
            f"{entry.f1:7.2f}{entry.support:6d}"
        )

    lines += ["", " SAFETY"]
    if report.critical_misses:
        lines.append(
            f"   CRITICAL MISSES       {len(report.critical_misses)}  "
            f"<- hazardous/e-waste routed to a general stream"
        )
        for item, gold, predicted in report.critical_misses[:8]:
            lines.append(f"     · {item[:44]!r}: {gold} -> {predicted}")
    else:
        lines.append("   critical misses       0  ✓")
    lines.append(f"   conservative errors   {report.conservative_errors}  "
                 f"(recyclable -> hazardous; wasteful, not dangerous)")
    lines.append(f"   guardrail overrides   {report.guardrail_fires}")

    lines += ["", " CALIBRATION (observed accuracy at each stated confidence)"]
    for level in ("high", "medium", "low"):
        total, hits = report.reliability.get(level, (0, 0))
        if not total:
            continue
        lines.append(f"   {level:<10} {hits / total:6.1%}   (n={total})")
    monotonic = is_monotonic(report)
    if monotonic is not None:
        mark = "✓ monotonic" if monotonic else "✗ NOT monotonic — confidence is not informative"
        lines.append(f"   {mark}")

    lines += ["", " BEHAVIOUR"]
    if report.clarify_recall is not None:
        lines.append(
            f"   clarify recall        {report.clarify_recall:7.1%}   "
            f"(n={report.clarify_total})"
        )
    if report.false_confidence_rate is not None:
        lines.append(
            f"   false confidence      {report.false_confidence_rate:7.1%}   "
            f"(n={report.confident_total})  <- lower is better"
        )

    if report.latencies_ms:
        lines += [
            "",
            " LATENCY (ms)",
            f"   p50 {report.latency(50):.0f}   p95 {report.latency(95):.0f}   "
            f"p99 {report.latency(99):.0f}",
        ]

    lines.append("=" * 66)
    return "\n".join(lines)


def confusion_matrix_markdown(report: EvalReport) -> str:
    """Confusion matrix as a markdown table for the evaluation doc."""
    labels = [c for c in CLASSIFIABLE + ("unknown",) if report.per_class.get(c, ClassReport()).support]
    predicted_labels = sorted({p for _, p in report.confusion})
    columns = [c for c in labels if c in predicted_labels]
    columns += [c for c in predicted_labels if c not in columns]

    header = "| gold \\ pred | " + " | ".join(columns) + " |"
    divider = "|---" * (len(columns) + 1) + "|"
    rows = [header, divider]
    for gold in labels:
        cells = [str(report.confusion.get((gold, pred), 0)) for pred in columns]
        rows.append(f"| **{gold}** | " + " | ".join(cells) + " |")
    return "\n".join(rows)


def to_json(report: EvalReport) -> dict[str, Any]:
    """Machine-readable form, for regression tracking across runs."""
    return {
        "n": report.n,
        "json_validity": round(report.json_validity, 4),
        "schema_validity": round(report.schema_validity, 4),
        "accuracy": round(report.accuracy, 4),
        "macro_f1": round(report.macro_f1, 4),
        "critical_misses": len(report.critical_misses),
        "critical_miss_items": report.critical_misses,
        "conservative_errors": report.conservative_errors,
        "guardrail_overrides": report.guardrail_fires,
        "clarify_recall": report.clarify_recall,
        "false_confidence_rate": report.false_confidence_rate,
        "calibration_monotonic": is_monotonic(report),
        "reliability": {k: {"n": v[0], "accuracy": round(v[1] / v[0], 4)}
                        for k, v in report.reliability.items() if v[0]},
        "per_class": {
            name: {
                "precision": round(entry.precision, 4),
                "recall": round(entry.recall, 4),
                "f1": round(entry.f1, 4),
                "support": entry.support,
            }
            for name, entry in report.per_class.items()
            if entry.support
        },
        "latency_ms": {
            "p50": report.latency(50),
            "p95": report.latency(95),
            "p99": report.latency(99),
        } if report.latencies_ms else None,
    }


def parse_prediction(item: str, gold: dict[str, Any], raw: str,
                     latency_ms: float = 0.0) -> Prediction:
    """Build a Prediction from a raw model string, applying the guardrail.

    The guardrail runs *inside* evaluation on purpose. The app never shows a
    user an un-guarded answer, so an evaluation that skips it would measure a
    system that is not the one shipped.
    """
    from safety import guard  # local import: keeps metrics importable standalone

    parsed = extract_json(raw)
    guardrail = None
    if parsed is not None:
        parsed, guardrail = guard(item, parsed)
    return Prediction(
        item=item,
        gold=gold,
        raw=raw,
        predicted=parsed,
        latency_ms=latency_ms,
        guardrail=guardrail,
    )
