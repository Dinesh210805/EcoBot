import 'package:flutter/foundation.dart';

import 'package:ecobot_app/core/data/content_store.dart';

enum ContentUpdate { updated, upToDate, failed }

/// Fetches newer guides, items and places without an app update.
///
/// - Contract: runs only when the user taps "Check for new content", and sends
///   nothing about them: it reads one public file. A pack that is not newer,
///   not readable by this app ([checkedPackVersion]) or not installable changes
///   nothing, so the phone keeps the last good content.
/// - Fails: every failure is [ContentUpdate.failed]; it never throws.
class ContentUpdater {
  const ContentUpdater({
    required this.fetch,
    required this.install,
    required this.store,
  });

  /// Downloads the published pack as text.
  final Future<String> Function() fetch;

  /// Puts a pack to use (database, search index, guides); throws when it can't.
  final Future<void> Function(Pack pack) install;
  final ContentStore store;

  Future<ContentUpdate> run(int installedVersion) async {
    try {
      final json = await fetch();
      final pack = await decodePack(json);
      final version = checkedPackVersion(pack);
      if (version == null) return ContentUpdate.failed;
      if (version <= installedVersion) return ContentUpdate.upToDate;
      // Installed first: a pack the database refuses must not be saved, or
      // the next launch would try it again.
      await install(pack);
      await store.save(json);
      return ContentUpdate.updated;
    } on Object catch (error) {
      debugPrint('[ContentUpdater] $error');
      return ContentUpdate.failed;
    }
  }
}
