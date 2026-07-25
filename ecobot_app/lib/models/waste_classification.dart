class WasteClassification {
  final String id;
  final String itemName;
  final String category;
  final String binColor;
  final String binLabel;
  final bool recyclable;
  final String confidence;
  final String reason;
  final List<String> preparationSteps;
  final String? safetyNotes;
  final bool specialFacilityRequired;
  final ClassificationSource source;
  final DateTime timestamp;

  WasteClassification({
    required this.id,
    required this.itemName,
    required this.category,
    required this.binColor,
    required this.binLabel,
    required this.recyclable,
    required this.confidence,
    required this.reason,
    required this.preparationSteps,
    this.safetyNotes,
    required this.specialFacilityRequired,
    required this.source,
    required this.timestamp,
  });

  factory WasteClassification.fromLocalJson(Map<String, dynamic> json) {
    return WasteClassification(
      id: json['id'] ?? '',
      itemName: json['item'] ?? '',
      category: json['category'] ?? '',
      binColor: json['bin_color'] ?? '',
      binLabel: json['bin_label'] ?? '',
      recyclable: json['recyclable'] ?? false,
      confidence: json['confidence'] ?? 'medium',
      reason: json['reason'] ?? '',
      preparationSteps: List<String>.from(json['preparation_steps'] ?? []),
      safetyNotes: json['safety_notes'],
      specialFacilityRequired: json['special_facility_required'] ?? false,
      source: ClassificationSource.values.firstWhere(
        (e) => e.name == json['source'],
        orElse: () => ClassificationSource.local,
      ),
      timestamp: DateTime.parse(json['timestamp'] ?? DateTime.now().toIso8601String()),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'item': itemName,
      'category': category,
      'bin_color': binColor,
      'bin_label': binLabel,
      'recyclable': recyclable,
      'confidence': confidence,
      'reason': reason,
      'preparation_steps': preparationSteps,
      'safety_notes': safetyNotes,
      'special_facility_required': specialFacilityRequired,
      'source': source.name,
      'timestamp': timestamp.toIso8601String(),
    };
  }

  String get binColorHex {
    switch (binColor) {
      case 'green':
        return '#2E7D32';
      case 'blue':
        return '#1565C0';
      case 'red':
        return '#C62828';
      case 'black':
        return '#212121';
      case 'grey':
        return '#757575';
      default:
        return '#9E9E9E';
    }
  }
}

enum ClassificationSource { local, cloud, exa }
