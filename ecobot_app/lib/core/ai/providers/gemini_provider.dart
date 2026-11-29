import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:ecobot_app/core/ai/providers/cloud_provider.dart';
import 'package:ecobot_app/core/config/app_config.dart';
import 'package:ecobot_app/models/waste_classification.dart';

class GeminiProvider implements CloudProvider {
  final Dio _dio;
  final String apiKey;
  final String model;

  final double temperature;
  final int maxTokens;
  final double topP;

  GeminiProvider({
    required this.apiKey,
    this.model = 'gemini-2.0-flash',
    this.temperature = 0.7,
    this.maxTokens = 1024,
    this.topP = 1.0,
  }) : _dio = Dio(
         BaseOptions(
           sendTimeout: const Duration(seconds: 15),
           receiveTimeout: const Duration(seconds: 30),
         ),
       );

  @override
  String get name => 'Gemini ($model)';

  @override
  bool get isAvailable => apiKey.isNotEmpty;

  @override
  Future<List<String>> fetchModels() async {
    if (!isAvailable) return [];
    try {
      final url =
          'https://generativelanguage.googleapis.com/v1beta/models?key=$apiKey';
      final response = await _dio.get(url);
      final data = response.data;
      final List models = data['models'] ?? [];
      return models
          .map((m) => m['name'] as String? ?? '')
          .where((n) => n.isNotEmpty)
          .map((n) => n.startsWith('models/') ? n.substring(7) : n)
          .where((n) => !n.contains('evaluation') && !n.contains('tuned'))
          .toList();
    } catch (e) {
      print('[GeminiProvider] fetchModels failed: $e');
      return [];
    }
  }

  @override
  Future<WasteClassification?> classify(String itemName) async {
    return _classifyWithContent([
      {'text': 'Classify this waste item: $itemName'},
    ]);
  }

  @override
  Future<WasteClassification?> classifyImage(File imageFile) async {
    final bytes = await imageFile.readAsBytes();
    final base64Image = base64Encode(bytes);

    return _classifyWithContent([
      {
        'text':
            'Identify this waste item and classify it. Return ONLY valid JSON.',
      },
      {
        'inline_data': {'mime_type': 'image/jpeg', 'data': base64Image},
      },
    ]);
  }

  @override
  Future<String?> chat(List<Map<String, String>> messages) async {
    if (!isAvailable) return null;

    try {
      final url =
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey';

      final contents = messages
          .map(
            (m) => {
              'role': m['role'] == 'assistant' ? 'model' : 'user',
              'parts': [
                {'text': m['content']},
              ],
            },
          )
          .toList();

      final response = await _dio.post(
        url,
        options: Options(headers: {'Content-Type': 'application/json'}),
        data: {
          'contents': contents,
          'generationConfig': {
            'temperature': temperature,
            'maxOutputTokens': maxTokens,
            if (topP < 1.0) 'topP': topP,
          },
        },
      );

      return response.data['candidates']?[0]?['content']?['parts']?[0]?['text']
          as String?;
    } catch (e) {
      print('[GeminiProvider] chat failed: $e');
      return null;
    }
  }

  Future<WasteClassification?> _classifyWithContent(
    List<Map<String, dynamic>> parts,
  ) async {
    if (!isAvailable) return null;

    try {
      final url =
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey';

      final response = await _dio.post(
        url,
        options: Options(headers: {'Content-Type': 'application/json'}),
        data: {
          'contents': [
            {
              'parts': [
                {'text': AppConfig.classificationPrompt},
                ...parts,
              ],
            },
          ],
          'generationConfig': {
            'temperature': temperature.clamp(0.0, 1.0),
            'maxOutputTokens': maxTokens,
          },
        },
      );

      final content =
          response.data['candidates'][0]['content']['parts'][0]['text']
              as String;
      return _parseResponse(content);
    } catch (e) {
      print('[GeminiProvider] API call failed: $e');
      return null;
    }
  }

  WasteClassification? _parseResponse(String raw) {
    try {
      String cleaned = raw.trim();
      cleaned = cleaned.replaceAll('```json', '').replaceAll('```', '').trim();

      final match = RegExp(r'\{[\s\S]*\}').firstMatch(cleaned);
      if (match == null) return null;

      final json = jsonDecode(match.group(0)!) as Map<String, dynamic>;

      return WasteClassification(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        itemName: json['item'] ?? json['item_name'] ?? 'Unknown',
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
      print('[GeminiProvider] JSON parse error: $e');
      return null;
    }
  }
}
