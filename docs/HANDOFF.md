# Handoff

> Overwritten at the end of every session (CLAUDE.md → Session protocol). The newest state only;
> history is in the README Progress list and `git log`.

**Updated:** 2026-12-04 07:45
**Phase / step:** Phase 5 (UI) in progress: P5.1, P5.2a, P5.2b done. Next is P5.3 (History) in
`docs/specs/ui/feature-simple-ui.md` (approved, PASS after 2 reviewer rounds).
**Branch:** `main` · **Last commit:** `0d565e5`. Working tree clean.

**Standing instruction (2026-12-04):** "complete the project, complete all phases". The user chose:
- treat each `⟂ new session` mark as a save point: rewrite this file, commit, keep going;
- build the release **unsigned** (no upload key is created);
- **pushing to GitHub is allowed** (for the CI proof in P8.1);
- phone checks stay open and listed, never ticked as passed. No phone was connected.

## Done this session
- Spec `docs/specs/ai/feature-ask-and-correct.md`: two spec-reviewer rounds (REVISE with 11 points, then PASS).
- **P4.1a** (`1aa3c59`): Exa web search removed everywhere. `ApiConfig.migrateSecrets` deletes an old `exa_api_key`.
- **P4.1b** (`fa52df2`): `InferenceGate` runs one generation at a time; a caller waits at most 20 s
  (`GemmaService.generationTimeout`), then `stopGeneration()` is called and the gate stays held until the
  native call returns. Each chat is now closed (each had opened a native session that leaked).
- **P4.2** (`ee0337e`): `ClassificationService.correct(item, category)` guards first and refuses
  ("AA battery" → dry waste is refused). `CorrectionStore`, `corrections` table (schema v4),
  `LookupIndex.canonicalKey` (alias and item share one correction). Corrections answer before lookup.
- **P4.3** (`98cb73c`): `classify(item, replies: [...])`; the joined text goes to the cascade and the guard;
  after 2 replies with no category: `clarify_exhausted`, no question, one step.
- Checks: `flutter test` 532 passed; safety pytest 443 passed.

## Next action
P5.3 → P5.5 of `docs/specs/ui/feature-simple-ui.md`, then Phase 6. Phase 5 so far: theme + `BinStyle` + ARB
strings (`lib/l10n/app_en.arb`, generated `app_localizations*.dart` committed); `ResultCard`; `ScanScreen`;
3-tab `AppShell` (Nearby is still the old `MapScreen` until P5.4); chat deleted. `flutter test` 543 passed.

## Open (needs the phone)
- P0.1–P0.3 baseline run; Phase 2 phone check (kill mid-download); P3 phone runs (off / BM25 / hybrid).
- Generation timeout is 20 s from the LLD; set it to the phone's p95 × 2 once measured.

## Open questions
- **The `HF_TOKEN` in `.env` is dead** (401). EmbeddingGemma cannot install, so retrieval is BM25 only on the phone.
- Training/serving mismatch (`item: reason` note vs full pack document) belongs in a fine-tune spec.
- Safety line dropped from passages (66 of 226 sources have `safety_notes`).

## Gotchas
- **Hook:** a Bash call containing `git commit` and any `-n` (even `grep -n`) is blocked. Commit in its own call with `git commit -F -`.
- **CRLF:** many files are CRLF on disk even when `grep -c $'\r'` says 0 (Git Bash). Edit with
  `scratchpad/edit.py`-style helpers that normalise to LF and write the original ending back.
- **`dart format` reflows unrelated code.** Format, then `git diff` and undo the unrelated hunks (done this session
  for `pack_loader_test.dart`, `lookup.dart`, `app_database.dart`).
- `flutter analyze` on a few files can take 2–3 minutes the first time; it reports one older info in `settings_screen.dart`.
- Tests read shipped assets with paths relative to `ecobot_app/`; run `flutter test` there.

## Prompt for the next session
```
Continue EcoBot. Read CLAUDE.md, then docs/HANDOFF.md, the README "Progress" list, and docs/PLAN.md.
Phase 4 is done on the laptop. The standing instruction is to complete all phases without an interview,
committing at each save point. Start Phase 5: write docs/specs/ui/feature-simple-ui.md, run spec-reviewer,
then build P5.1–P5.5. Phone checks stay open and listed.
```
