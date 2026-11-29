"""Run the EcoBot classification eval against any backend.

Examples
--------
    # Stock Gemma 4 through Ollama (baseline, fully local)
    python scripts/eval/run_eval.py --backend ollama --model gemma4:e4b

    # Any OpenAI-compatible endpoint (Groq, OpenRouter, Together, vLLM)
    python scripts/eval/run_eval.py --backend openai \\
        --model llama-3.3-70b-versatile \\
        --base-url https://api.groq.com/openai/v1 --api-key-env GROQ_API_KEY

    # The exported .litertlm, through the litert-lm CLI — closest to on-device
    python scripts/eval/run_eval.py --backend litertlm --model model.litertlm

    # Re-score predictions captured earlier, no inference
    python scripts/eval/run_eval.py --backend replay --predictions runs/base.jsonl

Every run writes raw predictions next to the report so a scoring change can be
replayed over old runs without paying for inference again.

The prompt is built by `schema.build_messages`, the same function that built
the training corpus, so the eval measures the system that ships rather than a
paraphrase of it. The safety guardrail runs inside scoring for the same reason.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any, Callable, Iterable

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts" / "finetune"))
sys.path.insert(0, str(Path(__file__).parent))

from metrics import (  # noqa: E402
    confusion_matrix_markdown,
    evaluate,
    format_report,
    parse_prediction,
    to_json,
)
from schema import SYSTEM_PROMPT, extract_json  # noqa: E402

DEFAULT_TEST = ROOT / "data" / "finetuning" / "v2" / "test.jsonl"
RUNS = ROOT / "docs" / "eval" / "runs"

# Windows consoles default to cp1252, which cannot encode the report's tick and
# cross marks and would crash the run at print time rather than at compute time.
try:  # pragma: no cover - environment dependent
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except (AttributeError, ValueError):
    pass


Backend = Callable[[list[dict[str, str]]], str]


# --- Backends ---------------------------------------------------------------

def openai_backend(model: str, base_url: str, api_key: str) -> Backend:
    """Any OpenAI-compatible chat-completions endpoint."""
    def call(messages: list[dict[str, str]]) -> str:
        payload = json.dumps({
            "model": model,
            "messages": messages,
            # Greedy. The app wants the same answer for the same item every
            # time; sampling would make the eval unreproducible too.
            "temperature": 0,
            "max_tokens": 400,
        }).encode()
        request = urllib.request.Request(
            f"{base_url.rstrip('/')}/chat/completions",
            data=payload,
            headers={
                "Content-Type": "application/json",
                "Authorization": f"Bearer {api_key}",
            },
        )
        with urllib.request.urlopen(request, timeout=90) as response:
            body = json.loads(response.read())
        return body["choices"][0]["message"]["content"]

    return call


def ollama_backend(model: str, base_url: str = "http://localhost:11434") -> Backend:
    def call(messages: list[dict[str, str]]) -> str:
        payload = json.dumps({
            "model": model,
            "messages": messages,
            "stream": False,
            # Gemma 4 thinks by default in Ollama; thinking can spend all of
            # num_predict and leave the answer empty. The phone never thinks.
            "think": False,
            "options": {"temperature": 0, "num_predict": 400},
        }).encode()
        request = urllib.request.Request(
            f"{base_url.rstrip('/')}/api/chat",
            data=payload,
            headers={"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(request, timeout=180) as response:
            body = json.loads(response.read())
        return body["message"]["content"]

    return call


def litertlm_backend(model_path: str) -> Backend:
    """The `litert-lm` CLI — the same C++ engine the phone runs.

    Slowest option by far, and the only one whose numbers transfer directly to
    on-device behaviour, because it uses the identical quantised weights.
    """
    def call(messages: list[dict[str, str]]) -> str:
        # Gemma folds system into the first user turn; mirror the app exactly.
        system = next((m["content"] for m in messages if m["role"] == "system"), "")
        user = next((m["content"] for m in messages if m["role"] == "user"), "")
        result = subprocess.run(
            ["litert-lm", "run", model_path, "--prompt", f"{system}\n\n{user}"],
            capture_output=True, text=True, timeout=300,
        )
        if result.returncode != 0:
            raise RuntimeError(result.stderr[:400])
        return result.stdout

    return call


# --- Data -------------------------------------------------------------------

def load_rows(path: Path, limit: int | None, behaviour_first: bool) -> list[dict]:
    rows = [json.loads(line) for line in
            path.read_text(encoding="utf-8").splitlines() if line.strip()]
    if not behaviour_first or limit is None:
        return rows[:limit] if limit else rows

    # Behaviour rows are scarce (~6 clarify, ~16 non-high out of 212). A plain
    # head-slice would leave the clarify metric computed over one or two rows.
    def is_behaviour(row: dict) -> bool:
        gold = extract_json(row["messages"][-1]["content"]) or {}
        return bool(gold.get("clarification_question")) or \
            gold.get("confidence") != "high"

    behaviour = [r for r in rows if is_behaviour(r)]
    ordinary = [r for r in rows if not is_behaviour(r)]
    return behaviour + ordinary[: max(0, limit - len(behaviour))]


def item_of(row: dict) -> str:
    return row["messages"][-2]["content"].rsplit("Item:", 1)[-1].strip()


def run(rows: Iterable[dict], backend: Backend, verbose: bool) -> list[dict[str, Any]]:
    captured: list[dict[str, Any]] = []
    rows = list(rows)
    for index, row in enumerate(rows, 1):
        messages = [m for m in row["messages"] if m["role"] != "assistant"]
        started = time.perf_counter()
        try:
            raw = backend(messages)
        except (urllib.error.URLError, RuntimeError, TimeoutError, OSError) as error:
            raw = ""
            if verbose:
                print(f"  [{index}] backend error: {error}", file=sys.stderr)
        elapsed_ms = (time.perf_counter() - started) * 1000
        captured.append({
            "item": item_of(row),
            "gold": row["messages"][-1]["content"],
            "raw": raw,
            "latency_ms": round(elapsed_ms, 1),
        })
        if verbose or index % 10 == 0:
            print(f"  {index}/{len(rows)}  {elapsed_ms:7.0f} ms  {item_of(row)[:40]}")
    return captured


def score(captured: list[dict[str, Any]]):
    return evaluate(
        parse_prediction(
            entry["item"],
            extract_json(entry["gold"]) or {},
            entry["raw"],
            entry.get("latency_ms", 0.0),
        )
        for entry in captured
    )


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--backend",
                        choices=["openai", "ollama", "litertlm", "replay"],
                        required=True)
    parser.add_argument("--model", default="")
    parser.add_argument("--base-url", default="http://localhost:11434")
    parser.add_argument("--api-key-env", default="GROQ_API_KEY")
    parser.add_argument("--test-set", type=Path, default=DEFAULT_TEST)
    parser.add_argument("--predictions", type=Path,
                        help="replay backend: a predictions.jsonl from a prior run")
    parser.add_argument("--limit", type=int, default=None)
    parser.add_argument("--label", default="", help="name for this run's output files")
    parser.add_argument("--all-rows", action="store_true",
                        help="do not prioritise behaviour rows when limiting")
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()

    label = args.label or f"{args.backend}-{args.model or 'run'}".replace("/", "_")

    if args.backend == "replay":
        if not args.predictions or not args.predictions.exists():
            raise SystemExit("--predictions is required for the replay backend")
        captured = [json.loads(line) for line in
                    args.predictions.read_text(encoding="utf-8").splitlines() if line.strip()]
    else:
        rows = load_rows(args.test_set, args.limit, not args.all_rows)
        print(f"Evaluating {len(rows)} rows via {args.backend} ({args.model})")
        if args.backend == "openai":
            api_key = os.environ.get(args.api_key_env, "")
            if not api_key:
                raise SystemExit(
                    f"{args.api_key_env} is not set. Export it, or use "
                    f"--backend ollama for a fully local run."
                )
            backend = openai_backend(args.model, args.base_url, api_key)
        elif args.backend == "ollama":
            backend = ollama_backend(args.model, args.base_url)
        else:
            backend = litertlm_backend(args.model)
        captured = run(rows, backend, args.verbose)

    report = score(captured)
    print(format_report(report, label))
    print("\nCONFUSION MATRIX\n")
    print(confusion_matrix_markdown(report))

    RUNS.mkdir(parents=True, exist_ok=True)
    (RUNS / f"{label}.predictions.jsonl").write_text(
        "\n".join(json.dumps(entry, ensure_ascii=False) for entry in captured) + "\n",
        encoding="utf-8",
    )
    summary = to_json(report)
    summary["label"] = label
    summary["backend"] = args.backend
    summary["model"] = args.model
    (RUNS / f"{label}.metrics.json").write_text(
        json.dumps(summary, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    print(f"\nwrote {RUNS / f'{label}.metrics.json'}")
    print(f"wrote {RUNS / f'{label}.predictions.jsonl'}  (replayable)")

    if report.critical_misses:
        print(f"\n⚠  {len(report.critical_misses)} CRITICAL MISSES — "
              f"hazardous/e-waste routed to a general stream. Target is zero.")


if __name__ == "__main__":
    main()
