# Release v1: CI, diagnostics export, release build

> **Status:** done on the laptop; phone checks open (P8.2 phone export, P8.3 release build on a phone). **Written:** 2026-12-04. **Branch:** main.

## Goal
EcoBot works on the laptop, but three things stand between it and a release. Nothing stops a broken
change or a hand-edited generated file from landing. Results measured on a phone cannot reach the
offline scoring harness. And no release build exists. The user asked to "complete all phases", and
chose an **unsigned** build: no upload key is created yet.

## End product
- Every push to GitHub runs analyze, the Flutter tests, the Python tests and a drift check. A
  hand-edit of `ecobot_app/lib/core/ai/safety_guard.dart` turns the run red.
- On the phone, Settings → Diagnostics → run the golden set → **Export JSONL** shares two files:
  - `eval-<date>.jsonl`, which `python scripts/eval/run_eval.py --backend replay --predictions
    eval-<date>.jsonl` scores on the laptop;
  - `corrections-<date>.jsonl`, with the user's bin corrections.
- `flutter build appbundle --release` gives an unsigned, R8-shrunk `app-release.aab`. Its size and
  the final test counts are in the HLD and the README.

## Out of scope
- Signing and Play Store upload. The user chose unsigned for now. The build picks up a key the day
  `android/key.properties` exists (step P8.3).
- Accuracy and latency numbers from a phone. They need the device (P0); no number goes into a doc
  without its run (AGENTS.md).
- Running the eval in CI. It needs a model and a backend; CI checks the code, not the model.

## Steps

- [x] **P8.1 GitHub Actions and a local drift check**. Evidence:
  - the drift check exits 0 clean and 1 with a staged hand-edit;
  - `flutter analyze` printed "No issues found!";
  - CI was green on `main`: https://github.com/Dinesh210805/EcoBot/actions/runs/47260677484;
  - CI went red on the throwaway branch `ci-drift-proof`, at "Generated files match their generators" with
    `M ecobot_app/lib/core/ai/safety_guard.dart`: https://github.com/Dinesh210805/EcoBot/actions/runs/47262930455.
    The branch is deleted.
  - **What changes:**
    - `scripts/check_generated.sh` (new) runs the five generators from the AGENTS.md table:
      `emit_dart_safety.py`, `emit_dart_contract.py`, `build_dataset.py`, `make_notebook.py` and
      `build_pack.py`. It then fails if `git status --porcelain` on their outputs is not empty. That
      catches changed and new files, which `git diff` alone misses. The outputs are
      `safety_guard.dart`, `prompt_contract.dart`, `data/finetuning/v2/`, the notebook and
      `ecobot_app/assets/pack/`; they are named exactly, because `lib/core/ai/` also holds hand-written
      files.
    - `.github/workflows/ci.yml` (new) has one job on ubuntu with `actions/setup-python@v5`
      (Python 3.12) and `subosito/flutter-action@v2` (Flutter 3.44.9). The emitters call
      `dart format`, so the drift check needs Flutter in the same job. Its steps:
      - `pip install pytest`; the scripts need only the standard library, because `pdfplumber` is
        imported lazily and `torch`/`unsloth` sit inside notebook cell strings;
      - `pytest scripts -q`, which collects every `test_*.py` under `scripts/` (new ones too);
      - `cd ecobot_app && flutter pub get && flutter analyze && flutter test`;
      - `bash scripts/check_generated.sh`.
    - `ecobot_app/lib/core/ai/providers/gemini_provider.dart:92,123` and `openai_provider.dart:105,136`:
      `print` becomes `debugPrint`. `GroqProvider`, `OpenRouterProvider` and `TogetherProvider`
      (`openai_provider.dart`) use super parameters. `flutter analyze` at `ffe3921` reported exactly
      these 7 infos (4 `avoid_print`, 3 `use_super_parameters`), and `flutter analyze` fails on infos.
    - `AGENTS.md` "Build and test": add `bash scripts/check_generated.sh` and say that CI runs these.
  - **Reuse:** `subosito/flutter-action` (MIT), the standard Flutter CI action. Nothing else fits better
    than plain steps.
  - **Logic:** a generated file that differs from its generator's output is a hand-edit or a forgotten
    regeneration, so the drift check fails it. Locally, all five generators already reproduce the
    committed files byte for byte (checked on `ffe3921`: `git status` clean after running them).
    `test_geocode.py` uses an in-file gazetteer, not the git-ignored `data/raw/pincode/`.
  - **Done when:**
    - `bash scripts/check_generated.sh` exits 0 on a clean tree, and exits 1 after a hand-edit of
      `safety_guard.dart` is staged. Regeneration overwrites an unstaged edit, so a staged or
      committed one is what it catches, as in CI.
    - `flutter analyze` prints "No issues found!".
    - After a push, the CI run on GitHub is green. A throwaway branch with a hand-edited
      `safety_guard.dart` turns it red (run URLs pasted here). The branch is then deleted.

