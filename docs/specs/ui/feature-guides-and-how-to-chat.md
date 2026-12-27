> **Status:** in progress. **Written:** 2026-12-27. **Branch:** feat/india-2026.

# Guides, how-to answers, and content that updates itself

## 1. Goal

The user asked for a waste guide "to be seen from the app", written from researched sources, and for a
chatbot that can talk about waste, not only name a bin. They also asked why important things are fixed
in the app when it has a model on the phone. Today "how do I start composting?" is treated as an item to
throw away, there is no page to read, and a corrected fact needs a new app release.

## 2. End product

- A **Guides** tab with 16 short guides: what to do, what not to do, common questions, the sources and
  the day they were checked. It works offline and has a search box.
- "How do I start composting?" in the chat gets 2 to 4 sentences written by the model from the composting
  guide, with a link to it. Without the model, the guide's own summary and steps appear at once.
- "used AA battery" still gets its black bin card, with "Guide: Batteries and power banks" under it.
- Settings → **Check for new content** fetches newer guides, items and places without an app update.

## 3. Out of scope

- **Free chat about anything.** A how-to question without a guide still goes to the classifier, which can
  greet, ask or say it does not know. An unsourced answer about medicines or mercury is a risk.
- **Automatic updates.** The app looks only when asked, because it promises that nothing happens online
  by itself.
- **Hindi or Tamil guides.** The app's language is English for now.

## 4. Steps

### - [x] 1. Guides as data

**What changes:** `data/guides/guides.json` (new); `scripts/build_pack.py`: `load_guides`, `_validate_guides`
and `FORMAT` (new); `data/pack/pack_version.txt` 4 → 5.

**Logic:** each guide has a title, summary, steps, things to avoid, questions, topics, sources and a
checked date. The build fails when a guide has no https source or date, or when one topic or category leads to
two guides. The wording is our own; the sources are the SWM Rules 2026, NDMC and Chintan's citizen guide,
Swachh Bharat Mission's composting guide, CDSCO, PIB, US EPA and US FDA.

**Done when** `python -m pytest scripts/test_build_pack.py -q` passes and `build_pack.py` prints `16 guides`.

### - [x] 2. The Guides tab

**What changes:** `lib/core/guides/guide.dart`, `lib/features/guides/guides_screen.dart`,
`lib/features/guides/guide_screen.dart` (all new); `lib/app_shell.dart`: four tabs (Ask, Guides, Nearby, History).

**Done when** `accessibility_test.dart` passes for the list and an open guide in all six themes.

### - [x] 3. How-to questions in the chat

**What changes:** `lib/core/guides/guide_match.dart`, `lib/core/guides/guide_chat.dart` (new);
`GemmaService.explain` (new); `BotGuide` in `chat_message.dart` (new); `chat_screen.dart`; `chat_bubbles.dart`;
`searchText` in `retriever.dart` (new).

**Logic**
- `guideForQuestion` decides in code, not with the model: the message must read as a how-to question, must not
  ask for a bin, and must contain a guide's topic. The longest topic wins, as in the keyword tier.
- `GuideChat.answer` gives the model one guide and the question. `checkedAnswer` refuses a bin colour the
  guide does not name, the green or blue bin for a dangerous item, and any Indian script. A refused, cut-off or
  missing answer shows the guide's own words.
- A follow-up such as "and the lid?" now searches the notes with the earlier item in front.

**Done when** `guide_match_test.dart` (no item of the 207-item test set reaches a guide), `guide_chat_test.dart` and
`chat_screen_test.dart` pass, and the laptop transcript shows model-written guide answers.

### - [x] 4. Content updates

**What changes:** `lib/core/data/content_store.dart`, `lib/core/data/content_updater.dart` (new); `PackLoader`,
`Retriever` and `main.dart` take the pack the store chose; `contentUpdateProvider`; a row in Settings.

**Logic:** the published pack is `ecobot_app/assets/pack/pack.json` on the `main` branch, so publishing content is a
push that passed CI. `checkedPackVersion` refuses another format, an empty part, an unknown category or a link
that is not https. The pack is installed in one database transaction and saved only after that worked.

**Done when** `content_update_test.dart` passes: newer installs; older, cut-off, foreign and broken packs, and no
internet, change nothing.

## 5. Left out on purpose

- **The model picking the guide.** The same words must always take the same path, and a wrong pick costs 20 seconds.
- **Signing the pack.** It comes over https from the repository that also ships the APK, so a signature protects only
  when the signing key is kept elsewhere. Add it when content is published from another place.
- **A guides table in SQLite.** Sixteen guides are read from the pack in memory; nothing queries them.
