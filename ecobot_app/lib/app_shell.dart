import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ecobot_app/features/eco_ai/eco_ai.dart';
import 'package:ecobot_app/features/map/map_screen.dart';
import 'package:ecobot_app/features/history/history_screen.dart';
import 'package:ecobot_app/features/evaluation/evaluation_screen.dart';
import 'package:ecobot_app/features/settings/settings_screen.dart';
import 'package:ecobot_app/providers.dart';
import 'package:ecobot_app/core/ai/cloud_classifier.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _currentIndex = 0;
  CloudProviderType _activeProvider = CloudProviderType.groq;

  // Index 0 is the centre button (Classify). Grove and My Page were removed:
  // both rendered fabricated progress — hardcoded scrap prices, badge counts,
  // a "community forest" with no community behind it — which is worse than
  // absent in an app whose whole claim is measured, honest output.
  //
  // Evaluation takes a first-class nav slot rather than hiding in Settings.
  // Being able to measure the model on the device it runs on is the product.
  final _screens = const [
    EcoAIScreen(),
    MapScreen(),
    EvaluationScreen(),
    HistoryScreen(),
  ];

  final _titles = const ['Eco AI', 'Facilities', 'Evaluation', 'History'];

  @override
  void initState() {
    super.initState();
    _activeProvider = ref.read(apiConfigProvider).activeProvider;
  }

  void _switchProvider(CloudProviderType type) async {
    setState(() => _activeProvider = type);
    final config = ref.read(apiConfigProvider);
    config.activeProvider = type;
    await config.applyTo(ref.read(cloudClassifierProvider));
    await config.save();
  }

  IconData _providerIcon(CloudProviderType type) {
    switch (type) {
      case CloudProviderType.groq:
        return Icons.flash_on;
      case CloudProviderType.gemini:
        return Icons.auto_awesome;
      case CloudProviderType.openai:
        return Icons.language;
      case CloudProviderType.openrouter:
        return Icons.hub;
      case CloudProviderType.together:
        return Icons.groups;
      case CloudProviderType.custom:
        return Icons.dns;
    }
  }

  String _providerShortName(CloudProviderType type) {
    switch (type) {
      case CloudProviderType.groq:
        return 'Groq';
      case CloudProviderType.gemini:
        return 'Gemini';
      case CloudProviderType.openai:
        return 'OpenAI';
      case CloudProviderType.openrouter:
        return 'OpenRouter';
      case CloudProviderType.together:
        return 'Together';
      case CloudProviderType.custom:
        return 'Custom';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.eco, size: 22, color: cs.primary),
            const SizedBox(width: 6),
            Text(_titles[_currentIndex]),
          ],
        ),
        centerTitle: true,
        actions: [
          PopupMenuButton<CloudProviderType>(
            tooltip: 'Switch AI provider',
            icon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_providerIcon(_activeProvider), size: 16),
                const SizedBox(width: 4),
                Text(
                  _providerShortName(_activeProvider),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
            onSelected: _switchProvider,
            itemBuilder: (_) => CloudProviderType.values.map((type) {
              final isActive = type == _activeProvider;
              return PopupMenuItem(
                value: type,
                child: Row(
                  children: [
                    Icon(
                      _providerIcon(type),
                      size: 20,
                      color: isActive ? cs.primary : null,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      _providerShortName(type),
                      style: TextStyle(
                        fontWeight: isActive
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                    if (isActive) ...[
                      const Spacer(),
                      Icon(Icons.check, size: 16, color: cs.primary),
                    ],
                  ],
                ),
              );
            }).toList(),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      body: IndexedStack(index: _currentIndex, children: _screens),
      bottomNavigationBar: _buildNavBar(theme, cs),
    );
  }

  Widget _buildNavBar(ThemeData theme, ColorScheme cs) {
    final navItemColor = cs.onSurfaceVariant;
    final navActiveColor = cs.primary;

    return Container(
      padding: EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(
          top: BorderSide(
            color: cs.outlineVariant.withValues(alpha: 0.3),
            width: 0.5,
          ),
        ),
      ),
      child: SizedBox(
        height: 52,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Row(
              children: [
                // Two items either side of the 68px centre-button gap. When
                // Grove and My Page were removed this was left at 1-and-2,
                // which pushed the centre button off-centre.
                Expanded(
                  child: _item(
                    navItemColor,
                    navActiveColor,
                    1,
                    Icons.place_outlined,
                    'Facilities',
                  ),
                ),
                Expanded(
                  child: _item(
                    navItemColor,
                    navActiveColor,
                    2,
                    Icons.insights_outlined,
                    'Evaluation',
                  ),
                ),
                const SizedBox(width: 68),
                Expanded(
                  child: _item(
                    navItemColor,
                    navActiveColor,
                    3,
                    Icons.history,
                    'History',
                  ),
                ),
                Expanded(child: _settingsItem(navItemColor)),
              ],
            ),
            _buildCenterButton(theme, cs),
          ],
        ),
      ),
    );
  }

  /// Settings is a pushed route, not a tab, so it never renders as selected.
  Widget _settingsItem(Color navItemColor) {
    return GestureDetector(
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.settings_outlined,
              size: 18, color: navItemColor.withValues(alpha: 0.45)),
          const SizedBox(height: 1),
          Text(
            'Settings',
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w500,
              color: navItemColor.withValues(alpha: 0.4),
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _item(
    Color navItemColor,
    Color navActiveColor,
    int index,
    IconData icon,
    String label,
  ) {
    final isSelected = _currentIndex == index;
    return GestureDetector(
      onTap: () => setState(() => _currentIndex = index),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 18,
            color: isSelected
                ? navActiveColor
                : navItemColor.withValues(alpha: 0.45),
          ),
          const SizedBox(height: 1),
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              color: isSelected
                  ? navActiveColor
                  : navItemColor.withValues(alpha: 0.4),
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCenterButton(ThemeData theme, ColorScheme cs) {
    return GestureDetector(
      onTap: () => setState(() => _currentIndex = 0),
      child: Container(
        width: 68,
        height: 68,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: [cs.primary, cs.primary.withValues(alpha: 0.85)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(color: cs.primary.withValues(alpha: 0.3), blurRadius: 12),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.eco, size: 24, color: cs.onPrimary),
            const SizedBox(height: 1),
            Text(
              'AI',
              style: TextStyle(
                fontSize: 7,
                fontWeight: FontWeight.w700,
                color: cs.onPrimary.withValues(alpha: 0.9),
                height: 1.1,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
