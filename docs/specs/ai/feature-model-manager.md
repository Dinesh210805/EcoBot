# Model manager, Models screen and keys in the keystore (P2.1–P2.3, F10, F11)

> **Status:** in progress (all steps done; the phone check is open). **Written:** 2026-11-29. **Branch:** main.

## 1. Goal

Getting the on-device model onto the phone is spread over three classes that overlap and are
partly dead:

- `EdgeModelService` (`lib/core/ai/edge_model_service.dart`) downloads with `dio` into
  `<documents>/models/`, scans `/sdcard/Download` and other folders for side-loaded files, and
  talks to a `MethodChannel('com.ecobot.ecobot_app/litertlm')` that `GemmaService` replaced.
- `model_source.dart` puts a "bundled in the APK or downloaded" strategy on top of it, with
  `AppConfig.modelSource`. Bundling is out (FEATURES E4: the model is never inside the APK).
- `MainActivity.kt` still runs a second LiteRT-LM engine for that dead channel.

Nothing checks that the phone can run the model, that a downloaded or copied file is complete
(a truncated `.litertlm` fails deep in native code), or what a 401/403 means. The Hugging Face
token and every cloud key sit in plain `shared_preferences`.

The user wants one owner for the model's life: a fixed allowlist of models, a device check, a
download that survives the app being killed, a file check before first use, a way to use a model
file already on the phone without downloading it again, and delete. Keys go to the Android
keystore.

Decisions from the interview (2026-11-29):
- Keep "use a file already on this phone", verified by size + SHA-256 against the allowlist.
  The phone already holds stock E4B in `/sdcard/Download/model.litertlm` (3,659,530,240 bytes,
  the same size as on Hugging Face).
- Less RAM than `minDeviceMemoryInGb`: **warn and allow**. The minimums are Edge Gallery's
  estimates, not our measurements.
- Allowlist holds Gemma 4 E2B (default) and E4B only. The embedder joins in P3.2, when
  EmbeddingGemma 2 arrives with `flutter_edge_ai`. Until then the current embedder path in
  `GemmaService.installEmbedder` is unchanged.
- **One model installed at a time.** Installing or importing the other deletes the current one,
  after the new file has passed its check.
- The phone check (real 2.59 GB download, kill, complete) runs later, on Wi-Fi. That file then
  also unblocks Phase 0.

## 2. End product

Settings has one row, "On-device model: Gemma 4 E2B · ready". It opens the Models screen:

```
Gemma 4 E2B            2.6 GB   [Ready ✓]           [Delete]
Gemma 4 E4B            3.7 GB   ⚠ needs 8 GB RAM; this phone has 6 GB
                                                    [Download]
[Use a model file already on this phone]
```

Tapping Download on E4B shows a progress bar and a notification. The user swipes the app away;
the download keeps going; on reopening, the screen shows the bar again and then "Checking file…",
then "Ready". E2B's file is deleted only after E4B passes its check. If Hugging Face answers 401
or 403, the row says "This model needs a Hugging Face token", with links to the model page and
to the token page, a paste field and Retry. Picking `/sdcard/Download/model.litertlm` with "Use a
model file" matches E4B by size, checks its SHA-256 and makes it Ready with no download. A file
of any other size gets "This file is not one of the supported models". With no model, "banana
peel" still answers from the pack.

## 3. Out of scope

- **Embedder in the allowlist.** P3.2, with EmbeddingGemma 2 on `flutter_edge_ai`.
- **Bundling a model in the APK.** E4 says runtime download only; `model_source.dart` goes.
- **Hugging Face OAuth.** Cut in FEATURES; a pasted token covers it (HLD D8).
- **Resuming a half-finished HTTP transfer.** Hugging Face's CDN doesn't support it; the library
  restarts the transfer and we accept that (LLD §5).
- **Measuring the RAM minimums.** F12's benchmark corrects `minDeviceMemoryInGb` later.
- **The Settings screen shrink.** P5.5. This spec only swaps the model card for one row.

## 4. Steps

### Step 1 (P2.1a): allowlist and `ModelCatalog`

- [x] done

**What changes**
- `ecobot_app/assets/models.json` (new), registered under `flutter: assets:` in `pubspec.yaml`.
- `lib/core/ai/model_catalog.dart` (new): `ModelEntry`, `ModelCatalog.parse(String json)`.
- `test/model_catalog_test.dart` (new).

