# Name a photographed item on the phone, then classify it like typed text

> **Status:** done on the laptop; phone checks open (P7.1 vision + latency, P7.2 airplane-mode photo). **Written:** 2026-12-04. **Branch:** main.

## Goal
Today the camera button only works with a cloud provider switched on and a connection. Offline, or with
no provider set up, a photo gets "Photo recognition needs a connection right now". The on-device Gemma 4
model can see images, so the phone should work out what the item is by itself. The user then checks
that name before EcoBot answers, so a wrong guess is caught before it picks a bin (FEATURES **F2**).

## End product
Airplane mode, model downloaded. The user taps the camera and photographs an empty water bottle. A few
seconds later the input box reads "plastic water bottle", with a line under it: "From your photo. Is
that right? Fix the name if not, then tap the arrow." The user taps the arrow and gets the same result
card as for typed text (Blue bin), and History saves it as a photo scan. No network call is made.
If the model cannot name the photo, the line says "Couldn't tell what that is. Type its name instead."

## Out of scope
- Classifying straight from the picture. The confirm step is the point: a misread photo must never pick
  a bin unseen. It also keeps one pipeline (`classify()`) and one safety path.
- Picking from the gallery. The camera button is the F2 flow; gallery can be its own spec.
- Several items in one photo. The model names the main one.
- Measuring vision accuracy. That needs labelled photos and the phone (an eval spec, after P0).

## Steps

- [x] **P7.1 `GemmaService.describe(image)`** (done on the laptop: `photo_name_test` 6 passed, `flutter test` 564 passed; phone check open)
  - **What changes:**
    - `lib/core/ai/photo_name.dart` (new): `photoNamePrompt` and `String? itemNameFromReply(String reply)`.
    - `lib/core/ai/gemma_service.dart`:
      - `loadFromFile` loads with `supportImage: true, maxNumImages: 1`.
      - New `Future<String?> describe(Uint8List image)`; callers pass bytes (`namePhoto` reads the file
        with `File.readAsBytes()`).
      - `_generate(Message message, {String? systemInstruction, bool image = false})`, and
        `_generateNow` with the same options, so `classify` and `describe` share the gate, the timeout
        and the chat close. `createChat` gets `systemInstruction:` and `supportImage: image`.
        `classify` passes `Message.text` with `PromptContract.systemPrompt` and `image: false`, as
        today. `describe` passes `Message.withImage(text: photoNamePrompt, imageBytes:)` with no
        system instruction and `image: true`. An image message on a chat without `supportImage`
        throws `UnsupportedError` in flutter_gemma.
    - `test/photo_name_test.dart` (new).
  - **Reuse:** the flutter_gemma 1.5.2 multimodal API (`getActiveModel(supportImage:)`,
    `createChat(supportImage:)`, `Message.withImage`). flutter_gemma_litertlm 1.3.1 passes the bytes to
    the LiteRT-LM engine. The litert-community E2B model card says the vision model ships in the
    `.litertlm` and is "loaded on demand", so text-only use pays nothing for it. No new package.
  - **Logic:**
    - `describe` sends a user turn made of the photo and `photoNamePrompt`, which asks for the main
      item's everyday name in 2–6 words, the name only, or `unknown`. It sends no system turn: the
      classification system prompt demands JSON, and the answer here is a plain name.
    - `itemNameFromReply`:
      - takes the first non-empty line;
      - strips quotes, list markers, a leading "a/an/the" and trailing punctuation, then lowercases;
      - returns null for an empty result, `unknown`, more than 6 words, or more than 60 characters.
    - A null from `describe` means "no name", never a guess. That covers no model, a parse failure, an
      exception, and the shared 20 s `generationTimeout`. The user then sees the "type it" line.
      Whether 20 s is enough for vision prefill is the last phone check of P7.2.
    - **Accepted, not yet measured:** loading the model with `supportImage: true` may cost memory or
      text latency. The model card says the vision part loads on demand. The phone check below
      measures it on one phone, before and after this change.
  - **Done when:**
    - `flutter test test/photo_name_test.dart` passes. It covers a clean name, quotes and a full stop, a
      leading article, `unknown`, a rambling sentence and an empty reply.
    - The full `flutter test` stays green.
    - Phone (open, needs the device), with the default E2B model and the same phone: `describe` returns
      a name, so the model has the vision encoder. Text classification p50 over the Diagnostics run
      stays within 10% of a run of the previous commit.

