"""Evaluate the RAG layer's retrieval quality.

Run:  python scripts/eval/retrieval_eval.py

What this measures, and what it does not
----------------------------------------
The app retrieves with EmbeddingGemma-300M, which cannot run here. So this
scores a **BM25 lexical baseline** over the same corpus and the same queries.

That is not a substitute — it is a floor. A neural retriever that does not beat
BM25 is not earning the 180 MB it costs to ship, and "we added embeddings"
without a baseline to compare against is an assertion, not a result. The
in-app evaluation screen's retrieval-ablation toggle closes the loop by
measuring what retrieval contributes to end-to-end accuracy on the device.

Ground truth
------------
Built from the knowledge base itself: each entry's canonical `item` name and
each of its `aliases` become queries whose one relevant document is that entry.
Aliases are the interesting half — "raddi" must retrieve the newspaper entry,
"PMMA" the acrylic one. Lexical matching is expected to do badly there, which
is precisely the gap a semantic retriever exists to close.
"""

from __future__ import annotations

import json
import math
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PROCESSED = ROOT / "data" / "processed"
sys.path.insert(0, str(ROOT / "scripts" / "finetune"))

from schema import BIN_TABLE  # noqa: E402

try:  # pragma: no cover - environment dependent
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except (AttributeError, ValueError):
    pass

K_VALUES = (1, 3, 5)
BM25_K1 = 1.5
BM25_B = 0.75


def tokenise(text: str) -> list[str]:
    return re.findall(r"[a-z0-9]+", text.lower())


def bin_phrase(category: str) -> str:
    """Where a [category] goes, in the passage's words; the bin comes from `BIN_TABLE`."""
    if category == "construction":
        return "is kept separate from the home bins as construction."
    return f"goes to the {BIN_TABLE[category][0]} bin as {category}."


def build_corpus() -> tuple[list[str], list[str], list[tuple[str, int, bool]]]:
    """Return (doc_ids, doc_texts, queries).

    `queries` is a list of (query_text, relevant_doc_index, is_alias).
    This is the text that build_pack.py ships as pack.json `documents`, which
    the app reads and scores, so the text scored here is the text the app uses.
    """
    doc_ids: list[str] = []
    doc_texts: list[str] = []
    queries: list[tuple[str, int, bool]] = []

    for name in ("india_specific", "disposal_guides"):
        path = PROCESSED / f"{name}.json"
        if not path.exists():
            continue
        for entry in json.loads(path.read_text(encoding="utf-8")):
            item = str(entry.get("item", "")).strip()
            category = str(entry.get("category", "")).strip()
            if not item or not category:
                continue

            aliases = [str(a) for a in (entry.get("aliases") or []) if str(a).strip()]
            steps = [str(s) for s in (entry.get("preparation_steps") or [])]
            parts = [f"{item}:"]
            if aliases:
                parts.append(f"(also {', '.join(aliases)})")
            parts.append(bin_phrase(category))
            if entry.get("reason"):
                parts.append(str(entry["reason"]))
            if steps:
                parts.append("Steps: " + "; ".join(steps) + ".")

            index = len(doc_texts)
            doc_ids.append(f"{name}-{item}")
            doc_texts.append(" ".join(parts))
            queries.append((item, index, False))
            for alias in aliases:
                queries.append((alias, index, True))

    # Context passages the app also indexes. They are never the relevant
    # document for an item query, so they function as genuine distractors —
    # without them, precision would be measured against an unrealistically
    # clean corpus.
    for name in ("env_facts", "product_kb"):
        path = PROCESSED / f"{name}.json"
        if not path.exists():
            continue
        for entry in json.loads(path.read_text(encoding="utf-8")):
            text = str(entry.get("text", "")).strip()
            if text:
                doc_ids.append(f"{name}-{entry.get('id')}")
                doc_texts.append(text)

    return doc_ids, doc_texts, queries


