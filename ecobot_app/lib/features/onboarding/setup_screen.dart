import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/provider_models.dart';
import 'package:ecobot_app/core/ai/providers/openai_provider.dart';
import 'package:ecobot_app/core/ai/providers/gemini_provider.dart';
import 'package:ecobot_app/core/ai/providers/cloud_provider.dart';
import 'package:ecobot_app/providers.dart';
import 'package:ecobot_app/features/onboarding/post_setup_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  int _step = 0;
  CloudProviderType _provider = CloudProviderType.groq;
  final _keyCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  String _model = '';
  bool _testing = false;
  String? _testResult;
  List<String> _fetchedModels = [];
  bool _fetchingModels = false;
  Timer? _fetchDebounce;
  bool _modelsFetched = false;

  @override
  void initState() {
    super.initState();
    _keyCtrl.addListener(_onKeyChanged);
  }

  @override
  void dispose() {
    _keyCtrl.removeListener(_onKeyChanged);
    _keyCtrl.dispose();
    _modelCtrl.dispose();
    _fetchDebounce?.cancel();
    super.dispose();
  }

  void _onKeyChanged() {
    _fetchDebounce?.cancel();
    _fetchDebounce = Timer(const Duration(milliseconds: 800), () {
      if (_keyCtrl.text.trim().length >= 20) {
        _fetchModels();
      }
    });
  }

  Future<void> _fetchModels() async {
    final key = _keyCtrl.text.trim();
    if (key.isEmpty) return;
    setState(() {
      _fetchingModels = true;
      _modelsFetched = false;
    });
    try {
      final provider = _buildProvider(apiKeyOverride: key);
      if (provider != null) {
        final models = await ProviderModels.fetchFromProvider(provider);
        if (models.isNotEmpty) {
          setState(() {
            _fetchedModels = models;
            _fetchingModels = false;
            _modelsFetched = true;
            if (!models.contains(_model)) {
              _model = models.first;
              _modelCtrl.text = _model;
            }
          });
          return;
        }
      }
    } catch (_) {}
    setState(() => _fetchingModels = false);
  }

  void _pickProvider(CloudProviderType p) {
    final models = ProviderModels.fallbackFor(p);
    setState(() {
      _provider = p;
      _model = models.isNotEmpty ? models.first : '';
      _modelCtrl.text = _model;
      _keyCtrl.clear();
      _testResult = null;
      _fetchedModels = [];
      _modelsFetched = false;
    });
  }

  Future<void> _testConnection() async {
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      final classifier = CloudClassifier();
      final provider = _buildProvider();
      if (provider == null) {
        setState(() {
          _testing = false;
          _testResult = 'No provider built';
        });
        return;
      }
      classifier.setProvider(provider);
      classifier.setProviderType(_provider);
      final result = await provider
          .classify('cardboard box')
          .timeout(const Duration(seconds: 15));
      if (result != null) {
        _testResult = 'Connected! Identified as: ${result.category}';
      } else {
        _testResult = 'Connected but got no classification back';
      }
    } catch (e) {
      _testResult =
          'Failed: ${e.toString().length > 80 ? e.toString().substring(0, 80) : e.toString()}';
    }
    setState(() => _testing = false);
  }

  CloudProvider? _buildProvider({String? apiKeyOverride}) {
    final key = apiKeyOverride ?? _keyCtrl.text.trim();
    switch (_provider) {
      case CloudProviderType.groq:
        return GroqProvider(apiKey: key, model: _model);
      case CloudProviderType.gemini:
        return GeminiProvider(apiKey: key, model: _model);
      case CloudProviderType.openai:
        return OpenAIProvider(
          baseUrl: 'https://api.openai.com/v1',
          apiKey: key,
          model: _model,
        );
      case CloudProviderType.openrouter:
        return OpenRouterProvider(apiKey: key);
      case CloudProviderType.together:
        return TogetherProvider(apiKey: key);
      case CloudProviderType.custom:
        return OpenAIProvider(
          baseUrl: 'https://api.openai.com/v1',
          apiKey: key,
          model: _model,
        );
    }
  }

  Future<void> _complete() async {
    final config = ref.read(apiConfigProvider);
    config.activeProvider = _provider;
    config.groqApiKey = _provider == CloudProviderType.groq
        ? _keyCtrl.text.trim()
        : '';
    config.geminiApiKey = _provider == CloudProviderType.gemini
        ? _keyCtrl.text.trim()
        : '';
    config.openaiApiKey =
        _provider != CloudProviderType.groq &&
            _provider != CloudProviderType.gemini
        ? _keyCtrl.text.trim()
        : '';
    switch (_provider) {
      case CloudProviderType.groq:
        config.groqModel = _model;
      case CloudProviderType.gemini:
        config.geminiModel = _model;
      default:
        config.openaiModel = _model;
    }
    await config.save();
    await config.applyTo(ref.read(cloudClassifierProvider));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('setup_complete', true);
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const PostSetupScreen()),
        (_) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              _buildStepper(theme),
              const SizedBox(height: 24),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _step == 0
                            ? 'Choose your AI provider'
                            : _step == 1
                            ? 'Enter your API key'
                            : 'Setup complete!',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _step == 0
                            ? 'Pick one provider to get started. You can change later.'
                            : _step == 1
                            ? 'Paste your API key and select a model.'
                            : 'Test your connection or finish setup.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (_step == 0) _buildProviderGrid(theme),
                      if (_step == 1) _buildKeyStep(theme),
                      if (_step == 2) _buildDoneStep(theme),
                    ],
                  ),
                ),
              ),
              _buildBottomBar(theme),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepper(ThemeData theme) {
    return Row(
      children: List.generate(3, (i) {
        final isActive = i == _step;
        final isDone = i < _step;
        return Expanded(
          child: Row(
            children: [
              if (i > 0)
                Expanded(
                  child: Container(
                    height: 2,
                    color: isDone
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outlineVariant,
                  ),
                ),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isDone
                      ? theme.colorScheme.primary
                      : isActive
                      ? theme.colorScheme.primaryContainer
                      : theme.colorScheme.surfaceContainerHighest,
                ),
                child: Center(
                  child: isDone
                      ? Icon(
                          Icons.check,
                          size: 16,
                          color: theme.colorScheme.onPrimary,
                        )
                      : Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isActive
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                ),
              ),
              if (i < 2)
                Expanded(
                  child: Container(
                    height: 2,
                    color: isDone
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outlineVariant,
                  ),
                ),
            ],
          ),
        );
      }),
    );
  }

  Widget _buildProviderGrid(ThemeData theme) {
    final providers = [
      (CloudProviderType.groq, Icons.flash_on, 'Groq', 'Fast open-source'),
      (
        CloudProviderType.gemini,
        Icons.auto_awesome,
        'Gemini',
        'Google multimodal',
      ),
      (CloudProviderType.openai, Icons.language, 'OpenAI', 'GPT models'),
      (CloudProviderType.openrouter, Icons.hub, 'OpenRouter', '300+ models'),
      (CloudProviderType.together, Icons.groups, 'Together AI', 'Open-source'),
      (CloudProviderType.custom, Icons.dns, 'Custom API', 'Bring your own'),
    ];
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: providers.map((p) {
        final selected = p.$1 == _provider;
        return GestureDetector(
          onTap: () => _pickProvider(p.$1),
          child: Container(
            width: (MediaQuery.of(context).size.width - 24 - 24 - 10) / 2,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: selected
                  ? theme.colorScheme.primaryContainer
                  : theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: selected
                  ? Border.all(color: theme.colorScheme.primary, width: 2)
                  : null,
            ),
            child: Column(
              children: [
                Icon(
                  p.$2,
                  size: 28,
                  color: selected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 8),
                Text(
                  p.$3,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: selected ? theme.colorScheme.primary : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  p.$4,
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildKeyStep(ThemeData theme) {
    final models = _modelsFetched && _fetchedModels.isNotEmpty
        ? _fetchedModels
        : ProviderModels.fallbackFor(_provider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _keyCtrl,
          obscureText: true,
          decoration: InputDecoration(
            labelText: '${_providerLabel(_provider)} API Key',
            hintText: _provider == CloudProviderType.groq
                ? 'gsk_...'
                : _provider == CloudProviderType.gemini
                ? 'AIza...'
                : 'sk-...',
            border: const OutlineInputBorder(),
            isDense: true,
            suffixIcon: _fetchingModels
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : _modelsFetched
                ? Icon(Icons.check_circle, color: theme.colorScheme.primary)
                : null,
          ),
        ),
        const SizedBox(height: 14),
        if (_fetchingModels)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Fetching available models...',
              style: TextStyle(
                fontSize: 13,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (models.isNotEmpty) ...[
          DropdownButtonFormField<String>(
            initialValue: models.contains(_model) ? _model : null,
            decoration: const InputDecoration(
              labelText: 'Model',
              border: OutlineInputBorder(),
              isDense: true,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
            isExpanded: true,
            items: models
                .map(
                  (m) => DropdownMenuItem(
                    value: m,
                    child: Text(m, style: const TextStyle(fontSize: 13)),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v != null)
                setState(() {
                  _model = v;
                  _modelCtrl.text = v;
                });
            },
          ),
        ] else ...[
          TextField(
            controller: _modelCtrl,
            decoration: const InputDecoration(
              labelText: 'Model',
              hintText: 'Enter model name',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => _model = v,
          ),
        ],
        if (_provider == CloudProviderType.custom)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: TextField(
              decoration: const InputDecoration(
                labelText: 'Base URL',
                hintText: 'https://your-api.com/v1',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) {},
            ),
          ),
      ],
    );
  }

  Widget _buildDoneStep(ThemeData theme) {
    return Column(
      children: [
        Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.check_circle,
            size: 44,
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'You\'re all set!',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Your provider is configured. Start classifying waste right away.',
          textAlign: TextAlign.center,
          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 24),
        if (_keyCtrl.text.trim().isNotEmpty) ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _testing ? null : _testConnection,
              icon: _testing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.fiber_manual_record, size: 18),
              label: Text(_testing ? 'Testing...' : 'Test Connection'),
            ),
          ),
          if (_testResult != null) ...[
            const SizedBox(height: 8),
            Text(
              _testResult!,
              style: TextStyle(
                fontSize: 13,
                color: _testResult!.startsWith('Connected')
                    ? theme.colorScheme.primary
                    : theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildBottomBar(ThemeData theme) {
    return Row(
      children: [
        if (_step > 0)
          TextButton(
            onPressed: () => setState(() => _step--),
            child: const Text('Back'),
          ),
        const Spacer(),
        FilledButton(
          onPressed: () {
            if (_step == 0) {
              setState(() => _step = 1);
            } else if (_step == 1) {
              setState(() => _step = 2);
            } else {
              _complete();
            }
          },
          child: Text(_step == 2 ? 'Start Using EcoBot' : 'Continue'),
        ),
      ],
    );
  }

  String _providerLabel(CloudProviderType type) {
    switch (type) {
      case CloudProviderType.groq:
        return 'Groq';
      case CloudProviderType.gemini:
        return 'Gemini';
      case CloudProviderType.openai:
        return 'OpenAI';
      case CloudProviderType.openrouter:
        return 'OpenRouter';
      case CloudProviderType.together:
        return 'Together AI';
      case CloudProviderType.custom:
        return 'Custom API';
    }
  }
}
