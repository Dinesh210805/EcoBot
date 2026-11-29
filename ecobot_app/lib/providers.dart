import 'dart:async';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ecobot_app/core/data/lookup.dart';
import 'package:ecobot_app/core/db/app_database.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/providers/openai_provider.dart';
import 'package:ecobot_app/core/ai/providers/gemini_provider.dart';
import 'package:ecobot_app/core/geo/location_service.dart';
import 'package:ecobot_app/core/rag/retriever.dart';
import 'package:ecobot_app/core/search/exa_search.dart';
import 'package:ecobot_app/core/services/connectivity_service.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/services/history_service.dart';
import 'package:ecobot_app/core/services/chat_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

final connectivityServiceProvider = Provider<ConnectivityService>((ref) {
  final service = ConnectivityService();
  service.init();
  ref.onDispose(() => service.dispose());
  return service;
});

final locationServiceProvider = Provider<LocationService>((ref) {
  return LocationService();
});

/// The data pack index, loaded once after `main` has seeded the database.
final lookupIndexProvider = FutureProvider<LookupIndex>((ref) async {
  return LookupIndex.load(await AppDatabase.database);
});

/// Owns the on-device Gemma 4 runtime for the whole app.
///
/// One instance only: the LiteRT-LM engine holds the model weights and a KV
/// cache in native memory, so a second instance would double a ~2.5 GB
/// footprint and get the app OOM-killed on a mid-range phone.
final gemmaServiceProvider = Provider<GemmaService>((ref) {
  final service = GemmaService();
  ref.onDispose(service.unload);
  return service;
});

/// On-device retrieval over the pack's passages. Loaded by
/// [bootstrapOnDeviceAi]; until then it returns no passages.
final retrieverProvider = Provider<Retriever>((ref) {
  return Retriever();
});

/// Loads the passage index, then brings up the engine and the embedder.

/// - Contract: returns whether the embedder is installed. BM25 is loaded
///   first and needs no engine, so passages are available even when the
///   embedder download fails (vectors are added in P3.2b). The generative
///   model is not loaded here: `main.dart` loads it when `ModelManager`
///   reports `ModelReady`.
/// - Reads: `assets/pack/pack.json`, the same file `PackLoader` seeds from.
/// - Takes its collaborators explicitly rather than a `Ref`, because
///   Riverpod's `Ref` and `WidgetRef` are unrelated types.
Future<bool> bootstrapOnDeviceAi({
  required GemmaService gemma,
  required Retriever retriever,
}) async {
  retriever.load(
    passagesFromPack(await rootBundle.loadString('assets/pack/pack.json')),
  );
  await gemma.initialise();
  if (!await gemma.installEmbedder()) return false;
  // Vectors take a while on a phone. The model load must not wait for them.
  unawaited(retriever.addVectors(gemma.embedTexts));
  return true;
}

final cloudClassifierProvider = Provider<CloudClassifier>((ref) {
  return CloudClassifier();
});

final exaSearchProvider = Provider<ExaSearch>((ref) {
  final apiKey = ref.watch(apiConfigProvider).exaApiKey;
  return ExaSearch(apiKey: apiKey);
});

final classificationServiceProvider = Provider<ClassificationService>((ref) {
  return ClassificationService(
    lookup: () => ref.read(lookupIndexProvider.future),
    gemma: ref.watch(gemmaServiceProvider),
    retriever: ref.watch(retrieverProvider),
    cloudClassifier: ref.watch(cloudClassifierProvider),
    exaSearch: ref.watch(exaSearchProvider),
    connectivity: ref.watch(connectivityServiceProvider),
    // Web search stays opt-in: it needs a key, spends a quota, sends the
    // query off-device and breaks the offline guarantee — for an answer the
    // on-device model plus a clarifying question usually beats.
    allowWebFallback: ref.watch(apiConfigProvider).exaApiKey.isNotEmpty,
  );
});

final historyServiceProvider = Provider<HistoryService>((ref) {
  return HistoryService();
});

final apiConfigProvider = Provider<ApiConfig>((ref) {
  return ApiConfig();
});

class ApiConfig {
  String groqApiKey;
  String geminiApiKey;
  String openaiApiKey;
  String openaiBaseUrl;
  String openaiModel;
  String exaApiKey;

  CloudProviderType activeProvider;
  String groqModel;
  String geminiModel;
  double temperature;
  int maxTokens;
  double topP;

  ApiConfig({
    this.groqApiKey = '',
    this.geminiApiKey = '',
    this.openaiApiKey = '',
    this.openaiBaseUrl = 'https://api.openai.com/v1',
    this.openaiModel = 'gpt-4o-mini',
    this.exaApiKey = '',
    this.activeProvider = CloudProviderType.groq,
    this.groqModel = 'meta-llama/llama-3.3-70b-versatile',
    this.geminiModel = 'gemini-2.0-flash',
    this.temperature = 0.7,
    this.maxTokens = 1024,
    this.topP = 1.0,
  });

  /// The key the active provider needs; empty means "not set up".
  String get _activeKey => switch (activeProvider) {
    CloudProviderType.groq => groqApiKey,
    CloudProviderType.gemini => geminiApiKey,
    CloudProviderType.openai ||
    CloudProviderType.openrouter ||
    CloudProviderType.together ||
    CloudProviderType.custom => openaiApiKey,
  };

