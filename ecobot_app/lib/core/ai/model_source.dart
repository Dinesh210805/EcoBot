import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import 'package:ecobot_app/core/ai/edge_model_service.dart';
import 'package:ecobot_app/core/config/app_config.dart';

/// Where the `.litertlm` comes from.
///
/// Two implementations, selected by [AppConfig.modelSource]:
///
///  * [BundledAssetModelSource]   — ships inside the APK. Zero-setup: install
///    and classify offline immediately, no Hugging Face account, no download.
///  * [DownloadedModelSource]     — fetched on first use, or side-loaded.
///
/// Kept behind one interface because the bundling decision has a hard external
/// constraint (APK size) that can only be settled by building. If the bundled
/// APK turns out to be untenable, this is one constant to flip rather than a
/// rewrite. See docs/HLD.md section 5 for the measured sizes.
abstract interface class ModelSource {
  /// Human-readable name for Settings.
  String get label;

  /// Whether the model is present and ready to load.
  Future<bool> isAvailable();

  /// Returns an absolute filesystem path to a loadable `.litertlm`,
  /// or null if unavailable. May take minutes on first call.
  Future<String?> resolve({void Function(double progress)? onProgress});
}

/// Model shipped inside the app bundle.
///
/// **Why it still copies to disk.** LiteRT-LM memory-maps the model file, so it
/// needs a real path on the filesystem. Flutter assets live compressed inside
/// the APK and are only reachable through `rootBundle`, which materialises the
/// whole thing in memory — for a gigabyte-scale model that is an immediate OOM.
/// So the asset is streamed to the documents directory once, in chunks, and
/// mapped from there.
///
/// **The cost, stated plainly.** Peak storage is roughly 2x the model: the copy
/// inside the APK cannot be deleted, and the extracted copy is what actually
/// gets loaded. For E2B (2.59 GB) that is ~5.2 GB of the user's storage
/// permanently. E4B (3.66 GB) would be ~7.3 GB, which is not defensible on a
/// mid-range phone — if you bundle, bundle E2B.
class BundledAssetModelSource implements ModelSource {
  const BundledAssetModelSource();

  static const _assetPath = 'assets/model/ecobot.litertlm';

  /// Copy in 8 MB slices. Large enough that syscall overhead is irrelevant,
  /// small enough that peak heap stays flat regardless of model size.
  static const _chunkBytes = 8 * 1024 * 1024;

  @override
  String get label => '${AppConfig.edgeModelLabel} (bundled)';

  Future<File> _destination() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}/models/${AppConfig.edgeModelFileName}');
  }

  @override
  Future<bool> isAvailable() async {
    final file = await _destination();
    if (await file.exists() && await file.length() > 0) return true;
    // Not yet extracted — check the asset is actually present, so a build that
    // forgot to include it fails loudly here rather than at inference time.
    try {
      await rootBundle.load(_assetPath);
      return true;
    } on FlutterError {
      return false;
    }
  }

  @override
  Future<String?> resolve({void Function(double progress)? onProgress}) async {
    final destination = await _destination();
    if (await destination.exists() && await destination.length() > 0) {
      onProgress?.call(1.0);
      return destination.path;
    }

    try {
      await destination.parent.create(recursive: true);
      final data = await rootBundle.load(_assetPath);
      final total = data.lengthInBytes;

      // Write incrementally. `writeAsBytes` on the whole buffer would hold two
      // full copies (the ByteData and the write buffer) at once.
      final sink = destination.openWrite();
      var written = 0;
      while (written < total) {
        final end = (written + _chunkBytes).clamp(0, total);
        sink.add(data.buffer.asUint8List(data.offsetInBytes + written, end - written));
        written = end;
        onProgress?.call(written / total);
        // Yield so the extraction progress bar can actually paint.
        await sink.flush();
      }
      await sink.close();
      return destination.path;
    } on Exception catch (error) {
      debugPrint('[BundledAssetModelSource] extraction failed: $error');
      // A half-written file would be mapped as a corrupt model, which fails in
      // native code with a far less obvious error than "missing".
      if (await destination.exists()) await destination.delete();
      return null;
    }
  }
}

/// Model downloaded at runtime, or side-loaded by the user.
///
/// Delegates to [EdgeModelService], which already implements resumable
/// download, progress, cancellation, and scanning known folders for a manually
/// copied `.litertlm`.
class DownloadedModelSource implements ModelSource {
  const DownloadedModelSource(this._service);

  final EdgeModelService _service;

  @override
  String get label => '${AppConfig.edgeModelLabel} (downloaded)';

  @override
  Future<bool> isAvailable() => _service.isModelDownloaded();

  @override
  Future<String?> resolve({void Function(double progress)? onProgress}) async {
    if (await _service.isModelDownloaded()) {
      return _service.modelPath;
    }
    try {
      await _service.downloadModel(onProgress: onProgress);
      return _service.modelPath;
    } on Exception catch (error) {
      debugPrint('[DownloadedModelSource] download failed: $error');
      return null;
    }
  }
}

/// Picks the source configured in [AppConfig.modelSource].
///
/// [ModelSourceKind.auto] resolves at runtime rather than build time: it uses
/// the bundled asset when one was compiled in, and falls back to downloading
/// when it was not. That means the same source tree produces a
/// batteries-included build and a slim build with no code change — only whether
/// `assets/model/ecobot.litertlm` exists.
Future<ModelSource> resolveModelSource(EdgeModelService service) async {
  switch (AppConfig.modelSource) {
    case ModelSourceKind.bundledAsset:
      return const BundledAssetModelSource();
    case ModelSourceKind.download:
      return DownloadedModelSource(service);
    case ModelSourceKind.auto:
      const bundled = BundledAssetModelSource();
      if (await bundled.isAvailable()) {
        debugPrint('[ModelSource] using the bundled asset');
        return bundled;
      }
      debugPrint('[ModelSource] no bundled asset — falling back to download');
      return DownloadedModelSource(service);
  }
}
