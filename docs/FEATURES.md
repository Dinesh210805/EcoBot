# EcoBot — Features (v1 scope)

> **Last reviewed:** 2026-12-27. Status is checked against the code on that date.
> **built** = works, with tests · **phone check open** = not yet confirmed on a real phone.

## What the product is

A person in an Indian city is holding something they want to throw away. EcoBot tells them, without a
network, **which bin it goes in, how to prepare it, and whether it is dangerous**, and **where the nearest
place is** that takes it. It also answers how-to questions, such as how to start composting, from sourced guides.

Three promises decide every feature below:

1. **Works offline.** Every core feature runs on the phone. Cloud is an opt-in extra.
2. **Never confidently wrong about something dangerous.** A battery is never told "blue bin" (dry waste).
3. **Honest when unsure.** An uncertain answer asks one question instead of guessing.

Who it is for: households sorting waste under the Solid Waste Management Rules, 2026 (four
groups; see the category table in [AGENTS.md](../AGENTS.md)). Mid-range Android phones.

---

## v1 features

Each feature has one acceptance check. A feature is done when its check passes on a real phone.

| ID | Feature | Acceptance check | Status |
|---|---|---|---|
| **F1** | **Classify by text, offline.** Typed item → category, bin, steps, safety note, confidence. Understands Hinglish names (*raddi*, *thermocol*). | Airplane mode on, model downloaded: "old phone charger", "raddi", "banana peel" each return the right category. | built; measured on a laptop (`docs/eval/windows-benchmark.md`); phone check open |
| **F2** | **Classify by photo, on the phone.** Photo → "Is this a *plastic water bottle*?" → user confirms or edits the name → same pipeline as F1. | Airplane mode: photo of a bottle produces a name to confirm; after confirming, a result appears. No network call is made. | built on the laptop (P7.1–P7.2); phone check open |
| **F3** | **Ask when unsure.** A low-confidence or unknown item shows one specific question; the answer goes back through F1. | "cell" → the app asks whether it is a battery; answering "AA battery" returns `e_waste`/`hazardous`. | built on the laptop: `classify(item, replies:)` (P4.3); in the chat the next message answers the question, with tap-able quick replies (`chat_screen_test.dart`, `docs/specs/ui/feature-chat.md`); phone check open |
| **F4** | **Safety guard.** A deterministic check after every answer, from any source, that can only make an answer *more* cautious. | `pytest scripts/eval/test_safety.py` (443) and `safety_guard_test.dart` (392) pass. | built |
| **F5** | **Explainable result.** The result card shows the bin as a colour **plus a label and an icon**, steps, safety note, confidence, and a "Why?" panel: which source answered and which knowledge passages were used. | Result for "paint can" shows the source (e.g. on-device model) and the 1–3 passages used. | built on the laptop: `ResultCard` shows colour + icon + words, steps, safety note, "Why?" with source and passages (P5.2a, `result_card_test.dart`); phone check open |
| **F6** | **Correct a wrong answer.** "Wrong?" → pick the right category. Stored on the phone, used first next time for the same item, still passed through the safety guard. | Correct "tetra pak" to `dry_waste`; asking again returns `dry_waste` with the source "your correction". Correcting "AA battery" to `dry_waste` is refused by the guard. | built on the laptop: service, store and guard (P4.2) and "Wrong?" on the result card (P5.2); phone check open |
| **F7** | **History.** Past results on the phone: search, open, delete one, delete all. | Search "bottle" finds it; delete one removes only that row. | built on the laptop: search, swipe delete, clear all, read-only card (P5.3); phone check open |
| **F8** | **Nearby.** Places that take each kind of waste, sorted by distance from the phone's location. The list works offline; map when online; a search box when location is off; "Directions" and "Search in Maps" open the maps app. Every place carries its source and date. | Opening Nearby asks for location once, then the closest place is first (`nearby_screen_test.dart`). At least 200 places within 25 km of Chennai, 100 of Bengaluru, 120 of Hyderabad, 35 of Coimbatore, 15 of Puducherry (`scripts/test_sbm_places.py`). | built: 8,813 places across India. Most are municipal sites, and some may not take waste from the public, which the screen says. Phone check open |
| **F9** | **Versioned data pack.** Items, aliases, keyword rules, guides and facilities ship as one generated, versioned JSON asset. A new version re-seeds the database on the next launch. | Bump the pack version → on launch the app re-seeds once, and history and corrections survive. | built: `build_pack.py` + `PackLoader` re-seed on a version bump; history and corrections survive (`pack_loader_test.dart`). Newer packs can arrive without an app update (F17) |
| **F10** | **Model management.** A device check (RAM, free storage) against a model allowlist picks what the phone can run. The download runs in a foreground service and restarts with backoff after interruption, and the file is checked (size + SHA-256) before use. Optional Hugging Face token for gated models, stored in the keystore. Delete and re-download in Engine → Model files. Until the model is ready, the app works in lookup-only mode and says so. | Kill the app mid-download → it restarts and completes; a truncated file is rejected before loading; a 401/403 shows "accept the licence on Hugging Face" with a link; with no model, "banana peel" still answers. | built (P2.1–P2.2, `ModelManager`); phone check (kill mid-download) open |
| **F11** | **Optional cloud.** Bring your own key (Groq, Gemini, OpenAI-compatible). Keys live in the OS keystore. With no key, the app makes no network call except the model download, map tiles, and a content update the user taps. | Fresh install, no key: the network log shows no calls to an LLM provider. | keys in the keystore and no client without a key (P2.3); the network-log check is not run yet |
| **F12** | **Diagnostics and on-device eval.** Engine → Diagnostics: app, pack and model versions; run the golden set on this phone (accuracy, p50/p95 latency); export results and corrections as JSONL for the offline harness. | Run the golden set on a phone → a report with `n`, device and p95; the export opens in `scripts/eval/run_eval.py`. | built on the laptop (P8.2): export scores in `run_eval.py --backend replay`; phone run open |
| **F13** | **Grounded answers (on-device RAG).** Before the model answers, the app retrieves the 3 most relevant knowledge passages with **hybrid search**: BM25 keyword ranking plus EmbeddingGemma 2 vectors, fused by reciprocal rank fusion. With no embedder downloaded, BM25 alone still works. | On the leak-free alias set, hybrid recall@3 ≥ BM25 recall@3 (53.9%), and on the golden set accuracy with retrieval on ≥ off. Both are shown in Diagnostics with `n`. | partial: BM25 over the pack passages matches Python (P3.1); hybrid vectors are built (P3.2); phone numbers pending (no working embedder token) |
| **F14** | **Simple, obvious UI.** Four tabs (Ask, Guides, Nearby, History) and a settings gear. Ask is a plain chat: one input bar with a camera button, EcoBot's warm one- or two-line reply, and the bin card under it: colour + label + icon, then steps. Quick replies to tap when it asks; follow-ups like "and the lid?" understood. No jargon, nothing flashy. | A first-time user gets a result in ≤ 3 taps from launch; TalkBack reads every control; no overflow at 200% font size; every category is distinguishable in greyscale. | built: Ask (chat, `docs/specs/ui/feature-chat.md`), Guides, Nearby, History + settings gear; one input; bin-first card (P5.1–P5.5). `accessibility_test.dart`: tap targets, labels, contrast on every tab, no overflow at 200% text. Black and white themes, with accessibility checks in both. Phone checks open: ≤ 3 taps, TalkBack |
| **F15** | **Guides.** 16 short how-to guides on the rules, composting, batteries, medicines, needles, e-waste and more: what to do, what not to do, questions, sources with links, and the day they were checked. Offline, with search. | Every guide has an https source and a date, or the build fails (`scripts/test_build_pack.py`). | built; phone check open |
| **F16** | **How-to answers in the chat.** "Why does my compost smell?" is answered from the matching guide, in the model's words when it is ready and in the guide's own words when it is not. | None of the 207 test items is mistaken for a how-to question (`guide_match_test.dart`); an answer that names a wrong bin is not shown (`guide_chat_test.dart`). | built; phone check open |
| **F17** | **Content updates.** Settings → "Check for new content" fetches newer items, guides and places without an app update. | A broken, cut-off, older or foreign file changes nothing (`content_update_test.dart`). | built; works for the public once this version is on `main` |
| **F18** | **Engine in view.** A strip on the chat and an Engine screen show the model loading, reading and writing, with live tokens per second; every AI answer carries its measured run; a speed test and controls (chip, speculative decoding, context, notes, temperature, top-k, top-p). | A number the engine did not give is marked "~" or "–", never guessed; bin answers stay greedy whatever is set (`engine_settings_test.dart`, `engine_strip_test.dart`, `engine_screen_test.dart`). | built; measured on one phone (`docs/eval/phone-engine.md`) |

