# EcoBot — Low-Level Design

> **Last reviewed:** 2026-12-27. Implements [HLD.md](HLD.md). Every name is a real identifier in
> `ecobot_app/lib/` or `scripts/`.

## 1. Module map

```
ecobot_app/lib/
├── main.dart, app_shell.dart        app start, four tabs (Ask, Guides, Nearby, History)
├── providers.dart                   Riverpod wiring: the only place objects are constructed
├── app/theme.dart                   two themes: black and white
├── features/                        screens; no business logic
│   ├── chat/                        the Ask tab: thread, bubbles, input bar
│   ├── scan/result_card.dart        the bin card, "Wrong?"; answer_trace.dart: its Trace
│   ├── engine/                      strip, run line, Engine screen, controls
│   ├── guides/                      guide list and guide page
│   ├── nearby/  history/  settings/  models/  evaluation/ (Diagnostics)
├── core/
│   ├── services/classification_service.dart   the cascade; single guard exit
│   ├── services/history_service.dart
│   ├── ai/prompt_contract.dart      GENERATED: schema, bin table, validate, repair
│   ├── ai/safety_guard.dart         GENERATED: caution-only lexicon
│   ├── ai/gemma_service.dart        on-device model: classify, explain, describe (photo)
│   ├── ai/engine_status.dart, inference_run.dart, engine_settings.dart   loading state, measured runs, tuning
│   ├── ai/small_talk.dart           greetings, with a short prompt of their own
│   ├── ai/partial_answer.dart       reads the JSON answer while it is written
│   ├── ai/model_manager.dart, model_catalog.dart, model_installer.dart, model_state.dart
│   ├── ai/cloud_classifier.dart, providers/   optional cloud adapters
│   ├── guides/guide.dart            a guide from the pack
│   ├── guides/guide_match.dart      which guide answers a question (pure)
│   ├── guides/guide_chat.dart       the model's answer from one guide, checked
│   ├── data/content_store.dart      bundled or downloaded pack, and its checks
│   ├── data/content_updater.dart    "Check for new content"
│   ├── data/pack_loader.dart        re-seeds SQLite on a new pack version
│   ├── data/lookup.dart             exact / alias / keyword tier (in-memory LookupIndex)
│   ├── data/correction_store.dart   the user's corrections
│   ├── rag/retriever.dart, bm25.dart   BM25 + vectors, RRF
│   ├── db/app_database.dart         schema + migrations
│   ├── geo/                         location, distance, ranking, maps links
│   └── eval/on_device_eval.dart     golden-set runner (Diagnostics)
└── models/                          WasteClassification
```

**Rule:** `features/` read state through providers and call services. Services never import
`features/`. Generated files are never edited by hand (see [AGENTS.md](../AGENTS.md)).

## 2. The answer contract

One JSON object, produced by every tier, defined in `scripts/finetune/schema.py` and generated
into `PromptContract`.

```json
{
  "category": "wet_waste|dry_waste|hazardous|e_waste|sanitary|construction|non_recyclable|unknown",
  "bin_color": "set from category by code, never trusted from the model",
  "bin_label": "set from category by code",
  "recyclable": true,
  "confidence": "high|medium|low",
  "reason": "one sentence",
  "preparation_steps": ["..."],
  "safety_notes": "string or null",
  "special_facility_required": false,
  "clarification_question": "required when confidence is low or category is unknown"
}
```

Processing of raw model text, in order:
1. `PromptContract.extractJson(raw)`: strip fences and take the first JSON object.
2. `PromptContract.validate(answer)`: returns a list of errors.
3. `PromptContract.repair(answer)`: overwrites `bin_color` / `bin_label` from the category
   and fills missing optional fields. Text in an Indian script (`hasIndicScript`) is dropped:
   the reply becomes the template line for the bin, the reason empties, and such steps and
   safety notes go, because replies are English only (rule 10; the user turn ends with
   "Answer in English."). If it is still invalid, the tier returns `null` and the cascade
   falls through.

