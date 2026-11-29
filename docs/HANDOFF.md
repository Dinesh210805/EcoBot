# Handoff

> Overwritten at the end of every session (CLAUDE.md → Session protocol). The newest state only;
> history is in the README Progress list and `git log`.

**Updated:** 2026-11-29 08:56
**Phase / step:** Setup done → next is **P0.1** (Phase 0, session S1)
**Branch:** `main` · **Last commit:** `d76330c`
**Uncommitted:** the docs rewrite (FEATURES, HLD, LLD, PLAN, HANDOFF, README, THIRD_PARTY_NOTICES,
CLAUDE.md, AGENTS.md, spec-reviewer) plus deleted old docs. Commit before starting S1.

## Done last session
- Removed the FastAPI server stack and stale docs. Wrote FEATURES (F1–F14, E1–E6), HLD, LLD,
  PLAN, the session protocol, and THIRD_PARTY_NOTICES.
- Verified: Gemma 4 E2B 2.59 GB / E4B 3.66 GB are ungated; EmbeddingGemma 2 Text 270M is
  165 MB, ungated, Apache-2.0, and needs `flutter_edge_ai` (the successor to `flutter_gemma`).

## Next action
Write `docs/specs/eval/feature-stock-gemma-baseline.md` (interview first: which phone, what bar),
get approval, then P0.1.

## Open questions
- Which phone will run the baseline (model, RAM)?
- The accuracy bar for "no fine-tune needed" (suggest: macro accuracy ≥ 85% on 212 rows, 0
  hazardous items sent to a recyclable bin after the guard).

## Gotchas
- The old zero-shot run (`data/failure_set.json`) is invalid: the server crashed on 126/141 items.
- `AppConfig` currently points at **E4B**; Phase 0 needs E2B.
- `export_golden.py` exports 40 rows by default (thermal budget); P0.1 needs all 212, run in chunks.

## Prompt for the next session
```
Continue EcoBot. Read CLAUDE.md, then docs/HANDOFF.md, the README "Progress" list and
docs/PLAN.md Phase 0. We are at P0.1 (session S1). Start with the interview for
docs/specs/eval/feature-stock-gemma-baseline.md: ask me which phone and confirm the accuracy
bar, then write the spec, run spec-reviewer, and wait for my approval before any code.
```
