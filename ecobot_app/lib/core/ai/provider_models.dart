import 'package:ecobot_app/core/ai/cloud_classifier.dart';

/// The model name Settings suggests for each cloud provider.
///
/// - Contract: a suggestion only; the user can type any model the provider
///   serves. `custom` has none (the user's server decides).
class ProviderModels {
  static const Map<CloudProviderType, String> _defaults = {
    CloudProviderType.groq: 'llama-3.3-70b-versatile',
    CloudProviderType.gemini: 'gemini-2.5-flash',
    CloudProviderType.openai: 'gpt-4o-mini',
    CloudProviderType.openrouter: 'openai/gpt-4o-mini',
    CloudProviderType.together: 'meta-llama/Meta-Llama-3.3-70B-Instruct-Turbo',
  };

  static String defaultModel(CloudProviderType type) => _defaults[type] ?? '';
}
