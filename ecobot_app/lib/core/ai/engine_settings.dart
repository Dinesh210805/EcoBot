import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which chip to ask for; [auto] lets the runtime try the GPU, then the CPU.
enum EngineBackend { auto, gpu, cpu }

/// How the next word is picked.
typedef Sampling = ({double temperature, int topK, double topP});

/// Always the likeliest word, so the same question gets the same answer.
///
/// - Why not temperature 0: the runtime always samples; one candidate
///   (`topK` 1) is what makes it fixed. These are the benchmark's values.
const Sampling greedySampling = (temperature: 0.8, topK: 1, topP: 0.95);

/// What a person can tune on the Engine screen.
///
/// - Contract: immutable; the constructor keeps every value in range, so a
///   hand-edited or old saved value can't reach the engine.
/// - Contract: [talkSampling] is for how-to answers and small talk only. Bin
///   answers always use [greedySampling], so tuning can't move an item to
///   another bin by chance.
@immutable
class EngineSettings {
  EngineSettings({
    this.backend = EngineBackend.auto,
    this.speculative,
    int contextTokens = 2048,
    int notes = 3,
    double temperature = 0,
    int topK = 40,
    double topP = 0.95,
  }) : contextTokens = contextTokens >= 4096 ? 4096 : 2048,
       notes = notes.clamp(0, 5),
       temperature = temperature.clamp(0, 1).toDouble(),
       topK = topK.clamp(1, 64),
       topP = topP.clamp(0.1, 1).toDouble();

  final EngineBackend backend;

  /// Speculative decoding: on, off, or null for the model file's default.
  final bool? speculative;

  /// Room for the prompt and the answer together: 2048 or 4096.
  final int contextTokens;

  /// How many notes the model reads before a bin answer.
  final int notes;

  /// 0 means [greedySampling].
  final double temperature;
  final int topK;
  final double topP;

  Sampling get talkSampling => temperature == 0
      ? greedySampling
      : (temperature: temperature, topK: topK, topP: topP);

  /// Whether going from this to [next] needs the model loaded again.
  bool reloadsFor(EngineSettings next) =>
      backend != next.backend ||
      speculative != next.speculative ||
      contextTokens != next.contextTokens;

  EngineSettings copyWith({
    EngineBackend? backend,
    bool? Function()? speculative,
    int? contextTokens,
    int? notes,
    double? temperature,
    int? topK,
    double? topP,
  }) => EngineSettings(
    backend: backend ?? this.backend,
    speculative: speculative == null ? this.speculative : speculative(),
    contextTokens: contextTokens ?? this.contextTokens,
    notes: notes ?? this.notes,
    temperature: temperature ?? this.temperature,
    topK: topK ?? this.topK,
    topP: topP ?? this.topP,
  );

  String toJson() => jsonEncode({
    'backend': backend.name,
    'speculative': speculative,
    'contextTokens': contextTokens,
    'notes': notes,
    'temperature': temperature,
    'topK': topK,
    'topP': topP,
  });

  /// The settings in [source]; the defaults when it is null or unreadable.
  static EngineSettings fromJson(String? source) {
    if (source == null) return EngineSettings();
    try {
      final map = jsonDecode(source) as Map<String, dynamic>;
      final base = EngineSettings();
      return EngineSettings(
        backend:
            EngineBackend.values.asNameMap()[map['backend']] ?? base.backend,
        speculative: map['speculative'] as bool?,
        contextTokens: (map['contextTokens'] as num? ?? 2048).toInt(),
        notes: (map['notes'] as num? ?? base.notes).toInt(),
        temperature: (map['temperature'] as num? ?? 0).toDouble(),
        topK: (map['topK'] as num? ?? base.topK).toInt(),
        topP: (map['topP'] as num? ?? base.topP).toDouble(),
      );
    } on Object catch (error) {
      // TypeError is an Error: a saved value of the wrong type lands here.
      debugPrint('[EngineSettings] saved settings unreadable: $error');
      return EngineSettings();
    }
  }
}

/// Keeps [EngineSettings] and undoes settings that crash the app.
///
/// - Reads/Writes: prefs keys [_settingsKey] and [_loadingKey].
/// - Why the marker: a bad engine setting can crash the process inside native
///   code, where nothing can be caught, and would do so at every start. A load
///   with changed settings is marked before and unmarked after; a mark still
///   there at the next start means it never came back.
class EngineSettingsStore {
  const EngineSettingsStore();

  static const _settingsKey = 'engine_settings';
  static const _loadingKey = 'engine_loading';

  Future<EngineSettings> read() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_loadingKey) ?? false) {
      await prefs.remove(_loadingKey);
      await prefs.remove(_settingsKey);
      debugPrint('[EngineSettings] last load never finished; using defaults');
      return EngineSettings();
    }
    return EngineSettings.fromJson(prefs.getString(_settingsKey));
  }

  Future<void> save(EngineSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, settings.toJson());
  }

  /// Runs [load], marked when [settings] differ from the defaults.
  Future<T> guarded<T>(
    EngineSettings settings,
    Future<T> Function() load,
  ) async {
    if (!settings.reloadsFor(EngineSettings())) return load();
    final SharedPreferences prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_loadingKey, true);
    } on Exception catch (error) {
      debugPrint('[EngineSettings] no crash marker: $error');
      return load();
    }
    try {
      return await load();
    } finally {
      await prefs.remove(_loadingKey);
    }
  }
}
