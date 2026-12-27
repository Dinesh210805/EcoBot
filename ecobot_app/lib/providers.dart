import 'dart:async';
import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/config/app_config.dart';
import 'package:ecobot_app/core/data/content_store.dart';
import 'package:ecobot_app/core/data/content_updater.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/data/lookup.dart';
import 'package:ecobot_app/core/data/pack_loader.dart';
import 'package:ecobot_app/core/db/app_database.dart';
import 'package:ecobot_app/core/ai/engine_settings.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/hf_token_store.dart';
import 'package:ecobot_app/core/ai/small_talk.dart';
import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/providers/openai_provider.dart';
import 'package:ecobot_app/core/ai/providers/gemini_provider.dart';
import 'package:ecobot_app/core/geo/location_service.dart';
import 'package:ecobot_app/core/guides/guide.dart';
import 'package:ecobot_app/core/guides/guide_chat.dart';
import 'package:ecobot_app/core/rag/retriever.dart';
import 'package:ecobot_app/core/services/connectivity_service.dart';
import 'package:ecobot_app/core/services/classification_service.dart';
import 'package:ecobot_app/core/services/history_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The look the user picked in Settings → Theme.
///
/// - Contract: starts at the theme it is constructed with (`main.dart` passes
///   the saved one, so the first frame is already right); [select] changes it
///   at once and saves it.
/// - Writes: prefs key [prefsKey], the enum name.
class AppThemeNotifier extends Notifier<AppTheme> {
  AppThemeNotifier([this._initial = AppTheme.black]);

  static const String prefsKey = 'app_theme';

  final AppTheme _initial;

  @override
  AppTheme build() => _initial;

  Future<void> select(AppTheme theme) async {
    state = theme;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, theme.name);
  }
}

final appThemeProvider = NotifierProvider<AppThemeNotifier, AppTheme>(
  AppThemeNotifier.new,
);

/// What the person tuned on the Engine screen.
///
/// - Contract: starts at the settings `main.dart` read; [change] applies them
///   to the engine at once and saves them. `main.dart` listens, and loads the
///   model again when they need it.
class EngineSettingsNotifier extends Notifier<EngineSettings> {
  EngineSettingsNotifier([this._initial]);

  final EngineSettings? _initial;

  @override
  EngineSettings build() => _initial ?? EngineSettings();

  Future<void> change(EngineSettings next) async {
    ref.read(gemmaServiceProvider).settings = next;
    state = next;
    await const EngineSettingsStore().save(next);
  }
}

final engineSettingsProvider =
    NotifierProvider<EngineSettingsNotifier, EngineSettings>(
      EngineSettingsNotifier.new,
    );

final connectivityServiceProvider = Provider<ConnectivityService>((ref) {
  final service = ConnectivityService();
  service.init();
  ref.onDispose(() => service.dispose());
  return service;
});

final locationServiceProvider = Provider<LocationService>((ref) {
  return LocationService();
});

/// The category the Nearby tab filters by; null shows every facility.
/// Scan's "Find a drop-off point" sets it before switching tabs.
final nearbyCategoryProvider = StateProvider<String?>((ref) => null);

/// The data pack in use. `main` sets it at start; a content update replaces it.
final contentPackProvider = StateProvider<Pack>((ref) => const {});

/// The how-to guides, for the Guides tab and the chat.
final guidesProvider = Provider<List<Guide>>((ref) {
  return guidesFromPack(ref.watch(contentPackProvider));
});

final smallTalkProvider = Provider<SmallTalk>((ref) {
  return SmallTalk(ref.watch(gemmaServiceProvider));
});

final guideChatProvider = Provider<GuideChat>((ref) {
  return GuideChat(ref.watch(gemmaServiceProvider));
});

/// Where a downloaded data pack is kept.
Future<ContentStore> openContentStore() async =>
    ContentStore(await getApplicationSupportDirectory());