Domain object: `WasteClassification` (fields mirror the contract plus `id`, `itemName`,
`source`, `timestamp`). The cascade wraps it in `ClassificationResult`, which adds `method`,
`responseTimeMs`, `retrievedNotes` and `safetyOverride`.

## 3. Text classification sequence (F1, F3, F5, F6)

```mermaid
sequenceDiagram
    participant UI as Chat screen
    participant CS as ClassificationService
    participant DB as SQLite
    participant LK as Lookup
    participant RT as Retriever
    participant GM as GemmaService
    participant SG as SafetyGuard
    UI->>CS: classify("purana charger")
    CS->>CS: normalise via alias map
    CS->>DB: correction for "old charger"?
    DB-->>CS: none
    CS->>LK: match("old charger")
    LK-->>CS: miss, or a keyword guess (held back)
    CS->>RT: top3("old charger")
    RT-->>CS: 3 passages
    CS->>GM: classify(item, context)
    GM-->>CS: JSON answer or null on timeout
    CS->>CS: extractJson, validate, repair
    CS->>SG: guard(item, answer)
    SG-->>CS: answer, raised to e_waste if needed
    CS->>DB: insert history row
    CS-->>UI: ClassificationResult with method and notes
```

**Lookup (F1):** `LookupIndex.find` tries the exact name, then the exact alias, then the longest
keyword pattern the normalised query contains. A name or alias hit answers at once at `high`
(method `lookup`). A keyword hit is a substring guess: it is held back and returned at `medium`
(method `lookup_keyword`) only if the model and cloud tiers give nothing.

`classify()` is the only public entry. `_applyGuardrail` runs on every return path. That is
the invariant the safety tests protect.

**Clarification (F3):** when the result has `clarificationQuestion`, the result card shows the
question with a text field. The reply calls `classify(item, replies: [...])` (built in P4.3),
which joins them as "<item>: <reply>" for the cascade and the guard, so it is the same entry and
the same guard. At most 2 replies; after that the result stays `unknown` with no question and the
step "Take it to your local waste collection point and ask there." (method `clarify_exhausted`).

