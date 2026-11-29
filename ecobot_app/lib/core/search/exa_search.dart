import 'package:dio/dio.dart';

class ExaSearch {
  final Dio _dio;
  String apiKey;

  ExaSearch({required this.apiKey}) : _dio = Dio();

  void updateApiKey(String key) {
    apiKey = key;
  }

  Future<Map<String, String>?> search(String query) async {
    if (apiKey.isEmpty) return null;

    try {
      final response = await _dio.post(
        'https://api.exa.ai/search',
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
          headers: {'Content-Type': 'application/json', 'x-api-key': apiKey},
        ),
        data: {
          'query': 'how to dispose of $query in India waste management',
          'numResults': 3,
          'type': 'neural',
          'contents': {
            'text': {'maxCharacters': 1000},
          },
        },
      );

      final results = response.data['results'] as List;
      if (results.isEmpty) return null;

      final topResult = results[0];
      return {
        'title': topResult['title'] ?? '',
        'text': topResult['text'] ?? topResult['highlight'] ?? '',
        'url': topResult['url'] ?? '',
      };
    } catch (e) {
      print('[ExaSearch] Search failed: $e');
      return null;
    }
  }
}
