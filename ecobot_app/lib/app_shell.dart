import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ecobot_app/features/guides/guides_screen.dart';
import 'package:ecobot_app/features/history/history_screen.dart';
import 'package:ecobot_app/features/nearby/nearby_screen.dart';
import 'package:ecobot_app/features/chat/chat_screen.dart';
import 'package:ecobot_app/features/settings/settings_screen.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';

/// The app frame: four tabs (Ask, Guides, Nearby, History) and a settings gear.
///
/// - Contract: Ask is the first tab. "Find a drop-off point" on an answer or a
///   guide switches to Nearby, filtered by that kind of waste.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static const _nearbyTab = 2;
  static const _historyTab = 3;
  int _tab = 0;

  /// Bumped each time History is opened, so it reloads what Ask saved.
  int _historyVisits = 0;

  void _select(int tab) {
    setState(() {
      if (tab == _historyTab) _historyVisits++;
      _tab = tab;
    });
  }

  void _findDropOff(String category) {
    ref.read(nearbyCategoryProvider.notifier).state = category;
    // A guide can be open on top of the tabs.
    Navigator.of(context).popUntil((route) => route.isFirst);
    _select(_nearbyTab);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final titles = [
      l10n.appTitle,
      l10n.tabGuides,
      l10n.tabNearby,
      l10n.tabHistory,
    ];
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
          ChatScreen(onFindDropOff: _findDropOff),
          GuidesScreen(onFindDropOff: _findDropOff),
          NearbyScreen(active: _tab == _nearbyTab),
          HistoryScreen(key: ValueKey(_historyVisits)),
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
            icon: const Icon(Icons.menu_book_rounded),
            label: l10n.tabGuides,
          ),
          NavigationDestination(
            icon: const Icon(Icons.place_rounded),
            label: l10n.tabNearby,
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_rounded),
            label: l10n.tabHistory,
          ),
        ],
      ),
    );
  }
}
