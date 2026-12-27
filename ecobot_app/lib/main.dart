import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/app_shell.dart';
import 'package:ecobot_app/core/ai/engine_settings.dart';
import 'package:ecobot_app/core/ai/hf_token_store.dart';
import 'package:ecobot_app/core/ai/model_catalog.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/core/data/content_store.dart';
import 'package:ecobot_app/core/data/pack_loader.dart';
import 'package:ecobot_app/core/db/app_database.dart';
import 'package:ecobot_app/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // sqflite's own plugin exists only on Android, iOS and macOS; on Windows
  // and Linux the same API runs over FFI.
  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  LicenseRegistry.addLicense(thirdPartyNotices);
  final pack = await _loadDataPack();

  final prefs = await SharedPreferences.getInstance();
  await const HfTokenStore().migrateFromPrefs(prefs);
  final engineSettings = await const EngineSettingsStore().read();
  final apiConfig = await ApiConfig.load();
  final catalog = ModelCatalog.parse(
    await rootBundle.loadString('assets/models.json'),
  );

  runApp(
    ProviderScope(
      overrides: [
        contentPackProvider.overrideWith((ref) => pack),
        apiConfigProvider.overrideWithValue(apiConfig),
        modelCatalogProvider.overrideWithValue(catalog),
        engineSettingsProvider.overrideWith(
          () => EngineSettingsNotifier(engineSettings),
        ),
        appThemeProvider.overrideWith(
          () => AppThemeNotifier(
            AppTheme.fromName(prefs.getString(AppThemeNotifier.prefsKey)),
          ),
        ),
      ],
      child: EcoBotApp(apiConfig: apiConfig),
    ),
  );
}

/// The bundled fonts and their licence files.
///
/// - Change together: `flutter: fonts:` and the licence assets in `pubspec.yaml`.
const Map<String, String> bundledFontLicences = {
  'JetBrains Mono': 'assets/fonts/OFL-JetBrainsMono.txt',
  'Lucide icons': 'assets/fonts/LICENSE-Lucide.txt',
};

/// Ported code, models, data and fonts with their licences, for Settings →
/// Licences.
///
/// - Reads: `assets/THIRD_PARTY_NOTICES.md`, a copy of the repo-root file
///   (`test/notices_test.dart` fails when they differ), and
///   [bundledFontLicences].
Stream<LicenseEntry> thirdPartyNotices() async* {
  final notices = await rootBundle.loadString('assets/THIRD_PARTY_NOTICES.md');
  yield LicenseEntryWithLineBreaks(const [
    'EcoBot third-party notices',
  ], notices);
  for (final font in bundledFontLicences.entries) {
    final licence = await rootBundle.loadString(font.value);
    yield LicenseEntryWithLineBreaks([font.key], licence);
  }
}

/// Picks the newest data pack and re-seeds SQLite when its version changed.
///
/// - Fails: a database error is logged and the app continues; the old rows stay
///   (see `PackLoader`), and the guides and the model still work.
Future<Pack> _loadDataPack() async {
  final store = await openContentStore();
  final pack = await store.newest(
    await rootBundle.loadString('assets/pack/pack.json'),
  );
  try {
    final seeded = await PackLoader.ensureSeeded(
      await AppDatabase.database,
      pack,
    );
    if (seeded != null) debugPrint('Data pack v$seeded loaded');
  } on Exception catch (error) {
    debugPrint('Data pack not loaded: $error');
  }
  return pack;
}

class EcoBotApp extends ConsumerStatefulWidget {
  final ApiConfig apiConfig;
  const EcoBotApp({super.key, required this.apiConfig});

  @override
  ConsumerState<EcoBotApp> createState() => _EcoBotAppState();
}

class _EcoBotAppState extends ConsumerState<EcoBotApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.apiConfig.applyTo(ref.read(cloudClassifierProvider));
      final gemma = ref.read(gemmaServiceProvider)
        ..settings = ref.read(engineSettingsProvider);
      loadPassages(
        gemma: gemma,
        retriever: ref.read(retrieverProvider),
        pack: ref.read(contentPackProvider),
      );

      // The generative model follows ModelManager: load on Ready, unload when
      // it leaves Ready (delete, or a download of the other model).
      ref.listenManual(
        modelManagerProvider,
        _onModelState,
        fireImmediately: true,
      );
      ref.listenManual(engineSettingsProvider, (before, now) {
        final model = ref.read(modelManagerProvider);
        if (model is ModelReady && (before?.reloadsFor(now) ?? false)) {
          unawaited(_load(model));
        }
      });
    });
  }

  void _onModelState(ModelState? previous, ModelState next) {
    if (next is ModelReady) {
      unawaited(_load(next));
    } else if (previous is ModelReady) {
      unawaited(ref.read(gemmaServiceProvider).unload());
    }
  }

  /// Loads the model, then the embedder, so nothing on the network comes
  /// between the person and the model.
  Future<void> _load(ModelReady ready) async {
    final gemma = ref.read(gemmaServiceProvider)..expectLoad();
    final retriever = ref.read(retrieverProvider);
    final tokens = ref.read(hfTokenStoreProvider);
    final ok = await const EngineSettingsStore().guarded(
      gemma.settings,
      () => gemma.loadFromFile(ready.path, modelId: ready.entry.id),
    );
    if (ok && !gemma.isEmbedderReady) {
      await addVectorSearch(gemma: gemma, retriever: retriever, tokens: tokens);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EcoBot',
      debugShowCheckedModeBanner: false,
      theme: themeFor(ref.watch(appThemeProvider)),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const AppShell(),
    );
  }
}