**Correction (F6, built in P4.2):** `ClassificationService.correct(item, category)` runs
`SafetyGuard` on the correction first. If the guard would override it, nothing is stored and
`CorrectionRefused(keptCategory, reason)` comes back for the UI to show ("EcoBot kept this as
hazardous because …"). Otherwise `CorrectionStore.save` writes it to `corrections` under
`LookupIndex.canonicalKey(item)`, so an item and its aliases share one correction. The cascade
checks corrections before lookup (method `correction`, source `correction`) and builds the
answer from the category alone: bin from `PromptContract.binTable`, confidence high, no steps.
The guard still runs on the way out, so a later lexicon change wins over an old correction.

### How-to questions (F16)

The chat asks `guideForQuestion(message, guides, current:)` first, unless EcoBot is waiting for the
answer to its own question. It returns a guide only when all three hold, so nothing here depends on
the model's mood:
1. the message reads as a how-to question ("how", "why", "what is", "can I", "is … safe"),
   or tells of an accident ("my kid broke a thermometer"), which must name a topic itself;
2. it does not ask for a bin ("which bin", "where", "dispose", "throw", "recycle");
3. it contains a guide's topic. The longest topic wins; on a tie, the later guide. With no topic, a
   question right after a guide answer stays with that guide.

`GuideChat.answer` then sends one guide (`Guide.asNotes`) and the question to `GemmaService.explain`,
which streams plain text. `checkedAnswer` runs on every partial and on the final text. It refuses a bin
colour the guide never names, a green or blue bin when `SafetyGuard.detect(question)` finds a hazard, and
Indian script. A cut-off keeps whole sentences only (`wholeSentences`). A null answer shows the guide's
summary and steps, so the feature works without the model. These answers are not saved to History.

Under a bin card, `guideForItem(itemName, category)` offers the matching guide.
`guide_match_test.dart` checks that none of the 207 test items is routed to a guide.

## 4. Photo sequence (F2)

```mermaid
sequenceDiagram
    participant UI as Chat screen
    participant GM as GemmaService
    participant CS as ClassificationService
    UI->>CS: namePhoto(file)  (image_picker: 1024 px, JPEG 85)
    CS->>GM: describe(imageBytes)
    GM-->>CS: a short name, e.g. "plastic water bottle", or null
    CS-->>UI: name or null
    UI->>UI: name in the input + "From your photo. Is that right?"
    UI->>CS: classify(confirmedName)
    CS-->>UI: result, same path as text
```

- `GemmaService.describe(Uint8List image)` sends `photoNamePrompt` (`photo_name.dart`) with the
  photo on a chat created with `supportImage: true`, and no system turn. The model is loaded with
  `supportImage: true, maxNumImages: 1`. `itemNameFromReply` keeps a 2–6 word name or returns
  null.
- `ClassificationService.namePhoto(File)` is the single entry point. It tries on-device first, then
  cloud vision (only under the text cascade's check: `allowCloudFallback`, online, provider set
  up), keeping only the name. Null shows "Couldn't tell what that is. Type its name instead."
- No bin is shown until the user taps the arrow. History records the confirmed name with
  `inputKind: 'photo'`; the photo itself is not stored.
- Vision encoder: the litert-community E2B model card says the vision model ships inside the
  `.litertlm` and loads on demand. The phone check in `docs/specs/ai/feature-on-device-photo.md`
  confirms it.

## 5. Model lifecycle (F10)

```mermaid
stateDiagram-v2
    [*] --> Checking
    Checking --> Unsupported: RAM or storage below allowlist
    Checking --> Absent: no file (lowMemory flag = RAM warning)
    Checking --> Downloading: model.downloading set (re-attach after a kill)
    Checking --> Ready: size matches and model.verified marker
    Checking --> Verifying: file present, not yet verified
    Absent --> Downloading: user taps Download (needs 1.2 x size free)
    Absent --> Verifying: user picks a file on the phone (matched by size)
    Downloading --> NeedsToken: 401 or 403
    Downloading --> Absent: cancelled
    Downloading --> Failed: network or server error
    NeedsToken --> Downloading: token saved, Download again
    Downloading --> Verifying: bytes complete
    Verifying --> Ready: size and SHA-256 match (other model's file deleted)
    Verifying --> Failed: mismatch, file deleted
    Failed --> Downloading: Download again
    Ready --> Absent: user deletes model
```

`ModelManager` owns this state machine and exposes it as a Riverpod `Notifier`, so Settings and
the Models screen render from one state, and `main.dart` loads the model into `GemmaService` on
`Ready` (unloads when it leaves `Ready`). It is a thin layer: the transfer itself is the
library's installer (`installModel(...).fromNetwork(url, token:, foreground: true)`), which runs
large downloads as a WorkManager foreground task (it survives the app being killed), and throws
a typed `DownloadException` (401/403/404/429/5xx). Hugging Face's CDN doesn't support resuming,
so an interrupted transfer restarts; we don't fight that. One model is installed at a time.
Spec: `docs/specs/ai/feature-model-manager.md`.

- **Allowlist** `assets/models.json`, schema ported from Edge Gallery's
  `model_allowlists/*.json`:

  ```json
  {"id": "gemma-4-e2b", "name": "Gemma 4 E2B", "url": "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm",
   "sizeInBytes": 2588147712, "sha256": "1819381…a63c", "minDeviceMemoryInGb": 6,
   "licenseUrl": "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm", "isDefault": true}
  ```

  Entries: Gemma 4 E2B (default), Gemma 4 E4B (opt-in). EmbeddingGemma 2 Text 270M joins in
  P3.2 with a `kind` field; Both entries carry Gemma 4's vision encoder, so there is no per-model
  `llmSupportImage` flag; add one with the first text-only model. Sizes are unique, because an
  imported file is matched to its entry by size. `minDeviceMemoryInGb` starts at Edge Gallery's
  published values for the same model class (6 GB for E2B, 8 GB for E4B) and is corrected by
  the F12 benchmark. Swapping a model means editing this file, not code.
- **Device check:** total RAM (`/proc/meminfo`) below `minDeviceMemoryInGb` (decimal GB) shows a
  warning but allows the download; free storage (`StatFs` over the `com.ecobot.ecobot_app/device`
  channel) below 1.2 × `sizeInBytes` refuses it.
- **File check:** size, then SHA-256 in a background isolate, before the first load. A
  mismatch deletes the file.
- **Token:** `HfTokenStore` (ported from the `flutter_gemma` example's
  `auth_token_service.dart`) keeps an optional token in `flutter_secure_storage`. It is passed
  only to `huggingface.co` URLs. The Models screen always has the token field (the current
  embedder is gated); `NeedsToken` adds: accept the licence on the model page (link), then retry.
  Cloud keys live in the same keystore (`ApiConfig.secretKeys`), moved from prefs on first start.
- **Lookup-only mode:** while the model isn't `Ready` and loaded, `GemmaService.isReady` is false
  and the cascade skips the model tier (it already does this). While the embedder is missing,
  `Retriever` runs BM25 only.

## 6. Inference control

- **Single flight (built, P4.1b).** `GemmaService` keeps one model instance and runs one
  generation at a time through `InferenceGate` (`lib/core/ai/inference_gate.dart`). A second call
  waits on the same `Future` chain. LiteRT-LM can't run two sessions on one model in parallel anyway.
- **Timeout (built, P4.1b).** `GemmaService.generationTimeout` comes from
  `generationTimeoutFor(os)`, counted from the call: 20 s on a phone, 72 s on Windows (laptop CPU
  p95 36 s × 2, `docs/eval/windows-benchmark.md`). Set it from the measured p95 × 2. On timeout the caller gets `null` and the cascade falls through;
  `stopGeneration()` is called and the gate stays held until the native call returns, so the model
  is never entered twice. Each chat is closed after its answer (each opens a native session).
- **Output cap.** `maxTokens` is sized to the contract, so a run-on can't stall the UI.
- **Warm-up.** After `Ready`, one short prompt loads the model while the user types, hiding
  the cold-load cost.
- **Not built:** a result cache. Lookup and corrections already serve repeats instantly; add a
  cache only if the measured model p95 shows repeated slow queries matter.

## 7. Retrieval (F13)

```mermaid
flowchart LR
    Q["Query, after alias normalise"] --> B["BM25 over documents, in memory"]
    Q --> E{"Embedder ready?"}
    E -- yes --> V["EmbeddingGemma 2 query vector"] --> K["sqlite-vec KNN, top 10"]
    E -- no --> F
    B -- "top 10" --> F["RRF: score = sum of 1 / (60 + rank)"]
    K --> F
    F --> T["Top 3 passages into the prompt"]
```

- **Index build:** on first launch, and after a pack version bump, `Retriever.index(documents)`
  builds BM25 in memory (~226 docs, milliseconds). It also embeds every document into the
  library's SQLite vector store **in a background isolate**. BM25 serves queries until that
  finishes. Each vector row stores `doc_id` and `pack_version`, so a bump replaces them
  cleanly.
- **Query:** BM25 top 10 and vector top 10 (when ready), fused with RRF (k = 60), top 3 returned.
  RRF uses only ranks, so BM25 scores and cosine distances never need calibrating against each
  other.
- **Follow-ups:** `searchText(query, earlierItem)` puts the earlier item in front of a message such as
  "and the lid?", which alone would find notes about metal lids.
- **Prompt budget:** 3 passages, each cut at 600 characters, so input stays well inside
  `maxTokens`.
- **Port:** BM25 follows `scripts/eval/retrieval_eval.py` (k1 = 1.5, b = 0.75, the same tokenizer),
  so the Python floor and the phone rank identically. The test feeds both the same 20 queries and
  compares their top-3 lists.
- **Measured switch:** Diagnostics runs the golden set three ways (no retrieval, BM25, hybrid)
  and the leak-free alias set two ways (BM25, hybrid). The one with numbers stays the default.
- **As built (P3, deviations from the design above):** passages are the pack's `documents`, not a Dart
  rendering; vectors live in memory and are rebuilt each launch (no sqlite-vec yet); there is no 600-character
  cut; there is no cosine threshold, because RRF uses ranks; the embedder is EmbeddingGemma-300M until E5.
  Embedding runs in the plugin's worker isolate, so the bootstrap does not wait for it. Spec:
  `docs/specs/rag/feature-hybrid-retrieval.md`.

## 8. UI (F14)

Simple and monochrome: black (the default) or white, picked in Settings → Theme. No animations beyond the standard Material
transitions. Every screen answers one question. Spec: `docs/specs/ui/feature-engine-and-monochrome-ui.md`.

- **Themes:** `themeFor(AppTheme)` in `lib/app/theme.dart`. Headings, labels and numbers are JetBrains Mono (OFL, bundled); body text
  stays the system font. Icons are Lucide, cut down to `EcoIcons.ttf`.
- **Glass:** `GlassStyle` is a `ThemeExtension` with the see-through greys. `GlassCard` never blurs, because it scrolls and blur
  would use the GPU that runs the model; `GlassBar` (the tab bar) does.
- **Engine:** `GemmaService` publishes `status` (loading, warming, ready), `live` (the running answer) and `runs` (the last 20, measured).
  `EngineStrip` and `EngineScreen` listen; only they rebuild while the model writes. `EngineSettings` is saved in prefs, and a setting
  that crashed the app during a load is reset on the next start (`EngineSettingsStore.guarded`).
- **Choice:** `appThemeProvider` (`AppThemeNotifier`) saves the enum name in the prefs key `app_theme`.
  `main.dart` reads it before `runApp`, so the first frame is right. A missing or unknown name means
  black.
- **Bin colours never change with the theme** (`bin_style.dart`). The accessibility test runs every
  screen in both themes.

```mermaid
flowchart LR
    subgraph NAV["Bottom navigation"]
        S["Ask"]
        D["Guides"]
        N["Nearby"]
        H["History"]
    end
    S -- "how-to answer" --> D
    D -- "find a place" --> N
    S --> R["Result card"]
    R -- "Wrong?" --> C["Pick the right category"]
    R -- "needs facility" --> N
    R -- "question" --> S
    G["Settings"] --> M["Theme, Cloud keys, About"]
    S -- "strip" --> E["Engine: speed, tuning, model files, Diagnostics"]
```

| Screen | What is on it, top to bottom |
|---|---|
| **Ask** | The chat. A greeting with three examples to tap; the person's messages on the right, EcoBot's on the left; the bin card or a guide answer; one input bar with camera and send. A strip on top says what the engine is doing; a tap opens Engine |
| **Result card** | Bin block: colour + category label + icon (e.g. "Special care (hazardous), Black bin"); the reply; the safety note in a red box if any; numbered steps; "Find a drop-off point" if `special_facility_required`; the measured run; "Trace" (each stage with its time, the notes, a line that colours differ by city); confidence and "Wrong?" |
| **Engine** | Tokens per second, big; load time, first word, memory, chip, model size, context; bars and numbers of the last runs; speed test; controls; model files; Diagnostics |
| **Guides** | Search box, then the 16 guides. A guide: what to do, what not to do, good to know, find a place, sources with links, last checked |
| **Clarify** | The question in plain words, a text field, two or three suggested answers as chips when the model gives them |
| **History** | Search field; list rows with icon, item, bin tile, label, date; swipe to delete |
| **Nearby** | Category chips, search box, "Check before you go" and "Search in Maps"; then the list (works offline): name, distance, accepts, source, "Directions". Map toggle when online, nearest 100 places |
| **Settings** | Engine, Theme, Cloud provider (closed, off by default), "Check for new content", About: versions, licences |

Rules:
- **Never colour alone.** Every bin shows colour + text label + icon. Category colours are the
  colours cities announced for the 2026 rules, darkened where needed to reach 4.5:1 contrast for text.
- **Words a layperson uses.** "Wet waste (kitchen)", not `wet_waste`; "Not sure? Tell me more",
  not "low confidence".
- **Touch targets ≥ 48 dp**, semantic labels on every icon button, layouts that reflow at 200%
  text.
- **All strings in ARB** from day one, so the v1.1 Hindi UI is a translation, not a refactor.
- **Icons:** Flutter's built-in rounded Material icons, one per category (`BinStyle` in
  `lib/core/ui/bin_style.dart`; no icon package or SVG assets; see `docs/specs/ui/feature-simple-ui.md`).
