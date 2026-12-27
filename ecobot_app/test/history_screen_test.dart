import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ecobot_app/core/services/history_service.dart';
import 'package:ecobot_app/features/history/history_screen.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/models/waste_classification.dart';
import 'package:ecobot_app/providers.dart';

WasteClassification row(
  String id,
  String item, {
  String category = 'dry_waste',
}) {
  return WasteClassification(
    id: id,
    itemName: item,
    category: category,
    binColor: 'blue',
    binLabel: 'Dry Recyclable',
    recyclable: true,
    confidence: 'high',
    reason: '',
    preparationSteps: const [],
    specialFacilityRequired: false,
    source: ClassificationSource.local,
    timestamp: DateTime(2026, 12, 4),
  );
}

/// An in-memory history.
class MemoryHistory extends HistoryService {
  MemoryHistory(this.rows);

  final List<WasteClassification> rows;

  @override
  Future<List<WasteClassification>> getHistory({
    String query = '',
    int limit = 50,
  }) async => rows
      .where((r) => r.itemName.toLowerCase().contains(query.toLowerCase()))
      .toList();

  @override
  Future<void> deleteEntry(String id) async =>
      rows.removeWhere((r) => r.id == id);
}

void main() {
  testWidgets('swiping a row deletes only that row', (tester) async {
    final history = MemoryHistory([
      row('1', 'plastic bottle'),
      row('2', 'glass bottle'),
      row('3', 'banana peel'),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [historyServiceProvider.overrideWithValue(history)],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: HistoryScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.text('glass bottle'), const Offset(-600, 0));
    await tester.pumpAndSettle();

    expect(find.text('glass bottle'), findsNothing);
    expect(find.text('plastic bottle'), findsOneWidget);
    expect(find.text('banana peel'), findsOneWidget);
    expect(history.rows.map((r) => r.id), ['1', '3']);
  });

  testWidgets('search narrows the list', (tester) async {
    final history = MemoryHistory([
      row('1', 'plastic bottle'),
      row('3', 'banana peel'),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [historyServiceProvider.overrideWithValue(history)],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: HistoryScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'bottle');
    await tester.pumpAndSettle();

    expect(find.text('plastic bottle'), findsOneWidget);
    expect(find.text('banana peel'), findsNothing);
  });
}