**Logic**
- The file is a JSON list. Each entry keeps the field names of Edge Gallery's
  `model_allowlists/*.json` (Apache-2.0) for the fields we use, and nothing more:
  `id`, `name`, `url`, `sizeInBytes`, `sha256`, `minDeviceMemoryInGb`, `licenseUrl`, plus our
  `isDefault`. `licenseUrl` is the repo page (`https://huggingface.co/litert-community/<repo>`).
  Sizes and SHA-256s are the LFS `oid`s, read on 2026-11-29 with
  `curl -s https://huggingface.co/api/models/litert-community/<repo>/tree/main`, which printed
  the two `oid`s in the table below in full (`gemma-4-E2B-it.litertlm 2588147712 <oid>`).
  The phone check confirms one of them against a real file:

  | id | url (litert-community, `/resolve/main/`) | sizeInBytes | sha256 | min RAM |
  |---|---|---|---|---|
  | `gemma-4-e2b` | `gemma-4-E2B-it-litert-lm/…/gemma-4-E2B-it.litertlm` | 2588147712 | `181938105e0eefd105961417e8da75903eacda102c4fce9ce90f50b97139a63c` | 6 |
  | `gemma-4-e4b` | `gemma-4-E4B-it-litert-lm/…/gemma-4-E4B-it.litertlm` | 3659530240 | `0b2a8980ce155fd97673d8e820b4d29d9c7d99b8fa6806f425d969b145bd52e0` | 8 |

- `ModelEntry` is immutable. `fileName` is the last path segment of `url`.
- `parse` throws `FormatException` naming the entry when: a field is missing, `url` is not
  `https`, `sha256` is not 64 hex characters, `sizeInBytes ≤ 0`, ids repeat, or the number of
  `isDefault: true` entries is not exactly one.
- `ModelCatalog.defaultEntry`, `ModelCatalog.byId(id)`, `ModelCatalog.bySize(bytes)` (for
  import; sizes are unique in the list, and `parse` rejects duplicates).
- Reuse: field names from Edge Gallery's allowlist schema; no code copied.

**Done when** `flutter test test/model_catalog_test.dart` passes with: the shipped
`assets/models.json` parses to 2 entries with E2B as default; a 63-character `sha256`, an
`http://` url, two defaults and a duplicate size each throw `FormatException`.

### Step 2 (P2.1b): `ModelManager`, the installer and the token store

- [x] done

**What changes**
- `lib/core/ai/model_state.dart` (new): `sealed class ModelState` with `ModelChecking`,
  `ModelAbsent(entry, lowMemory)`, `ModelDownloading(entry, percent)`,
  `ModelNeedsToken(entry)`, `ModelVerifying(entry)`, `ModelReady(entry, path)`,
  `ModelFailed(entry, message)`.
- `lib/core/ai/model_installer.dart` (new): `DeviceFacts(totalRamBytes, freeStorageBytes)`
  (new), `parseMemTotalBytes(String meminfo)` (new, pure), `abstract class ModelInstaller`
  (new) and `GemmaModelInstaller` (new, the real one). Two implementations: the real one and
  the test fake. Methods: `download(entry, {token, onProgress, cancelToken})`, `pathOf(entry)`,
  `remove(entry)`, `sha256Of(path)`, `adopt(entry, sourcePath)`, `deviceFacts()`. The
  `download` body ports the call pattern of the `flutter_gemma` example's
  `services/model_download_service.dart` (MIT, © 2024 Sasha Denisov); its header goes on top
  of `GemmaModelInstaller`, and the file goes into `THIRD_PARTY_NOTICES.md` in this step.
- `lib/core/ai/hf_token_store.dart` (new): `HfTokenStore` with `read`, `save`, `clear` and
  `migrateFromPrefs(prefs)`, on `flutter_secure_storage` under the keystore key `hf_token`.
  Ported from the example's `services/auth_token_service.dart` (same licence, header kept,
  notice added), with `SharedPreferences` swapped for the keystore and the `dart-define`
  branch dropped. `migrateFromPrefs` moves a non-empty prefs `hf_token` into the keystore and
  removes it from prefs; it is idempotent.
- `lib/core/ai/model_manager.dart` (new): `ModelManager extends Notifier<ModelState>`,
  `modelManagerProvider`, `modelInstallerProvider`, `modelCatalogProvider`,
  `hfTokenStoreProvider`.