/// Settings → "Check for new content".
///
/// - Writes: SQLite (through `PackLoader`), then the downloaded pack file.
final contentUpdateProvider = Provider<Future<ContentUpdate> Function()>((ref) {
  return () async {
    final updater = ContentUpdater(
      store: await openContentStore(),
      fetch: () async {
        final response =
            await Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 60),
              ),
            ).get<String>(
              AppConfig.contentUrl,
              options: Options(responseType: ResponseType.plain),
            );
        return response.data ?? '';
      },
      install: (pack) async {
        await PackLoader.ensureSeeded(await AppDatabase.database, pack);
        ref.read(contentPackProvider.notifier).state = pack;
        loadPassages(
          gemma: ref.read(gemmaServiceProvider),
          retriever: ref.read(retrieverProvider),
          pack: pack,
        );
        ref
          ..invalidate(lookupIndexProvider)
          ..invalidate(facilitiesProvider)
          ..invalidate(packVersionProvider);
      },
    );
    final installed = await AppDatabase.packVersion(await AppDatabase.database);
    return updater.run(installed ?? 0);
  };
});

/// The installed data pack version, for Settings → About.
final packVersionProvider = FutureProvider<int?>((ref) async {
  return AppDatabase.packVersion(await AppDatabase.database);
});

/// Every facility with its accepted categories, for the Nearby tab.
final facilitiesProvider = FutureProvider<List<Map<String, Object?>>>((ref) {
  return AppDatabase.facilities();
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
  final service = GemmaService(
    generationTimeout: generationTimeoutFor(Platform.operatingSystem),
  );
  ref.onDispose(service.unload);
  return service;
});

/// On-device retrieval over the pack's passages. Loaded by [loadPassages];
/// until then it returns no passages.
final retrieverProvider = Provider<Retriever>((ref) {
  return Retriever();
});

/// Installs the embedder and adds vectors to [retriever], for hybrid search.
///
/// - Contract: does nothing without a Hugging Face token: the embedder is a
///   gated download, so it could only fail. Call it after the model has
///   loaded: it uses the network and can take long, and BM25 needs none of it.
Future<void> addVectorSearch({
  required GemmaService gemma,
  required Retriever retriever,
  required HfTokenStore tokens,
}) async {
  if (await tokens.read() == null) return;
  if (await gemma.installEmbedder()) {
    await retriever.addVectors(gemma.embedTexts);
  }
}

/// Indexes the passages of [pack], and embeds them again when the embedder is
/// already up (after a content update).
void loadPassages({
  required GemmaService gemma,
  required Retriever retriever,
  required Pack pack,
}) {
  retriever.load(passagesFromPack(pack));
  if (gemma.isEmbedderReady) unawaited(retriever.addVectors(gemma.embedTexts));
}

final cloudClassifierProvider = Provider<CloudClassifier>((ref) {
  return CloudClassifier();
});

/// The user's corrections, in the app database.
final correctionStoreProvider = Provider<CorrectionStore>((ref) {
  return CorrectionStore(() => AppDatabase.database);
});

final classificationServiceProvider = Provider<ClassificationService>((ref) {
  return ClassificationService(
    lookup: () => ref.read(lookupIndexProvider.future),
    corrections: ref.watch(correctionStoreProvider),
    gemma: ref.watch(gemmaServiceProvider),
    retriever: ref.watch(retrieverProvider),
    cloudClassifier: ref.watch(cloudClassifierProvider),
    connectivity: ref.watch(connectivityServiceProvider),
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
  ];

  /// The key of the removed web-search provider. [migrateSecrets] deletes it
  /// wherever an older build left it; keep the cleanup, old installs still
  /// carry it.
  static const removedSecretKey = 'exa_api_key';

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
    await prefs.remove(removedSecretKey);
    await storage.delete(key: removedSecretKey);
  }

  /// - Writes: the keystore for [secretKeys], prefs for the rest.
  Future<void> save() async {
    const storage = FlutterSecureStorage();
    await storage.write(key: 'groq_api_key', value: groqApiKey);
    await storage.write(key: 'gemini_api_key', value: geminiApiKey);
    await storage.write(key: 'openai_api_key', value: openaiApiKey);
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
