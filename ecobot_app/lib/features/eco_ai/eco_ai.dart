import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart' as share_plus;
import 'package:ecobot_app/models/waste_classification.dart';
import 'package:ecobot_app/providers.dart';
import 'package:ecobot_app/core/eco/eco_impact.dart';

class EcoAIScreen extends ConsumerStatefulWidget {
  const EcoAIScreen({super.key});

  @override
  ConsumerState<EcoAIScreen> createState() => _EcoAIScreenState();
}

class _EcoAIScreenState extends ConsumerState<EcoAIScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _picker = ImagePicker();
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _hasSpeech = false;
  bool _isListening = false;
  bool _isThinking = false;

  final List<_ChatMessage> _messages = [];
  final List<Map<String, String>> _messageHistory = [];

  @override
  void initState() {
    super.initState();
    _initSpeech();
    _messages.add(
      _ChatMessage(
        text:
            'Hi! I\'m Eco AI. Tell me what waste item you have, or use the camera / mic to identify it.',
        isUser: false,
        isWelcome: true,
      ),
    );
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    _speech.stop();
    super.dispose();
  }

  void _initSpeech() async {
    _hasSpeech = await _speech.initialize();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _listen() async {
    if (!_hasSpeech) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Speech not available on this device')),
        );
      return;
    }
    if (_isListening) {
      _speech.stop();
      setState(() => _isListening = false);
      return;
    }
    setState(() => _isListening = true);
    _speech.listen(
      onResult: (result) {
        setState(() => _textController.text = result.recognizedWords);
        if (result.finalResult) {
          setState(() => _isListening = false);
          _sendMessage();
        }
      },
      listenOptions: stt.SpeechListenOptions(
        listenFor: const Duration(seconds: 10),
        localeId: 'en_IN',
      ),
    );
  }

  Future<void> _pickFromGallery() async {
    try {
      final xFile = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (xFile == null) return;
      _addUserMessage('📷 [Image selected]');
      await _classifyImage(imageFile: File(xFile.path));
    } catch (_) {}
  }

  Future<void> _takePhoto() async {
    try {
      final xFile = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );
      if (xFile == null) return;
      _addUserMessage('📷 [Photo taken]');
      await _classifyImage(imageFile: File(xFile.path));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Could not open camera')));
    }
  }

  void _addUserMessage(String text) {
    setState(() => _messages.add(_ChatMessage(text: text, isUser: true)));
    _scrollToBottom();
  }

  bool _isConversational(String text) {
    final lower = text.toLowerCase().trim();
    final greetings = {
      'hi',
      'hello',
      'hey',
      'hii',
      'hiii',
      'hai',
      'yo',
      'sup',
      'good morning',
      'good afternoon',
      'good evening',
    };
    final questions = {
      'how are you',
      'what\'s up',
      'whats up',
      'how\'s it going',
      'how are you doing',
      'who are you',
      'what can you do',
      'what is your name',
      'your name',
      'tell me about yourself',
      'help',
      'what do you do',
    };
    final short = lower.length <= 5 && greetings.contains(lower);
    final asking = questions.any((q) => lower.contains(q));
    return short || asking;
  }

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    _textController.clear();
    _addUserMessage(text);

    setState(() => _isThinking = true);
    _scrollToBottom();

    final chatService = ref.read(chatServiceProvider);
    final classService = ref.read(classificationServiceProvider);

    final isChatty = _isConversational(text);

    final chatResponse = await chatService.sendMessage(
      text,
      history: _messageHistory,
    );

    if (chatResponse != null) {
      _messageHistory.add({'role': 'user', 'content': text});
      _messageHistory.add({'role': 'assistant', 'content': chatResponse});
      if (_messageHistory.length > 10) {
        _messageHistory.removeRange(0, _messageHistory.length - 10);
      }
    }

    if (isChatty) {
      setState(() {
        _isThinking = false;
        _messages.add(
          _ChatMessage(
            text:
                chatResponse ??
                'Hi! How can I help you with waste management today?',
            isUser: false,
          ),
        );
      });
      _scrollToBottom();
      return;
    }

    final classResult = await classService.classify(text);

    if (classResult.classification.confidence != 'low') {
      final c = classResult.classification;
      final isOnDevice =
          classResult.method == 'local_db' ||
          classResult.method == 'local_model';
      final co2 = co2Saved(isOnDevice);


      setState(() {
        _isThinking = false;
        _messages.add(
          _ChatMessage(
            classification: c,
            method: classResult.method,
            responseTimeMs: classResult.responseTimeMs,
            isUser: false,
          ),
        );
        if (co2 > 0) {
          _messages.add(
            _ChatMessage(
              text: '♻️ On-device — saved ${co2.toStringAsFixed(1)}g CO₂',
              isUser: false,
              isEcoTip: true,
            ),
          );
        }
      });
      await ref
          .read(historyServiceProvider)
          .saveClassification(classResult, inputKind: 'text');
    } else if (chatResponse != null) {
      setState(() {
        _isThinking = false;
        _messages.add(_ChatMessage(text: chatResponse, isUser: false));
      });
    } else {
      setState(() {
        _isThinking = false;
        _messages.add(
          _ChatMessage(
            text:
                'Sorry, I couldn\'t process that. Try rephrasing or use the camera.',
            isUser: false,
          ),
        );
      });
    }
    _scrollToBottom();
  }

  Future<void> _classifyImage({required File imageFile}) async {
    setState(() => _isThinking = true);
    _scrollToBottom();

    final service = ref.read(classificationServiceProvider);
    final result = await service.classifyImageFile(imageFile);

    if (result.classification.confidence != 'low') {
      final c = result.classification;
      final isOnDevice =
          result.method == 'local_db' || result.method == 'local_model';
      final co2 = co2Saved(isOnDevice);


      setState(() {
        _isThinking = false;
        _messages.add(
          _ChatMessage(
            classification: c,
            method: result.method,
            responseTimeMs: result.responseTimeMs,
            isUser: false,
          ),
        );
        if (co2 > 0) {
          _messages.add(
            _ChatMessage(
              text: '♻️ On-device — saved ${co2.toStringAsFixed(1)}g CO₂',
              isUser: false,
              isEcoTip: true,
            ),
          );
        }
      });
      await ref
          .read(historyServiceProvider)
          .saveClassification(result, inputKind: 'photo');
    } else {
      setState(() {
        _isThinking = false;
        _messages.add(
          _ChatMessage(
            text: 'Couldn\'t identify from image. Try describing it in text.',
            isUser: false,
          ),
        );
      });
    }
    _scrollToBottom();
  }

  void _shareResult(WasteClassification c, String method) {
    final sv = scrapValue(c.category);
    final text =
        '♻️ EcoBot Classification\n\n'
        'Item: ${c.itemName}\n'
        'Bin: ${c.binLabel} (${c.binColor.toUpperCase()})\n'
        'Recyclable: ${c.recyclable ? "Yes" : "No"}\n'
        '${sv > 0 ? "Scrap value: ₹$sv/kg\n" : ""}'
        'Confidence: ${c.confidence}\n'
        'Source: $method\n\n'
        'Classify your waste with EcoBot!';
    share_plus.Share.share(text);
  }

  Widget _buildMessage(_ChatMessage msg, ColorScheme cs) {
    if (msg.isWelcome) {
      return Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: cs.primary.withValues(alpha: 0.15)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.eco, size: 20, color: cs.primary),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    msg.text,
                    style: TextStyle(
                      fontSize: 14,
                      color: cs.primary,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (msg.isEcoTip) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            const Spacer(flex: 2),
            Expanded(
              flex: 5,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.energy_savings_leaf,
                      size: 16,
                      color: cs.primary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        msg.text,
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.primary,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Spacer(flex: 2),
          ],
        ),
      );
    }

    if (msg.classification != null) {
      return _buildResultCard(msg, cs);
    }

    final isUser = msg.isUser;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: isUser
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isUser) ...[
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: cs.primary,
              ),
              child: Icon(Icons.eco, size: 16, color: cs.onPrimary),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              decoration: BoxDecoration(
                color: isUser ? cs.primary : cs.surfaceContainerHigh,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: isUser ? const Radius.circular(18) : Radius.zero,
                  bottomRight: isUser ? Radius.zero : const Radius.circular(18),
                ),
              ),
              child: Text(
                msg.text,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: isUser ? cs.onPrimary : cs.onSurface,
                ),
              ),
            ),
          ),
          if (isUser) ...[
            const SizedBox(width: 8),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.person, size: 16, color: cs.primary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildResultCard(_ChatMessage msg, ColorScheme cs) {
    final c = msg.classification!;
    final binColor = Color(int.parse(c.binColorHex.replaceFirst('#', '0xFF')));
    final sv = scrapValue(c.category);
    final sell = sellUrl(c.category);
    final isOnDevice = msg.method == 'local_db' || msg.method == 'local_model';

    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: cs.primary,
            ),
            child: Icon(Icons.eco, size: 16, color: cs.onPrimary),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: binColor.withValues(alpha: 0.2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: binColor,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        c.itemName,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.confidence == 'high'
                              ? cs.primary.withValues(alpha: 0.12)
                              : c.confidence == 'medium'
                              ? const Color(0xFFFFF8E1).withValues(alpha: 0.2)
                              : const Color(0xFFFFEBEE).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          c.confidence.toUpperCase(),
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: c.confidence == 'high'
                                ? cs.primary
                                : c.confidence == 'medium'
                                ? const Color(0xFFF57F17)
                                : const Color(0xFFC62828),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: binColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${c.binLabel} (${c.binColor.toUpperCase()} BIN)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: binColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    c.reason,
                    style: TextStyle(
                      fontSize: 13,
                      color: cs.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  if (c.preparationSteps.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    ...c.preparationSteps.asMap().entries.map(
                      (e) => Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${e.key + 1}. ',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurface,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                e.value,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (c.safetyNotes != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEBEE).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 16,
                            color: Color(0xFFEF5350),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              c.safetyNotes!,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFFEF5350),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (sv > 0) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(
                          Icons.monetization_on_outlined,
                          size: 16,
                          color: Color(0xFF34D399),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '₹$sv/kg',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF34D399),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            scrapTip(c.category),
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    if (sell != null) ...[
                      const SizedBox(height: 6),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => launchUrl(
                            Uri.parse(sell),
                            mode: LaunchMode.externalApplication,
                          ),
                          icon: const Icon(Icons.open_in_new, size: 14),
                          label: const Text(
                            'Sell Online',
                            style: TextStyle(fontSize: 12),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: cs.primary,
                            side: BorderSide(
                              color: cs.primary.withValues(alpha: 0.3),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isOnDevice
                              ? cs.primary.withValues(alpha: 0.12)
                              : cs.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isOnDevice ? Icons.eco : Icons.cloud,
                              size: 12,
                              color: isOnDevice
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              isOnDevice ? 'Edge AI' : 'via cloud',
                              style: TextStyle(
                                fontSize: 10,
                                color: isOnDevice
                                    ? cs.primary
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${msg.responseTimeMs}ms',
                        style: TextStyle(
                          fontSize: 10,
                          color: cs.onSurfaceVariant.withValues(alpha: 0.5),
                        ),
                      ),
                      const Spacer(),
                      GestureDetector(
                        onTap: () => _shareResult(c, msg.method),
                        child: Icon(
                          Icons.share,
                          size: 16,
                          color: cs.onSurfaceVariant.withValues(alpha: 0.5),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            itemCount: _messages.length + (_isThinking ? 1 : 0),
            itemBuilder: (ctx, i) {
              if (i >= _messages.length) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: cs.primary,
                        ),
                        child: Icon(Icons.eco, size: 16, color: cs.onPrimary),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: cs.primary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Thinking...',
                              style: TextStyle(
                                fontSize: 13,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }
              return _buildMessage(_messages[i], cs);
            },
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: cs.surface,
            boxShadow: [
              BoxShadow(
                color: cs.shadow.withValues(alpha: 0.25),
                blurRadius: 8,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.camera_alt_outlined,
                            size: 20,
                            color: cs.onSurfaceVariant,
                          ),
                          onPressed: _isThinking ? null : _takePhoto,
                          tooltip: 'Camera',
                          style: IconButton.styleFrom(
                            shape: const CircleBorder(),
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.photo_library_outlined,
                            size: 20,
                            color: cs.onSurfaceVariant,
                          ),
                          onPressed: _isThinking ? null : _pickFromGallery,
                          tooltip: 'Gallery',
                          style: IconButton.styleFrom(
                            shape: const CircleBorder(),
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            _isListening ? Icons.mic : Icons.mic_none,
                            size: 20,
                            color: _isListening
                                ? const Color(0xFFC62828)
                                : cs.onSurfaceVariant,
                          ),
                          onPressed: _isThinking ? null : _listen,
                          tooltip: 'Voice',
                          style: IconButton.styleFrom(
                            shape: const CircleBorder(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _textController,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: InputDecoration(
                        hintText: 'Ask about any waste item...',
                        hintStyle: TextStyle(
                          fontSize: 14,
                          color: cs.onSurfaceVariant.withValues(alpha: 0.5),
                        ),
                        filled: true,
                        fillColor: cs.surfaceContainerHigh,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide(
                            color: cs.primary.withValues(alpha: 0.3),
                          ),
                        ),
                      ),
                      style: TextStyle(fontSize: 14, color: cs.onSurface),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: _isThinking ? null : _sendMessage,
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: cs.primary,
                      ),
                      child: Icon(
                        Icons.send_rounded,
                        size: 20,
                        color: cs.onPrimary.withValues(
                          alpha: _isThinking ? 0.4 : 1.0,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ChatMessage {
  final String text;
  final bool isUser;
  final bool isWelcome;
  final bool isEcoTip;
  final WasteClassification? classification;
  final String method;
  final int responseTimeMs;

  _ChatMessage({
    this.text = '',
    required this.isUser,
    this.isWelcome = false,
    this.isEcoTip = false,
    this.classification,
    this.method = '',
    this.responseTimeMs = 0,
  });
}
