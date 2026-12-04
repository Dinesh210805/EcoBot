# AGENTS.md

> **Keep this file current.** Update it in the same commit as any change it describes.
>
> **Last reviewed:** 2026-12-04.

Instructions for AI coding agents (and humans) working in this repo.

## What this is
EcoBot is an Android app that tells you which bin a waste item goes in, for Indian cities. It
takes text or a photo. Classification runs on the phone; cloud providers are opt-in.

- `ecobot_app/`: the Flutter app. It is the product.
  - `lib/core/ai/`: classifier cascade (`classification_service.dart` drives it): pack
    `Lookup` (`lib/core/data/lookup.dart`) → on-device Gemma 4 (`gemma_service.dart`, LiteRT-LM) → cloud provider (opt-in) →
    Exa search (opt-in). `safety_guard.dart` and `prompt_contract.dart` are **generated**.
  - `lib/core/rag/`: on-device retrieval; BM25 over the pack documents (`retriever.dart`), EmbeddingGemma vectors when installed.
  - `lib/features/`: screens (eco_ai, map, history, settings, onboarding, evaluation).
- `scripts/finetune/`: the single source of truth for the prompt, schema and safety lexicon.
  It generates both the Dart files above and the training data.
- `scripts/eval/`: offline eval (safety audit, retrieval baseline, classification run).
- `scraping/`: builds `data/processed/*.json` (the knowledge base) from Earth911 and CPCB.
- `data/finetuning/v2/`: train/val/test split. `test.jsonl` is the gold set.
- `fine_tuning/ecobot_gemma4_unsloth.ipynb`: QLoRA notebook for Colab/Kaggle (generated).

Design docs: `docs/FEATURES.md` (scope), `docs/HLD.md` (architecture, evidence), `docs/LLD.md` (modules, schema).
Build order: `docs/PLAN.md`. Current state and next-session prompt: `docs/HANDOFF.md`.

## Build and test
```
cd ecobot_app && flutter test                        # 635 tests
cd ecobot_app && flutter run                         # on a connected Android device
cd ecobot_app && flutter build windows               # desktop build (needs Windows Developer Mode)
python -m pytest scripts/eval/test_safety.py -q      # 443 safety property tests
python -m pytest scripts/test_build_pack.py -q       # data pack merge + validation
python scripts/build_pack.py                         # rebuild assets/pack/pack.json
python scripts/eval/audit_guardrail.py               # guardrail precision/recall vs gold
python scripts/eval/retrieval_eval.py                # BM25 retrieval floor
bash scripts/check_generated.sh                      # generated files match their generators
```
CI (`.github/workflows/ci.yml`) runs on every push: `pytest scripts -q`, `flutter analyze`, `flutter test`
and `scripts/check_generated.sh`. `flutter analyze` fails on infos too, so keep it at "No issues found!".
The real-model benchmark runs on the Windows build: `flutter test integration_test/model_benchmark_test.dart
-d windows --dart-define=ECOBOT_MODEL=<.litertlm> --dart-define=ECOBOT_OUT=<replay.jsonl>`; plain `flutter test`
skips it. `integration_test/chat_transcript_test.dart` (same `ECOBOT_MODEL`, plus `ECOBOT_PHOTO=<.jpg>`) holds
a scripted chat with the real model and prints the transcript. On Windows the model runs on CPU
(`preferredBackendFor`; the GPU path crashes the process) and waits 72 s, not 20 s (`generationTimeoutFor`).
The keyword tier takes the longest pattern a query contains, so a specific rule beats a generic one.
Flutter ≥ 3.44 / Dart ≥ 3.12 (the `flutter_gemma` packages refuse to resolve below that).
Python deps: `pip install -r requirements.txt` into `venv/`.

There is no app `.env`. Provider keys are entered in the app's Settings at runtime. `.env` is
read only by `scraping/convert_to_json.py` and `scraping/augment_dataset.py` (`GROQ_API_KEY*`).

