import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ecobot_app/core/guides/guide.dart';
import 'package:ecobot_app/core/ui/retro_card.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';

/// Opens [guide] on top of the current screen.
void openGuide(
  BuildContext context,
  Guide guide, {
  void Function(String category)? onFindDropOff,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => GuideScreen(guide: guide, onFindDropOff: onFindDropOff),
    ),
  );
}

/// "Guide: Batteries and power banks", under an answer in the chat.
class GuideLink extends StatelessWidget {
  const GuideLink({super.key, required this.guide, this.onFindDropOff});

  final Guide guide;
  final void Function(String category)? onFindDropOff;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: () =>
            openGuide(context, guide, onFindDropOff: onFindDropOff),
        icon: const Icon(Icons.menu_book_rounded),
        label: Text(AppLocalizations.of(context).guideReadMore(guide.title)),
      ),
    );
  }
}

/// One guide: what to do, what not to do, questions, and its sources.
class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key, required this.guide, this.onFindDropOff});

  final Guide guide;
  final void Function(String category)? onFindDropOff;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final dropoff = guide.dropoff;
    final find = onFindDropOff;
    return Scaffold(
      appBar: AppBar(title: Text(guide.title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(guide.summary, style: text.bodyLarge),
          ),
          _Section(
            title: l10n.guideSteps,
            children: [
              for (final (index, step) in guide.steps.indexed)
                _Line(mark: Text('${index + 1}.'), text: step),
            ],
          ),
          if (guide.avoid.isNotEmpty)
            _Section(
              title: l10n.guideAvoid,
              children: [
                for (final line in guide.avoid)
                  _Line(mark: const Icon(Icons.close_rounded), text: line),
              ],
            ),
          if (guide.questions.isNotEmpty)
            _Section(
              title: l10n.guideQuestions,
              children: [
                for (final entry in guide.questions) ...[
                  Text(entry.question, style: text.titleSmall),
                  const SizedBox(height: 2),
                  Text(entry.answer),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          if (dropoff != null && find != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: FilledButton.icon(
                onPressed: () => find(dropoff),
                icon: const Icon(Icons.place_rounded),
                label: Text(l10n.findDropOff),
              ),
            ),
          _Section(
            title: l10n.guideSources,
            children: [
              for (final source in guide.sources)
                TextButton.icon(
                  onPressed: () => launchUrl(
                    source.url,
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.open_in_new_rounded),
                  label: Text(source.title),
                ),
              Text(l10n.guideChecked(guide.checked), style: text.bodySmall),
            ],
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return RetroCard(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// A step or a warning, with its number or cross in a column of its own.
class _Line extends StatelessWidget {
  const _Line({required this.mark, required this.text});

  final Widget mark;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 32,
            child: Align(alignment: Alignment.topLeft, child: mark),
          ),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
