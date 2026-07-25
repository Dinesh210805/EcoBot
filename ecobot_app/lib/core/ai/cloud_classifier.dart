import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:ecobot_app/core/ai/classifier.dart';
import 'package:ecobot_app/core/config/app_config.dart';
import 'package:ecobot_app/models/waste_classification.dart';

class CloudClassifier implements Classifier {
  final Dio _dio;
  final String apiUrl;
  final String? apiKey;

  CloudClassifier({required this.apiUrl, this.apiKey})
      : _dio = Dio();

  bool get isAvailable => apiUrl.isNotEmpty;
  String get sourceName => 'cloud';

  @override
  Future<WasteClassification?> classify(String itemName) async {
    if (!isAvailable) return null;

    try {
      final response = await _dio.post(
        apiUrl,
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            if (apiKey != null) 'Authorization': 'Bearer $apiKey',
          },
        ),
        data: {
          'model': 'meta-llama/llama-3.3-70b-versatile',
          'messages': [
            {'role': 'system', 'content': AppConfig.classificationPrompt},
            {'role': 'user', 'content': 'Classify this waste item: $itemName'},
          ],
          'temperature': 0.1,
          'max_tokens': 1024,
        },
      );

      final content = response.data['choices'][0]['message']['content'] as String;
      return _parseResponse(content, itemName);
    } catch (e) {
      print('[CloudClassifier] API call failed: $e');
      return null;
    }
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
        source: ClassificationSource.cloud,
        timestamp: DateTime.now(),
      );
    } catch (e) {
      print('[CloudClassifier] JSON parse error: $e');
      return null;
    }
  }
}