  /// Points [classifier] at the active provider.
  ///
  /// - Contract: with no key for the active provider, no client is built and
  ///   the classifier has no provider, so nothing leaves the phone (F11).
  Future<void> applyTo(CloudClassifier classifier) async {
    classifier.setProviderType(activeProvider);
    if (_activeKey.isEmpty) {
      classifier.clearProvider();
      return;
    }
    switch (activeProvider) {
      case CloudProviderType.groq:
        classifier.setProvider(
          GroqProvider(
            apiKey: groqApiKey,
            model: groqModel,
            temperature: temperature,
            maxTokens: maxTokens,
            topP: topP,
          ),
        );
        break;
      case CloudProviderType.gemini:
        classifier.setProvider(
          GeminiProvider(
            apiKey: geminiApiKey,
            model: geminiModel,
            temperature: temperature,
            maxTokens: maxTokens,
            topP: topP,
          ),
        );
        break;
      case CloudProviderType.openai:
        classifier.setProvider(
          OpenAIProvider(
            baseUrl: openaiBaseUrl,
            apiKey: openaiApiKey,
            model: openaiModel,
            temperature: temperature,
            maxTokens: maxTokens,
            topP: topP,
          ),
        );
        break;
      case CloudProviderType.openrouter:
        classifier.setProvider(
          OpenRouterProvider(
            apiKey: openaiApiKey,
            temperature: temperature,
            maxTokens: maxTokens,
            topP: topP,
          ),
        );
        break;
      case CloudProviderType.together:
        classifier.setProvider(
          TogetherProvider(
            apiKey: openaiApiKey,
            temperature: temperature,
            maxTokens: maxTokens,
            topP: topP,
          ),
        );
        break;
      case CloudProviderType.custom:
        classifier.setProvider(
          OpenAIProvider(
            baseUrl: openaiBaseUrl,
            apiKey: openaiApiKey,
            model: openaiModel,
            temperature: temperature,
            maxTokens: maxTokens,
            topP: topP,
          ),
        );
        break;
    }
  }

  /// Prefs keys of the secrets, which live in the keystore under the same
  /// names. Everything else ApiConfig saves is not secret and stays in prefs.
  static const secretKeys = [
    'groq_api_key',
    'gemini_api_key',
    'openai_api_key',
    'exa_api_key',
  ];

  /// Moves secrets that older builds wrote to plain prefs into the keystore.
  ///
  /// - Contract: idempotent; a key already moved is not in prefs any more,
  ///   so a later run never overwrites a newer keystore value.
  static Future<void> migrateSecrets(
    SharedPreferences prefs,
    FlutterSecureStorage storage,
  ) async {
    for (final key in secretKeys) {
      final old = prefs.getString(key);
      if (old == null) continue;
      if (old.isNotEmpty) await storage.write(key: key, value: old);
      await prefs.remove(key);
    }
  }

  /// - Writes: the keystore for [secretKeys], prefs for the rest.
  Future<void> save() async {
    const storage = FlutterSecureStorage();
    await storage.write(key: 'groq_api_key', value: groqApiKey);
    await storage.write(key: 'gemini_api_key', value: geminiApiKey);
    await storage.write(key: 'openai_api_key', value: openaiApiKey);
    await storage.write(key: 'exa_api_key', value: exaApiKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('openai_base_url', openaiBaseUrl);
    await prefs.setString('openai_model', openaiModel);
    await prefs.setString('groq_model', groqModel);
    await prefs.setString('gemini_model', geminiModel);
    await prefs.setDouble('temperature', temperature);
    await prefs.setInt('max_tokens', maxTokens);
    await prefs.setDouble('top_p', topP);
    await prefs.setString('active_provider', activeProvider.name);
  }

  static Future<ApiConfig> load() async {
    const storage = FlutterSecureStorage();
    final prefs = await SharedPreferences.getInstance();
    await migrateSecrets(prefs, storage);
    Future<String> secret(String key) async =>
        await storage.read(key: key) ?? '';
    final providerName = prefs.getString('active_provider') ?? 'groq';

    return ApiConfig(
      groqApiKey: await secret('groq_api_key'),
      geminiApiKey: await secret('gemini_api_key'),
      openaiApiKey: await secret('openai_api_key'),
      openaiBaseUrl:
          prefs.getString('openai_base_url') ?? 'https://api.openai.com/v1',
      openaiModel: prefs.getString('openai_model') ?? 'gpt-4o-mini',
      exaApiKey: await secret('exa_api_key'),
      groqModel:
          prefs.getString('groq_model') ?? 'meta-llama/llama-3.3-70b-versatile',
      geminiModel: prefs.getString('gemini_model') ?? 'gemini-2.0-flash',
      temperature: prefs.getDouble('temperature') ?? 0.7,
      maxTokens: prefs.getInt('max_tokens') ?? 1024,
      topP: prefs.getDouble('top_p') ?? 1.0,
      activeProvider: CloudProviderType.values.firstWhere(
        (e) => e.name == providerName,
        orElse: () => CloudProviderType.groq,
      ),
    );
  }
}

final chatServiceProvider = Provider<ChatService>((ref) {
  return ChatService(cloudClassifier: ref.watch(cloudClassifierProvider));
});
