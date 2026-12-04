import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ecobot_app/features/history/history_screen.dart';
import 'package:ecobot_app/features/nearby/nearby_screen.dart';
import 'package:ecobot_app/features/chat/chat_screen.dart';
import 'package:ecobot_app/features/settings/settings_screen.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';

/// The app frame: three tabs (Scan, History, Nearby) and a settings gear.
///
/// - Contract: Scan is the first tab. "Find a drop-off point" on a result
///   switches to Nearby.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static const _historyTab = 1;
  static const _nearbyTab = 2;
  int _tab = 0;

  /// Bumped each time History is opened, so it reloads what Scan saved.
  int _historyVisits = 0;

  void _select(int tab) {
    setState(() {
      if (tab == _historyTab) _historyVisits++;
      _tab = tab;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final titles = [l10n.appTitle, l10n.tabHistory, l10n.tabNearby];
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tab]),
        actions: [
          IconButton(
            tooltip: l10n.settings,
            icon: const Icon(Icons.settings_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          ChatScreen(
            onFindDropOff: (category) {
              ref.read(nearbyCategoryProvider.notifier).state = category;
              _select(_nearbyTab);
            },
          ),
          HistoryScreen(key: ValueKey(_historyVisits)),
          const NearbyScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _select,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.chat_bubble_rounded),
            label: l10n.tabAsk,
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_rounded),
            label: l10n.tabHistory,
          ),
          NavigationDestination(
            icon: const Icon(Icons.place_rounded),
            label: l10n.tabNearby,
          ),
        ],
      ),
    );
  }
}
