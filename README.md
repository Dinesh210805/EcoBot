<div align="center">

<img src="ecobot_app/assets/images/ecobot_icon.png" alt="EcoBot logo: a green bin with a friendly face" width="110">

# EcoBot

### Which bin does this go in?

**An offline AI helper for waste at home in India. Ask about any item, learn how to handle it,
and find a place that takes it. The AI runs on your phone, not on a server.**

[![CI](https://github.com/Dinesh210805/EcoBot/actions/workflows/ci.yml/badge.svg)](https://github.com/Dinesh210805/EcoBot/actions/workflows/ci.yml)
![Platform](https://img.shields.io/badge/platform-Android%207.0%2B-3DDC84?logo=android&logoColor=white)
![Flutter](https://img.shields.io/badge/Flutter-3.44-02569B?logo=flutter&logoColor=white)
![On-device AI](https://img.shields.io/badge/AI-Gemma%204%20on--device-4285F4?logo=google&logoColor=white)
![Works offline](https://img.shields.io/badge/works-offline-2E7D32)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[Demo](#demo) · [What it does](#what-it-does) · [How it works](#how-it-works) · [Results](#results) ·
[Get the app](#get-the-app) · [Build it](#build-it-yourself) · [Docs](#documentation)

</div>

---

## The problem

Since 1 April 2026, India's [Solid Waste Management Rules](https://goaprintingpress.gov.in/downloads/2627/2627-11-SI-SUG-1.pdf)
ask every home to sort waste into four groups. Most people don't know where a used battery, an old medicine strip or a
milk packet goes, and the wrong bin matters: a crushed battery can start a fire, and a loose needle can injure the person
who sorts your waste.

| Group | Bin | Examples |
|---|---|---|
| Wet | 🟢 Green | food scraps, peels, tea leaves |
| Dry | 🔵 Blue | paper, plastic, metal, glass, chips packets |
| Sanitary | 🔴 Red | pads, diapers, bandages, always wrapped |
| Special care | ⚫ Black | batteries, bulbs, medicines, needles, paint tins, old chargers |
| Building waste | Keep separate | bricks, tiles, cement |

The rules name the groups, not the colours. These are the colours used by the cities we found that announced them, and the app
says that yours may differ.

## Demo

<div align="center">
<img src="docs/screenshots/demo.gif" width="300" alt="Demo: a Hinglish question about a pesticide bottle is typed while the model warms up; the strip shows reading and writing with live tokens per second; the black bin card appears, then a composting question is answered in steps, and the Engine screen opens">
</div>

<sub>The app's real screens, played at real speed. The answers are the model's own, saved from real runs, and are written at the speeds measured on a
phone. Recorded on a laptop with `flutter test tool/readme_demo_test.dart`, so the memory figure is the laptop's.</sub>

| Ask about an item | Ask how to do something | Watch the AI work |
|:---:|:---:|:---:|
| <img src="docs/screenshots/chat-black.png" width="240" alt="Chat: a used AA battery goes in the black special care bin, with a safety note and steps"> | <img src="docs/screenshots/how-to.png" width="240" alt="Chat: how to start composting, answered from a guide as numbered steps"> | <img src="docs/screenshots/engine.png" width="240" alt="Engine screen: tokens per second, load time, first word, memory and the last runs"> |
| **Find a place near you** | **Read a guide, with sources** | **Black or white** |
| <img src="docs/screenshots/nearby.png" width="240" alt="Nearby: dry waste centres in Chennai, closest first"> | <img src="docs/screenshots/guide.png" width="240" alt="The batteries guide: what to do and what not to do"> | <img src="docs/screenshots/chat-white.png" width="240" alt="The same battery answer in the white theme"> |

<details>
<summary>More screens</summary>

| Tune the model | Settings | All guides | History |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/engine-tune.png" width="190" alt="Engine controls: speculative decoding, context, notes and temperature"> | <img src="docs/screenshots/settings.png" width="190" alt="Settings: engine, theme, cloud provider, content and about"> | <img src="docs/screenshots/guides.png" width="190" alt="Guides tab with a search box"> | <img src="docs/screenshots/history.png" width="190" alt="History of past answers"> |

</details>

<sub>The pictures are drawn from the app's real screens and data by `flutter test tool/readme_screenshots_test.dart --update-goldens`.
The battery answer in them is a fixed sample; the speeds are runs measured on a phone, but the memory figure is the laptop's. Real model answers are under [Results](#results).</sub>

## What it does

- **Tells you the bin.** Type an item, in English or Hinglish (*raddi*, *purana charger*), or take a photo and confirm
  what it is. You get the bin, the steps and a safety note.
- **Answers how-to questions.** "Why does my compost smell?" is answered from one of 16 guides, and you can open the guide.
- **Shows places near you.** 8,813 places across India that handle dry waste, e-waste, building waste and special care
  waste, closest first. Many are run by the city, so check before you go.
- **Works offline.** Known items, guides and the list of places need no internet. The AI needs one download.
- **Can ask back.** An unclear item gets one short question with answers to tap. The AI still asks too seldom
  (see [Results](#results)).
- **Learns your fixes.** Tap "Wrong?" to correct an answer. It refuses a fix that would be dangerous.
- **Stays current.** "Check for new content" brings new guides, items and places without an app update.
- **Shows its engine.** Every AI answer says how fast it was. The Engine screen shows tokens per second, memory and load time live, has a
  speed test, and lets you tune the model: chip, context, notes, temperature and more. Bin answers always take the likeliest word.
- **Is easy to read.** Large text, screen readers and strong contrast are tested in both themes, and a bin is never shown by
  colour alone.

## How it works

![EcoBot architecture: you ask, EcoBot finds the facts in its data pack, Gemma 4 writes an answer from them on the phone, and a safety check has the last word](docs/design/architecture/architecture-light.png)

<sub>Interactive version: download [ecobot-architecture.html](docs/design/architecture/ecobot-architecture.html) and open it in a browser.</sub>

1. **Find the facts.** EcoBot checks your own corrections, then its list of 189 items. A known item is answered at once, without
   the AI. For the rest it picks the three most relevant of 226 notes, or the matching guide for a how-to question.
2. **Write the answer.** Gemma 4, running on the phone, writes the answer from those facts.
3. **Check it.** Code sets the bin from the category, whatever colour the model wrote. Then a safety guard looks for dangerous
   items. It can only move an answer towards more care, never less.

If a step fails, the next one covers for it: without the AI, known items, guides and places still work, and an item the list doesn't
know gets a question.

Three decisions shape the code:

- **Content is data.** Items, guides and places are one versioned file, built and checked by `scripts/build_pack.py`. A guide without a
  source fails the build.
- **One source for the rules.** The prompt, the bins and the danger words live in Python and are generated into Dart. CI fails if the
  two differ.
- **No server.** There is no account, no tracking and nothing to keep running.

The reasons and the evidence are in [docs/HLD.md](docs/HLD.md). Modules, schema and sequences are in [docs/LLD.md](docs/LLD.md).

## Results

### The AI

Stock Gemma 4 E2B (not fine-tuned), a fixed set of 207 test items, on a laptop CPU (Intel i7-1360P), 27 December 2026:

| | Result |
|---|---|
| Right category | **94.2%** (195 of 207) |
| Right bin | **96.1%** (199 of 207; some categories share a bin) |
| Dangerous misses (a hazardous item or e-waste sent to an everyday bin) | **0** |
| Replies in English, also to Hindi and Hinglish questions | 207 of 207 |
| Asks when it should | 2 of 6, its weakest point |
| Time per answer | 24 s in the middle, 35 s at the slow end |

The laptop was busy for part of the run; the run before it, with nothing else going, took 20 s and 23 s. Known items skip the AI and
are answered at once. Commands and every run: [docs/eval/windows-benchmark.md](docs/eval/windows-benchmark.md).

### Speed on a phone

OnePlus CPH2661, Android 16, Gemma 4 E2B on the GPU, 27 December 2026. Few runs, so read them as a rough guide:

| | |
|---|---|
| Writing speed (speed test, median of 5) | 17.9 tokens per second |
| Model ready after opening the app | about 10 s; questions typed earlier wait for it |
| A battery question | first word 1.3 s, bin on screen 2.3 s, whole answer 10.6 s |
| "How do I start composting?" | first word 0.9 s, whole answer 5.8 s |

What keeps it fast: the GPU, a model with small (quantised) numbers, a warm-up at the start, the bin shown before the steps are written, and a list
that answers known items without the AI. Speculative decoding was tried and was 15 % slower, so it is off. Every run:
[docs/eval/phone-engine.md](docs/eval/phone-engine.md).

### Real answers

From the real model on the same laptop, with the app's own chat screen:

| You | EcoBot |
|---|---|
| purana phone charger kahan daalun | ⚫ Please dispose of your old phone charger in the black bin for proper e-waste recycling. |
| diwali wet wipes | 🔴 Please dispose of the wet wipes in the red bin. Remember never to flush them down the toilet. |
| my kid broke a thermometer | 📖 If your kid broke a thermometer, you should open the windows first and take the children and pets out of the room. Wear gloves and scoop the pieces up with stiff paper or cardboard. … |
| why does my compost smell so bad | 📖 Your compost smells bad because there is not enough air inside the pile. You should turn the pile and mix in some dry leaves to fix this. |
| dead rat | ❓ I am not sure what you are referring to; could you please tell me what item you would like to dispose of? |

📖 means it answered from a guide. The last one is a miss: it should tell you to call your city.

### Tests

| Suite | Command | Result |
|---|---|---|
| App: logic, screens, accessibility | `cd ecobot_app && flutter test` | 787 passed |
| Data, safety rules, evaluation | `python -m pytest scripts -q` | 577 passed |
| Static analysis | `cd ecobot_app && flutter analyze` | no issues |
| Generated files match their source | `bash scripts/check_generated.sh` | clean |
| Release APK can use the internet and location | `aapt dump permissions` | yes, checked on 1.2.0 |

[CI](.github/workflows/ci.yml) runs the first four on every push.

### What is not proven yet

- **Accuracy on a phone.** The app was tried by hand on one phone; the accuracy numbers above are from a laptop. A photo, flight mode and the
  model download have not been checked there.
- **The places.** The government list has no phone numbers or opening hours, and we have not visited any of them.
- **The colours** for Bengaluru, Greater Hyderabad and Puducherry. We found no official ones.

## Get the app

Download the APK from [GitHub Releases](https://github.com/Dinesh210805/EcoBot/releases) and open it on your phone. Almost every phone from
2017 on needs `app-arm64-v8a-release.apk`.

> [!NOTE]
> Use version 1.2.0 or newer. The old 1.0.0-beta can't download the AI model or use your location.

- **Android 7.0 or newer.** The AI needs a 64-bit phone with about 6 GB of memory and 3 GB of free space. On smaller phones the
  built-in items, guides and places still work.
- **First run:** the app answers from its built-in list straight away. For the AI, tap the strip on top of the chat, then **Model files**, and download it
  over Wi-Fi (2.6 GB, once).

## Build it yourself

You need Flutter 3.44 or newer, the Android SDK and JDK 17. Python 3.12 is only for the data and evaluation scripts.

```bash
git clone https://github.com/Dinesh210805/EcoBot.git
cd EcoBot/ecobot_app
flutter pub get
flutter run --release                         # on a connected Android phone
flutter build apk --release --split-per-abi   # APK files; signed when android/key.properties exists
```

To change content, edit the files in `data/`, then:

```bash
pip install -r requirements.txt
python scripts/build_pack.py
```

There is no `.env` for the app. An optional cloud key is typed in Settings and kept in the Android Keystore.

## Project structure

```text
EcoBot/
├── ecobot_app/          the Flutter app
│   ├── lib/core/        cascade, on-device model, safety guard, guides, search, data pack
│   ├── lib/features/    screens: chat, guides, nearby, history, settings, models
│   ├── assets/pack/     pack.json, everything the app knows (generated)
│   ├── test/            unit, screen and accessibility tests
│   └── integration_test/ benchmark and chat with the real model
├── data/                items, guides, places and test sets (see data/README.md)
├── scripts/             builds the pack; generates the prompt and safety rules; evaluation
├── scraping/            builds the lists of places and the disposal notes
├── fine_tuning/         notebook to fine-tune Gemma 4 (not used by the app yet)
└── docs/                features, design, plan, specs, benchmark reports
```

## Privacy

- History, corrections and photos stay on the phone.
- The app goes online only for the model download, the map (OpenStreetMap sees the area you look at), a content check when you tap
  it, and a cloud AI if you add your own key. With a cloud key, your question is sent to that provider when the phone's own answer is missing.
- Your location is used on the phone to sort places. EcoBot never sends it.

## Documentation

| Read this | For |
|---|---|
| [docs/FEATURES.md](docs/FEATURES.md) | what is in scope, how each feature is checked, what was cut and why |
| [docs/HLD.md](docs/HLD.md) | architecture, failure modes, decisions with evidence |
| [docs/LLD.md](docs/LLD.md) | modules, sequences, data formats, database schema, tests |
| [data/README.md](data/README.md) | where every fact comes from, and known limits |
| [docs/eval/windows-benchmark.md](docs/eval/windows-benchmark.md) | every benchmark run, with commands |
| [docs/specs/](docs/specs/) and [docs/PROGRESS.md](docs/PROGRESS.md) | the design of each piece of work, and when it was done |
| [CONTRIBUTING.md](CONTRIBUTING.md) | how to add a fact, fix a bin or change the code |

## Credits and licence

EcoBot is released under the [MIT License](LICENSE). It builds on Google's Gemma 4 and LiteRT-LM,
[flutter_gemma](https://github.com/DenisovAV/flutter_gemma) by Sasha Denisov, places from Swachh Bharat Mission Urban collected by
[DataMeet](https://datameet.org), the CPCB recycler list, and guidance from NDMC and Chintan. The full list, with licences, is in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