- `android/app/src/main/kotlin/com/ecobot/ecobot_app/MainActivity.kt`: add
  `MethodChannel('com.ecobot.ecobot_app/device')` with `freeBytes`
  (`StatFs(filesDir.path).availableBytes`). The old `litertlm` channel stays until step 3.
- `android/app/src/main/AndroidManifest.xml`: `POST_NOTIFICATIONS` and
  `FOREGROUND_SERVICE_DATA_SYNC` permissions, and the `SystemForegroundService` override with
  `foregroundServiceType="dataSync"` and `tools:node="merge"` (adding `xmlns:tools` to the
  root element), exactly as the `flutter_gemma`
  README ("Required on Android 14+") gives it. Without them a `foreground: true` download
  crashes on API 34+; the test phone is SDK 36.
- `pubspec.yaml`: `crypto` moves from transitive to direct (already resolved, 3.0.7);
  `flutter_secure_storage: ^10.0.0` (new; 11.x needs `win32` 6, which `share_plus` 10 blocks).
- `test/model_manager_test.dart` (new) with a `FakeInstaller` and a fake token store;
  `test/hf_token_store_test.dart` (new).

**Logic**

`GemmaModelInstaller`:
- `download`: `FlutterGemma.installModel(modelType: ModelType.gemma4, fileType:
  ModelFileType.litertlm).fromNetwork(url, token:, foreground: true).withProgress(…)
  .withCancelToken(…).install()`. The library runs the transfer with `background_downloader`
  as an Android foreground task, so it keeps going after the app is killed, and calling
  `install()` again re-attaches to it. It asks for the notification permission itself.
- `pathOf`: an imported file lives at `<applicationSupport>/models/<fileName>`; otherwise
  `FlutterGemma.getModelPath(fileName)`. The first that exists wins; null if neither.
- `remove`: if `FlutterGemma.isModelInstalled(fileName)`, call
  `FlutterGemma.uninstallModel(fileName)` (it throws a plain `Exception` for an unknown id, so
  we check first instead of catching). Then delete the file at `pathOf` if it is still there.
  **Why both:** a file registered through `fromFile` counts as external, and `uninstallModel`
  then keeps it on disk; `GemmaService.loadFromFile` registers every file that way, so without
  the second delete, Delete would leak 2.6 GB.
- `sha256Of`: `Isolate.run` streaming the file through `sha256.bind(file.openRead())`, so a
  2.6 GB hash never blocks the UI or loads the file into memory.
- `adopt`: `File.rename` into `<applicationSupport>/models/<fileName>`; if rename fails (other
  filesystem), copy then delete the source.
- `deviceFacts`: `parseMemTotalBytes(File('/proc/meminfo').readAsStringSync())` and the
  `freeBytes` channel.

`ModelManager` (prefs keys `model.active_id`, `model.verified`, `model.downloading`):
- `build()` returns `ModelChecking` and starts `_restore()`.
- `_restore()`, in order:
  1. `model.downloading` names an entry → download it again (re-attach after a kill). The
     free-storage check is skipped here: the partial file already holds that space.
  Otherwise entry = `byId(model.active_id)` or the default, then:
  2. File exists, its size equals `sizeInBytes` and `model.verified == "<id>:<size>"` →
     `ModelReady`. No hash at every start.
  3. File exists, any other case → `_verify(entry, path)`.
  4. No file → `ModelAbsent(entry, lowMemory: totalRam < minDeviceMemoryInGb GiB)`.
- `download(entry)`: if `freeStorage < 1.2 × sizeInBytes` → `ModelFailed("Needs X GB free")`
  and stop. Else set `model.downloading`, emit `ModelDownloading` on each progress tick, then
  `_verify`. Token: `HfTokenStore.read()`, passed only when the URL host is `huggingface.co`.
  Outcomes: `DownloadException` with `UnauthorizedError` or `ForbiddenError` →
  `ModelNeedsToken`; `DownloadCancelledException` → `ModelAbsent`; any other `Exception` →
  `ModelFailed(message)`. `model.downloading` is cleared on every outcome.
- `_verify(entry, path)`: emit `ModelVerifying`. Size, then `sha256Of`. Match → write
  `model.verified`, `model.active_id`, remove every *other* catalog entry's file (one model at a
  time), emit `ModelReady`. Mismatch → `remove(entry)` and `ModelFailed("The file was damaged.
  Download it again.")`.
