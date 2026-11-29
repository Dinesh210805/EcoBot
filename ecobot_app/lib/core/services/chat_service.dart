import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/config/app_config.dart';

class ChatService {
  final CloudClassifier cloudClassifier;

  ChatService({required this.cloudClassifier});

  Future<String?> sendMessage(
    String message, {
    List<Map<String, String>>? history,
  }) async {
    final messages = <Map<String, String>>[
      {'role': 'system', 'content': AppConfig.chatPrompt},
      ...?history,
      {'role': 'user', 'content': message},
    ];
    return cloudClassifier.chat(messages);
  }
}