- **Location:** asked for once, when Nearby is first opened (`NearbyScreen.active`), and again when
  the user taps "Update my location". The app never sends it anywhere (no IP geolocation, no reverse
  geocoding). The map loads OpenStreetMap tiles for the area on screen.
- **Built (P5.1–P5.5, chat C3):** `ChatScreen` (`lib/features/chat/`: `chat_message.dart` holds the
  thread types and `planTurn`), `ResultCard`, `HistoryScreen`, `NearbyScreen`,
  `SettingsScreen`, `AppShell`; strings in `lib/l10n/app_en.arb`.
- **Ported:** the model download and downloaded-models screens start from the `flutter_gemma`
  example (`model_download_screen.dart`, `downloaded_models_screen.dart`), restyled to this
  layout.

## 9. Data pack (F9)

Built by `scripts/build_pack.py` and written to `ecobot_app/assets/pack/pack.json` (3.1 MB, version 5:
189 items, 498 aliases, 463 keyword patterns, 226 documents, 16 guides, 8,813 places). The places are
8,247 public sites from Swachh Bharat Mission Urban (`data/facilities_sbm.csv`), 551 CPCB-authorised
e-waste recyclers (`data/facilities_cpcb.csv`) and 15 entered by hand. Specs: `docs/specs/data/`.

