import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ecobot_app/core/ai/model_catalog.dart';
import 'package:ecobot_app/core/ai/model_installer.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/model_state.dart';

const _contentA = 'aaaa';
const _contentB = 'bbbbbb';

String _sha(String text) => sha256.convert(utf8.encode(text)).toString();

/// Entry `a` (default) is on huggingface.co, entry `b` is not.
final _catalog = ModelCatalog.parse(
  jsonEncode([
    {
      'id': 'a',
      'name': 'A',
      'url': 'https://huggingface.co/org/a/resolve/main/a.litertlm',
      'sizeInBytes': _contentA.length,
      'sha256': _sha(_contentA),
      'minDeviceMemoryInGb': 6,
      'licenseUrl': 'https://huggingface.co/org/a',
      'isDefault': true,
    },
    {
      'id': 'b',
      'name': 'B',
      'url': 'https://example.com/b.litertlm',
      'sizeInBytes': _contentB.length,
      'sha256': _sha(_contentB),
      'minDeviceMemoryInGb': 8,
      'licenseUrl': 'https://example.com/b',
      'isDefault': false,
    },
  ]),
);
final _a = _catalog.byId('a')!;
final _b = _catalog.byId('b')!;

/// A [ModelInstaller] on a temp folder: one file per entry, named by id.
class FakeInstaller implements ModelInstaller {
  FakeInstaller(this.dir);

  final Directory dir;

  /// What [download] writes for each entry; defaults to the right bytes.
  final downloadContent = <String, String>{'a': _contentA, 'b': _contentB};
  Exception? downloadError;
  DeviceFacts facts = const DeviceFacts(
    totalRamBytes: 12000000000,
    freeStorageBytes: 1000000,
  );
  final downloads = <String>[];
  final tokens = <String?>[];
  int hashCalls = 0;

  File fileOf(ModelEntry entry) => File('${dir.path}/${entry.id}');

  @override
  Future<void> download(
    ModelEntry entry, {
    required String? token,
    required void Function(int percent) onProgress,
    required CancelToken cancelToken,
  }) async {
    downloads.add(entry.id);
    tokens.add(token);
    final error = downloadError;
    if (error != null) throw error;
    onProgress(50);
    await fileOf(entry).writeAsString(downloadContent[entry.id]!);
  }

  @override
  Future<String?> pathOf(ModelEntry entry) async =>
      await fileOf(entry).exists() ? fileOf(entry).path : null;

  @override
  Future<void> remove(ModelEntry entry) async {
    if (await fileOf(entry).exists()) await fileOf(entry).delete();
  }

  @override
  Future<String> sha256Of(String path) async {
    hashCalls++;
    return sha256.convert(await File(path).readAsBytes()).toString();
  }

  @override
  Future<String> adopt(ModelEntry entry, String sourcePath) async =>
      (await File(sourcePath).rename(fileOf(entry).path)).path;

  @override
  Future<DeviceFacts> deviceFacts() async => facts;
}

