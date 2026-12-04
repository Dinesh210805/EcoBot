# EcoBot

**Which bin does this go in?** An Android app that answers that for Indian households: offline,
on the phone, and never confidently wrong about a battery.

Type an item ("purana charger", "thermocol box") or take a photo. EcoBot returns the category
and bin, how to prepare the item, and a safety note. For e-waste and hazardous items, it also
shows the nearest authorised drop-off point. When it isn't sure, it asks one question instead
of guessing.

## How it works

- **On the phone:** Gemma 4 E2B via LiteRT-LM, grounded by hybrid on-device RAG (BM25 +
  EmbeddingGemma 2 vectors, fused by reciprocal rank fusion) over a bundled knowledge pack,
  behind a curated lookup and a deterministic safety guard. No EcoBot server exists.
- **Built on proven parts:** the runtime, download handling and model screens come from
  `flutter_gemma` / `flutter_edge_ai`; the model allowlist pattern comes from Google AI Edge
  Gallery. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- **Safety by construction:** every answer, from every source, passes one guard that can only
  make it more cautious. This is checked by 835 property tests: 443 in `python -m pytest scripts/eval/test_safety.py` and 392 in
  `flutter test test/safety_guard_test.dart`.
- **Retro look, your pick:** Settings → Theme switches between Poster (default), Pixel, 70s,
  Typewriter, Modern and Night. Text stays easy to read, and bin colours never change.
- **Cloud is optional:** bring your own Groq, Gemini or OpenAI key if you want. Without one,
  nothing leaves the phone.

## Numbers

Measured on the laptop on 2026-12-04, at the commit that ticks P8.3.

| What | Value | Command |
|---|---|---|
| Flutter tests | 572 passed | `cd ecobot_app && flutter test` |
| Python tests | 475 passed | `python -m pytest scripts -q` |
| Data pack | 442 KB: 187 items, 498 aliases, 226 documents, 566 facilities (pack v2) | `python scripts/build_pack.py` |
| Release bundle | 109.2 MB unsigned AAB. 51.9 MB of it is debug symbols and the R8 mapping, which phones never download. The arm64 code is 43.2 MB compressed. No model inside | `cd ecobot_app && flutter build appbundle --release` |
| Accuracy and latency on a phone | not measured yet (P0 needs the phone) | Settings → Diagnostics → run, then Export JSONL |

## Docs

| Doc | What's in it |
|---|---|
| [docs/FEATURES.md](docs/FEATURES.md) | v1 scope, each feature's acceptance check and status, what was cut and why |
| [docs/HLD.md](docs/HLD.md) | architecture, pipeline, failure modes, scaling, decisions with measured evidence |
| [docs/LLD.md](docs/LLD.md) | modules, contract, sequences, model state machine, schema, testing |
| [docs/PLAN.md](docs/PLAN.md) | phases, steps, Done-when checks, where sessions break |
| [docs/HANDOFF.md](docs/HANDOFF.md) | where we are now, plus the prompt to start the next session |
| [AGENTS.md](AGENTS.md) | repo rules, build and test commands, generated files, code style |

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

## Run

```bash
cd ecobot_app
flutter pub get
flutter run                     # Android device; Flutter >= 3.44
flutter test

# Python tooling: data, eval, codegen
python -m venv venv && venv/Scripts/pip install -r requirements.txt
python -m pytest scripts/eval/test_safety.py -q
```

The model (2.6 GB) downloads on first run. Until then, the app answers from its lookup table.