- [x] **P8.2 Diagnostics export (F12)**. Done on the laptop:
  - `eval_export_test` 2 passed;
  - `test_replay_export.py` 1 passed;
  - the replay CLI printed "fixture-replay (n=3)", accuracy 33.3%;
  - `flutter test` 572 passed, `pytest scripts` 475 passed.

  The phone export is still open.
  - **What changes:**
    - `ecobot_app/lib/core/eval/on_device_eval.dart`:
      - `EvalOutcome` gains `final Map<String, dynamic>? answer`. It holds the full map that
        `GemmaService.classify` returned (repaired by `PromptContract.repair`, before the guard), and
        `OnDeviceEvaluator.run` sets it from its `answer` local;
      - new top-level `String replayJsonl(List<EvalOutcome> outcomes)`.
    - `ecobot_app/lib/core/data/correction_store.dart`: new `Future<List<Map<String, Object?>>> all()`
      and `String correctionsJsonl(rows)`.
    - `ecobot_app/lib/features/evaluation/evaluation_screen.dart`: an **Export JSONL** button next to
      "Share report", which stays as it is. The button writes both files to `getTemporaryDirectory()`
      (`path_provider`, already a dependency) and shares them with `share_plus` 10's
      `Share.shareXFiles`.
    - `scripts/eval/fixtures/device_export.jsonl` (new), plus `ecobot_app/test/eval_export_test.dart`
      (new) and `scripts/eval/test_replay_export.py` (new).
  - **Logic:**
    - One eval line has the shape the replay backend reads:
      - `item`;
      - `gold`, JSON text of `{"category", "confidence", "clarification_question"}` from `GoldenCase`.
        The question is `"?"` when `GoldenCase.expectsQuestion` is true, else null;
      - `raw`, JSON text of the unguarded answer, or `""` when the model gave none;
      - `latency_ms`.
    - `raw` is unguarded because `metrics.parse_prediction` applies the guard itself. That way the
      phone and the laptop are scored the same way.
    - A corrections line is `{"item", "category", "created_at"}`, read from the `corrections` table.
    - Format: `jsonEncode` of maps built in the key order shown, one object per line, and a single
      trailing `\n`. The fixture is committed, and the Dart test only compares against it. The
      Python test then proves the same bytes score.
  - **Done when:**
    - `flutter test test/eval_export_test.dart` passes. It checks that `replayJsonl` of three fixed
      outcomes equals `scripts/eval/fixtures/device_export.jsonl` byte for byte. The outcomes are:
      - "used AA battery": gold `hazardous`, answered `hazardous` (right);
      - "banana peel": gold `wet_waste`, answered `dry_waste` (wrong);
      - "mystery gadget": gold `e_waste`, no answer.

      It also checks that `correctionsJsonl` gives one line per row.
    - `python -m pytest scripts/eval/test_replay_export.py -q` passes. It scores the same fixture
      with `run_eval.score` and gets n = 3, 1 correct.
    - `python scripts/eval/run_eval.py --backend replay --predictions scripts/eval/fixtures/device_export.jsonl --label fixture-replay`
      prints a report with n = 3.
    - Phone (open): run the golden set, export, and score the exported file on the laptop.

- [x] **P8.3 Release build, unsigned, and the final numbers**. Done on the laptop:
  - "Built build\app\outputs\bundle\release\app-release.aab (109.2MB)";
  - `jarsigner -verify` said "jar is unsigned";
  - the bundle has no `.litertlm`, `.tflite` or `.task`, and R8's mapping is in `BUNDLE-METADATA`.

  The release build on a phone is still open.
  - **What changes:**
    - `ecobot_app/android/app/build.gradle.kts`, following the "Configure signing in Gradle" section
      of Flutter's Android deployment page (docs.flutter.dev/deployment/android):
      - a `java.util.Properties` loader for `android/key.properties`;
      - `signingConfigs { create("release") { ... } }` filled from it, only when the file exists;
      - `buildTypes.release.signingConfig` set to that config only when the file exists.

      The debug-key fallback at lines 37–39 goes, so a release is never quietly debug-signed. The
      template TODOs at lines 24 and 37 go too.
    - `.gitignore`: `ecobot_app/android/key.properties` and `*.jks`.
    - `docs/HLD.md` and `README.md` get the AAB size, the test counts and the pack size, each with
      its command.
  - **Logic:** R8 is on by default in Flutter release builds. The plugins ship their own keep rules.
    Whether anything is stripped wrongly can only be seen by running the release on a phone, so that
    is a phone check.
  - **Done when:**
    - `flutter build appbundle --release` succeeds, and the size of
      `build/app/outputs/bundle/release/app-release.aab` is recorded.
    - `"$JAVA_HOME/bin/jarsigner" -verify` on it says "jar is unsigned" (`jarsigner` comes with the
      JDK and is not on the default PATH).
    - Phone (open): the release build, signed by the user's key later, classifies offline (R8 check).

## Left out on purpose
- **A release keystore made by us.** The user chose unsigned; a key is theirs to create and keep.
- **A Python requirements file for CI.** The tests need only pytest, so one `pip install pytest` line
  says it.
- **Two CI jobs.** The drift check needs both Python and `dart format`; one job with both is simpler.
- **Matrix builds or caching tweaks.** One OS and one Flutter version is what ships; add a matrix when
  a second target appears.
- **Exporting raw model text.** `GemmaService.classify` returns the repaired map. The replay format
  accepts JSON text, so exporting the map loses nothing the scorer reads.