```json
{
  "format": 2,
  "version": 5,
  "items":      [{"name": "newspaper", "category": "dry_waste", "recyclable": true, "reason": "...",
                  "steps": ["..."], "safety_notes": null, "special_facility_required": false}],
  "aliases":    [{"alias": "raddi papers", "item": "newspaper bundle"}],
  "keywords":   [{"pattern": "news paper", "item": "newspaper"}],
  "documents":  [{"id": "india_specific-agarbatti ash", "text": "..."}],
  "guides":     [{"id": "batteries", "title": "...", "summary": "...", "steps": ["..."], "avoid": ["..."],
                  "questions": [{"q": "...", "a": "..."}], "topics": ["battery", "power bank"],
                  "category": null, "dropoff": "e_waste", "checked": "2026-12-27",
                  "sources": [{"title": "...", "url": "https://..."}]}],
  "facilities": [{"name": "...", "lat": 12.97, "lng": 77.59, "accepts": ["dry_waste"], "exact": true,
                  "address": "...", "city": "...",
                  "source": "Swachh Bharat Mission Urban, via DataMeet", "source_date": "2026-11-19"}]
}
```

- **Sources, in priority order for items:** `data/processed/india_specific.json`,
  `data/waste_items.csv`, `data/pack/keyword_rules.json` (the longest pattern a query contains wins),
  `data/processed/disposal_guides.json`. Documents come from `retrieval_eval.build_corpus()`, so
  their text is what the Python BM25 baseline scores. Guides come from `data/guides/guides.json`, places from the three
  `data/facilities*.csv` files.