void main() {
  late Directory dir;
  late FakeInstaller installer;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('model_manager_test');
    installer = FakeInstaller(dir);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() => dir.delete(recursive: true));

  /// Builds the manager and waits for its start-up restore.
  Future<(ProviderContainer, ModelManager)> start() async {
    final container = ProviderContainer(
      overrides: [
        modelCatalogProvider.overrideWithValue(_catalog),
        modelInstallerProvider.overrideWithValue(installer),
      ],
    );
    addTearDown(container.dispose);
    container.read(modelManagerProvider);
    final manager = container.read(modelManagerProvider.notifier);
    await manager.restored;
    return (container, manager);
  }

  ModelState stateOf(ProviderContainer c) => c.read(modelManagerProvider);

  test('restart while downloading re-attaches', () async {
    SharedPreferences.setMockInitialValues({ModelManager.downloadingKey: 'a'});
    final (c, _) = await start();
    expect(installer.downloads, ['a']);
    expect(stateOf(c), isA<ModelReady>());
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ModelManager.downloadingKey), isNull);
  });

  test('restart with verified file is Ready without hashing', () async {
    await installer.fileOf(_a).writeAsString(_contentA);
    SharedPreferences.setMockInitialValues({
      ModelManager.activeIdKey: 'a',
      ModelManager.verifiedKey: 'a:4',
    });
    final (c, _) = await start();
    expect(stateOf(c), isA<ModelReady>());
    expect(installer.hashCalls, 0);
  });

  test('restart with wrong size removes the file', () async {
    await installer.fileOf(_a).writeAsString('aaa');
    final (c, _) = await start();
    expect(stateOf(c), isA<ModelFailed>());
    expect(installer.fileOf(_a).existsSync(), isFalse);
  });

  test('sha mismatch after download removes the file', () async {
    installer.downloadContent['a'] = 'abcd';
    final (c, manager) = await start();
    await manager.download(_a);
    final state = stateOf(c);
    expect(state, isA<ModelFailed>());
    expect((state as ModelFailed).message, contains('damaged'));
    expect(installer.fileOf(_a).existsSync(), isFalse);
  });

  test('401 gives NeedsToken', () async {
    installer.downloadError = const DownloadException(UnauthorizedError());
    final (c, manager) = await start();
    await manager.download(_a);
    expect(stateOf(c), isA<ModelNeedsToken>());
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ModelManager.downloadingKey), isNull);
  });

  test('403 gives NeedsToken', () async {
    installer.downloadError = const DownloadException(ForbiddenError());
    final (c, manager) = await start();
    await manager.download(_a);
    expect(stateOf(c), isA<ModelNeedsToken>());
  });

  test('cancel gives Absent', () async {
    installer.downloadError = DownloadCancelledException('cancelled', null);
    final (c, manager) = await start();
    await manager.download(_a);
    expect(stateOf(c), isA<ModelAbsent>());
  });

  test('low RAM warns but allows download', () async {
    installer.facts = const DeviceFacts(
      totalRamBytes: 4000000000,
      freeStorageBytes: 1000000,
    );
    final (c, manager) = await start();
    expect((stateOf(c) as ModelAbsent).lowMemory, isTrue);
    await manager.download(_a);
    expect(stateOf(c), isA<ModelReady>());
  });

  test('low storage refuses download', () async {
    // Needs 1.2 × 4 bytes = 5; has 4.
    installer.facts = const DeviceFacts(
      totalRamBytes: 12000000000,
      freeStorageBytes: 4,
    );
    final (c, manager) = await start();
    await manager.download(_a);
    expect(stateOf(c), isA<ModelFailed>());
    expect(installer.downloads, isEmpty);
  });

  test('token only sent to huggingface.co', () async {
    FlutterSecureStorage.setMockInitialValues({'hf_token': 'hf_secret'});
    final (_, manager) = await start();
    await manager.download(_a);
    await manager.download(_b);
    expect(installer.tokens, ['hf_secret', null]);
  });

  test('import matches by size and adopts', () async {
    final picked = File('${dir.path}/picked.litertlm')
      ..writeAsStringSync(_contentB);
    final (c, manager) = await start();
    await manager.importFile(picked.path);
    expect(stateOf(c), isA<ModelReady>());
    expect((stateOf(c) as ModelReady).entry.id, 'b');
    expect(picked.existsSync(), isFalse);
    expect(installer.fileOf(_b).existsSync(), isTrue);
  });

  test('import of unknown size leaves the file', () async {
    final picked = File('${dir.path}/picked.litertlm')
      ..writeAsStringSync('xyz');
    final (c, manager) = await start();
    await manager.importFile(picked.path);
    expect(stateOf(c), isA<ModelFailed>());
    expect(picked.existsSync(), isTrue);
  });

  test('import with the right size but wrong hash leaves the file', () async {
    final picked = File('${dir.path}/picked.litertlm')
      ..writeAsStringSync('cccccc');
    final (c, manager) = await start();
    await manager.importFile(picked.path);
    expect(stateOf(c), isA<ModelFailed>());
    expect(picked.existsSync(), isTrue);
    expect(installer.fileOf(_b).existsSync(), isFalse);
  });

  test('ready removes the other model', () async {
    await installer.fileOf(_b).writeAsString(_contentB);
    final (c, manager) = await start();
    await manager.download(_a);
    expect(stateOf(c), isA<ModelReady>());
    expect(installer.fileOf(_b).existsSync(), isFalse);
  });

  test('delete gives Absent', () async {
    final (c, manager) = await start();
    await manager.download(_a);
    await manager.delete();
    expect(stateOf(c), isA<ModelAbsent>());
    expect(installer.fileOf(_a).existsSync(), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(ModelManager.verifiedKey), isNull);
  });

  test('parseMemTotalBytes reads a real meminfo', () {
    const meminfo =
        'MemTotal:        7645412 kB\n'
        'MemFree:          312876 kB\n'
        'MemAvailable:    2954620 kB\n';
    expect(parseMemTotalBytes(meminfo), 7645412 * 1024);
    expect(parseMemTotalBytes('nothing here'), 0);
  });

  test('parseWindowsFacts reads the PowerShell output', () {
    final facts = parseWindowsFacts('16769581056\r\n68400000000\r\n');
    expect(facts.totalRamBytes, 16769581056);
    expect(facts.freeStorageBytes, 68400000000);
    final broken = parseWindowsFacts('Get-CimInstance : error');
    expect(broken.totalRamBytes, 0);
    expect(broken.freeStorageBytes, 0);
  });

  test('adopt moves only a copy the app owns, never the user\'s file', () {
    final temp = p.join('home', 'me', 'cache');
    expect(
      ownsImportSource(p.join(temp, 'file_picker', 'm.litertlm'), temp),
      isTrue,
      reason: 'the phone picker hands over a cache copy',
    );
    expect(
      ownsImportSource(p.join('home', 'me', 'models', 'm.litertlm'), temp),
      isFalse,
      reason: 'a desktop picker hands over the user\'s own file',
    );
  });
}