- [x] **P7.2 Photo → confirm → the same `classify()`** (done on the laptop: `classification_service_test` 16 passed, `scan_screen_test` 4 passed, `flutter test` 570 passed; phone check open)
  - **What changes:**
    - `lib/core/services/classification_service.dart`:
      - `classifyImageFile` is replaced by `Future<String?> namePhoto(File image)`.
      - The `cloud_vision` and `image_unresolved` methods go.
    - `lib/features/scan/scan_screen.dart`, in `_ScanScreenState`:
      - `_takePhoto` asks for a 1024 px JPEG, calls `namePhoto`, fills `_input` and sets `_photoNote`
        (new), plus `_nameFromPhoto` (new) when a name came back. It no longer calls `_run` and
        clears any shown result;
      - `_ask` passes `inputKind: _nameFromPhoto ? 'photo' : 'text'`, then clears `_photoNote` and
        `_nameFromPhoto`.
        Editing the text keeps the flag: a fixed name is still a photo scan.
    - `lib/l10n/app_en.arb`: `photoConfirm` and `photoUnknown` added; `cloud_vision` dropped from
      `sourceWords`. The generated `lib/l10n/app_localizations*.dart` come from `flutter pub get`
      (`generate: true`); they are never hand-edited, and `flutter gen-l10n` is never run by hand.
    - `pubspec.yaml`: `image_picker_platform_interface` added as a dev dependency. It is already in the
      lock file, and the widget test fakes the camera through it.
    - Tests: `test/classification_service_test.dart` gets a `namePhoto` group. `FakeGemma` gains a
      `describe` override returning a set `photoName`, and `FakeCloud` gains a `classifyImage` override
      and an `imageCalls` counter. `test/scan_screen_test.dart` gets the photo flow, with a fake
      `ImagePickerPlatform`; `FakeClassificationService` gains `namePhoto`.
  - **Logic:**
    - `namePhoto` is one entry point. It tries the on-device `gemma.describe` first when the model is
      ready. If that gives no name, it asks `cloudClassifier.classifyImage` and keeps only its
      `itemName`, but only under the same check as the text cascade: `allowCloudFallback`, online,
      and a provider set up (`cloudClassifier.isAvailable`). Otherwise it returns null.
    - The screen never shows a bin for a photo until the user taps the arrow on the confirmed name.
      The answer then runs the same `classify()` as typed text: correction, lookup, model, cloud and
      the guard.
  - **Done when:**
    - `flutter test test/classification_service_test.dart` passes, with these cases:
      - with the model ready, `namePhoto` returns the on-device name and `FakeCloud.imageCalls` stays 0;
      - with no on-device name, it returns the cloud name only when online with a provider;
      - otherwise it returns null.
    - `flutter test test/scan_screen_test.dart` passes, with these cases:
      - a faked camera photo puts the name in the input with the confirm line, and no result card shows;
      - tapping the arrow shows the result card, and history gets `inputKind: 'photo'`;
      - no name shows the "type it" line.
    - The full `flutter test` stays green.
    - Phone (open): in airplane mode, a bottle photo puts an editable name in the box, and confirming
      it shows a result. Note the photo's time to a name; a photo that hits `generationTimeout` shows
      the "type it" line.

## Left out on purpose
- **Keeping the model's guess hidden and auto-classifying.** That skips the user's check, the one thing
  that makes a vision guess safe here.
- **Our own image resizing code.** `ImagePicker(maxWidth: 1024, imageQuality: 85)` resizes natively, and
  flutter_gemma validates the bytes.
- **A separate vision model.** Gemma 4 E2B and E4B already carry one.
- **A cloud-first order for photos.** Nothing leaves the phone when the phone can answer (AGENTS.md).
