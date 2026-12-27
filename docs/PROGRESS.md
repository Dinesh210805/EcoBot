# Progress

Every step of the build. Step details are in [PLAN.md](PLAN.md) and [specs/](specs/); the current state is in
[HANDOFF.md](HANDOFF.md). Finished items stay, struck through, with the time they were finished. Never delete one.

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

**India 2026** (`docs/specs/data/feature-india-2026-rules-and-places.md`)
- [x] ~~I1 Internet and location permissions in the release build~~ — done 2026-12-27 14:22 (`android_manifest_test.dart`; release APK 1.1.0 checked with `aapt` 2026-12-27 16:13)
- [x] ~~I2 The four bins of the 2026 rules~~ — done 2026-12-27 14:22 (0 of 212 test categories changed)
- [x] ~~I3 Knowledge text follows the new bins~~ — done 2026-12-27 14:22 (pack v4)
- [x] ~~I4 8,247 public places across India~~ — done 2026-12-27 14:48 (pack v5)
- [x] ~~I5 Nearby starts from where the phone is~~ — done 2026-12-27 14:48 (phone check open)
- [x] ~~I6 The model still answers well with the new prompt~~ — done 2026-12-27 16:13 (195/207, 0 critical misses; `docs/eval/windows-benchmark.md`)

**Guides and how-to chat** (`docs/specs/ui/feature-guides-and-how-to-chat.md`)
- [x] ~~G1 16 sourced guides as data~~ — done 2026-12-27 14:48
- [x] ~~G2 The Guides tab~~ — done 2026-12-27 14:48
- [x] ~~G3 How-to questions in the chat~~ — done 2026-12-27 14:48 (real-model transcript on the laptop: 2026-12-27 16:13)
- [x] ~~G4 Content updates without an app release~~ — done 2026-12-27 14:48

**Engine and black-and-white UI** (`docs/specs/ui/feature-engine-and-monochrome-ui.md`)
- [x] ~~E1 The model loads first, and questions wait for it~~ — done 2026-12-27 19:01 (the waiting is proven by `engine_status_test.dart`; on the phone "hi" was typed during the load and got a model answer)
- [x] ~~E2 Real metrics for every run~~ — done 2026-12-27 19:01
- [x] ~~E3 Small talk gets a small prompt~~ — done 2026-12-27 19:01 (96 tokens, was the full sorting prompt)
- [x] ~~E4 Engine settings~~ — done 2026-12-27 19:01
- [x] ~~E5 Two themes, one typeface, line icons, glass~~ — done 2026-12-27 19:01
- [x] ~~E6 Strip, Engine screen, new answer card~~ — done 2026-12-27 19:01 (flutter test 787)
- [x] ~~E7 Measured on the phone; speculative decoding stays off; warm-up added~~ — done 2026-12-27 19:01 (`docs/eval/phone-engine.md`)
- [ ] E8 Look at the last build on the phone: `WARMING UP`, map markers, "hi" during the warm-up
- [x] ~~E9 v1.2.0 published on GitHub Releases~~ — done 2026-12-27 19:43 (built from `421f103`, release key; downloaded back and checksums match)
