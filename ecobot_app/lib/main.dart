import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ecobot_app/app_shell.dart';
import 'package:ecobot_app/core/data/pack_loader.dart';
import 'package:ecobot_app/core/db/app_database.dart';
import 'package:ecobot_app/features/onboarding/onboarding_screen.dart';
import 'package:ecobot_app/features/onboarding/setup_screen.dart';
import 'package:ecobot_app/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _loadDataPack();

  final apiConfig = await ApiConfig.load();
  final prefs = await SharedPreferences.getInstance();
  final setupComplete = prefs.getBool('setup_complete') ?? false;

  runApp(
    ProviderScope(
      overrides: [apiConfigProvider.overrideWithValue(apiConfig)],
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
  @override
  void initState() {
    super.initState();
    _firstLaunch = !widget.setupComplete;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.apiConfig.applyTo(ref.read(cloudClassifierProvider));

      // Bring up the on-device stack in the background: LiteRT-LM engine,
      // EmbeddingGemma, the RAG index, then the generative model if it has
      // been downloaded. Deliberately not awaited — first-run embedding of the
      // knowledge base takes a few seconds and the UI must stay interactive.
      // Every stage degrades independently, so a failure here leaves the app
      // working on the SQLite and bundled tiers rather than blocking startup.
      unawaited(
        bootstrapOnDeviceAi(
          gemma: ref.read(gemmaServiceProvider),
          knowledgeBase: ref.read(knowledgeBaseProvider),
          edgeModel: ref.read(edgeModelServiceProvider),
        ).then((ready) => debugPrint('[EcoBot] on-device model ready: $ready')),
      );
    });
  }

  ThemeData _buildDarkTheme() {
    const primary = Color(0xFF34D399);
    const onPrimary = Color(0xFF003320);
    const surface = Color(0xFF000000);
    const card = Color(0xFF0D0D0D);
    const elevated = Color(0xFF1A1A1A);
    const onSurface = Color(0xFFE5E7EB);
    const onSurfaceVariant = Color(0xFF9CA3AF);
    const outline = Color(0xFF2A2A2A);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        primary: primary,
        onPrimary: onPrimary,
        secondary: Color(0xFF00E676),
        onSecondary: Color(0xFF003320),
        surface: surface,
        onSurface: onSurface,
        onSurfaceVariant: onSurfaceVariant,
        outline: outline,
        outlineVariant: Color(0xFF1F1F1F),
        surfaceContainerLow: Color(0xFF080808),
        surfaceContainer: card,
        surfaceContainerHigh: elevated,
        surfaceContainerHighest: Color(0xFF222222),
        inverseSurface: Color(0xFFE5E7EB),
        onInverseSurface: Color(0xFF141414),
      ),
      scaffoldBackgroundColor: surface,
      cardColor: card,
      dividerColor: outline,
      appBarTheme: const AppBarTheme(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        foregroundColor: onSurface,
        elevation: 0,
        scrolledUnderElevation: 0.5,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: card,
        selectedItemColor: primary,
        unselectedItemColor: onSurfaceVariant,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: card,
        indicatorColor: primary.withValues(alpha: 0.15),
        surfaceTintColor: Colors.transparent,
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: primary,
        unselectedLabelColor: onSurfaceVariant,
        indicatorColor: primary,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: elevated,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: primary, width: 1.5),
        ),
        labelStyle: const TextStyle(color: onSurfaceVariant),
        hintStyle: const TextStyle(color: Color(0xFF4A4A4A)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: const BorderSide(color: primary),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: elevated,
        selectedColor: primary,
        labelStyle: const TextStyle(color: onSurface),
        side: const BorderSide(color: outline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: elevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: elevated,
        contentTextStyle: const TextStyle(color: onSurface),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        behavior: SnackBarBehavior.floating,
      ),
      dividerTheme: const DividerThemeData(color: outline, thickness: 0.5),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: primary,
        inactiveTrackColor: outline,
        thumbColor: primary,
        overlayColor: primary.withValues(alpha: 0.12),
        valueIndicatorColor: primary,
        valueIndicatorTextStyle: const TextStyle(color: onPrimary),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EcoBot',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorSchemeSeed: const Color(0xFF059669),
      ),
      darkTheme: _buildDarkTheme(),
      themeMode: ThemeMode.system,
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
