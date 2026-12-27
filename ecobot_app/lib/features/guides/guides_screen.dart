import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ecobot_app/core/guides/guide.dart';
import 'package:ecobot_app/core/ui/glass_card.dart';
import 'package:ecobot_app/features/guides/guide_screen.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';
import 'package:ecobot_app/core/ui/eco_icons.dart';

/// The Guides tab: every how-to guide, searchable, readable offline.
///
/// - Reads: `guidesProvider` (the data pack). No network.
class GuidesScreen extends ConsumerStatefulWidget {
  const GuidesScreen({super.key, this.onFindDropOff});

  /// Called with a category when a guide's "Find a drop-off point" is tapped.
  final void Function(String category)? onFindDropOff;

  @override
  ConsumerState<GuidesScreen> createState() => _GuidesScreenState();
}

class _GuidesScreenState extends ConsumerState<GuidesScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Every word must appear somewhere in the guide or its topics.
  bool _matches(Guide guide) {
    final text = '${guide.asNotes} ${guide.topics.join(' ')}'.toLowerCase();
    return _search.text
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .every(text.contains);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final guides = ref.watch(guidesProvider).where(_matches).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: l10n.searchGuides,
              prefixIcon: const Icon(EcoIcons.search),
            ),
          ),
        ),
        Expanded(
          child: guides.isEmpty
              ? Center(child: Text(l10n.noGuides))
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    0,
                    12,
                    16 + MediaQuery.paddingOf(context).bottom,
                  ),
                  itemCount: guides.length,
                  itemBuilder: (context, index) => _GuideTile(
                    guide: guides[index],
                    onFindDropOff: widget.onFindDropOff,
                  ),
                ),
        ),
      ],
    );
  }
}

class _GuideTile extends StatelessWidget {
  const _GuideTile({required this.guide, required this.onFindDropOff});

  final Guide guide;
  final void Function(String category)? onFindDropOff;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: ListTile(
        title: Text(guide.title),
        subtitle: Text(
          guide.summary,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(EcoIcons.next),
        onTap: () => openGuide(context, guide, onFindDropOff: onFindDropOff),
      ),
    );
  }
}
