@AGENTS.md

# Session protocol: mandatory, no exceptions

Context is lost between sessions, so it is kept in four files, and they are kept current.

| File | Holds | Rule |
|---|---|---|
| `docs/HANDOFF.md` | where we are, the next action, open questions, gotchas, the prompt for the next session | Overwritten at every session end |
| `README.md` → Progress | status of every step | Tick and strike through with a timestamp; never delete a line |
| `docs/PLAN.md` | what each step is, and where sessions break (`⟂ new session`) | Edit only when the plan changes, and say why |
| `docs/specs/...` | the detailed design and the step checkboxes for the current phase | As in section 4 below |

**At session start**, before anything else:
1. Read `docs/HANDOFF.md`, the README Progress list, the current phase in `docs/PLAN.md`, and
   the open spec.
2. State in one line where we are and what you will do. If HANDOFF and the code disagree (for
   example a step marked done but tests red), say so and stop for direction.

**When a step finishes** (its Done-when check passed and was shown):
1. Tick it in the spec.
2. In the README, change `- [ ] P1.2 Text` to `- [x] ~~P1.2 Text~~ — done YYYY-MM-DD HH:MM`.
   Get the time from `date "+%Y-%m-%d %H:%M"`; never guess it.

**At session end.** End at the first `⟂ new session` mark in PLAN, or when the context is
about 60% used, or after one compaction, whichever comes first:
1. Make sure the working tree is green: tests pass, or revert to the last green commit and
   say so.
2. Rewrite `docs/HANDOFF.md` completely: timestamp, phase and step, branch, last commit,
   uncommitted files, what was done, the exact next action, open questions, gotchas learned,
   and a **paste-ready prompt** that tells the next session what to read and do first.
3. Ask the user to commit, or commit if they already said to. Then tell them: "Start a new
   session and paste the prompt from docs/HANDOFF.md."

Never end a session without step 2. A gotcha that cost time goes into HANDOFF, and into AGENTS.md
if it is permanent.

# How Claude works in this repo

Every non-trivial task goes **interview → spec → spec review → user approval → small steps, each
proven by its check**. No code is written before the spec is approved.

## This overrides other planning rules
For this repo, this file replaces the global PRD / architecture / system_design / task_list docs,
the planner agent, and the default save paths of brainstorming and plan-writing skills. A task
gets **one spec file in `docs/specs/`** and nothing else. Tests are written for what each step's
**Done when** names, not to reach a coverage number.

## When to skip it
Skip the interview and the spec only for: a typo or wording fix, a one-file change whose check is
obvious, a question that needs no code, or when the user says "just do it". Say in one line that
you are skipping it. Anything else gets the full flow.

## 1. Interview
Goal: understand what the user actually wants to hold in their hand at the end.

- **Read first.** Read the code, docs and specs the task touches before asking. Never ask what
  the code or the conversation already answers.
- **Ask with `AskUserQuestion`**: at most 4 questions per round, 2–4 options each, your
  recommended option first. Run as many rounds as needed; let each round build on the last.