### Engineering features (not visible to users, still required for v1)

| ID | Feature | Acceptance check | Status |
|---|---|---|---|
| **E1** | **One source of truth.** Prompt, schema, safety lexicon and data pack are generated from `scripts/` into Dart. Nothing is hand-copied. | Editing `scripts/finetune/safety.py` without regenerating fails CI. | built |
| **E2** | **CI gates.** GitHub Actions runs `flutter analyze`, `flutter test`, `pytest`, and a generated-file drift check on every push. | A PR that hand-edits `safety_guard.dart` goes red. | built (P8.1): `.github/workflows/ci.yml` + `scripts/check_generated.sh`; green on `main` (run 47260677484), red on a hand-edit (run 47262930455) |
| **E3** | **Schema migrations.** Versioned SQLite migrations, tested from every past version. | Migration test opens a v2 database and upgrades it with history intact. | built: v2, v3 and v4 all upgrade to v5 with history and corrections intact (`migration_test.dart`) |
| **E4** | **Release build.** Signed AAB with R8 and the model downloaded at runtime (never inside the APK). The version screen shows app, pack and model versions. | `flutter build appbundle --release` succeeds and the AAB is under Play's base-module size limit (record the measured size here). | built (P8.3): 109.2 MB AAB, R8 on, no model inside, arm64 code 43.2 MB compressed. Unsigned by choice; it signs when `android/key.properties` exists. Phone check of the release build open |
| **E5** | **Runtime upgrade.** Move from `flutter_gemma` 1.5.2 to its renamed successor `flutter_edge_ai` (2.8), which adds EmbeddingGemma 2 `.litertlm` support. | App builds, F1 and F13 pass on a phone with the new packages. | to build |
| **E6** | **Licences.** `THIRD_PARTY_NOTICES.md` lists every ported file, model and icon set with its licence. | Every file ported from another project carries its original copyright header. | built: every ported file (`hf_token_store.dart`, `model_installer.dart`, `models_screen.dart`, `bm25.dart`) names its source. Settings → About → Licences shows `THIRD_PARTY_NOTICES.md` (P5.5) |