class BM25:
    """Standard Okapi BM25. ~230 documents, so a plain scan is instant."""

    def __init__(self, documents: list[str]) -> None:
        self.docs = [tokenise(d) for d in documents]
        self.lengths = [len(d) for d in self.docs]
        self.avg_length = sum(self.lengths) / len(self.docs) if self.docs else 0
        self.freqs = [Counter(d) for d in self.docs]
        self.doc_freq: Counter = Counter()
        for doc in self.docs:
            for term in set(doc):
                self.doc_freq[term] += 1
        self.n = len(self.docs)

    def score(self, query: str) -> list[float]:
        terms = tokenise(query)
        scores = [0.0] * self.n
        for term in terms:
            df = self.doc_freq.get(term, 0)
            if df == 0:
                continue
            idf = math.log(1 + (self.n - df + 0.5) / (df + 0.5))
            for index in range(self.n):
                tf = self.freqs[index].get(term, 0)
                if tf == 0:
                    continue
                norm = 1 - BM25_B + BM25_B * self.lengths[index] / self.avg_length
                scores[index] += idf * tf * (BM25_K1 + 1) / (tf + BM25_K1 * norm)
        return scores


# Shared queries for the Dart parity test (docs/specs/rag/feature-hybrid-retrieval.md, P3.1).
PARITY_QUERIES = (
    # Python "NOT IN TOP-3" misses
    "Tin Cans", "Cardboard", "Newspaper", "Plastic Bag", "Glass", "Paperboard", "Cell Phones",
    # alias queries
    "raddi", "PMMA", "agarbatti remains",
    # multi-token
    "agarbatti ash", "old tube light", "plastic bottle cap", "PET bottle",
    # repeated token
    "paper paper paper",
    # no hits: only the tie-break decides
    "zzqx lorem",
    # near ties (top-1 and top-2 within 2%)
    "energy saving bulb", "cement debris", "fluorescent tube", "lead-acid batteries",
)
PACK_PATH = ROOT / "ecobot_app" / "assets" / "pack" / "pack.json"


def pack_passages() -> list[str]:
    """The passage texts the app ships, in pack order."""
    pack = json.loads(PACK_PATH.read_text(encoding="utf-8"))
    return [doc["text"] for doc in pack["documents"]]


def parity_fixture() -> dict:
    """Top-3 indices and scores for PARITY_QUERIES over the shipped passages."""
    bm25 = BM25(pack_passages())
    queries = []
    for query in PARITY_QUERIES:
        scores = bm25.score(query)
        top3 = sorted(range(len(scores)), key=lambda i: scores[i], reverse=True)[:3]
        queries.append({"query": query, "top3": top3, "scores": [scores[i] for i in top3]})
    return {
        "source": "ecobot_app/assets/pack/pack.json documents",
        "documents": len(bm25.docs),
        "queries": queries,
    }