- **Merge:** names and aliases are keys (trimmed, lower case). The first row to claim a key owns
  it; same-category duplicates merge their aliases. Two categories on one key fail the build
  unless `data/pack/resolutions.json` picks one (or `null` to drop an ambiguous key) with a
  one-line `why`. A resolution that no longer matches a conflict also fails.
- **Validation:** every category is in the contract enum, every alias and keyword points to an
  item, every facility is inside India with a source and an ISO date, an item's text names no bin but its own,
  and every guide has https sources, a checked date and topics no other guide has. A bad row fails the
  build, not the phone. Every error is printed at once.
- **Version:** `data/pack/pack_version.txt`, bumped by hand. The build fails if the content
  changed but the number did not, or if it went down. No timestamp, so builds are byte-identical.
- **Bin colour, label and confidence are not in the pack:** colour and label come from the
  category in `prompt_contract.dart`; the lookup tier sets confidence by match kind (P1.5).
- **Which pack:** `ContentStore.newest` takes the bundled pack, or a downloaded one with a higher
  version that `checkedPackVersion` accepts (same `format`, no empty part, known categories, guides that
  parse, https links).
- **Updating:** "Check for new content" runs `ContentUpdater`: fetch `AppConfig.contentUrl` (the pack on
  the `main` branch), check it, install it in one transaction, then save the file. Any failure leaves the
  last good pack in place. A pack an older app can't read gets a new `format`, and old apps ignore it.
