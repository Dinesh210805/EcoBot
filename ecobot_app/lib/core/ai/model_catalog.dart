import 'dart:convert';

/// One on-device model the app may install, as listed in `assets/models.json`.
///
/// - Contract: immutable; [sha256] is 64 lowercase-or-uppercase hex characters
///   and [url] is https (checked by [ModelCatalog.parse]).
/// - Change together: `assets/models.json`. Field names follow Edge Gallery's
///   `model_allowlists/*.json` for the fields used here.
class ModelEntry {
  const ModelEntry({
    required this.id,
    required this.name,
    required this.url,
    required this.sizeInBytes,
    required this.sha256,
    required this.minDeviceMemoryInGb,
    required this.licenseUrl,
    required this.isDefault,
  });

  final String id;
  final String name;
  final String url;
  final int sizeInBytes;
  final String sha256;
  final int minDeviceMemoryInGb;
  final String licenseUrl;
  final bool isDefault;

  /// The file's basename, e.g. `gemma-4-E2B-it.litertlm`.
  String get fileName => Uri.parse(url).pathSegments.last;

  /// Whether a phone with [totalRamBytes] has less RAM than this model asks
  /// for. The user is warned, not blocked.
  ///
  /// Why decimal GB: a phone sold as "6 GB" reports about 5.6 GiB in
  /// `MemTotal` (the kernel reserves some), which is about 6.0e9 bytes.
  bool isLowMemory(int totalRamBytes) =>
      totalRamBytes < minDeviceMemoryInGb * 1000000000;
}

/// The model allowlist: which models exist, their sizes and pinned hashes.
///
/// - Contract: [parse] returns a catalog with unique ids, unique sizes and
///   exactly one default, or throws [FormatException] naming the bad entry.
/// - Why unique sizes: importing a file picked on the phone finds its entry by
///   size before hashing it ([bySize]).
class ModelCatalog {
  ModelCatalog._(this.entries);

  final List<ModelEntry> entries;

  static final _hex64 = RegExp(r'^[0-9a-fA-F]{64}$');

  static ModelCatalog parse(String json) {
    final raw = jsonDecode(json);
    if (raw is! List) {
      throw const FormatException('models.json must be a JSON list');
    }
    final entries = List<ModelEntry>.unmodifiable(raw.map(_parseEntry));
    _checkUnique(entries.map((e) => e.id), 'id');
    _checkUnique(entries.map((e) => '${e.sizeInBytes}'), 'sizeInBytes');
    final defaults = entries.where((e) => e.isDefault).length;
    if (defaults != 1) {
      throw FormatException('models.json needs one default, has $defaults');
    }
    return ModelCatalog._(entries);
  }

  ModelEntry get defaultEntry => entries.firstWhere((e) => e.isDefault);

  ModelEntry? byId(String? id) => _firstWhere((e) => e.id == id);

  ModelEntry? bySize(int bytes) => _firstWhere((e) => e.sizeInBytes == bytes);

  ModelEntry? _firstWhere(bool Function(ModelEntry) test) {
    for (final entry in entries) {
      if (test(entry)) return entry;
    }
    return null;
  }

  static ModelEntry _parseEntry(dynamic raw) {
    if (raw is! Map<String, dynamic>) {
      throw FormatException('models.json entry is not an object: $raw');
    }
    final id = raw['id'];
    T field<T>(String name) {
      final value = raw[name];
      if (value is! T) {
        throw FormatException('models.json entry "$id": bad or missing $name');
      }
      return value;
    }

    final entry = ModelEntry(
      id: field<String>('id'),
      name: field<String>('name'),
      url: field<String>('url'),
      sizeInBytes: field<int>('sizeInBytes'),
      sha256: field<String>('sha256'),
      minDeviceMemoryInGb: field<int>('minDeviceMemoryInGb'),
      licenseUrl: field<String>('licenseUrl'),
      isDefault: field<bool>('isDefault'),
    );
    if (!entry.url.startsWith('https://')) {
      throw FormatException('models.json entry "$id": url must be https');
    }
    if (!_hex64.hasMatch(entry.sha256)) {
      throw FormatException('models.json entry "$id": sha256 is not 64 hex');
    }
    if (entry.sizeInBytes <= 0) {
      throw FormatException('models.json entry "$id": sizeInBytes must be > 0');
    }
    return entry;
  }

  static void _checkUnique(Iterable<String> values, String field) {
    final seen = <String>{};
    for (final value in values) {
      if (!seen.add(value)) {
        throw FormatException('models.json: duplicate $field $value');
      }
    }
  }
}