- **Ask in plain words, not tech talk.** The user must understand every question without
  knowing the code. For each question:
  - Start with one or two sentences on *why* you are asking: what happens in the app today and
    what the choice changes for the person using it.
  - Describe options by what the user will see or feel ("the app warns but still lets you
    download"), not by code ("set `lowMemory` on `ModelAbsent`").
  - No file names, class names, flags or jargon (SHA-256, 401, allowlist, state machine) in the
    question or options. If a term can't be avoided, explain it in a few words.
  - Give a short real example where it helps ("e.g. your phone has 6 GB of memory, the bigger
    model wants 8 GB").
  - The playback summary follows the same rule: plain words, what the user gets.
- **Cover all of these** (skip one only if it is already clear):
  1. The problem, in the user's words. What happens today that is wrong or missing?
  2. Who uses it, and when (scan by text, scan by photo, map, history, offline at home)?
  3. The end product: what does the user see or tap when it is done? A concrete example item.
  4. In scope and **out of scope**.
  5. How the user will check it worked: what would convince them?
  6. Constraints: on-device only, offline, model size (E2B vs E4B), low-end phones, speed.
  7. What happens when it fails: model not downloaded, no network, unknown item, wrong answer
     on something dangerous.
  8. Priority against other open work, and what can wait for a later spec.
- **Stop asking** when you can write every Done-when check without guessing. Then play back a
  summary of at most 5 lines (problem, end product, out of scope, how we check) and get a yes.

## 2. Spec
**Location and name:** `docs/specs/<area>/<kind>-<topic>.md`, kebab-case, no date in the name.

| area | covers |
|---|---|
| `ai` | the classifier cascade, Gemma runtime, cloud providers (`lib/core/ai/`, `services/`) |
| `safety` | the safety guard and its lexicon (`scripts/finetune/safety.py`, `safety_guard.dart`) |
| `rag` | on-device retrieval and the knowledge base (`lib/core/rag/`, `data/processed/`) |
| `eval` | offline and on-device evaluation (`scripts/eval/`, `lib/core/eval/`) |
| `finetune` | dataset build, prompt contract, notebook (`scripts/finetune/`, `fine_tuning/`) |
| `data` | scraping and knowledge-base sources (`scraping/`, `data/raw/`) |
| `ui` | app screens and navigation (`lib/features/`, `app_shell.dart`) |
| `release` | APK builds, bundled model, Play Store |

Add a new area only when none of these fits, and add it to this table in the same commit.

| kind | use for |
|---|---|
| `feature` | something new the user can do |
| `fix` | a bug: what goes wrong, the root cause, the fix |
| `arch` | how parts fit together; a design other specs build on |
| `refactor` | same behaviour, better code |

Examples: `docs/specs/ai/feature-on-device-vision.md`, `docs/specs/safety/fix-charger-label.md`,
`docs/specs/eval/feature-stock-gemma-baseline.md`. One spec per task. Before writing a new one,
check whether an open spec already covers it and extend that one instead.

**Header:** `> **Status:** planned | in progress | done | dropped. **Written:** YYYY-MM-DD. **Branch:** name.`
`grep -r "Status:" docs/specs` is the index; there is no separate index file.

**Sections, in order:**
1. **Goal**: the problem and what the user wants, in their words from the interview. The spec
   must make sense to someone who never saw the chat.
2. **End product**: what the user sees when it is done, as one concrete example.
3. **Out of scope**: what we are not doing, and why.
4. **Steps**: numbered, foundation first (data, schema, contracts), then the features on top.
   Each step is small, shippable and committed on its own. Each step has:
   - **What changes**: the files and identifiers involved. Mark new ones `(new)`.
   - **Logic**: plain words, pseudocode, or both. The lasting design, not a workaround.
   - **Done when**: the winning criterion. It must be a named test that passes, a command
     with its expected output, or a result you can see on the phone. "Works well",
     "is robust" or "handles errors" is not a criterion.
5. **Left out on purpose**: things considered and rejected, one line each with the reason.

**Writing rules:**
- Plain, short sentences a newcomer understands. Name exact identifiers.
- **Permanent logic only.** No "for now", no temporary flags, no TODO hacks. A deliberate
  shortcut says what it can't handle and what would replace it.
- **No over-engineering.** No interface with one implementation, no config for a fixed value, no
  step for a need nobody has yet. Prefer reusing what the repo already has.
- **Reuse before writing.** Before designing a part, look for code that already does it:
  the `flutter_edge_ai` / `flutter_gemma` example app, Google AI Edge Gallery, pub.dev packages,
  other OSS. Each step names what it copies or ports (file, repo, licence), or says why nothing
  fit. Ported code keeps its copyright header and goes into `THIRD_PARTY_NOTICES.md`. Reuse never
  lowers the bar: ported code meets the same tests and comment standard as our own.
- **Measure before you train.** Any spec that trains or swaps a model first runs the stock model
  on `data/finetuning/v2/test.jsonl` and states the bar it must beat.
- **No 100% perfection.** Aim for reliable and done; polish can be its own later spec.

## 3. Spec review (subagent)
Before showing the spec to the user, run the `spec-reviewer` subagent on it. The reviewer checks
that every file and identifier the spec names actually exists, that each Done-when can be run,
that the steps are in order, and that nothing is over-engineered or temporary.
- It answers **PASS** or **REVISE** with numbered findings. Fix what is right; push back on what
  is wrong, with evidence.
- **At most 2 revise rounds.** After that, show the user the spec with the points still in
  dispute, and let them decide.
- Then get the user's approval. Only then does implementation start.

## 4. Build in small steps
- Work one step at a time, in spec order. Set the header to `in progress` when you start.
- **Report, then wait.** After each step, and before anything that touches the phone (install,
  model download, runs on device), spends API quota or GPU time, or writes a file the user did
  not ask for, stop and tell the user in a few lines what was done, what was found, and what
  comes next. Don't chain many actions without an update.
- A step is done only when its **Done when** check has been run and passed. Paste the command
  and its output (or describe what you saw on the phone) as the evidence. Never mark a step
  done because the code compiles.
- Tick the step (`- [x]`) in the same commit that finishes it. Set `done` when every step is ticked.
- **If the plan changes while building, edit the spec first,** say what changed and why, and
  get a yes if it changes the end product or the scope.
- Stuck after two tries at the same step: stop, say what failed, and ask. Don't widen the scope
  to get around it.
- Commit only when the user asks, and stage exact paths, never a folder.
