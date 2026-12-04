import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/app_shell.dart';
import 'package:ecobot_app/core/ai/hf_token_store.dart';
import 'package:ecobot_app/core/ai/model_catalog.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/core/data/pack_loader.dart';
import 'package:ecobot_app/core/db/app_database.dart';
import 'package:ecobot_app/features/onboarding/onboarding_screen.dart';
import 'package:ecobot_app/features/onboarding/setup_screen.dart';
import 'package:ecobot_app/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _loadDataPack();

  final prefs = await SharedPreferences.getInstance();
  await const HfTokenStore().migrateFromPrefs(prefs);
  final apiConfig = await ApiConfig.load();
  final setupComplete = prefs.getBool('setup_complete') ?? false;
  final catalog = ModelCatalog.parse(
    await rootBundle.loadString('assets/models.json'),
  );

  runApp(
    ProviderScope(
      overrides: [
        apiConfigProvider.overrideWithValue(apiConfig),
        modelCatalogProvider.overrideWithValue(catalog),
      ],
      child: EcoBotApp(apiConfig: apiConfig, setupComplete: setupComplete),
    ),
  );
}

/// Re-seeds SQLite from the bundled pack when its version changed.
///
/// - Fails: logs and continues; the old rows stay (see `PackLoader`) and the
///   cascade still has the model and the clarifying question.
Future<void> _loadDataPack() async {
  try {
    final seeded = await PackLoader.ensureSeeded(
      await AppDatabase.database,
      await rootBundle.loadString('assets/pack/pack.json'),
    );
    if (seeded != null) debugPrint('Data pack v$seeded loaded');
  } on Exception catch (error) {
    debugPrint('Data pack not loaded: $error');
  }
}

class EcoBotApp extends ConsumerStatefulWidget {
  final ApiConfig apiConfig;
  final bool setupComplete;
  const EcoBotApp({
    super.key,
    required this.apiConfig,
    required this.setupComplete,
  });

  @override
  ConsumerState<EcoBotApp> createState() => _EcoBotAppState();
}

class _EcoBotAppState extends ConsumerState<EcoBotApp> {
  late final bool _firstLaunch;

  /// Passage index, engine and embedder. The model loads after it, so a
  /// 2.6 GB load never runs alongside first-run embedding.
  late final Future<bool> _bootstrap;

  @override
  void initState() {
    super.initState();
    _firstLaunch = !widget.setupComplete;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.apiConfig.applyTo(ref.read(cloudClassifierProvider));

      // Bring up the engine, EmbeddingGemma and the RAG index in the
      // background. Not awaited: first-run embedding takes a few seconds and
      // the UI must stay interactive. A failure leaves the pack lookup working.
      _bootstrap =
          bootstrapOnDeviceAi(
            gemma: ref.read(gemmaServiceProvider),
            retriever: ref.read(retrieverProvider),
          ).catchError((Object error) {
            debugPrint('[EcoBot] on-device bootstrap failed: $error');
            return false;
          });
      unawaited(
        _bootstrap.then((ready) => debugPrint('[EcoBot] retrieval: $ready')),
      );

      // The generative model follows ModelManager: load on Ready, unload when
      // it leaves Ready (delete, or a download of the other model).
      ref.listenManual(
        modelManagerProvider,
        _onModelState,
        fireImmediately: true,
      );
    });
  }

  void _onModelState(ModelState? previous, ModelState next) {
    final gemma = ref.read(gemmaServiceProvider);
    if (next is ModelReady) {
      unawaited(_loadAfterBootstrap(next));
    } else if (previous is ModelReady) {
      unawaited(gemma.unload());
    }
  }

  Future<void> _loadAfterBootstrap(ModelReady ready) async {
    await _bootstrap;
    // The user may have deleted or replaced the model meanwhile.
    if (!mounted || ref.read(modelManagerProvider) is! ModelReady) return;
    final ok = await ref
        .read(gemmaServiceProvider)
        .loadFromFile(ready.path, modelId: ready.entry.id);
    debugPrint('[EcoBot] ${ready.entry.id} loaded: $ok');
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EcoBot',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      initialRoute: '/',
      onGenerateRoute: (settings) {
        if (settings.name == '/setup') {
          return MaterialPageRoute(builder: (_) => const SetupScreen());
        }
        return MaterialPageRoute(builder: (_) => const AppShell());
      },
      home: _firstLaunch ? const OnboardingScreen() : const AppShell(),
    );
  }
}
