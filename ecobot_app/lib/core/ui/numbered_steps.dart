import 'package:flutter/material.dart';

import 'package:ecobot_app/app/theme.dart';

/// Steps with a mono number in a column of its own.
class NumberedSteps extends StatelessWidget {
  const NumberedSteps(this.steps, {super.key});

  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final number = Theme.of(
      context,
    ).textTheme.labelLarge?.copyWith(color: GlassStyle.of(context).muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, step) in steps.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 28),
                  child: Text('${index + 1}', style: number),
                ),
                Expanded(child: Text(step)),
              ],
            ),
          ),
      ],
    );
  }
}
