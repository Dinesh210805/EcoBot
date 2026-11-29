import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ecobot_app/core/config/app_config.dart';

enum EdgeModelStatus {
  notDownloaded,
  downloading,
  downloaded,
  loading,
  loaded,
  error,
}

class DiscoveredModel {
  final String path;
  final String fileName;
  final int sizeBytes;

  String get sizeFormatted {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024)
      return '${(sizeBytes / 1024).toStringAsFixed(0)} KB';
    if (sizeBytes < 1024 * 1024 * 1024) {
      return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(sizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  DiscoveredModel({required this.path, int? sizeBytes})
    : fileName = path.split(RegExp(r'[/\\]')).last,
      sizeBytes = sizeBytes ?? 0;
}

class EdgeModelService extends ChangeNotifier {
  static const _channel = MethodChannel('com.ecobot.ecobot_app/litertlm');

  EdgeModelStatus _status = EdgeModelStatus.notDownloaded;
  String? _modelPath;
  double _downloadProgress = 0.0;
  String? _errorMessage;
  CancelToken? _cancelToken;

  EdgeModelStatus get status => _status;
  double get downloadProgress => _downloadProgress;
  String? get errorMessage => _errorMessage;
  bool get isAvailable => _status == EdgeModelStatus.loaded;
  String? get modelPath => _modelPath;

  String get _modelFileName => AppConfig.edgeModelFileName;
  String get _modelUrl => AppConfig.edgeModelUrl;

  Future<String> get _modelsDir async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/models');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  Future<bool> isModelDownloaded() async {
    final dir = await _modelsDir;
    return File('$dir/$_modelFileName').exists();
  }

  Future<void> downloadModel({
    void Function(double progress)? onProgress,
  }) async {
    _status = EdgeModelStatus.downloading;
    _downloadProgress = 0.0;
    _errorMessage = null;
    _cancelToken = CancelToken();
    notifyListeners();

    try {
      final dir = await _modelsDir;
      final filePath = '$dir/$_modelFileName';
      final dio = Dio();

      await dio.download(
        _modelUrl,
        filePath,
        cancelToken: _cancelToken,
        onReceiveProgress: (received, total) {
          if (total > 0) {
            _downloadProgress = received / total;
            onProgress?.call(_downloadProgress);
            notifyListeners();
          }
        },
      );

      _modelPath = filePath;
      _status = EdgeModelStatus.downloaded;
      _downloadProgress = 1.0;
      notifyListeners();
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) {
        _status = EdgeModelStatus.notDownloaded;
      } else {
        _status = EdgeModelStatus.error;
        _errorMessage = e.toString();
      }
      notifyListeners();
      rethrow;
    } finally {
      _cancelToken = null;
    }
  }

  void cancelDownload() {
    _cancelToken?.cancel();
    _cancelToken = null;
  }

  Future<void> useExternalModel(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      throw StateError('File not found at: $path');
    }
    _modelPath = path;
    _status = EdgeModelStatus.downloaded;
    _downloadProgress = 1.0;
    _errorMessage = null;
    notifyListeners();
  }

  static Future<List<DiscoveredModel>> scanForModels() async {
    final found = <String, DiscoveredModel>{};

    final dirs = [
      '/storage/emulated/0/Download',
      '/sdcard/Download',
      '/storage/emulated/0/Downloads',
      '/sdcard/Downloads',
      '/storage/emulated/0/models',
      '/sdcard/models',
      '/storage/emulated/0/ai_models',
      '/sdcard/ai_models',
      '/storage/emulated/0/.litert-lm/models',
      '/sdcard/.litert-lm/models',
      '/storage/emulated/0/Android/data/com.google.ai.edge.gallery/files',
      '/sdcard/Android/data/com.google.ai.edge.gallery/files',
    ];

    for (final dirPath in dirs) {
      final dir = Directory(dirPath);
      if (!await dir.exists()) continue;
      try {
        await for (final entity in dir.list(
          recursive: true,
          followLinks: false,
        )) {
          final name = entity.path.toLowerCase();
          if (entity is File &&
              (name.endsWith('.gguf') || name.endsWith('.litertlm'))) {
            final stat = await entity.stat();
            found.putIfAbsent(
              entity.path,
              () => DiscoveredModel(path: entity.path, sizeBytes: stat.size),
            );
          }
        }
      } catch (_) {}
    }

    return found.values.toList()
      ..sort((a, b) => a.fileName.compareTo(b.fileName));
  }

  Future<void> loadModel() async {
    if (_status == EdgeModelStatus.notDownloaded) {
      final dir = await _modelsDir;
      final path = '$dir/$_modelFileName';
      if (!await File(path).exists()) {
        throw StateError('Model not downloaded');
      }
      _modelPath = path;
    }

    if (_modelPath == null) {
      throw StateError('Model path unknown');
    }

    _status = EdgeModelStatus.loading;
    _errorMessage = null;
    notifyListeners();

    try {
      if (Platform.isAndroid) {
        await _channel.invokeMethod('loadModel', {'path': _modelPath});
      }
      _status = EdgeModelStatus.loaded;
      notifyListeners();
    } catch (e) {
      _status = EdgeModelStatus.error;
      _errorMessage = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<String> runInference(String prompt) async {
    if (_status != EdgeModelStatus.loaded) {
      throw StateError('Model not loaded');
    }
    if (Platform.isAndroid) {
      final result = await _channel.invokeMethod<String>('runInference', {
        'prompt': prompt,
      });
      return result ?? '';
    }
    throw UnimplementedError('LiteRT-LM is only available on Android');
  }

  Future<void> unloadModel() async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('unloadModel');
      } catch (_) {}
    }
    _status = EdgeModelStatus.downloaded;
    notifyListeners();
  }

  Future<void> deleteModel() async {
    await unloadModel();
    if (_modelPath != null) {
      final file = File(_modelPath!);
      if (await file.exists()) {
        await file.delete();
      }
    }
    _modelPath = null;
    _status = EdgeModelStatus.notDownloaded;
    _downloadProgress = 0.0;
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    // `unloadModel` is async and ends in `notifyListeners()`. Calling it here
    // let that notification land after `super.dispose()`, tripping
    // "A EdgeModelService was used after being disposed". Release the native
    // handle directly and mutate state without notifying — nobody is listening
    // to an object that is going away.
    if (Platform.isAndroid) {
      _channel.invokeMethod('unloadModel').catchError((_) => null);
    }
    _status = EdgeModelStatus.downloaded;
    super.dispose();
  }
}
