import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ecobot_app/core/data/lookup.dart';
import 'package:ecobot_app/core/db/app_database.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/model_source.dart';
import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/providers/openai_provider.dart';
import 'package:ecobot_app/core/ai/providers/gemini_provider.dart';
import 'package:ecobot_app/core/ai/edge_model_service.dart';
import 'package:ecobot_app/core/geo/location_service.dart';
import 'package:ecobot_app/core/rag/knowledge_base.dart';
import 'package:ecobot_app/core/search/exa_search.dart';
import 'package:ecobot_app/core/services/connectivity_service.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/services/history_service.dart';
import 'package:ecobot_app/core/services/chat_service.dart';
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

final edgeModelServiceProvider = ChangeNotifierProvider<EdgeModelService>((
  ref,
) {
  // No ref.onDispose here: ChangeNotifierProvider already calls dispose() on
  // the notifier it holds. Adding a manual disposal made it a double-dispose,
  // which trips "A EdgeModelService was used after being disposed".
  return EdgeModelService();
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

/// On-device retrieval over the bundled knowledge base.
///
/// Depends on [gemmaServiceProvider] having been initialised first — the RAG
/// store needs the embedding backend registered before `addDocument` works.
/// [bootstrapOnDeviceAi] enforces that ordering.
final knowledgeBaseProvider = Provider<KnowledgeBase>((ref) {
  return KnowledgeBase();
});

/// Brings up the on-device stack: engine -> model (if present) -> RAG index.
///
/// Call once at startup and await it behind the splash screen. Returns whether
/// the generative model is live; retrieval and the rest of the cascade work
/// either way, so a `false` here degrades the app rather than breaking it.
/// Takes its collaborators explicitly rather than a `Ref`, because Riverpod's
/// `Ref` and `WidgetRef` are unrelated types and this needs calling from both
/// provider scope and widget scope.
Future<bool> bootstrapOnDeviceAi({
  required GemmaService gemma,
  required KnowledgeBase knowledgeBase,
  required EdgeModelService edgeModel,
  String huggingFaceToken = '',
}) async {
  await gemma.initialise(huggingFaceToken: huggingFaceToken);

  // Order matters: the embedder must be installed before the knowledge base is
  // seeded, or every addDocument call fails and the index ends up empty with
  // no error surfaced anywhere.
  if (await gemma.installEmbedder()) {
    await knowledgeBase.seed();
  }

  // The model source is a strategy: bundled-in-APK or downloaded. Both are
  // implemented; AppConfig.modelSource selects. See core/ai/model_source.dart.
  final source = await resolveModelSource(edgeModel);
  if (!await source.isAvailable()) return false;
  final path = await source.resolve();
  if (path == null || path.isEmpty) return false;
  return gemma.loadFromFile(path);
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
    knowledgeBase: ref.watch(knowledgeBaseProvider),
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

  /// Hugging Face access token.
  ///
  /// Required, not optional: EmbeddingGemma-300M is a **gated** repo, so the
  /// embedder download returns HTTP 401 without it and on-device retrieval
  /// never comes up. A read-only token from
  /// https://huggingface.co/settings/tokens is enough, after accepting the
  /// licence on the model page.
  String huggingFaceToken;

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
    this.huggingFaceToken = '',
    this.activeProvider = CloudProviderType.groq,
    this.groqModel = 'meta-llama/llama-3.3-70b-versatile',
    this.geminiModel = 'gemini-2.0-flash',
    this.temperature = 0.7,
    this.maxTokens = 1024,
    this.topP = 1.0,
  });

  Future<void> applyTo(CloudClassifier classifier) async {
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
    classifier.setProviderType(activeProvider);
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('groq_api_key', groqApiKey);
    await prefs.setString('gemini_api_key', geminiApiKey);
    await prefs.setString('openai_api_key', openaiApiKey);
    await prefs.setString('openai_base_url', openaiBaseUrl);
    await prefs.setString('openai_model', openaiModel);
    await prefs.setString('exa_api_key', exaApiKey);
    await prefs.setString('hf_token', huggingFaceToken);
    await prefs.setString('groq_model', groqModel);
    await prefs.setString('gemini_model', geminiModel);
    await prefs.setDouble('temperature', temperature);
    await prefs.setInt('max_tokens', maxTokens);
    await prefs.setDouble('top_p', topP);
    await prefs.setString('active_provider', activeProvider.name);
  }

  static Future<ApiConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    final providerName = prefs.getString('active_provider') ?? 'groq';

    return ApiConfig(
      groqApiKey: prefs.getString('groq_api_key') ?? '',
      geminiApiKey: prefs.getString('gemini_api_key') ?? '',
      openaiApiKey: prefs.getString('openai_api_key') ?? '',
      openaiBaseUrl:
          prefs.getString('openai_base_url') ?? 'https://api.openai.com/v1',
      openaiModel: prefs.getString('openai_model') ?? 'gpt-4o-mini',
      exaApiKey: prefs.getString('exa_api_key') ?? '',
      huggingFaceToken: prefs.getString('hf_token') ?? '',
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
