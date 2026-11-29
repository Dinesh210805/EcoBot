import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/providers/cloud_provider.dart';

class ProviderModels {
  static const Map<CloudProviderType, List<String>> fallbackModels = {
    CloudProviderType.groq: [
      'llama-3.3-70b-versatile',
      'llama-3.1-8b-instant',
      'llama-4-maverick-17b-128e-instruct',
      'llama-4-scout-17b-16e-instruct',
      'mixtral-8x7b-32768',
      'gemma2-9b-it',
      'deepseek-r1-distill-llama-70b',
    ],
    CloudProviderType.gemini: [
      'gemini-2.5-flash',
      'gemini-2.5-flash-lite',
      'gemini-2.5-pro',
    ],
    CloudProviderType.openai: ['gpt-4.1', 'gpt-4o-mini'],
    CloudProviderType.openrouter: [
      'openai/gpt-4o-mini',
      'meta-llama/llama-3.3-70b-instruct',
      'anthropic/claude-sonnet-4-20250514',
      'deepseek/deepseek-chat',
      'qwen/qwen3-coder',
    ],
    CloudProviderType.together: [
      'meta-llama/Meta-Llama-3.3-70B-Instruct-Turbo',
      'meta-llama/Llama-4-Scout-17B-16E-Instruct',
      'meta-llama/Llama-4-Maverick-17B-128E-Instruct-FP8',
      'deepseek-ai/DeepSeek-V3.1',
      'mistralai/Mixtral-8x7B-Instruct-v0.1',
      'google/gemma-2-27b-it',
    ],
    CloudProviderType.custom: [],
  };

  static Future<List<String>> fetchFromProvider(CloudProvider provider) async {
    final live = await provider.fetchModels();
    if (live.isNotEmpty) return live;
    return [];
  }

  static List<String> fallbackFor(CloudProviderType type) {
    return fallbackModels[type] ?? [];
  }

  static String defaultModel(CloudProviderType type) {
    final list = fallbackFor(type);
    return list.isNotEmpty ? list.first : '';
  }
}
