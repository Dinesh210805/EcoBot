import 'dart:convert';
import 'package:ecobot_app/core/ai/classifier.dart';
import 'package:ecobot_app/models/waste_classification.dart';

class LocalClassifier implements Classifier {
  bool _modelLoaded = false;
  String? _modelPath;

  bool get isAvailable => _modelLoaded;
  String get sourceName => 'local';

  Future<void> loadModel(String modelPath) async {
    try {
      _modelPath = modelPath;
      _modelLoaded = true;
      print('[LocalClassifier] Model loaded from $modelPath');
    } catch (e) {
      print('[LocalClassifier] Failed to load model: $e');
      _modelLoaded = false;
    }
  }

  void unloadModel() {
    _modelLoaded = false;
    _modelPath = null;
  }

  @override
  Future<WasteClassification?> classify(String itemName) async {
    if (!_modelLoaded) {
      print('[LocalClassifier] Model not loaded, skipping');
      return null;
    }

    try {
      final prompt = 'Classify this waste item: $itemName';
      final rawResponse = await _runInference(prompt);
      return _parseResponse(rawResponse, itemName);
    } catch (e) {
      print('[LocalClassifier] Inference failed: $e');
      return null;
    }
  }

  Future<String> _runInference(String prompt) async {
    print('[LocalClassifier] Running inference for: $prompt');
    // TODO: Wire up llama_cpp_dart package here
    // Example:
    // final llama = Llama(path: _modelPath!);
    // final response = await llama.prompt(prompt, maxTokens: 512);
    // return response;

    // Placeholder until model is wired
    return jsonEncode({
      'category': 'dry_waste',
      'bin_color': 'blue',
      'bin_label': 'Dry Recyclable',
      'recyclable': true,
      'confidence': 'medium',
      'reason': 'Local model placeholder response',
      'preparation_steps': ['Rinse before disposal'],
      'safety_notes': null,
      'special_facility_required': false,
    });
  }

  WasteClassification? _parseResponse(String raw, String itemName) {
    try {
      String cleaned = raw.trim();
      cleaned = cleaned.replaceAll('```json', '').replaceAll('```', '').trim();

      final match = RegExp(r'\{[\s\S]*\}').firstMatch(cleaned);
      if (match == null) return null;

      final json = jsonDecode(match.group(0)!) as Map<String, dynamic>;

      return WasteClassification(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        itemName: itemName,
        category: json['category'] ?? '',
        binColor: json['bin_color'] ?? '',
        binLabel: json['bin_label'] ?? '',
        recyclable: json['recyclable'] ?? false,
        confidence: json['confidence'] ?? 'medium',
        reason: json['reason'] ?? '',
        preparationSteps: List<String>.from(json['preparation_steps'] ?? []),
        safetyNotes: json['safety_notes'],
        specialFacilityRequired: json['special_facility_required'] ?? false,
        source: ClassificationSource.local,
        timestamp: DateTime.now(),
      );
    } catch (e) {
      print('[LocalClassifier] JSON parse error: $e');
      return null;
    }
  }
}