- `import(path)`: `bySize(file length)`; no match → `ModelFailed("This file is not one of the
  supported models")`, the user's file untouched. Match → hash the file where it is; mismatch →
  same message, untouched. Match → `adopt`, then accept it (markers, remove the other model,
  `ModelReady`) without hashing a second time: `adopt` is a rename, and a failed copy throws.
- `delete()`: `remove(active)`, clear `model.verified`, `ModelAbsent`.
- `cancel()`: cancels the token.
- Loading into `GemmaService` is not the manager's job: whoever watches the state (step 3)
  calls `gemma.loadFromFile` on `ModelReady`.

**Done when** `flutter test test/model_manager_test.dart test/hf_token_store_test.dart` passes
with these named tests: `restart while downloading re-attaches`, `restart with verified file is
Ready without hashing`, `restart with wrong size removes the file`, `sha mismatch after
download removes the file`, `401 gives NeedsToken`, `403 gives NeedsToken`, `cancel gives
Absent`, `low RAM warns but allows download`, `low storage refuses download`, `token only sent
to huggingface.co`, `import matches by size and adopts`, `import of unknown size leaves the
file`, `ready removes the other model`, `delete gives Absent`, `parseMemTotalBytes reads a real
meminfo`, `hf_token moves from prefs to keystore once`; and `flutter build apk --debug`
succeeds (the manifest merge and `MainActivity.kt` compile). Before writing the last test, confirm
after `flutter pub get` that `FlutterSecureStorage.setMockInitialValues` exists in 11.2.0; if
it doesn't, `HfTokenStore` takes the storage in its constructor and the test passes a fake.
The behaviour of the real `GemmaModelInstaller` against the plugin is covered by the phone
check (section 4, "Phone check"), not here.

### Step 3 (P2.2): Models screen and the switch-over

- [x] done

**What changes**
- `lib/features/models/models_screen.dart` (new): one row per catalog entry, rendered by a
  `switch` over `ModelState`; the "Use a model file already on this phone" button
  (`file_picker`, already a dependency). Row layout and the token prompt are ported from the
  example's `model_download_screen.dart` (MIT, header kept, notice added).
- `lib/features/settings/settings_screen.dart`: `_EdgeModelCard`, `_EdgeModelActions` and
  `_buildHuggingFaceCard` are replaced by one `ListTile` that opens `ModelsScreen`; the
  `_hfCtrl` controller and its uses at `:48` and `:226` go with them.
- `lib/core/ai/gemma_service.dart`: `loadFromFile(path, {required String modelId})` remembers
  `modelId`; new getter `modelId` (null when nothing is loaded). `initialise` reads its token
  from `HfTokenStore`.
- `lib/core/services/classification_service.dart:170`: `modelId: AppConfig.edgeModelFileName`
  → `gemma.modelId`; the comment at `:297` follows.
- `lib/features/evaluation/evaluation_screen.dart:328`: `AppConfig.edgeModelLabel|edgeModelChunkSizeMb|.huggingFaceToken|assets/model/` →
  `gemma.modelId`.
- `lib/providers.dart`: `edgeModelServiceProvider` goes; `bootstrapOnDeviceAi` loses its
  `edgeModel` parameter and the `resolveModelSource` block (it now only initialises, installs
  the embedder and seeds the knowledge base). `ApiConfig.edgeModelLabel|edgeModelChunkSizeMb|.huggingFaceToken|assets/model/`, its `hf_token`
  prefs write and read go.
- `lib/main.dart`: `main` calls `HfTokenStore.migrateFromPrefs` before `ApiConfig.load`.
  `_EcoBotAppState` drops the `edgeModel:` argument and adds a
  `ref.listenManual(modelManagerProvider, …)` that calls `gemma.loadFromFile(path, modelId:)`
  on `ModelReady` and `gemma.unload()` when the state leaves `ModelReady`.
- `lib/core/config/app_config.dart`: `ModelSourceKind`, `modelSource`, `edgeModelFileName`,
  `edgeModelUrl`, `edgeModelLabel|edgeModelChunkSizeMb|.huggingFaceToken|assets/model/`, `edgeModelChunkSizeMb` go.
- `MainActivity.kt`: the `litertlm` channel, its `Engine` and `onDestroy` cleanup go.
  `android/app/build.gradle.kts:46`: the direct `litertlm-android:0.14.0` dependency goes
  (`flutter_gemma_litertlm` brings its own).
- `pubspec.yaml`: the `edgeModelLabel|edgeModelChunkSizeMb|.huggingFaceToken|assets/model/` entry and its comment go; `assets/model/README.txt` is
  deleted.