- **On the phone:** `PackLoader.ensureSeeded()` compares `pack.version` to `meta.pack_version`.
  If they differ, it replaces `items`, `aliases`, `keywords` and `facilities` in one
  transaction. `history` and `corrections` are never touched. `Retriever.load` indexes the documents (§7), and
  `guidesProvider` reads the guides from the pack in memory.

## 10. SQLite schema (schema version 5)

```mermaid
erDiagram
    META {
        text key PK
        text value
    }
    ITEMS {
        integer id PK
        text name UK
        text category
        text reason
        integer recyclable
        text safety_notes
        text steps_json
        integer special_facility
    }
    ALIASES {
        text alias PK
        integer item_id FK
    }
    KEYWORDS {
        integer id PK
        text pattern
        integer item_id FK
    }
    FACILITIES {
        integer id PK
        text name
        real lat
        real lng
        text accepts_json
        text address
        text city
        text pincode
        text hours
        text phone
        text source
        text source_date
        integer exact
    }
    HISTORY {
        text id PK
        text item_name
        text category
        text confidence
        text input_kind
        text method
        integer response_ms
        text safety_override
        text model_id
        integer pack_version
        text timestamp
    }
    CORRECTIONS {
        text item PK
        text category
        text created_at
    }
    ITEMS ||--o{ ALIASES : "known as"
    ITEMS ||--o{ KEYWORDS : "guessed from"
```

DDL: `AppDatabase.createSchema` in `lib/core/db/app_database.dart`. `items`, `aliases`,
`keywords` and `facilities` belong to the pack and are replaced wholesale by `PackLoader`;
`history`, `corrections` and `meta` belong to the phone. `meta` holds only `pack_version`; the schema version
is SQLite's `PRAGMA user_version`. `history` also keeps its v2 columns (`bin_color`,
`bin_label`, `recyclable`, `reason`, `preparation_steps`, `safety_notes`,
`special_facility_required`, `source`), which are still written. `keywords.id` keeps the pack
order: the first pattern the query contains wins.

Migration 2 → 3 (`AppDatabase.migrate`):
1. Drop the seeded tables `waste_items` and `facilities`, and the cut features' tables
   `complaints`, `gamification`, `collection_schedule`.
2. Create `meta`, `items`, `aliases`, `keywords`, `facilities` (the same DDL as a fresh install).
3. `ADD COLUMN` to `history`: `input_kind`, `method`, `response_ms`, `safety_override`,
   `model_id`, `pack_version`, each only if missing. Existing rows get `NULL`.
4. On launch, `PackLoader.ensureSeeded` fills the pack tables.

No table or column is renamed: Android's system SQLite on older API levels has no
`RENAME COLUMN`/`DROP COLUMN`, and the laptop's ffi SQLite does, so a test could pass where a
phone fails.

