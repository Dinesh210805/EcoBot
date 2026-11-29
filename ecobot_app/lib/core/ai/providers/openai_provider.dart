import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:ecobot_app/core/ai/providers/cloud_provider.dart';
import 'package:ecobot_app/core/config/app_config.dart';
import 'package:ecobot_app/models/waste_classification.dart';

class OpenAIProvider implements CloudProvider {
  final Dio _dio;
  final String baseUrl;
  final String apiKey;
  final String model;

  final double temperature;
  final int maxTokens;
  final double topP;

  OpenAIProvider({
    required this.baseUrl,
    required this.apiKey,
    this.model = 'meta-llama/llama-3.3-70b-versatile',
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
  String get name => 'OpenAI-compatible ($model)';

  @override
  bool get isAvailable => apiKey.isNotEmpty;

  @override
  Future<List<String>> fetchModels() async {
    if (!isAvailable) return [];
    try {
      final url = '${baseUrl.endsWith('/') ? baseUrl : '$baseUrl/'}models';
      final response = await _dio.get(
        url,
        options: Options(headers: {'Authorization': 'Bearer $apiKey'}),
      );
      final data = response.data;
      final List models = data['data'] ?? [];
      return models.map((m) => m['id'] as String).toList();
    } catch (e) {
      print('[OpenAIProvider] fetchModels failed: $e');
      return [];
    }
  }

  @override
  Future<WasteClassification?> classify(String itemName) async {
    return _classifyWithMessages([
      {'role': 'user', 'content': 'Classify this waste item: $itemName'},
    ]);
  }

  @override
  Future<WasteClassification?> classifyImage(File imageFile) async {
    final bytes = await imageFile.readAsBytes();
    final base64Image = base64Encode(bytes);

    return _classifyWithMessages([
      {
        'role': 'user',
        'content': [
          {
            'type': 'text',
            'text':
                'Identify this waste item and classify it. Return ONLY valid JSON matching this schema:\n'
                '{"item": "<item name>", "category": "<category>", "bin_color": "<color>", '
                '"bin_label": "<label>", "recyclable": true/false, "confidence": "high/medium/low", '
                '"reason": "<reason>", "preparation_steps": ["<step1>"], '
                '"safety_notes": "<note or null>", "special_facility_required": true/false}',
          },
          {
            'type': 'image_url',
            'image_url': {'url': 'data:image/jpeg;base64,$base64Image'},
          },
        ],
      },
    ]);
  }

  @override
  Future<String?> chat(List<Map<String, String>> messages) async {
    if (!isAvailable) return null;

    try {
      final url =
          '${baseUrl.endsWith('/') ? baseUrl : '$baseUrl/'}chat/completions';

      final response = await _dio.post(
        url,
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $apiKey',
          },
        ),
        data: {
          'model': model,
          'messages': messages
              .map((m) => {'role': m['role'], 'content': m['content']})
              .toList(),
          'temperature': temperature,
          'max_tokens': maxTokens,
          if (topP < 1.0) 'top_p': topP,
        },
      );

      return response.data['choices']?[0]?['message']?['content'] as String?;
    } catch (e) {
      print('[OpenAIProvider] chat failed: $e');
      return null;
    }
  }

  Future<WasteClassification?> _classifyWithMessages(
    List<Map<String, dynamic>> messages,
  ) async {
    if (!isAvailable) return null;

    try {
      final url =
          '${baseUrl.endsWith('/') ? baseUrl : '$baseUrl/'}chat/completions';

      final response = await _dio.post(
        url,
        options: Options(
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $apiKey',
          },
        ),
        data: {
          'model': model,
          'messages': [
            {'role': 'system', 'content': AppConfig.classificationPrompt},
            ...messages,
          ],
          'temperature': temperature.clamp(0.0, 1.0),
          'max_tokens': maxTokens,
          if (topP < 1.0) 'top_p': topP,
        },
      );

      final content =
          response.data['choices'][0]['message']['content'] as String;
      return _parseResponse(content);
    } catch (e) {
      print('[OpenAIProvider] API call failed: $e');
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
      print('[OpenAIProvider] JSON parse error: $e');
      return null;
    }
  }
}

/// Pre-configured providers
class GroqProvider extends OpenAIProvider {
  GroqProvider({
    required String apiKey,
    String model = 'meta-llama/llama-3.3-70b-versatile',
    double temperature = 0.7,
    int maxTokens = 1024,
    double topP = 1.0,
  }) : super(
         baseUrl: 'https://api.groq.com/openai/v1',
         apiKey: apiKey,
         model: model,
         temperature: temperature,
         maxTokens: maxTokens,
         topP: topP,
       );
}

class OpenRouterProvider extends OpenAIProvider {
  OpenRouterProvider({
    required String apiKey,
    String model = 'meta-llama/llama-3.3-70b-instruct',
    double temperature = 0.7,
    int maxTokens = 1024,
    double topP = 1.0,
  }) : super(
         baseUrl: 'https://openrouter.ai/api/v1',
         apiKey: apiKey,
         model: model,
         temperature: temperature,
         maxTokens: maxTokens,
         topP: topP,
       );
}

class TogetherProvider extends OpenAIProvider {
  TogetherProvider({
    required String apiKey,
    String model = 'meta-llama/Meta-Llama-3.3-70B-Instruct-Turbo',
    double temperature = 0.7,
    int maxTokens = 1024,
    double topP = 1.0,
  }) : super(
         baseUrl: 'https://api.together.xyz/v1',
         apiKey: apiKey,
         model: model,
         temperature: temperature,
         maxTokens: maxTokens,
         topP: topP,
       );
}
