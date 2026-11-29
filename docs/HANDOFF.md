# Handoff

> Overwritten at the end of every session (CLAUDE.md → Session protocol). The newest state only;
> history is in the README Progress list and `git log`.

**Updated:** 2026-11-29 20:26
**Phase / step:** Phase 3 (Retrieval) done on the laptop: P3.1, P3.2 (a and b), P3.3. The phone
runs are pending. Next is Phase 4 (P4.1), which starts with a spec, not code.
**Branch:** `main` · **Last commit:** `e163487` (docs). Working tree clean.
**Phase 2:** committed as `02df5ae`. Its phone check is still open (see the Phase 2 spec).

## Done this session
- Spec `docs/specs/rag/feature-hybrid-retrieval.md`: approved under the user's blanket instruction
  (no interview). Two spec-reviewer rounds: REVISE with 13 points, then REVISE with 11. Points were
  fixed, and a few were kept on the user's instruction (the approval line; ticking P3.3 on the laptop number).
- **P3.1** (`d025631`): BM25 ported to `ecobot_app/lib/core/rag/bm25.dart`. `passagesFromPack` reads the
  226 shipped pack documents. `retrieval_eval.py --parity-fixture` writes `test/fixtures/retrieval_parity.json`
  (20 shared queries). `test_retrieval_parity.py` and `retriever_test.dart` both read it. Dart and Python agree.
- **P3.2a** (`9c6950e`): `Retriever` (BM25 only) replaces `KnowledgeBase`. The bootstrap loads the passages
  before the engine. Deleted `knowledge_base.dart`, `assets/data/` (4 JSON files) and the
  `flutter_gemma_rag_sqlite` dependency.
- **P3.2b** (`b85bb12`): `addVectors` (batches of 16, published only when all succeed), `retrieve` with
  RRF (k = 60) over BM25 and cosine candidates, `effectiveMode`, and `GemmaService.embedTexts`. The vector
  build is unawaited in the bootstrap. Tested with a fake embedder (40 retriever tests in total).
- **P3.3** (`85bb12`): Evaluation screen has Off / BM25 / Hybrid. The report line reads
  `retrieval: <asked> (ran as <effective>)`. HLD D3 has the laptop numbers from a real run
  (n = 597; leak-free n = 456): recall@3 98.3%, leak-free 53.9%, same as before.
- Checks at the last green state: `flutter test` 511 passed; `flutter analyze` clean on every touched file
  (the project has pre-existing info/warnings elsewhere, left alone); `pytest` for safety, build_pack and
  retrieval parity 462 passed.

## Next action
1. **Phone runs for P3 (when the phone is free; another process was using it this session):**
   - Off and BM25 on the golden set: Evaluation screen, with the Gemma model on the phone. Paste each
     report into HLD D3 with its `n` and device. This answers whether retrieval helps at all.
   - Hybrid: needs a working EmbeddingGemma download. Today it cannot run (dead token, see below).
     Until then the phone runs as BM25 and the report says so ("hybrid (ran as bm25)").
2. Phase 2 phone check, and Phase 0 (207-row Evaluation run) as in the Phase 2 spec and PLAN.
3. Then Phase 4: write `docs/specs/ai/feature-ask-and-correct.md` through the interview, spec, review
   and approval flow in CLAUDE.md. Do not start P4.1 code before that.

## Open questions
- **The `HF_TOKEN` in `.env` is dead** (`huggingface.co/api/whoami-v2` answers 401). The phone's copy
  (now in the keystore) gets 401 on EmbeddingGemma, so vectors are off and retrieval is BM25 only.
  Fix: a new read token after accepting the licence on `huggingface.co/litert-community/embeddinggemma-300m`.
  Or E5, which moves the embedder to EmbeddingGemma 2 (`flutter_edge_ai`).
- **Training/serving mismatch (not fixed here).** `scripts/finetune/build_dataset.py` trains with the note
  `item: reason`. The runtime passes the full pack document. This belongs in the fine-tuning spec.
- **Safety line dropped from passages.** The old Dart renderer added `Safety:`; the pack does not have it.
  66 of 226 source entries have `safety_notes`. Restoring it means a pack version bump and a new BM25 floor.

## Gotchas
- **Passages come from `pack.json` `documents`**, not from `assets/data` (deleted). The bootstrap reads
  `assets/pack/pack.json` a second time (about 230 KB).
- **Bootstrap order matters:** `retriever.load` runs before `gemma.initialise`, and vectors are unawaited.
  Do not await `addVectors` before model load, or the model waits on 226 embeddings every launch.
- **Vectors are in memory and rebuilt each launch.** Ceiling: a sqlite-vec cache when that launch cost is measured.
- **Old installs keep the old SQLite RAG rows** (`flutter_gemma_rag_sqlite` is no longer registered). Nothing reads them.
- **600-character cut not implemented:** 11 of 226 passages exceed 600 characters (longest 754).
- **Tie-break:** Dart `List.sort` is not stable. `Bm25Index.ranking` breaks ties by lower index, as Python does.
- **`dart format` reflows unrelated code** in the whole file. Format only changed files and check the diff
  (it reflowed `on_device_eval_test.dart` this session; I restored that file).
- **Hook:** a Bash call that contains `git commit` and any `-n` (even `grep -n`) is blocked. Commit in its own call with `git commit -F -`.
- **CRLF:** some files (`retrieval_eval.py`, `on_device_eval.dart`) are CRLF. Edit them with a script that keeps
  line endings. Git prints a harmless CRLF warning on commit.
- Tests that read shipped assets (`pack.json`, `retrieval_parity.json`) use paths relative to `ecobot_app/`, so run `flutter test` there.

## Prompt for the next session
```
Continue EcoBot. Read CLAUDE.md, then docs/HANDOFF.md, the README "Progress" list, and docs/PLAN.md
(Phase 3 is done, Phase 4 is next). Phase 3 is built and green on the laptop; its phone runs are open.
Ask me whether the phone is free:
- If yes: run the P3 golden-set diagnostics (off and BM25) on the Evaluation screen, paste the reports into
  HLD D3 with n and device, and do the Phase 2 phone check the Phase 2 spec lists.
- If no: start Phase 4. Do the interview for docs/specs/ai/feature-ask-and-correct.md first (CLAUDE.md:
  plain-words questions, at most 4 per round, then spec, spec-review, approval). Do not write P4.1 code before approval.
Ask me questions in plain words.
```
