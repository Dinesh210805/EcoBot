> **Status:** in progress. **Written:** 2026-12-04. **Branch:** main.

# Windows desktop build

## Goal
The user wants EcoBot to run on their Windows laptop from the same codebase, with the real
offline Gemma 4 E2B model, so they can measure how fast and how accurate it is, use it like
a real user, and find and fix the bugs no phone run has shown yet. The app has never run
end to end with the real model; the laptop is the first place it can.

## End product
`flutter build windows` produces `build\windows\x64\runner\Release\ecobot_app.exe`. On first
run the user goes to Models → "Use a file on this phone", picks
`gemma-4-E2B-it.litertlm`, and the app checks and loads it. Typing "used AA battery"
gives the red Hazardous card, and "banana peel" gives the green Wet card. A benchmark file
records the speed and accuracy on the gold set, with `n` and the machine.

## Out of scope
- An installer (MSIX) or a store listing. A zip of the Release folder is enough for a demo.
- macOS and Linux builds. Nobody has asked for them, and there is no machine to test on.
- Desktop-specific layouts. The phone layout in a phone-sized window is the product.

## Steps

- [x] **D1. Windows runner and platform gaps**
  - What changes:
    - `ecobot_app/windows/` (new, from `flutter create --platforms=windows .`).
    - `lib/main.dart`: on Windows and Linux, set `databaseFactory = databaseFactoryFfi`
      before `runApp`. `sqflite_common_ffi` moves from dev_dependencies to dependencies.
    - `lib/core/ai/model_installer.dart` `deviceFacts()`: `/proc/meminfo` and the
      `device` channel exist only on Android. On Windows one PowerShell call reads total
      RAM and free space on the app-storage drive (`parseWindowsFacts`, tested). Why not
      0: `isLowMemory(0)` is true and a 0 free-space reading refuses every download.
    - `GemmaModelInstaller.adopt`: copies, not moves, a file outside the app's temporary
      folder (`ownsImportSource`). A desktop picker hands over the user's own file;
      moving it took it away from where they keep it. `models_screen.dart` clears the
      picker cache only on phones (`clearTemporaryFiles` throws on Windows).
    - `windows/runner/main.cpp`, `Runner.rc`: window title "EcoBot", phone-shaped
      420 × 860 window; `flutter_launcher_icons` makes the Windows icon.
    - `lib/features/scan/scan_screen.dart` `_takePhoto`: on platforms with no camera
      picker (Windows), it picks an image file (`ImageSource.gallery`, which `image_picker`
      maps to a file dialog on desktop).
  - Logic: a platform check at each of the three I/O edges; no other code changes.
  - Done when: `flutter build windows` exits 0, and `flutter test` and `flutter analyze`
    stay green.

- [ ] **D2. The real model on the desktop**
  - What changes: `gemma_service.dart` `preferredBackendFor` (new, tested): CPU on Windows.
    The plugin's default tries the GPU first, and its WebGPU accelerator crashes the
    process (access violation in `libLiteRtWebGpuAccelerator.dll`) on Intel Iris Xe;
    a native crash can't be caught, so it never falls back. Without this the app
    crashed on every start once a model was imported.
  - Logic: import the downloaded file with the Models screen. The plugin downloads its
    Windows LiteRT-LM DLLs at build time.
  - Done when: in the running Windows app, "banana peel" and "used AA battery" (not in the
    lookup list, so the model answers) show a card whose source line reads "offline model".

- [ ] **D3. Benchmark and tune**
  - What changes: `integration_test/model_benchmark_test.dart` (new): loads the real model
    from `--dart-define=ECOBOT_MODEL`, runs the app's own `OnDeviceEvaluator` over
    `assets/eval/golden.jsonl` (n = 207, the in-app copy of the gold set) with BM25
    retrieval, prints the in-app report (accuracy, p50/p95), and writes a replay JSONL
    (`replayJsonl`) that `scripts/eval/run_eval.py --backend replay` scores. It measures
    the model tier, not the lookup in front of it. `GemmaService.generationTimeout`
    becomes a constructor value so the benchmark can wait for the real latency.
  - Logic: measure first; then try CPU against GPU (`preferredBackend`) and the
    `maxTokens` / `generationTimeout` values, and keep the setting that wins on speed
    without losing accuracy. Results go in `docs/eval/windows-benchmark.md` (new), with the
    command, `n`, and the machine.
  - Done when: the benchmark file exists with numbers from a real run, and any changed
    setting is backed by those numbers.

- [ ] **D4. Real-user pass and fixes**
  - What changes: whatever is broken. Each fix gets a regression test.
  - Logic: drive the Windows app like a user: empty input, gibberish, a very long input,
    emoji, Hinglish ("plastic ki bottle"), dangerous items (car battery, syringe), the
    "cell" question and reply, a refused correction, offline, the model missing or still
    loading, fast repeated taps, a resized window, every theme, history search with
    `%` and `'`, and a photo from a file.
  - Done when: every case in the list is noted in `docs/eval/windows-benchmark.md` with the
    result, and each bug found has a passing regression test.

## Left out on purpose
- A Windows-native RAM reading through FFI (`GlobalMemoryStatusEx`): one PowerShell call
  gives the same two numbers with no new code to maintain.
- Reusing the system prompt's KV cache across items (`litert_lm_conversation_clone`): it
  would cut prefill (half the time), but the plugin does not expose it publicly.
- Rewording "this phone" for desktop: the desktop build is a demo and test bench for the
  phone app, and the phone wording is right where the product ships.
- A camera on desktop: laptop webcams make poor photos of waste, and a file works.
