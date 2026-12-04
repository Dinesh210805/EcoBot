// GemmaModelInstaller.download ports the install call pattern of
// flutter_gemma's example/lib/services/model_download_service.dart:
//
// Copyright (c) 2024 Sasha Denisov
// Licensed under the MIT License (see THIRD_PARTY_NOTICES.md).

import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/model_catalog.dart';

/// Total RAM and free app storage of this phone, in bytes.
class DeviceFacts {
  const DeviceFacts({
    required this.totalRamBytes,
    required this.freeStorageBytes,
  });
  final int totalRamBytes;
  final int freeStorageBytes;
}

/// Reads `MemTotal` from the text of `/proc/meminfo`, in bytes; 0 if absent.
int parseMemTotalBytes(String meminfo) {
  final match = RegExp(
    r'^MemTotal:\s+(\d+)\s+kB',
    multiLine: true,
  ).firstMatch(meminfo);
  if (match == null) return 0;
  return int.parse(match.group(1)!) * 1024;
}

/// True when [sourcePath] lies inside the app's temporary folder [tempDir],
/// so the app may move (and so remove) it.
bool ownsImportSource(String sourcePath, String tempDir) =>
    p.isWithin(tempDir, sourcePath);

/// Reads the two numbers `_windowsFacts` prints (total RAM, then free bytes),
/// one per line; a missing or unreadable number is 0.
DeviceFacts parseWindowsFacts(String output) {
  final lines = output.trim().split(RegExp(r'\s+'));
  int at(int index) =>
      index < lines.length ? int.tryParse(lines[index]) ?? 0 : 0;
  return DeviceFacts(totalRamBytes: at(0), freeStorageBytes: at(1));
}

/// Moves model files on and off the phone. `ModelManager` decides when.
///
/// - Contract: [pathOf] returns null when no file exists for the entry.
///   [download] completes when the whole file is on disk.
/// - Fails: [download] throws `DownloadException` (HTTP errors) or
///   `DownloadCancelledException`; the others throw `FileSystemException`.
/// - Why abstract: the real plugin can't run in `flutter test`; tests use a
///   fake on temp files.
abstract class ModelInstaller {
  Future<void> download(
    ModelEntry entry, {
    required String? token,
    required void Function(int percent) onProgress,
    required CancelToken cancelToken,
  });

  Future<String?> pathOf(ModelEntry entry);

  Future<void> remove(ModelEntry entry);

  Future<String> sha256Of(String path);

  /// Moves a file the user picked into app storage; returns its new path.
  Future<String> adopt(ModelEntry entry, String sourcePath);

  Future<DeviceFacts> deviceFacts();
}

/// [ModelInstaller] on `flutter_gemma`'s installer.
///
/// - Reads/Writes: `<applicationSupport>/models/` (imported files), the
///   plugin's managed model folder (downloads), `/proc/meminfo`, and the
///   `com.ecobot.ecobot_app/device` channel (`MainActivity.kt`).
/// - Contract: the download runs as an Android foreground task through
///   `background_downloader`, so it continues after the app is killed;
///   calling [download] again re-attaches to it.
class GemmaModelInstaller implements ModelInstaller {
  GemmaModelInstaller(this._gemma);

  final GemmaService _gemma;
  static const _device = MethodChannel('com.ecobot.ecobot_app/device');

  @override
  Future<void> download(
    ModelEntry entry, {
    required String? token,
    required void Function(int percent) onProgress,
    required CancelToken cancelToken,
  }) async {
    await _gemma.initialise();
    await FlutterGemma.installModel(
          modelType: ModelType.gemma4,
          fileType: ModelFileType.litertlm,
        )
        .fromNetwork(entry.url, token: token, foreground: true)
        .withProgress(onProgress)
        .withCancelToken(cancelToken)
        .install();
  }

  @override
  Future<String?> pathOf(ModelEntry entry) async {
    final imported = await _importedFile(entry);
    if (await imported.exists()) return imported.path;
    await _gemma.initialise();
    final managed = File(await FlutterGemma.getModelPath(entry.fileName));
    return await managed.exists() ? managed.path : null;
  }

  /// Why both steps: `GemmaService.loadFromFile` registers every file through
  /// `fromFile`, which marks it external, and `uninstallModel` then keeps an
  /// external file on disk. Deleting it ourselves stops a 2.6 GB leak.
  @override
  Future<void> remove(ModelEntry entry) async {
    await _gemma.initialise();
    // uninstallModel throws a plain Exception for an unknown id; ask first.
    if (await FlutterGemma.isModelInstalled(entry.fileName)) {
      await FlutterGemma.uninstallModel(entry.fileName);
    }
    final path = await pathOf(entry);
    if (path != null) await File(path).delete();
  }

  @override
  Future<String> sha256Of(String path) => Isolate.run(() => _hashFile(path));

  /// Moves the file when the picker handed over its own cache copy (phones);
  /// copies it when the path is the user's own file (desktop pickers), so
  /// importing never takes a file away from where the user keeps it.
  @override
  Future<String> adopt(ModelEntry entry, String sourcePath) async {
    final target = await _importedFile(entry);
    await target.parent.create(recursive: true);
    final source = File(sourcePath);
    final temp = await getTemporaryDirectory();
    if (!ownsImportSource(sourcePath, temp.path)) {
      return (await source.copy(target.path)).path;
    }
    try {
      return (await source.rename(target.path)).path;
    } on FileSystemException {
      // Rename can't cross filesystems; copy, then remove the source.
      await source.copy(target.path);
      await source.delete();
      return target.path;
    }
  }

  @override
  Future<DeviceFacts> deviceFacts() async {
    if (Platform.isWindows) return _windowsFacts();
    final meminfo = await File('/proc/meminfo').readAsString();
    final freeBytes = await _device.invokeMethod<int>('freeBytes');
    return DeviceFacts(
      totalRamBytes: parseMemTotalBytes(meminfo),
      freeStorageBytes: freeBytes ?? 0,
    );
  }

  /// Windows has neither `/proc/meminfo` nor the Android device channel, so
  /// one PowerShell call reads total RAM and free space on the drive that
  /// holds app storage.
  ///
  /// - Fails: unreadable output gives 0 for that value, as Android does.
  Future<DeviceFacts> _windowsFacts() async {
    final support = await getApplicationSupportDirectory();
    final drive = support.path.substring(0, 1);
    final result = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      '(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory; '
          '(Get-PSDrive $drive).Free',
    ]);
    return parseWindowsFacts(result.stdout as String);
  }

  Future<File> _importedFile(ModelEntry entry) async {
    final support = await getApplicationSupportDirectory();
    return File('${support.path}/models/${entry.fileName}');
  }
}

/// Streams [path] through SHA-256; never holds the file in memory.
Future<String> _hashFile(String path) async {
  final digest = await sha256.bind(File(path).openRead()).first;
  return digest.toString();
}