---

## Cut, on purpose

| Was planned | Why it is out |
|---|---|
| Voice input | The keyboard's mic already does voice typing in every Indian language Gboard supports. An in-app recogniser adds a permission and a dependency for nothing. |
| Exa / web search fallback | It breaks offline use, sends the query off the phone, and a search snippet is not a classification. F3 (ask) is the better dead end. |
| Gamification (trees, streaks, organisms saved, CO₂) | It doesn't help anyone put an item in the right bin, and the CO₂ numbers can't be defended. |
| Scrap prices, sell links, rate alerts | Needs a live data feed nobody maintains. A wrong price is worse than none. |
| Complaints, collection calendar, reminders | Ward-level schedules differ per city and have no reliable source. It's a different product. |
| Accounts, sync, leaderboards, community stats | Needs a server, which contradicts the on-device promise. History stays on the phone. |
| Gemini Nano via Android AICore | It would be a second inference engine with different behaviour, and only a few phones have it. One engine, one eval. |
| Hugging Face OAuth sign-in | It's the right way to ship gated models to the public (Edge Gallery does it), but v1's models are ungated. A pasted token covers developers. See HLD D8. |
| Qdrant-edge vector store | ~226 documents. The SQLite store is enough. |
| Agent, function calling, "thinking" mode | One item in, one structured answer out. Tool use adds latency and failure modes and no accuracy. |
| Bundling the model inside the APK | Gemma 4 E2B is 2.6 GB. It exceeds store limits and the copy can't be freed after extraction. |

## Next, after v1 (only with evidence)

- **Hindi UI** (strings in ARB from day one; translation is v1.1).
- **Phone numbers and opening hours for places**: the public list has none.
- **Replacing the 64 disposal notes reworded from Earth911** with Indian sources (they feed the model, and changing them reshuffles the test set).
- **Fine-tune Gemma**: only if stock Gemma misses the accuracy bar on `data/finetuning/v2/test.jsonl`
  (see [HLD §8](HLD.md#8-decisions-and-evidence)).
