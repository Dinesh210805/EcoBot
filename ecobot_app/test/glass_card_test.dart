import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/ui/glass_card.dart';

void main() {
  for (final theme in AppTheme.values) {
    testWidgets('${theme.name}: a card is outlined and never blurs', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: themeFor(theme),
          home: const Scaffold(
            body: Backdrop(
              child: GlassCard(child: ListTile(title: Text('x'))),
            ),
          ),
        ),
      );
      final box = tester.widget<Container>(
        find.descendant(
          of: find.byType(GlassCard),
          matching: find.byType(Container),
        ),
      );
      expect((box.decoration! as BoxDecoration).border, isNotNull);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a fixed bar blurs', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: GlassBar(child: Text('x'))),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
  });
}