def main() -> None:
    doc_ids, doc_texts, queries = build_corpus()
    if not queries:
        raise SystemExit("No knowledge base found under data/processed/")

    bm25 = BM25(doc_texts)
    hits: dict[int, int] = defaultdict(int)
    hits_alias: dict[int, int] = defaultdict(int)
    reciprocal_ranks: list[float] = []
    alias_total = sum(1 for _, _, is_alias in queries if is_alias)
    misses: list[tuple[str, str]] = []

    for query, relevant, is_alias in queries:
        scores = bm25.score(query)
        ranking = sorted(range(len(scores)), key=lambda i: scores[i], reverse=True)
        try:
            rank = ranking.index(relevant) + 1
        except ValueError:  # pragma: no cover - relevant doc always present
            rank = len(ranking) + 1
        reciprocal_ranks.append(1 / rank)
        for k in K_VALUES:
            if rank <= k:
                hits[k] += 1
                if is_alias:
                    hits_alias[k] += 1
        if rank > 3:
            misses.append((query, doc_ids[relevant]))

    total = len(queries)
    canonical_total = total - alias_total

    print("=" * 68)
    print(" RETRIEVAL EVAL — BM25 lexical baseline")
    print("=" * 68)
    print(f" documents indexed : {len(doc_texts)}")
    print(f" queries           : {total}  "
          f"({canonical_total} canonical, {alias_total} alias)")
    print()
    print(f"   {'metric':<16}{'overall':>10}{'alias-only':>13}")
    for k in K_VALUES:
        overall = hits[k] / total
        alias = hits_alias[k] / alias_total if alias_total else 0.0
        print(f"   recall@{k:<9}{overall:>9.1%}{alias:>13.1%}")
    print(f"   {'MRR':<16}{sum(reciprocal_ranks) / total:>9.3f}")

    # --- Leak-free ablation ------------------------------------------------
    # The numbers above are contaminated and must not be quoted on their own.
    # The indexed document text contains "(also raddi, purana akhbaar)", so an
    # alias query string-matches the very document it is meant to retrieve.
    # That measures a leak, not vocabulary mismatch. Re-index with the alias
    # line stripped and re-run only the alias queries: that is the real gap a
    # semantic retriever has to close.
    stripped = [re.sub(r"\(also [^)]*\)\s*", "", text) for text in doc_texts]
    bm25_stripped = BM25(stripped)
    alias_hits: dict[int, int] = defaultdict(int)
    alias_rr: list[float] = []
    for query, relevant, is_alias in queries:
        if not is_alias:
            continue
        scores = bm25_stripped.score(query)
        ranking = sorted(range(len(scores)), key=lambda i: scores[i], reverse=True)
        rank = ranking.index(relevant) + 1
        alias_rr.append(1 / rank)
        for k in K_VALUES:
            if rank <= k:
                alias_hits[k] += 1

    print()
    print(" LEAK-FREE ABLATION — alias queries, alias text removed from the index")
    for k in K_VALUES:
        value = alias_hits[k] / alias_total if alias_total else 0.0
        print(f"   recall@{k:<9}{value:>9.1%}")
    print(f"   {'MRR':<16}{sum(alias_rr) / len(alias_rr):>9.3f}"
          if alias_rr else "")
    print("   This is the honest lexical floor for vocabulary mismatch.")

    print()
    print(" READ THIS AS A FLOOR, NOT A RESULT")
    print("   BM25 sees only surface tokens, so a canonical query trivially")
    print("   matches its own document. The alias column is the honest signal:")
    print("   it is the vocabulary-mismatch case ('raddi' -> newspaper) that a")
    print("   semantic retriever exists to solve. EmbeddingGemma must beat the")
    print("   alias column to justify the ~180 MB it costs to ship.")

    if misses:
        print()
        print(f" NOT IN TOP-3 ({len(misses)} queries) — where lexical matching fails")
        for query, doc in misses[:10]:
            print(f"   · {query!r} did not retrieve {doc!r}")
        if len(misses) > 10:
            print(f"   ... and {len(misses) - 10} more")
    print("=" * 68)

    summary = {
        "method": "BM25 lexical baseline",
        "documents": len(doc_texts),
        "queries": total,
        "canonical_queries": canonical_total,
        "alias_queries": alias_total,
        "recall": {f"@{k}": round(hits[k] / total, 4) for k in K_VALUES},
        "recall_alias_only": {
            f"@{k}": round(hits_alias[k] / alias_total, 4) if alias_total else None
            for k in K_VALUES
        },
        "mrr": round(sum(reciprocal_ranks) / total, 4),
        "top3_misses": len(misses),
        "leak_free_alias_ablation": {
            "note": "alias text removed from indexed documents; alias queries only",
            "recall": {
                f"@{k}": round(alias_hits[k] / alias_total, 4) if alias_total else None
                for k in K_VALUES
            },
            "mrr": round(sum(alias_rr) / len(alias_rr), 4) if alias_rr else None,
        },
    }
    out = ROOT / "docs" / "eval" / "retrieval_baseline.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f" written to {out}")


if __name__ == "__main__":
    if "--parity-fixture" in sys.argv:
        target = Path(sys.argv[sys.argv.index("--parity-fixture") + 1])
        target.parent.mkdir(parents=True, exist_ok=True)
        fixture = json.dumps(parity_fixture(), indent=2, ensure_ascii=False) + "\n"
        target.write_text(fixture, encoding="utf-8")
        print(f"parity fixture written to {target}")
    else:
        main()
