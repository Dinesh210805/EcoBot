<div align="center">

<img src="ecobot_app/assets/images/ecobot_icon.png" alt="EcoBot logo: a green bin with a friendly face" width="120">

# EcoBot

### Which bin does this go in?

**An offline, on-device AI app that tells Indian households how to dispose of any waste item:
the right bin, how to prepare it, and where to drop it off.**

[![CI](https://github.com/Dinesh210805/EcoBot/actions/workflows/ci.yml/badge.svg)](https://github.com/Dinesh210805/EcoBot/actions/workflows/ci.yml)
![Platform](https://img.shields.io/badge/platform-Android%207.0%2B-3DDC84?logo=android&logoColor=white)
![Flutter](https://img.shields.io/badge/Flutter-3.44-02569B?logo=flutter&logoColor=white)
![On-device AI](https://img.shields.io/badge/AI-Gemma%204%20on--device-4285F4?logo=google&logoColor=white)
![Offline first](https://img.shields.io/badge/works-offline-2E7D32)
![Privacy](https://img.shields.io/badge/privacy-no%20server-1B1B1B)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[![Download APK](https://img.shields.io/github/v/release/Dinesh210805/EcoBot?include_prereleases&label=download%20APK&color=C62828)](https://github.com/Dinesh210805/EcoBot/releases)

[Features](#features) · [Screenshots](#screenshots) · [How it works](#how-it-works) · [Get the app](#get-the-app) ·
[Build from source](#build-from-source) · [Testing](#testing-and-ci) · [Docs](#documentation)

</div>

---

## About

India's waste rules (CPCB) ask every household to separate waste into colour-coded bins: green for
wet, blue for dry, red for hazardous and e-waste, black for sanitary, grey for the rest. In practice
nobody remembers whether a *Tetra Pak*, a *used AA battery* or *thermocol* goes in blue or red. A
battery in the wrong bin can start a fire at a recycling plant.

**EcoBot answers that question in seconds, on the phone, without the internet.** Type an item
("purana charger", "thermocol box") or take a photo. EcoBot tells you:

- the **category and bin**, with the bin colour, an icon and words, so colour-blind users can read it;
- **how to prepare it**, such as "tape the battery terminals";
- a **safety note** when it matters;
- the **nearest authorised drop-off point** for e-waste and hazardous items.

When it isn't sure, it **asks one clear question** instead of guessing.

## Features

| | Feature | What it means for you |
|---|---|---|
| ✍️ | **Ask by typing** | Any item, in English or Hinglish (*raddi*, *purana charger*). |
| 📷 | **Ask by photo** | The phone names the item and you confirm it. A photo never picks a bin unseen. |
| 📴 | **Works offline** | A built-in list of 187 items with 498 aliases answers at once. After a one-time model download, the on-device AI answers almost anything. |
| 🛡️ | **Safety first** | One safety guard checks every answer and can only make it more careful. A battery never lands in the recycling bin. |
| ❓ | **Asks, doesn't guess** | A low-confidence answer turns into one specific question. |
| ✏️ | **Fix wrong answers** | Tap "Wrong?" to save the right bin. Unsafe corrections are refused. |
| 📍 | **Nearby drop-off points** | 566 places, including 551 government-authorised e-waste recyclers in 22 states. Sorted by distance, offline, with directions and call buttons. |
| 🕘 | **History** | Search, swipe to delete, clear all. |
| 🎨 | **Retro themes** | Poster (default), Pixel, 70s, Typewriter, Modern and Night. Text stays readable and bin colours never change. |
| ☁️ | **Optional cloud** | Bring your own Groq, Gemini or OpenAI key if you want. Off by default. |
| 🔬 | **Diagnostics** | Run the 207-item test set on your own phone and export the results. |
| ♿ | **Accessible** | Screen-reader labels, large tap targets, high contrast, no layout breaks at 200% text, in every theme. |

### Bin colours (CPCB)

| Category | Bin | Examples |
|---|---|---|
| Wet waste | 🟢 Green | vegetable peels, tea leaves, leftover food |
| Dry waste | 🔵 Blue | newspaper, PET bottles, cardboard |
| Hazardous | 🔴 Red | batteries, paint, CFL bulbs, medicines |
| E-waste | 🔴 Red | chargers, phones, cables |
| Sanitary | ⚫ Black | diapers, sanitary pads, bandages |
| Construction, reject | ⚪ Grey | debris, ceramics, non-recyclables |

## Screenshots

The same answer ("used AA battery") in each of the six themes. The bin colour never changes.

| Poster (default) | Pixel | 70s |
|:---:|:---:|:---:|
| <img src="docs/screenshots/scan-poster.png" width="230" alt="Poster theme"> | <img src="docs/screenshots/scan-pixel.png" width="230" alt="Pixel theme"> | <img src="docs/screenshots/scan-seventies.png" width="230" alt="70s theme"> |
| **Typewriter** | **Modern** | **Night** |
| <img src="docs/screenshots/scan-typewriter.png" width="230" alt="Typewriter theme"> | <img src="docs/screenshots/scan-modern.png" width="230" alt="Modern theme"> | <img src="docs/screenshots/scan-night.png" width="230" alt="Night theme"> |

| Nearby drop-off points | History | Theme picker |
|:---:|:---:|:---:|
| <img src="docs/screenshots/nearby.png" width="230" alt="Nearby screen"> | <img src="docs/screenshots/history.png" width="230" alt="History screen"> | <img src="docs/screenshots/settings-themes.png" width="230" alt="Settings theme picker"> |

<sub>Rendered from the real widgets with `flutter test tool/readme_screenshots_test.dart --update-goldens`.</sub>

## How it works

Every question runs through a cascade, cheapest and most private first. Whichever step answers, the
answer passes the same safety guard on the way out.

```mermaid
flowchart LR
    Q["Item: typed, or a photo name you confirmed"] --> C{"Your own<br/>correction?"}
    C -- no --> L{"Built-in list<br/>(exact match)?"}
    L -- no --> G{"On-device Gemma 4<br/>+ retrieval (RAG)"}
    G -- no answer --> K{"Cloud provider<br/>(only if you set a key)"}
    K -- no answer --> A["Ask one question"]
    C -- yes --> S
    L -- yes --> S
    G -- answer --> S
    K -- answer --> S
    S["Safety guard<br/>(can only add caution)"] --> R["Bin, steps, safety note,<br/>drop-off points"]
```

- **On-device model:** Gemma 4 E2B (2.6 GB, downloaded once, checked by SHA-256) runs through
  LiteRT-LM. Gemma 4 E4B is optional on phones with 8 GB of memory.
- **Retrieval:** BM25 over 226 knowledge passages, fused with EmbeddingGemma vectors when they are
  installed (reciprocal rank fusion).
- **One source of truth:** the prompt, the answer schema and the safety lexicon live in Python
  (`scripts/finetune/`) and are generated into Dart. CI fails if anyone hand-edits the output.
- **Bin colour comes from code, not the model.** If the model says "dry waste, red bin", the code
  wins.
- **No EcoBot server exists.** Nothing leaves the phone unless you turn on a cloud provider.

More detail is in [docs/HLD.md](docs/HLD.md) (architecture and decisions) and
[docs/LLD.md](docs/LLD.md) (modules, schema and sequences).

## Tech stack

| Layer | Technology |
|---|---|
| App | Flutter 3.44, Dart 3.12, Material 3, Riverpod |
| On-device AI | Gemma 4 E2B / E4B (`.litertlm`) via `flutter_gemma` and LiteRT-LM; EmbeddingGemma for vectors |
| Retrieval | BM25 (ported from Python, results match) + vector search, fused with RRF |
| Storage | SQLite (`sqflite`) with versioned migrations; keys in the Android Keystore (`flutter_secure_storage`) |
| Maps | OpenStreetMap tiles (`flutter_map`), only when online; the list works offline |
| Data pipeline | Python: scraping (Earth911, CPCB), PDF parsing (`pdfplumber`), offline geocoding by pincode |
| Evaluation | Python harness (`scripts/eval/`) plus an on-device runner in the app |
| CI | GitHub Actions: `flutter analyze`, `flutter test`, `pytest`, generated-file drift check |

## Get the app

**[Download the APK from GitHub Releases](https://github.com/Dinesh210805/EcoBot/releases).**
Pick the file for your phone:
- `app-arm64-v8a-release.apk` for almost every phone from 2017 on;
- `app-armeabi-v7a-release.apk` for older 32-bit phones. These get the built-in list and the
  optional cloud provider, but not on-device AI: the LiteRT-LM runtime is 64-bit only.

Open the file on the phone and allow "Install unknown apps" when Android asks. The current release
is a **beta**: it passes the full automated test suite, and real-phone testing is under way.

**Requirements:**
- Android 7.0 (API 24) or newer.
- **6 GB of memory** for the on-device model. On phones with less, the built-in list and the
  optional cloud provider still work.
- About **3 GB of free space** for the model download (one time, over Wi-Fi recommended).

**Or install from source**, with the phone connected over USB:
```bash
cd ecobot_app
flutter run --release
```

**First run:** the app answers from its built-in list straight away. To unlock the AI, open
**Settings → Offline model → Get it**.

## Build from source

**Prerequisites:**
- Flutter ≥ 3.44 (Dart ≥ 3.12); the `flutter_gemma` packages will not resolve below that.
- Android SDK and JDK 17.
- Python 3.12, only for the data, eval and code-generation scripts.

```bash
git clone https://github.com/Dinesh210805/EcoBot.git
cd EcoBot/ecobot_app
flutter pub get
flutter run                       # on a connected Android device
```

**Release build:**
```bash
flutter build appbundle --release
```
The bundle is unsigned unless `ecobot_app/android/key.properties` exists, in Flutter's standard
format (see `android/app/build.gradle.kts`). Key files are git-ignored.

**Python tooling (optional):**
```bash
python -m venv venv
venv/Scripts/pip install -r requirements.txt     # Windows; use venv/bin/pip on macOS/Linux
python scripts/build_pack.py                     # rebuild the offline data pack
```

There is no `.env` for the app. Cloud keys are entered in **Settings** at run time and stored in the
Android Keystore.

## Testing and CI

| Suite | Command | Result |
|---|---|---|
| Flutter unit, widget and accessibility tests | `cd ecobot_app && flutter test` | 607 passed |
| Python tests (safety, data pack, parsing, geocoding, eval) | `python -m pytest scripts -q` | 475 passed |
| Safety property tests | `pytest scripts/eval/test_safety.py` + `flutter test test/safety_guard_test.dart` | 443 + 392 |
| Generated files match their source | `bash scripts/check_generated.sh` | clean |
| Static analysis | `cd ecobot_app && flutter analyze` | no issues |

[GitHub Actions](.github/workflows/ci.yml) runs all of these on every push. A hand-edit of a
generated file such as `safety_guard.dart` turns CI red.

### Numbers

Measured on the laptop on 2026-12-04.

| What | Value | Command |
|---|---|---|
| Data pack | 442 KB: 187 items, 498 aliases, 226 documents, 566 facilities (pack v2) | `python scripts/build_pack.py` |
| Release bundle | 109.2 MB unsigned AAB, of which 51.9 MB is debug symbols and the R8 mapping that phones never download. The arm64 code is 43.2 MB compressed. No model inside | `cd ecobot_app && flutter build appbundle --release` |
| Recycler placement | 551 of 569 CPCB recyclers placed offline; 87% within 50 km of the true spot (n = 150) | `python scraping/geocode_facilities.py` |
| Accuracy and latency on a phone | not measured yet (needs a phone run) | Settings → Diagnostics → run, then Export JSONL |

## Project structure

```text
EcoBot/
├── ecobot_app/                 Flutter app (the product)
│   ├── lib/
│   │   ├── app/                themes (Poster, Pixel, 70s, Typewriter, Modern, Night)
│   │   ├── core/ai/            classifier cascade, Gemma runtime, safety guard (generated)
│   │   ├── core/rag/           on-device retrieval (BM25 + vectors)
│   │   ├── core/data/          lookup table, corrections, data pack loader
│   │   ├── core/geo/           facility ranking, directions
│   │   └── features/           scan, history, nearby, settings, models, evaluation
│   ├── assets/                 data pack, model allowlist, fonts, logo
│   └── test/                   unit, widget and accessibility tests
├── scripts/
│   ├── finetune/               single source of truth: prompt, schema, safety lexicon
│   ├── eval/                   offline evaluation harness and safety tests
│   └── build_pack.py           builds the offline data pack
├── scraping/                   knowledge-base and recycler-list builders
├── data/                       knowledge base, training split, facility lists
├── fine_tuning/                QLoRA notebook (Colab or Kaggle)
└── docs/                       features, design (HLD/LLD), plan, specs
```

## Privacy and safety

- **No account, no server, no tracking.** History and corrections stay in SQLite on the phone.
- **The network is used only for:**
  - the one-time model download from Hugging Face;
  - map tiles, when you open the map;
  - your own cloud provider, if you turn one on.
- **Location** is asked for only when you tap "Use my location". It is never sent anywhere.
- **Photos** are named on the phone and are not stored. History keeps the name you confirmed.
- **The safety guard** is a fixed word list built from CPCB hazard categories. It can raise an answer
  to hazardous, e-waste or sanitary, but it can never lower one, mark something recyclable, or raise
  confidence.

## Roadmap

- [ ] Measure accuracy and latency on real phones (Diagnostics → export → `run_eval.py`)
- [ ] Decide on fine-tuning Gemma 4 for EcoBot, from those numbers
- [ ] Move to `flutter_edge_ai`, the successor to `flutter_gemma`
- [x] Signed APK on GitHub Releases (beta)
- [x] Screenshots of every theme in this README
- [ ] Play Store listing

## Documentation

| Doc | What's in it |
|---|---|
| [docs/FEATURES.md](docs/FEATURES.md) | scope, each feature's acceptance check and status, what was cut and why |
| [docs/HLD.md](docs/HLD.md) | architecture, pipeline, failure modes, scaling, decisions with measured evidence |
| [docs/LLD.md](docs/LLD.md) | modules, answer contract, sequences, model state machine, schema, testing |
| [docs/PLAN.md](docs/PLAN.md) | phases, steps and their Done-when checks |
| [docs/specs/](docs/specs/) | one design spec per piece of work |
| [AGENTS.md](AGENTS.md) | repo rules, build and test commands, generated files, code style |

## Contributing

Issues and pull requests are welcome.

1. Read [AGENTS.md](AGENTS.md) first. It covers the code style, the generated files you must not
   edit by hand, and the safety rules.
2. Non-trivial changes start with a short spec in `docs/specs/<area>/` (see [CLAUDE.md](CLAUDE.md)
   for the format).
3. `flutter test`, `python -m pytest scripts -q` and `bash scripts/check_generated.sh` must pass, as
   they do in CI.

## License

EcoBot is released under the [MIT License](LICENSE). The third-party code, models, data and fonts it
uses keep their own licences, listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The Gemma
models are under Google's Gemma terms and are downloaded by the user, not shipped with the app.

## Acknowledgements

- **Google:** Gemma 4, EmbeddingGemma, LiteRT-LM and the AI Edge Gallery model-allowlist pattern.
- **`flutter_gemma`** by Sasha Denisov (MIT): the runtime bindings and the model download flow.
- **CPCB** (Central Pollution Control Board): waste categories and the authorised e-waste recycler
  list.
- **India Post** pincode directory (GODL) and **IndiaPIN** (MIT): offline geocoding.
- **Earth911:** the recycling knowledge base. **OpenStreetMap** contributors: the map tiles.
- **Fonts** (SIL OFL): Archivo Black, VT323, Righteous and Courier Prime.

## Keywords

`android` · `flutter` · `dart` · `on-device-ai` · `edge-ai` · `gemma` · `litert` · `llm` ·
`multimodal` · `rag` · `offline-first` · `privacy` · `waste-management` · `waste-segregation` ·
`recycling` · `e-waste` · `sustainability` · `india` · `cpcb` · `swachh-bharat`

---

<details>
<summary><b>Development progress</b> (every step, with the time it was finished)</summary>

## Progress

Step details are in [docs/PLAN.md](docs/PLAN.md), and the current state is in [docs/HANDOFF.md](docs/HANDOFF.md).
Finished items stay in this list, struck through, with the time they were finished. Never delete them.

**Setup**
- [x] ~~Remove the FastAPI server stack and stale docs~~ — done 2026-11-29 07:52
- [x] ~~Write FEATURES, HLD, LLD, PLAN, handoff and session protocol~~ — done 2026-11-29 08:56

**Phase 0 — Baseline**
- [ ] P0.1 Switch to Gemma 4 E2B; export the 212-row golden set
- [ ] P0.2 Run the on-device eval on a real phone
- [ ] P0.3 Set the bar; record the fine-tune decision in HLD D4

**Phase 1 — Foundation**
- [ ] P1.1 Upgrade to `flutter_edge_ai` (E5)
- [x] ~~P1.2 `build_pack.py` data pack builder (F9)~~ — done 2026-11-29 10:55
- [x] ~~P1.3 Migration v2 → v3 (E3)~~ — done 2026-11-29 11:31
- [x] ~~P1.4 `PackLoader` re-seeds on version change (F9)~~ — done 2026-11-29 11:31
- [x] ~~P1.5 `Lookup` tier replaces the bundled classifier (F1)~~ — done 2026-11-29 12:02

**Phase 2 — Models**
- [x] ~~P2.1 Model allowlist + `ModelManager` (F10)~~ — done 2026-11-29 12:48
- [x] ~~P2.2 Models screen + HF token, ported (F10)~~ — done 2026-11-29 13:00 (phone check pending, see the spec)
- [x] ~~P2.3 Keys in secure storage (F11)~~ — done 2026-11-29 13:02

**Phase 3 — Retrieval**
- [x] ~~P3.1 BM25 `Retriever` matching Python (F13)~~ — done 2026-11-29 20:05
- [x] ~~P3.2 Vectors + RRF hybrid, BM25 fallback (F13)~~ — done 2026-11-29 20:17 (real embedder pending the phone, see the spec)
- [x] ~~P3.3 Retrieval ablation numbers in HLD D3~~ — done 2026-11-29 20:22 (laptop BM25 only; phone runs pending, see the spec)

**Phase 4 — Pipeline**
- [x] ~~P4.1 Cascade cleanup, single-flight + timeout (F1)~~ — done 2026-12-04 07:10
- [x] ~~P4.2 Corrections, still guarded (F6)~~ — done 2026-12-04 07:21 (service; the button arrives with P5.2)
- [x] ~~P4.3 Clarify round-trip (F3)~~ — done 2026-12-04 07:24 (service; the reply box arrives with P5.2)

**Phase 5 — UI**
- [x] ~~P5.1 Theme, strings, icon assets~~ — done 2026-12-04 07:36 (built-in Material icons, no icon assets; see the spec)
- [x] ~~P5.2 Scan + result card + Why panel (F14, F5)~~ — done 2026-12-04 07:44 (≤ 3 taps phone check open)
- [x] ~~P5.3 History: search, delete (F7)~~ — done 2026-12-04 07:48 (phone check open)
- [x] ~~P5.4 Nearby: offline list + map (F8)~~ — done 2026-12-04 07:53 (phone check open)
- [x] ~~P5.5 Settings shrink; licences screen~~ — done 2026-12-04 08:10 (TalkBack phone check open)

**Phase 6 — Facility data**
- [x] ~~P6.1 Parse the CPCB authorised recycler list~~ — done 2026-12-04 08:25 (569 rows)
- [x] ~~P6.2 Geocode, then add to the pack~~ — done 2026-12-04 08:36 (551 of 569 placed; pack v2)

**Phase 7 — Photo**
- [x] ~~P7.1 Check vision support; `describe(image)`~~ — done 2026-12-04 08:45 (laptop; phone check open)
- [x] ~~P7.2 Photo → confirm → classify (F2)~~ — done 2026-12-04 08:53 (laptop; phone check open)

**Phase 8 — Ship**
- [x] ~~P8.1 CI (E2)~~ — done 2026-12-04 09:33 (green on main; a hand-edited `safety_guard.dart` turns it red)
- [x] ~~P8.2 Diagnostics export (F12)~~ — done 2026-12-04 09:35 (laptop; phone export open)
- [x] ~~P8.3 Signed release, final numbers (E4, E6)~~ — done 2026-12-04 09:49 (unsigned by the user's choice; signs when `android/key.properties` exists)

**Windows desktop** (`docs/specs/release/feature-windows-desktop.md`)
- [x] ~~D1 Windows runner and platform gaps~~ — done 2026-12-04 16:10 (`flutter build windows` exits 0; 612 tests)
- [ ] D2 The real model on the desktop
- [x] ~~D3 Benchmark and tune~~ — done 2026-12-04 22:00 (n=207 on E2B CPU; timeout 72 s from p95 × 2)
- [ ] D4 Real-user pass and fixes

**Chat** (`docs/specs/ui/feature-chat.md`)
- [x] ~~C0 Baseline on the current prompt~~ — done 2026-12-04 18:48
- [x] ~~C1 Prompt contract v3: item, reply, quick_replies~~ — done 2026-12-04 17:58 (pytest 483, flutter test 617; golden set unchanged)
- [x] ~~C2 The service speaks: replies on every path, follow-ups, the guard~~ — done 2026-12-04 18:08 (flutter test 623)
- [x] ~~C3 The chat screen~~ — done 2026-12-04 18:26 (flutter test 628; accessibility on all 6 themes)
- [ ] C4 Check it on the laptop, like a user

**Fast replies** (`docs/specs/ai/feature-fast-replies.md`)
- [x] ~~R1 Contract v4: English replies, no bin fields from the model~~ — done 2026-12-06 08:18 (pytest 488, flutter test 635; answers 7.7% shorter, 0 of 2074 categories changed)
- [x] ~~R2 Stream the answer; keep a decided answer on timeout~~ — done 2026-12-06 08:27 (flutter test 650)
- [x] ~~R3 The early card in the chat~~ — done 2026-12-06 08:36 (flutter test 654)
- [x] ~~R4 Laptop check: accuracy held, replies in English~~ — done 2026-12-06 12:25
- [ ] R5 Phone: measure on a cool phone, set the phone wait

</details>
