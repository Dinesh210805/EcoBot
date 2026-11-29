import 'dart:async';
import 'dart:io';

import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ecobot_app/core/ai/hf_token_store.dart';
import 'package:ecobot_app/core/ai/model_catalog.dart';
import 'package:ecobot_app/core/ai/model_installer.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/providers.dart';

/// The model allowlist; `main` overrides it with `assets/models.json`.
final modelCatalogProvider = Provider<ModelCatalog>(
  (ref) => throw UnimplementedError('override with assets/models.json'),
);

final modelInstallerProvider = Provider<ModelInstaller>(
  (ref) => GemmaModelInstaller(ref.watch(gemmaServiceProvider)),
);

final hfTokenStoreProvider = Provider<HfTokenStore>(
  (ref) => const HfTokenStore(),
);

/// RAM and free storage, read once for the Models screen's warnings.
final deviceFactsProvider = FutureProvider<DeviceFacts>(
  (ref) => ref.watch(modelInstallerProvider).deviceFacts(),
);

final modelManagerProvider = NotifierProvider<ModelManager, ModelState>(
  ModelManager.new,
);

/// Owns the on-device model's life: restore at start, download, verify,
/// import a file from the phone, delete. One model is installed at a time.
///
/// - Contract: every public method ends in a non-busy state (`Absent`,
///   `NeedsToken`, `Ready` or `Failed`); calls made while downloading or
///   verifying are ignored. Loading into `GemmaService` is the listener's job.
/// - Fails: every error becomes `ModelFailed` with a message for the user.
/// - Reads/Writes: prefs `model.active_id`, `model.verified` (`<id>:<size>`
///   of the last file that passed its SHA-256), `model.downloading` (set
///   while a transfer runs, so a restart after a kill re-attaches).
class ModelManager extends Notifier<ModelState> {
  static const activeIdKey = 'model.active_id';
  static const verifiedKey = 'model.verified';
  static const downloadingKey = 'model.downloading';

  /// Completes when the start-up restore has finished. Tests await it.
  late Future<void> restored;
  CancelToken? _cancelToken;

  ModelCatalog get _catalog => ref.read(modelCatalogProvider);
  ModelInstaller get _installer => ref.read(modelInstallerProvider);

  @override
  ModelState build() {
    // A microtask, so no state is set before build() has returned.
    restored = Future.microtask(() => _guarded(_catalog.defaultEntry, _restore));
    return const ModelChecking();
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final resuming = _catalog.byId(prefs.getString(downloadingKey));
    if (resuming != null) return _download(resuming, checkStorage: false);

    final entry =
        _catalog.byId(prefs.getString(activeIdKey)) ?? _catalog.defaultEntry;
    final path = await _installer.pathOf(entry);
    if (path == null) {
      state = await _absent(entry);
      return;
    }
    final sizeMatches = await File(path).length() == entry.sizeInBytes;
    if (sizeMatches && prefs.getString(verifiedKey) == _marker(entry)) {
      state = ModelReady(entry, path);
      return;
    }
    await _verify(entry, path);
  }

  /// Downloads [entry], then verifies it. Refuses when free storage is below
  /// 1.2 × the file size.
  Future<void> download(ModelEntry entry) async {
    if (_busy) return;
    await _guarded(entry, () => _download(entry, checkStorage: true));
  }

