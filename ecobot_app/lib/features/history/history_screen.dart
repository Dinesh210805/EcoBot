import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ecobot_app/providers.dart';
import 'package:ecobot_app/models/waste_classification.dart';
import 'package:ecobot_app/core/eco/eco_impact.dart';
import 'package:share_plus/share_plus.dart' as share_plus;
import 'package:path_provider/path_provider.dart';
import 'package:intl/intl.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  List<WasteClassification> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    setState(() => _loading = true);
    final items = await ref.read(historyServiceProvider).getHistory();
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _exportCSV() async {
    if (_items.isEmpty) return;
    final dateFormat = DateFormat('yyyy-MM-dd HH:mm');
    final csvLines = <String>[
      'Item,Category,Bin Color,Bin Label,Recyclable,Confidence,Source,Timestamp,Scrap Value (₹/kg)',
    ];

    for (final c in _items) {
      final sv = scrapValue(c.category);
      csvLines.add(
        '"${c.itemName}","${c.category}","${c.binColor}","${c.binLabel}",${c.recyclable ? "Yes" : "No"},"${c.confidence}","${c.source.name}","${dateFormat.format(c.timestamp)}",$sv',
      );
    }

    final csv = csvLines.join('\n');
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/ecobot_export_${DateTime.now().millisecondsSinceEpoch}.csv',
    );
    await file.writeAsString(csv);

    await share_plus.Share.shareXFiles([
      share_plus.XFile(file.path),
    ], text: 'EcoBot Waste Classification Report');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    if (_loading) {
      return Center(child: CircularProgressIndicator(color: cs.primary));
    }

    if (_items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.recycling,
              size: 64,
              color: cs.primary.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 16),
            Text(
              'No history yet',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w500,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Scan an item to get started',
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      );
    }

    final totalCO2 = _items.length * co2SavedPerInference;
    final totalValue = _items.fold(
      0,
      (sum, item) => sum + scrapValue(item.category),
    );
    final organisms = organismsSaved(totalCO2);

    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cs.primary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cs.primary.withValues(alpha: 0.1)),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Expanded(
                    child: _impactTile(
                      Icons.eco,
                      '${_items.length}',
                      'Items',
                      cs.primary,
                      cs,
                    ),
                  ),
                  Expanded(
                    child: _impactTile(
                      Icons.monetization_on,
                      '₹$totalValue',
                      'Scrap value',
                      const Color(0xFF34D399),
                      cs,
                    ),
                  ),
                  Expanded(
                    child: _impactTile(
                      Icons.cloud_outlined,
                      '${totalCO2.toStringAsFixed(1)}g',
                      'CO₂ saved',
                      cs.primary.withValues(alpha: 0.8),
                      cs,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (organisms > 0)
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.eco, size: 16, color: cs.primary),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                '~$organisms organisms protected by your grove',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: cs.primary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: Icon(
                      Icons.file_download_outlined,
                      size: 20,
                      color: cs.onSurfaceVariant,
                    ),
                    onPressed: _exportCSV,
                    tooltip: 'Export as CSV',
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${_items.length} items scanned',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: cs.onSurface,
                ),
              ),
              TextButton(
                onPressed: () async {
                  await ref.read(historyServiceProvider).clearHistory();
                  _loadHistory();
                },
                child: const Text(
                  'Clear All',
                  style: TextStyle(color: Colors.red),
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            itemCount: _items.length,
            itemBuilder: (ctx, i) {
              final item = _items[i];
              final value = scrapValue(item.category);
              final isFirst = i == 0;
              final isLast = i == _items.length - 1;
              final binColor = Color(
                int.parse(item.binColorHex.replaceFirst('#', '0xFF')),
              );

              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 32,
                      child: Column(
                        children: [
                          Container(
                            width: 2,
                            height: isFirst ? 12 : 0,
                            color: cs.outlineVariant,
                          ),
                          Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: binColor,
                              shape: BoxShape.circle,
                              border: Border.all(color: cs.surface, width: 2),
                            ),
                          ),
                          Expanded(
                            child: Container(
                              width: 2,
                              color: isLast
                                  ? Colors.transparent
                                  : cs.outlineVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _showDetail(item, cs),
                        child: Card(
                          margin: const EdgeInsets.only(bottom: 4),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.itemName,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 15,
                                          color: cs.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Row(
                                        children: [
                                          Text(
                                            item.binLabel,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: binColor,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            '· ${_formatTime(item.timestamp)}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: cs.onSurfaceVariant
                                                  .withValues(alpha: 0.7),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                if (value > 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: cs.primary.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '₹$value',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: cs.primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                const SizedBox(width: 8),
                                Text(
                                  item.source.name[0].toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: cs.onSurfaceVariant.withValues(
                                      alpha: 0.6,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _impactTile(
    IconData icon,
    String value,
    String label,
    Color color,
    ColorScheme cs,
  ) {
    return Column(
      children: [
        Icon(icon, size: 24, color: color),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: cs.onSurfaceVariant.withValues(alpha: 0.7),
          ),
        ),
      ],
    );
  }

  void _showDetail(WasteClassification item, ColorScheme cs) {
    final value = scrapValue(item.category);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        expand: false,
        builder: (ctx, scrollController) => SingleChildScrollView(
          controller: scrollController,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.itemName,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Bin: ${item.binLabel} (${item.binColor})',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
              Text(
                'Category: ${item.category}',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
              Text(
                'Recyclable: ${item.recyclable ? "Yes" : "No"}',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
              Text(
                'Source: ${item.source.name}',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
              if (value > 0)
                Text(
                  'Scrap value: ₹$value/kg',
                  style: TextStyle(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                'Reason: ${item.reason}',
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
              if (item.preparationSteps.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Preparation:',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: cs.onSurface,
                  ),
                ),
                ...item.preparationSteps.map(
                  (s) => Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      '  - $s',
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  ),
                ),
              ],
              if (item.safetyNotes != null) ...[
                const SizedBox(height: 4),
                Text(
                  item.safetyNotes!,
                  style: const TextStyle(color: Colors.redAccent),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }
}
