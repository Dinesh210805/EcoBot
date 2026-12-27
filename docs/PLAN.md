# EcoBot — Build Plan

> **Last reviewed:** 2026-11-29. Status lives **only** in the README's Progress list; this file
> says *what* each step is and *where* sessions break. Scope: [FEATURES.md](FEATURES.md).
> Design: [HLD.md](HLD.md), [LLD.md](LLD.md). Where we are right now: [HANDOFF.md](HANDOFF.md).

## How to read this

- **Phase** = a group of related features. **Step** (`P1.2`) = one shippable change with one
  Done-when check. A step is committed on its own.
- **Session** (`S3`) = one Claude Code conversation. **`⟂ new session`** marks where the
  current session ends: write the handoff, `/clear` or open a new chat, paste the prompt
  from `docs/HANDOFF.md`.
- Each phase gets **one spec** in `docs/specs/` (see CLAUDE.md). The first session of a phase
  writes and approves it; later sessions implement it step by step.
- Order is fixed. Foundation first: nothing later works without the data pack and the model
  manager.

## When a session ends (the rule)

End the session and hand off at the first of these:
1. A spec was just approved. Implementation starts fresh with full context room.
2. A step is committed **and** the next step touches a different area (Python ↔ Dart,
   data ↔ UI).
3. The context is about 60% used, or the conversation has been compacted once.
4. You (the user) need to do something on the phone or the web that takes a while.

Never end mid-step with red tests. If time runs out, revert to the last green commit and note
it in the handoff.

---

## Phase 0 — Baseline: is stock Gemma good enough? (S1)

Decides whether fine-tuning (Phase 9) happens. Spec: `docs/specs/eval/feature-stock-gemma-baseline.md`.

| Step | What | Done when |
|---|---|---|
| P0.1 | Point the app at Gemma 4 **E2B** (`AppConfig.edgeModelFileName`/`edgeModelUrl`); export 207 rows of the test set for the phone (`scripts/eval/export_golden.py`); laptop proxy run through Ollama | App shows E2B; the golden asset has 207 rows; proxy report written |
| P0.2 | Run the in-app Evaluation screen on your phone | A report with accuracy, unknown rate, p50/p95, `n`, device |
| P0.3 | Write the result into HLD D4 against the bar in the spec: fine-tune yes or no | HLD D4 has the number, `n`, device, decision |

**Changed 2026-11-29.** 207 rows, not 212: the 5 multi-turn rows need a conversation the
in-app runner does not send. P0.2 and P0.3 wait for the 2.59 GB model download (metered
connection), so they may run alongside P1.2–P1.5, which don't depend on the model. They must
run **before P1.1** lands (P1.1 replaces the runtime being measured), or be re-run after it.

⟂ new session

## Phase 1 — Foundation: runtime, data pack, migration (S2–S5)

Spec: `docs/specs/data/feature-data-pack.md` (+ `docs/specs/release/refactor-edge-ai-upgrade.md` for P1.1).

| Step | What | Done when |
|---|---|---|
| P1.1 | **E5** Upgrade `flutter_gemma*` → `flutter_edge_ai` packages; port call sites | `flutter test` green; text classify works on the phone |

⟂ new session (Dart → Python)

| Step | What | Done when |
|---|---|---|
| P1.2 | **F9** `scripts/build_pack.py`: items, aliases, keyword rules (moved out of `bundled_classifier.dart`), documents, facilities → `assets/pack/pack.json` with validation | Script runs; a bad category fails the build; pytest for the validator |

⟂ new session (Python → Dart)

| Step | What | Done when |
|---|---|---|
| P1.3 | **E3** Migration v2 → v3 (new tables, drop dead ones) + `migration_test.dart` | Test upgrades a v2 DB with history intact |
| P1.4 | **F9** `PackLoader` seeds SQLite from the pack on version change | Bump version → re-seed once; history survives |
| P1.5 | **F1** `Lookup` tier replaces `bundled_classifier.dart` + `_searchLocalDb`; delete the old code | Cascade tests green; "raddi" → dry_waste offline with no model |

⟂ new session

## Phase 2 — Models: download, device check, keys (S6–S7)

Spec: `docs/specs/ai/feature-model-manager.md`. Ports: `flutter_gemma` example screens and `auth_token_service.dart`; Edge Gallery allowlist schema.

| Step | What | Done when |
|---|---|---|
| P2.1 | **F10** `assets/models.json` allowlist + `ModelManager` state machine (unit-tested with a fake installer) | `model_manager_test.dart` covers restart, size/SHA mismatch, 401 → NeedsToken, low-RAM warning |
| P2.2 | **F10** Models screen (ported) + `HfTokenStore`; delete `edge_model_service.dart`, `model_source.dart` | `flutter test`, `flutter analyze`, `flutter build apk --debug` green. Then, separately, the spec's Phone check: download, kill the app, it completes; delete works; import E4B |
| P2.3 | **F11** Keys → `flutter_secure_storage` with one-time migration from prefs | Test: old prefs key moves and is deleted; no client is built without a key |

**Changed 2026-11-29.** P2.1 warns on low RAM instead of marking the phone unsupported (the
minimums are Edge Gallery estimates; the user chose warn-and-allow). P2.2 is ticked on its
laptop checks; the phone run needs the 2.59 GB E2B download, which waits for Wi-Fi, so it is a
separate named check in `docs/specs/ai/feature-model-manager.md`. That same download unblocks
Phase 0.

