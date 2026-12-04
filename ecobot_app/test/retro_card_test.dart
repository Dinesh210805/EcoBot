import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/ui/retro_card.dart';

/// The `Container` that `RetroCard` draws, under [theme].
Future<Container> pumpCard(WidgetTester tester, AppTheme theme) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: themeFor(theme),
      home: const Scaffold(body: RetroCard(child: Text('inside'))),
    ),
  );
  return tester.widget<Container>(
    find
        .descendant(
          of: find.byType(RetroCard),
          matching: find.byType(Container),
        )
        .first,
  );
}

void main() {
  testWidgets('Poster draws an ink outline and a hard offset shadow', (
    tester,
  ) async {
    final box = await pumpCard(tester, AppTheme.poster);

    final fill = box.decoration! as BoxDecoration;
    expect(fill.boxShadow, hasLength(1));
    expect(fill.boxShadow!.single.blurRadius, 0);
    expect(fill.boxShadow!.single.offset, const Offset(4, 4));

    final outline = box.foregroundDecoration! as BoxDecoration;
    expect((outline.border! as Border).top.width, 2.5);
    expect(find.text('inside'), findsOneWidget);
  });

  testWidgets('Modern draws no outline and no shadow', (tester) async {
    final box = await pumpCard(tester, AppTheme.modern);

    expect((box.decoration! as BoxDecoration).boxShadow, isEmpty);
    expect(box.foregroundDecoration, isNull);
  });
}