  Future<void> _download(ModelEntry entry, {required bool checkStorage}) async {
    if (checkStorage) {
      final free = (await _installer.deviceFacts()).freeStorageBytes;
      final needed = (entry.sizeInBytes * 1.2).round();
      if (free < needed) {
        state = ModelFailed(
          entry,
          'Needs ${_gb(needed)} GB free; this phone has ${_gb(free)} GB.',
        );
        return;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(downloadingKey, entry.id);
    state = ModelDownloading(entry, 0);
    final cancelToken = _cancelToken = CancelToken();
    try {
      await _installer.download(
        entry,
        token: await _tokenFor(entry),
        onProgress: (percent) => state = ModelDownloading(entry, percent),
        cancelToken: cancelToken,
      );
    } on DownloadCancelledException {
      state = await _absent(entry);
      return;
    } on DownloadException catch (error) {
      state = await _downloadFailure(entry, error);
      return;
    } finally {
      _cancelToken = null;
      await prefs.remove(downloadingKey);
    }
    final path = await _installer.pathOf(entry);
    if (path == null) {
      state = ModelFailed(
        entry,
        'The download finished but no file was found.',
      );
      return;
    }
    await _verify(entry, path);
  }

  Future<ModelState> _downloadFailure(
    ModelEntry entry,
    DownloadException error,
  ) async {
    switch (error.error) {
      case UnauthorizedError() || ForbiddenError():
        return ModelNeedsToken(entry);
      case CanceledError():
        return _absent(entry);
      default:
        return ModelFailed(entry, error.error.toUserMessage());
    }
  }

  /// Size, then SHA-256. A bad file is deleted.
  Future<void> _verify(ModelEntry entry, String path) async {
    state = ModelVerifying(entry);
    final sizeMatches = await File(path).length() == entry.sizeInBytes;
    if (!sizeMatches || !await _hashMatches(entry, path)) {
      await _installer.remove(entry);
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(verifiedKey) == _marker(entry)) {
        await prefs.remove(verifiedKey);
      }
      state = ModelFailed(entry, 'The file was damaged. Download it again.');
      return;
    }
    await _accept(entry, path);
  }

  /// Uses a model file already on the phone (picked by the user). It is
  /// matched to an allowlist entry by size, hashed where it is, and only
  /// moved into app storage when the hash matches; otherwise left untouched.
  Future<void> importFile(String sourcePath) async {
    if (_busy) return;
    final fallback = _currentEntry;
    await _guarded(fallback, () async {
      const notSupported = 'This file is not one of the supported models.';
      final entry = _catalog.bySize(await File(sourcePath).length());
      if (entry == null) {
        state = ModelFailed(fallback, notSupported);
        return;
      }
      state = ModelVerifying(entry);
      if (!await _hashMatches(entry, sourcePath)) {
        state = ModelFailed(entry, notSupported);
        return;
      }
      final path = await _installer.adopt(entry, sourcePath);
      await _accept(entry, path);
    });
  }

  /// Deletes the current model's file.
  Future<void> delete() async {
    if (_busy) return;
    final entry = _currentEntry;
    await _guarded(entry, () async {
      await _installer.remove(entry);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(verifiedKey);
      state = await _absent(entry);
    });
  }

  void cancel() => _cancelToken?.cancel('Cancelled by the user');

  /// Marks [entry] verified and active, and removes every other model's file.
  Future<void> _accept(ModelEntry entry, String path) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(verifiedKey, _marker(entry));
    await prefs.setString(activeIdKey, entry.id);
    for (final other in _catalog.entries) {
      if (other.id == entry.id) continue;
      if (await _installer.pathOf(other) != null) {
        await _installer.remove(other);
      }
    }
    state = ModelReady(entry, path);
  }

  Future<bool> _hashMatches(ModelEntry entry, String path) async =>
      await _installer.sha256Of(path) == entry.sha256.toLowerCase();

  Future<ModelAbsent> _absent(ModelEntry entry) async {
    final ram = (await _installer.deviceFacts()).totalRamBytes;
    return ModelAbsent(entry, lowMemory: entry.isLowMemory(ram));
  }

  /// The token goes to Hugging Face only, never to another host.
  Future<String?> _tokenFor(ModelEntry entry) async {
    if (Uri.parse(entry.url).host != 'huggingface.co') return null;
    return ref.read(hfTokenStoreProvider).read();
  }

  Future<void> _guarded(ModelEntry entry, Future<void> Function() body) async {
    try {
      await body();
    } on Exception catch (error) {
      state = ModelFailed(entry, 'Something went wrong: $error');
    }
  }

  bool get _busy => state is ModelDownloading || state is ModelVerifying;

  ModelEntry get _currentEntry => entryOf(state) ?? _catalog.defaultEntry;

  static String _marker(ModelEntry entry) => '${entry.id}:${entry.sizeInBytes}';

  static String _gb(int bytes) => (bytes / 1000000000).toStringAsFixed(1);
}
