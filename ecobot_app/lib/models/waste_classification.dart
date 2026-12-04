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

  /// One specific question to put to the user when the item could not be
  /// routed confidently. Non-null implies [confidence] is not `high`.
  ///
  /// This is the honest alternative to guessing. The old cascade defaulted
  /// every dead end to `dry_waste`/blue, which told users to put unidentified
  /// batteries and medicine bottles in the recycling bin.
  final String? clarificationQuestion;

  /// True when the item could not be classified and the UI should ask rather
  /// than display a bin.
  bool get needsClarification =>
      category == 'unknown' || (clarificationQuestion?.isNotEmpty ?? false);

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
    this.clarificationQuestion,
  });

  /// Builds a classification from a contract-shaped answer map (the output of
  /// `PromptContract.repair`, or a row from the bundled knowledge base).
  ///
  /// Centralising this keeps every producer — on-device model, cloud provider,
  /// SQLite lookup — emitting the same object, so the UI never has to know
  /// which one answered.
  factory WasteClassification.fromContract(
    Map<String, dynamic> answer, {
    required String itemName,
    required ClassificationSource source,
    String? id,
    DateTime? timestamp,
  }) {
    final now = timestamp ?? DateTime.now();
    return WasteClassification(
      id: id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      itemName: itemName,
      category: answer['category']?.toString() ?? 'unknown',
      binColor: answer['bin_color']?.toString() ?? 'unknown',
      binLabel: answer['bin_label']?.toString() ?? 'Needs Clarification',
      recyclable: answer['recyclable'] == true,
      confidence: answer['confidence']?.toString() ?? 'low',
      reason: answer['reason']?.toString() ?? '',
      preparationSteps:
          (answer['preparation_steps'] as List?)
              ?.map((s) => s.toString())
              .toList() ??
          const <String>[],
      safetyNotes: answer['safety_notes']?.toString(),
      specialFacilityRequired: answer['special_facility_required'] == true,
      source: source,
      timestamp: now,
      clarificationQuestion: answer['clarification_question']?.toString(),
    );
  }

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
      clarificationQuestion: json['clarification_question'],
      source: ClassificationSource.values.firstWhere(
        (e) => e.name == json['source'],
        orElse: () => ClassificationSource.local,
      ),
      timestamp: DateTime.parse(
        json['timestamp'] ?? DateTime.now().toIso8601String(),
      ),
    );
  }

  /// The contract-shaped map that [PromptContract] and [SafetyGuard] operate on.
  ///
  /// Distinct from [toJson], which is the persistence shape (carries `id`,
  /// `source`, `timestamp`). Keeping them separate stops storage concerns from
  /// leaking into the safety layer's input.
  Map<String, dynamic> toContract() {
    return {
      'category': category,
      'bin_color': binColor,
      'bin_label': binLabel,
      'recyclable': recyclable,
      'confidence': confidence,
      'reason': reason,
      'preparation_steps': preparationSteps,
      'safety_notes': safetyNotes,
      'special_facility_required': specialFacilityRequired,
      'clarification_question': clarificationQuestion,
    };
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
      'clarification_question': clarificationQuestion,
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
      // `unknown` deliberately has no bin colour. The UI must render the
      // clarification question here, not a confident-looking swatch.
      case 'unknown':
        return '#9E9E9E';
      default:
        return '#9E9E9E';
    }
  }
}

/// Who produced an answer. `correction` is the user's own earlier answer.
enum ClassificationSource { local, cloud, correction }
