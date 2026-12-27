import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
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

/// The bundled theme fonts and their SIL OFL licence files.
///
/// - Change together: `flutter: fonts:` and the OFL assets in `pubspec.yaml`.
const Map<String, String> bundledFontLicences = {
  'Archivo Black': 'assets/fonts/OFL-ArchivoBlack.txt',
  'VT323': 'assets/fonts/OFL-VT323.txt',
  'Righteous': 'assets/fonts/OFL-Righteous.txt',
  'Courier Prime': 'assets/fonts/OFL-CourierPrime.txt',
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
  /// Passage index, engine and embedder. The model loads after it, so a
  /// 2.6 GB load never runs alongside first-run embedding.
  late final Future<bool> _bootstrap;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.apiConfig.applyTo(ref.read(cloudClassifierProvider));

      // Bring up the engine, EmbeddingGemma and the RAG index in the
      // background. Not awaited: first-run embedding takes a few seconds and
      // the UI must stay interactive. A failure leaves the pack lookup working.
      _bootstrap =
          bootstrapOnDeviceAi(
            gemma: ref.read(gemmaServiceProvider),
            retriever: ref.read(retrieverProvider),
            pack: ref.read(contentPackProvider),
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
      theme: themeFor(ref.watch(appThemeProvider)),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const AppShell(),
    );
  }
}