- Deleted files: `lib/core/ai/edge_model_service.dart`, `lib/core/ai/model_source.dart`.

**Logic**: as in step 2; the screen holds no logic beyond mapping states to widgets. An
optional "Hugging Face token" field sits at the bottom of the screen at all times, with a link
to `https://huggingface.co/settings/tokens`. **Why always:** the current knowledge-base embedder
(EmbeddingGemma-300M) is gated, and the Settings card that took its token goes away here; both
Gemma 4 models are ungated, so a field shown only in `ModelNeedsToken` would never appear. In
`ModelNeedsToken` the row explains the steps, links to the entry's `licenseUrl`, and shows
Download again. `ModelManager.build` starts `_restore` in a microtask, not a timer, so widget
tests end with no pending timers; `test/widget_test.dart` overrides `modelCatalogProvider` like
`main` does.

**Done when** `flutter test` passes, `flutter analyze` shows no errors, `flutter build apk
--debug` succeeds, and this prints nothing:
`grep -rn "EdgeModelService\|edgeModelServiceProvider\|ModelSourceKind\|modelSource\|resolveModelSource\|edgeModelFileName\|edgeModelUrl\|edgeModelLabel\|edgeModelChunkSizeMb\|\.huggingFaceToken\|assets/model/" ecobot_app/lib ecobot_app/test ecobot_app/pubspec.yaml`

### Step 4 (P2.3): keys in the keystore

- [x] done

**What changes**
- `lib/providers.dart`: `ApiConfig.load`/`save` keep the secrets (`groq_api_key`,
  `gemini_api_key`, `openai_api_key`, `exa_api_key`) in `flutter_secure_storage` under the same
  key names; settings that aren't secret (models, base URL, temperature…) stay in prefs.
  `ApiConfig.applyTo` builds no provider when the active provider's key is empty.
- `lib/core/ai/cloud_classifier.dart`: `clearProvider()` (new) sets the provider to null.
- `ApiConfig.migrateSecrets(prefs, storage)` (new, static): for each secret key, if prefs has a
  non-empty value, write it to the keystore, then remove it from prefs. Called at the top of
  `ApiConfig.load`. Idempotent. (`hf_token` already moved in step 2.)
- `test/api_config_test.dart` (new).

**Done when** `flutter test test/api_config_test.dart` passes with: an old prefs
`groq_api_key` ends up in secure storage and is gone from prefs; running the migration twice
changes nothing; `applyTo` with an empty Groq key leaves `CloudClassifier.isAvailable == false`
and `sourceName == 'none'`. And the whole `flutter test` suite passes.

### Phone check (after step 3, on Wi-Fi)

A separate, named check, not a step: steps 2 and 3 are ticked on their laptop checks. It covers
what only the real plugin can show. Record the result here with the date.

- [ ] Download E2B; swipe the app away mid-download; reopen: it completes, shows Ready, and
      "banana peel" is answered with method `model`.
- [ ] Delete: `adb shell run-as com.ecobot.ecobot_app du -sh files/ app_flutter/` drops by
      about 2.6 GB.
- [ ] "Use a model file" on `/sdcard/Download/model.litertlm` gives E4B Ready with no download
      (this proves the pinned E4B SHA-256 against a real file).
- [x] Phone check of the v2 → v3 upgrade: the History rows from before the install are still
      there. 2026-11-29: `adb install -r` over the v2 app; `ecobot.db` went from `user_version` 2
      to 3 with 2 → 2 `history` rows; the 3 cloud keys left prefs for the keystore.

If one fails, it becomes a `fix` spec; the step stays ticked because its own check passed.

## 5. Left out on purpose

- **A `Loaded` state in `ModelManager`.** `GemmaService.isReady` already says whether the model
  is in memory; a second flag could disagree with it.
- **`kind`, `llmSupportImage`, `defaultConfig` in the allowlist.** No code reads them yet;
  they come with the embedder (P3.2) and vision (P7.1).
- **Hashing at every start.** 2.6 GB costs seconds on each launch; the size check plus the
  `model.verified` marker catches truncation, and a full hash runs after every download and import.
- **Blocking low-RAM phones.** The user chose warn-and-allow.
- **`device_info_plus` for RAM and storage.** `/proc/meminfo` and ten lines of `StatFs` do it
  without a new dependency.
- **Scanning `/sdcard/Download` automatically.** Needs broad storage permission; the system file
  picker needs none.
