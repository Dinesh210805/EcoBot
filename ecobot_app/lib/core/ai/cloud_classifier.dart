import 'dart:io';
import 'package:ecobot_app/core/ai/providers/cloud_provider.dart';
import 'package:ecobot_app/models/waste_classification.dart';

enum CloudProviderType { groq, openai, gemini, openrouter, together, custom }

class CloudClassifier {
  CloudProvider? _provider;
  CloudProviderType _providerType = CloudProviderType.groq;

  CloudClassifier();

  bool get isAvailable => _provider?.isAvailable ?? false;

  String get sourceName => _provider?.name ?? 'none';

  CloudProviderType get providerType => _providerType;

  void setProvider(CloudProvider provider) {
    _provider = provider;
  }

  /// Drops the provider, so nothing is sent off the phone.
  void clearProvider() {
    _provider = null;
  }

  void setProviderType(CloudProviderType type) {
    _providerType = type;
  }

  Future<WasteClassification?> classify(String itemName) async {
    if (_provider == null) return null;
    return _provider!.classify(itemName);
  }

  Future<WasteClassification?> classifyImage(File imageFile) async {
    if (_provider == null) return null;
    return _provider!.classifyImage(imageFile);
  }

  Future<String?> chat(List<Map<String, String>> messages) async {
    if (_provider == null) return null;
    return _provider!.chat(messages);
  }
}
