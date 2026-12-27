import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart';

import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/guides/guide.dart';

/// A decoded data pack (`scripts/build_pack.py` defines its shape).
typedef Pack = Map<String, dynamic>;

/// The pack shape this app reads. Equals `FORMAT` in `scripts/build_pack.py`.
const int packFormat = 2;

/// Decodes a pack off the UI thread; it is about 3 MB.
Future<Pack> decodePack(String json) =>
    Isolate.run(() => jsonDecode(json) as Pack);

/// The version of [pack] when this app can use it, else null.
///
/// - Contract: checks what a broken or foreign file could get wrong before it
///   reaches the database: the format, that no part is empty, that every item
///   has a known category, and that every guide parses. `PackLoader` checks the
///   links between rows.
int? checkedPackVersion(Pack pack) {
  try {
    if (pack['format'] != packFormat) return null;
    for (final part in [
      'items',
      'aliases',
      'keywords',
      'documents',
      'guides',
      'facilities',
    ]) {
      if ((pack[part] as List).isEmpty) return null;
    }
    for (final item in pack['items'] as List) {
      if (!PromptContract.binTable.containsKey(item['category'])) return null;
    }
    guidesFromPack(pack);
    return pack['version'] as int;
  } on Object catch (error) {
    // A wrong type anywhere is a TypeError, not an Exception: same answer.
    debugPrint('[ContentStore] pack refused: $error');
    return null;
  }
}

/// Picks the data pack to use: the bundled one, or a newer downloaded one.
///
/// - Contract: [newest] always returns a usable pack, because the bundled one
///   ships with the app. A missing, broken or older download is ignored, so an
///   app update with newer content wins over an old download.
/// - Reads/Writes: `content_pack.json` in [folder].
class ContentStore {
  const ContentStore(this.folder);

  final Directory folder;

  File get _file => File(join(folder.path, 'content_pack.json'));

  Future<Pack> newest(String bundledJson) async {
    final bundled = await decodePack(bundledJson);
    final downloaded = await _read();
    if (downloaded == null) return bundled;
    final version = checkedPackVersion(downloaded);
    if (version == null || version <= (bundled['version'] as int)) {
      return bundled;
    }
    return downloaded;
  }

  Future<Pack?> _read() async {
    if (!_file.existsSync()) return null;
    try {
      return await decodePack(await _file.readAsString());
    } on Object catch (error) {
      debugPrint('[ContentStore] download unreadable, ignored: $error');
      return null;
    }
  }

  /// Saves [json]. Renamed into place, so a crash never leaves half a file.
  Future<void> save(String json) async {
    final part = File('${_file.path}.part');
    await part.writeAsString(json, flush: true);
    await part.rename(_file.path);
  }
}
