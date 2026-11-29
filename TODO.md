# EcoBot Roadmap

## ✅ Done
- [x] Flutter project scaffold with Riverpod, SQLite, dio, flutter_map, image_picker, geolocator
- [x] Data models & SQLite database with seed data
- [x] 4-tier classification cascade (DB → Local Gemma 4 → Cloud → Exa)
- [x] Pluggable cloud providers: Groq, Gemini, OpenAI, OpenRouter, Together, Custom
- [x] Scan screen (text + camera/gallery)
- [x] Map screen (GPS + facility markers + filters)
- [x] History screen with impact summary
- [x] Settings screen (card-based, auto-save, real model lists, eye-toggle keys)
- [x] Provider quick-toggle in AppBar
- [x] Welcome screen + setup wizard
- [x] Scrap value display per category
- [x] Edge AI badge + CO₂ saved in results
- [x] Organisms saved / eco-grove messaging

## 🎯 Phase 1 — Real Value (now)
- [ ] **Scrap sell integration** — Deep links to Cashify, The Kabadiwala, KabadCart
- [ ] **Live scrap rates** — Daily price ticker by city (newspaper, plastic, metal, e-waste)
- [ ] **Rate alert** — Notify user when a material they have hits a high price
- [ ] **Collection day reminder** — Ward-based calendar, push notification

## 🌿 Phase 2 — Eco Gamification
- [ ] **Personal grove** — Each on-device classification grows a tree. Cloud = seed only
- [ ] **Organisms counter** — Real-time "You've protected X organisms"
- [ ] **Streaks** — "Classified 7 days in a row — your grove is thriving"
- [ ] **Impact timeline** — Scrollable river view instead of flat list
- [ ] **Eco-tips trivia** — Occasional facts unlocked after classification
- [ ] **Community forest** — "EcoBot users saved 1.4 tonnes CO₂ this week"
- [ ] **Monthly challenges** — "Sort 50 items this month → Master Sorter badge"

## 🗺️ Phase 3 — Civic Features
- [ ] **Grievance/complaint** — Photo + GPS → log missed pickup → show status
- [ ] **Complaint heatmap** — Cluster markers on map for pending issues
- [ ] **Swachh Bharat integration** — Link to SBM portal for official tracking
- [ ] **Facility directory** — CPCB-certified e-waste recyclers, scrap buyers, drop-off points
- [ ] **Waste collection calendar** — Ward-specific dry/wet/hazardous pickup schedule

## 🔌 Phase 4 — Integrations
- [ ] **Voice input** — Android native STT → classify
- [ ] **Gemma 4 fine-tuning** — On-device model for full offline pipeline
- [ ] **Exa search fallback** — Live web search for unknown items
- [ ] **Share classification** — Share card with bin color + scrap value on WhatsApp
- [ ] **Export history** — CSV/PDF of your waste breakdown + impact report

## 📊 Phase 5 — Scale
- [ ] **Multi-language** — Hindi, Tamil, Telugu, Bengali, Marathi
- [ ] **Profiles / auth** — Sync across devices
- [ ] **Leaderboard (city/colony/college)** — Cooperative, not competitive
- [ ] **NGO partnership** — Direct donation of scrap value to causes
- [ ] **Carbon credits** — Track verifiable offsets from on-device AI usage