## Generated files: never hand-edit
| Edit this | Then run | It regenerates |
|---|---|---|
| `scripts/finetune/safety.py` | `python scripts/finetune/emit_dart_safety.py` | `ecobot_app/lib/core/ai/safety_guard.dart` |
| `scripts/finetune/schema.py` | `python scripts/finetune/emit_dart_contract.py` | `ecobot_app/lib/core/ai/prompt_contract.dart` |
| `scripts/finetune/schema.py` | `python scripts/finetune/build_dataset.py` | `data/finetuning/v2/*.jsonl` |
| `scripts/finetune/*` | `python scripts/finetune/make_notebook.py` | `fine_tuning/ecobot_gemma4_unsloth.ipynb` |
| `data/pack/*`, `data/processed/*`, `data/waste_items.csv`, `data/facilities.csv` | `python scripts/build_pack.py` (bump `data/pack/pack_version.txt` first) | `ecobot_app/assets/pack/pack.json` |

A prompt change invalidates the training corpus and any trained model. Regenerate all of them
in the same commit. `safety_guard_test.dart` pins the lexicon term count so a hand-edit fails.

## Rules that are easy to break
- **The safety guard may only move an answer toward caution.** It can promote to `hazardous`
  / `e_waste` / `sanitary`; never demote, never set `recyclable: true`, never raise confidence.
- **Bin colour and label come from the category in code** (`prompt_contract.dart`), not from
  the model. A model that disagrees is overruled.
- Cloud providers and web search stay **off by default**; nothing leaves the phone unless the
  user turns it on and supplies a key.
- No accuracy number goes into a doc without the command that produced it, `n`, and the device.
- Low confidence means asking one specific question (`clarification_question`), not guessing.

## Waste categories (CPCB)
| Category | Bin |
|---|---|
| `wet_waste` | Green |
| `dry_waste` | Blue |
| `hazardous`, `e_waste` | Red |
| `sanitary` | Black |
| `construction`, `non_recyclable` | Grey |

## Code style: scalable, plain, easy to read
Write code that a new teammate (or a fresh AI session) understands in one read.

**Scalable means it grows by data, not by code.**
- New items, aliases, facilities and models are rows in `assets/pack/pack.json` or
  `assets/models.json`, never `if` branches or Dart constants.
- One entry point per job: `ClassificationService.classify()`, `ModelManager`,
  `Retriever.retrieve()`. Callers never reach past them.
- Logic in pure functions (input → output, no I/O) so it can be tested without a phone.
  I/O (SQLite, files, network, model) stays at the edges, in services.

**Plain means no cleverness and no speculation.**
- No interface with one implementation, no factory for one product, no config for a value
  that never changes, no "for later" hooks. Add the abstraction when the second case arrives.
- Explicit over clever: named variables over chained one-liners, `switch` over maps of
  closures, early returns over nesting (max 3 levels).
- Functions ≲ 40 lines, files ≲ 400 lines. One file, one concern. Split when a file needs a
  table of contents.
- Immutable models (`final` fields, `copyWith`). Model states as `sealed` classes or enums,
  not strings or bool flags.
- Failure is explicit: a tier that can't answer returns `null`, and errors are caught at the
  service edge and turned into a user message. Never swallow an error silently.
- Names say what something is in the domain: `binLabel`, `packVersion`, `retrieveTop3`. Not
  `data`, `helper`, `manager2`.
- Prefer the library's way (flutter_edge_ai, Riverpod, sqflite) over a wrapper around it.

## Comment standard
Comments are read by humans **and** by coding agents arriving cold. Write them so that a reader
with no chat history can change the code safely.

- **First line: one sentence saying what this is.** No preamble.
- **Then only the labelled parts that apply**, as short bullets:
  - `Contract:` what callers can rely on (return values, threading, idempotence)
  - `Fails:` what happens on error, offline, model not downloaded, missing key
  - `Reads/Writes:` external state: SQLite tables, prefs keys, asset paths, network hosts
  - `Change together:` other files that must be edited in the same commit
  - `Why:` the non-obvious reason, only if the code would otherwise look wrong
- **No history.** No dates, "we used to", or "this fixes the bug where…". That's git log.
- **No pointers outside this repo.** Name exact identifiers. Delete comments that restate code.

## Specs before code
Non-trivial work starts with a spec in `docs/specs/<area>/<kind>-<topic>.md`, written after
interviewing the user and approved before any code. `CLAUDE.md` has the workflow.

## Before you commit
- Code that nothing references is dead. Delete it, don't leave it "for later".
- Run `flutter test` and the safety pytest. Both must pass.
- Update `docs/FEATURES.md` status and `docs/HLD.md` / `docs/LLD.md` when you change what they describe.