⟂ new session

## Phase 3 — Retrieval (S8–S9)

Spec: `docs/specs/rag/feature-hybrid-retrieval.md`.

| Step | What | Done when |
|---|---|---|
| P3.1 | **F13** `Retriever`: BM25 ported from `scripts/eval/retrieval_eval.py`, same top-3 as Python | `retriever_test.dart`: 20 shared queries match Python |
| P3.2 | **F13** EmbeddingGemma vectors (300M today, 2 with E5; embedded in the plugin's worker isolate) + RRF; delete `knowledge_base.dart` | BM25-only when no embedder; hybrid when present |
| P3.3 | **F13/F12** Diagnostics: retrieval off / BM25 / hybrid runs; record numbers in HLD D3 | HLD D3 has hybrid vs BM25 with `n` |

⟂ new session

## Phase 4 — Pipeline behaviour (S10–S11)

Spec: `docs/specs/ai/feature-ask-and-correct.md`.

| Step | What | Done when |
|---|---|---|
| P4.1 | **F1** Cascade cleanup: drop Exa (P4.1a); single-flight + timeout in `GemmaService`, close each chat (P4.1b). Alias-normalised keys and corrections-first move to P4.2, where their first caller is | `classification_service_test.dart` covers order and fall-through |
| P4.2 | **F6** `CorrectionStore` + guard still applies | Correcting "AA battery" to dry_waste is refused |
| P4.3 | **F3** Clarify round-trip (max 2 rounds) | "cell" → question → "AA battery" → e_waste |

⟂ new session

## Phase 5 — UI (S12–S16)

Spec: `docs/specs/ui/feature-simple-ui.md`. Ports: example download screens (done in P2.2), Material Symbols, Fluent Emoji.

| Step | What | Done when |
|---|---|---|
| P5.1 | Theme + strings: Material 3 tokens, CPCB colours at 4.5:1, ARB strings, icon assets | Golden widget test of the theme; ARB builds |

⟂ new session

| Step | What | Done when |
|---|---|---|
| P5.2 | **F14/F5** Scan screen + result card + Why panel; delete the chat UI (`eco_ai.dart`) | `result_card_test.dart`; ≤ 3 taps to an answer on the phone |

⟂ new session

| Step | What | Done when |
|---|---|---|
| P5.3 | **F7** History: search, swipe delete, clear all | Widget test + phone check |
| P5.4 | **F8** Nearby: offline list by distance, map toggle, Directions intent | Offline list sorted correctly with location on and off |

⟂ new session

| Step | What | Done when |
|---|---|---|
| P5.5 | Settings shrink: Models, Cloud, Diagnostics, About + licences; delete onboarding | Settings under 400 lines; TalkBack pass on every screen |

⟂ new session

## Phase 6 — Facility data (S17–S18)

Spec: `docs/specs/data/feature-cpcb-facilities.md`.

| Step | What | Done when |
|---|---|---|
| P6.1 | Parse CPCB authorised e-waste recycler list (`scraping/crawl_cpcb.py`) to CSV with source + date | CSV with N rows, every row has a source |
| P6.2 | Geocode (pincode centroid first, address second); feed into `build_pack.py` | ≥ 90% of rows have coordinates; pack rebuilds |

⟂ new session

## Phase 7 — Photo (S19)

Spec: `docs/specs/ai/feature-on-device-photo.md`.

| Step | What | Done when |
|---|---|---|
| P7.1 | Check that the E2B `.litertlm` has the vision encoder; `GemmaService.describe(image)` | Airplane mode: bottle photo → editable name |
| P7.2 | **F2** Confirm screen → same `classify()` path | Photo → confirm → result, no network calls |

⟂ new session

## Phase 8 — Ship (S20–S21)

Spec: `docs/specs/release/feature-release-v1.md`.

| Step | What | Done when |
|---|---|---|
| P8.1 | **E2** GitHub Actions: analyze, test, pytest, generated-file drift check | A hand-edit of `safety_guard.dart` turns CI red |
| P8.2 | **F12** Diagnostics export (JSONL) read by `run_eval.py` | Exported file scores on the laptop |
| P8.3 | **E4/E6** Signed AAB, R8, licences screen, final numbers into HLD and README | `flutter build appbundle --release`; size recorded |

## India 2026 and guides (2026-12-27)

Specs: `docs/specs/data/feature-india-2026-rules-and-places.md`, `docs/specs/ui/feature-guides-and-how-to-chat.md`.
Added because the bins changed by law on 1 April 2026, Nearby had almost nothing outside e-waste, the published APK
could not use the internet, and how-to questions were treated as items.

## Engine and black-and-white UI (2026-12-27)

Spec: `docs/specs/ui/feature-engine-and-monochrome-ui.md`. Added because the user wants to show the model working, with live numbers and
controls, and found six themes too many.

## Phase 9 — Fine-tune (only if P0.3 says so)

Spec written then. Notebook: `fine_tuning/ecobot_gemma4_unsloth.ipynb`. The fine-tuned model must
beat stock on the same 212 rows on the same phone, or it doesn't ship.