Migration 3 → 4: create `corrections` (P4.2). `test/migration_test.dart` keeps a frozen v3
schema and checks a v3 file upgrades with history intact and equals a fresh v4 schema.

Migration 4 → 5: add `facilities.exact`, 1 when the coordinates are the site itself. `directionsUrl` uses
them then, and searches the address otherwise.

Test: `test/migration_test.dart` builds a v2 file from the frozen v2 DDL with history rows,
upgrades it, checks the rows survive and the dropped tables are gone, and checks a fresh
schema equals a migrated one column for column.

`history.model_id` and `pack_version` record *what* produced each answer. That makes a
reported bad answer reproducible.

## 11. Keys and privacy (F11)

- Provider keys live in `flutter_secure_storage` (Android Keystore). `ApiConfig.migrateSecrets` moves keys
  that older builds wrote to plain prefs.
- `cloudClassifierProvider` builds no client when no key is set. Test: with empty keys,
  `CloudClassifier.isAvailable` is false and no `dio` instance targets a provider host.
- The content update is one plain GET of a public file, only when tapped.
- Nothing is logged off the phone. There's no analytics SDK and no crash reporter in v1.

## 12. Diagnostics (F12)

- **Versions:** app version, `pack.version`, `model_id`, schema version.
- **Golden run:** `OnDeviceEval` runs `assets/eval/golden.jsonl` through `classify()`. It
  reports accuracy, unknown rate, guard-override count, p50 and p95 latency, `n`, the device
  model and Android version. The metric definitions mirror `scripts/eval/metrics.py`.
- **Export:** **Export JSONL** shares two files. `eval-<date>.jsonl` comes from `replayJsonl`, one
  `{item, gold, raw, latency_ms}` per line with `raw` the unguarded answer.
  `python scripts/eval/run_eval.py --backend replay --predictions eval-<date>.jsonl` scores it with
  the guard applied, as on the laptop. `corrections-<date>.jsonl` comes from `correctionsJsonl`.
  `scripts/eval/fixtures/device_export.jsonl` pins the format on both sides: `eval_export_test.dart`
  and `test_replay_export.py`.

## 13. Testing

| Level | What | Where |
|---|---|---|
| Property | Guard can only raise caution, over lexicon × categories | `scripts/eval/test_safety.py`, `test/safety_guard_test.dart` |
| Contract | extract, validate and repair on malformed model output | `test/prompt_contract_test.dart` |
| Unit | Cascade order and fall-through with fake tiers; corrections still guarded | `test/classification_service_test.dart` |
| Unit | BM25 matches the Python ranking; RRF fusion; BM25-only when no embedder | `test/retriever_test.dart` |
| Widget | Result card: label + icon present for every category; 200% text, no overflow | `test/result_card_test.dart` |
| Unit | Model state machine: restart, size/SHA mismatch, 401 → NeedsToken, unsupported device | `test/model_manager_test.dart` |
| Unit | Which questions reach which guide; none of the 207 test items do | `test/guide_match_test.dart` |
| Unit | Guide answers: streaming, cut-off, refused bins | `test/guide_chat_test.dart` |
| Unit | Content updates: newer, older, broken, foreign, offline | `test/content_update_test.dart` |
| Widget | Nearby asks for location once, and works without it | `test/nearby_screen_test.dart` |
| Data | Places: kinds, names, duplicates, minimum counts for five cities | `scripts/test_sbm_places.py` |
| Release | The manifest a release build uses has internet and location | `test/android_manifest_test.dart` |
| Migration | v2, v3 and v4 → v5 keep history and corrections | `test/migration_test.dart` |
| Build | Pack schema validation; generated Dart matches Python | `scripts/build_pack.py`, `emit_dart_*.py` in CI |
| Accuracy | Golden set offline and on a real phone | `scripts/eval/run_eval.py`, Diagnostics |

CI (`.github/workflows/ci.yml`): `flutter analyze`, `flutter test`,
`pytest scripts -q`, and a regenerate-then-`git diff --exit-code` step for the
generated files and the pack.
