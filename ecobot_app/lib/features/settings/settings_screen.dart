import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:ecobot_app/providers.dart';
import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/provider_models.dart';
import 'package:ecobot_app/core/config/app_config.dart';
import 'package:ecobot_app/core/ai/providers/cloud_provider.dart';
import 'package:ecobot_app/core/ai/providers/openai_provider.dart';
import 'package:ecobot_app/core/ai/providers/gemini_provider.dart';
import 'package:ecobot_app/core/ai/edge_model_service.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late TextEditingController _keyCtrl;
  late TextEditingController _urlCtrl;
  late TextEditingController _exaCtrl;
  late TextEditingController _hfCtrl;
  CloudProviderType _provider = CloudProviderType.groq;
  String _model = '';
  List<String> _fetchedModels = [];
  bool _fetchingModels = false;
  bool _fetchFailed = false;
  Timer? _debounce;
  bool _saving = false;

  double _temperature = 0.7;
  int _maxTokens = 1024;
  double _topP = 1.0;

  @override
  void initState() {
    super.initState();
    final config = ref.read(apiConfigProvider);
    _provider = config.activeProvider;
    _model = _modelFor(config);
    _keyCtrl = TextEditingController(text: _keyFor(config));
    _urlCtrl = TextEditingController(text: config.openaiBaseUrl);
    _exaCtrl = TextEditingController(text: config.exaApiKey);
    _hfCtrl = TextEditingController(text: config.huggingFaceToken);
    _temperature = config.temperature;
    _maxTokens = config.maxTokens;
    _topP = config.topP;

    _keyCtrl.addListener(_onFieldChanged);
    _urlCtrl.addListener(_onFieldChanged);
    _exaCtrl.addListener(_onFieldChanged);

    if (_keyCtrl.text.trim().length >= 20) _fetchModels();
  }

  String _modelFor(ApiConfig config) {
    switch (config.activeProvider) {
      case CloudProviderType.groq:
        return config.groqModel;
      case CloudProviderType.gemini:
        return config.geminiModel;
      default:
        return config.openaiModel;
    }
  }

  String _keyFor(ApiConfig config) {
    switch (config.activeProvider) {
      case CloudProviderType.groq:
        return config.groqApiKey;
      case CloudProviderType.gemini:
        return config.geminiApiKey;
      default:
        return config.openaiApiKey;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _keyCtrl.removeListener(_onFieldChanged);
    _urlCtrl.removeListener(_onFieldChanged);
    _exaCtrl.removeListener(_onFieldChanged);
    _keyCtrl.dispose();
    _urlCtrl.dispose();
    _exaCtrl.dispose();
    _hfCtrl.dispose();
    super.dispose();
  }

  void _onFieldChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () {
      _save();
      _fetchModels();
    });
  }

  CloudProvider? _buildProvider() {
    final key = _keyCtrl.text.trim();
    if (key.isEmpty) return null;
    switch (_provider) {
      case CloudProviderType.groq:
        return GroqProvider(
          apiKey: key,
          model: _model,
          temperature: _temperature,
          maxTokens: _maxTokens,
          topP: _topP,
        );
      case CloudProviderType.gemini:
        return GeminiProvider(
          apiKey: key,
          model: _model,
          temperature: _temperature,
          maxTokens: _maxTokens,
          topP: _topP,
        );
      case CloudProviderType.openai:
        return OpenAIProvider(
          baseUrl: _urlCtrl.text.trim(),
          apiKey: key,
          model: _model,
          temperature: _temperature,
          maxTokens: _maxTokens,
          topP: _topP,
        );
      case CloudProviderType.openrouter:
        return OpenRouterProvider(
          apiKey: key,
          temperature: _temperature,
          maxTokens: _maxTokens,
          topP: _topP,
        );
      case CloudProviderType.together:
        return TogetherProvider(
          apiKey: key,
          temperature: _temperature,
          maxTokens: _maxTokens,
          topP: _topP,
        );
      case CloudProviderType.custom:
        return OpenAIProvider(
          baseUrl: _urlCtrl.text.trim(),
          apiKey: key,
          model: _model,
          temperature: _temperature,
          maxTokens: _maxTokens,
          topP: _topP,
        );
    }
  }

  Future<void> _fetchModels() async {
    final key = _keyCtrl.text.trim();
    if (key.length < 20) return;
    if (_provider == CloudProviderType.custom) return;

    final provider = _buildProvider();
    if (provider == null) return;

    setState(() {
      _fetchingModels = true;
      _fetchFailed = false;
    });
    final models = await ProviderModels.fetchFromProvider(provider);
    setState(() {
      _fetchingModels = false;
      if (models.isNotEmpty) {
        _fetchedModels = models;
        _fetchFailed = false;
        if (_model.isEmpty || !models.contains(_model)) {
          _model = models.first;
        }
      } else {
        _fetchFailed = true;
      }
    });
  }

  void _switchProvider(CloudProviderType type) async {
    final config = ref.read(apiConfigProvider);
    setState(() {
      _provider = type;
      _model = _modelFor(config);
      _keyCtrl.text = _keyFor(config);
      if (type == CloudProviderType.openai ||
          type == CloudProviderType.custom) {
        _urlCtrl.text = config.openaiBaseUrl;
      }
      _fetchedModels = [];
      _fetchFailed = false;
    });
    if (_keyCtrl.text.trim().length >= 20) _fetchModels();
    _save();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final config = ref.read(apiConfigProvider);

    switch (_provider) {
      case CloudProviderType.groq:
        config.groqApiKey = _keyCtrl.text.trim();
        config.groqModel = _model;
        break;
      case CloudProviderType.gemini:
        config.geminiApiKey = _keyCtrl.text.trim();
        config.geminiModel = _model;
        break;
      case CloudProviderType.openai:
      case CloudProviderType.openrouter:
      case CloudProviderType.together:
      case CloudProviderType.custom:
        config.openaiApiKey = _keyCtrl.text.trim();
        config.openaiModel = _model;
        break;
    }
    config.activeProvider = _provider;
    config.openaiBaseUrl = _urlCtrl.text.trim();
    config.exaApiKey = _exaCtrl.text.trim();
    config.huggingFaceToken = _hfCtrl.text.trim();
    config.temperature = _temperature;
    config.maxTokens = _maxTokens;
    config.topP = _topP;

    await config.save();
    await config.applyTo(ref.read(cloudClassifierProvider));
    ref.read(exaSearchProvider).updateApiKey(config.exaApiKey);

    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          if (_saving)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Icon(
                Icons.check_circle_outline,
                size: 20,
                color: Colors.green,
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _sectionHeader('AI Provider', Icons.cloud_outlined),
          const SizedBox(height: 10),
          _buildProviderSelector(theme),
          const SizedBox(height: 20),
          _buildProviderConfig(theme),
          const SizedBox(height: 24),
          _buildParamsCard(theme),
          const SizedBox(height: 24),
          _sectionHeader('Edge AI Model', Icons.memory),
          const SizedBox(height: 8),
          _EdgeModelCard(),
          const SizedBox(height: 24),
          _sectionHeader('Web Search Fallback', Icons.search),
          const SizedBox(height: 8),
          _buildHuggingFaceCard(theme),
          _buildExaCard(theme),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _buildProviderSelector(ThemeData theme) {
    final providers = [
      (CloudProviderType.groq, Icons.flash_on, 'Groq'),
      (CloudProviderType.gemini, Icons.auto_awesome, 'Gemini'),
      (CloudProviderType.openai, Icons.language, 'OpenAI'),
      (CloudProviderType.openrouter, Icons.hub, 'OpenRouter'),
      (CloudProviderType.together, Icons.groups, 'Together'),
      (CloudProviderType.custom, Icons.dns, 'Custom'),
    ];

    return SizedBox(
      height: 72,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: providers.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final p = providers[i];
          final isActive = p.$1 == _provider;
          return GestureDetector(
            onTap: () => _switchProvider(p.$1),
            child: Container(
              width: 80,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: isActive
                    ? theme.colorScheme.primaryContainer
                    : theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(14),
                border: isActive
                    ? Border.all(color: theme.colorScheme.primary, width: 2)
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    p.$2,
                    size: 22,
                    color: isActive
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    p.$3,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isActive
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildProviderConfig(ThemeData theme) {
    final hasKey = _keyCtrl.text.trim().isNotEmpty;
    final models = _fetchedModels.isNotEmpty
        ? _fetchedModels
        : ProviderModels.fallbackFor(_provider);
    final showUrl =
        _provider == CloudProviderType.openai ||
        _provider == CloudProviderType.custom;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  _providerIcon(_provider),
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  _providerLabel(_provider),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: hasKey
                        ? const Color(0xFF34D399).withAlpha(25)
                        : const Color(0xFFFB923C).withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    hasKey ? 'Configured' : 'No key',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: hasKey
                          ? const Color(0xFF34D399)
                          : const Color(0xFFFB923C),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _ApiKeyField(controller: _keyCtrl),
            if (showUrl) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Base URL',
                  hintText: 'https://api.openai.com/v1',
                  border: OutlineInputBorder(),
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            _buildModelSection(theme, hasKey, models),
          ],
        ),
      ),
    );
  }

  Widget _buildModelSection(ThemeData theme, bool hasKey, List<String> models) {
    if (!hasKey) {
      return Row(
        children: [
          Icon(
            Icons.info_outline,
            size: 14,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Text(
            'Enter API key to load available models',
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    if (_fetchingModels) {
      return Row(
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          const Text('Loading models...', style: TextStyle(fontSize: 13)),
        ],
      );
    }

    if (_fetchFailed && models.isEmpty) {
      return Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 16,
            color: const Color(0xFFFB923C),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Could not load models. Check your API key.',
              style: TextStyle(fontSize: 12, color: const Color(0xFFFB923C)),
            ),
          ),
        ],
      );
    }

    if (models.isEmpty) {
      return TextField(
        decoration: const InputDecoration(
          labelText: 'Model',
          border: OutlineInputBorder(),
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
        controller: TextEditingController(text: _model),
        onChanged: (v) {
          _model = v;
          _save();
        },
      );
    }

    return DropdownButtonFormField<String>(
      initialValue: models.contains(_model) ? _model : null,
      decoration: const InputDecoration(
        labelText: 'Model',
        border: OutlineInputBorder(),
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      isExpanded: true,
      items: models
          .map(
            (m) => DropdownMenuItem(
              value: m,
              child: Text(
                m,
                style: const TextStyle(fontSize: 13),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: (v) {
        if (v != null) {
          _model = v;
          _save();
        }
      },
    );
  }

  Widget _buildParamsCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.tune, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Generation Parameters',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            _ParamSlider(
              label: 'Temperature',
              value: _temperature,
              min: 0.0,
              max: 2.0,
              divisions: 40,
              display: _temperature.toStringAsFixed(2),
              onChanged: (v) {
                setState(() => _temperature = v);
                _save();
              },
            ),
            const SizedBox(height: 16),
            _ParamSlider(
              label: 'Max Tokens',
              value: _maxTokens.toDouble(),
              min: 64,
              max: 8192,
              divisions: 127,
              display: _maxTokens.toString(),
              onChanged: (v) {
                setState(() => _maxTokens = v.round());
                _save();
              },
            ),
            const SizedBox(height: 16),
            _ParamSlider(
              label: 'Top-P',
              value: _topP,
              min: 0.0,
              max: 1.0,
              divisions: 20,
              display: _topP.toStringAsFixed(2),
              onChanged: (v) {
                setState(() => _topP = v);
                _save();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHuggingFaceCard(ThemeData theme) {
    final hasToken = _hfCtrl.text.trim().isNotEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.download_outlined,
                    size: 20, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                const Text('Hugging Face token',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: hasToken
                        ? const Color(0xFF34D399).withAlpha(25)
                        : const Color(0xFFEF4444).withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    hasToken ? 'Configured' : 'Required',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: hasToken
                          ? const Color(0xFF34D399)
                          : const Color(0xFFEF4444),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'EmbeddingGemma is a gated model — without a token its download '
              'returns HTTP 401 and knowledge-base retrieval stays off. '
              'Accept the licence on the model page, then paste a read-only '
              'token here and restart the app.',
              style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _hfCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'hf_...',
                border: OutlineInputBorder(),
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExaCard(ThemeData theme) {
    final hasKey = _exaCtrl.text.trim().isNotEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.search,
                  size: 20,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Exa Search',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: hasKey
                        ? const Color(0xFF34D399).withAlpha(25)
                        : const Color(0xFFFB923C).withAlpha(25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    hasKey ? 'Configured' : 'No key',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: hasKey
                          ? const Color(0xFF34D399)
                          : const Color(0xFFFB923C),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Web search fallback when classification confidence is low',
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _exaCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Exa API Key',
                border: OutlineInputBorder(),
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _providerIcon(CloudProviderType type) {
    switch (type) {
      case CloudProviderType.groq:
        return Icons.flash_on;
      case CloudProviderType.gemini:
        return Icons.auto_awesome;
      case CloudProviderType.openai:
        return Icons.language;
      case CloudProviderType.openrouter:
        return Icons.hub;
      case CloudProviderType.together:
        return Icons.groups;
      case CloudProviderType.custom:
        return Icons.dns;
    }
  }

  String _providerLabel(CloudProviderType type) {
    switch (type) {
      case CloudProviderType.groq:
        return 'Groq';
      case CloudProviderType.gemini:
        return 'Google Gemini';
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

class _ApiKeyField extends StatefulWidget {
  final TextEditingController controller;
  const _ApiKeyField({required this.controller});

  @override
  State<_ApiKeyField> createState() => _ApiKeyFieldState();
}

class _ApiKeyFieldState extends State<_ApiKeyField> {
  bool _obscured = true;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      obscureText: _obscured,
      decoration: InputDecoration(
        labelText: 'API Key',
        border: const OutlineInputBorder(),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        suffixIcon: IconButton(
          icon: Icon(
            _obscured ? Icons.visibility_off : Icons.visibility,
            size: 18,
          ),
          onPressed: () => setState(() => _obscured = !_obscured),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        ),
      ),
    );
  }
}

class _ParamSlider extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String display;
  final ValueChanged<double> onChanged;

  const _ParamSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.display,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer.withAlpha(60),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                display,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _EdgeModelCard extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final model = ref.watch(edgeModelServiceProvider);
    final status = model.status;
    final progress = model.downloadProgress;
    final hasModel = model.modelPath != null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.memory,
                  size: 20,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Edge AI Model',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (!hasModel)
                        Text(
                          AppConfig.edgeModelLabel,
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                _statusBadge(status, theme),
              ],
            ),
            if (hasModel) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer.withAlpha(60),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: theme.colorScheme.primary.withAlpha(40),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.description,
                          size: 16,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            model.modelPath!.split(RegExp(r'[/\\]')).last,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.primary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      model.modelPath!,
                      style: TextStyle(
                        fontSize: 10,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            _EdgeModelActions(
              model: model,
              hasModel: hasModel,
              status: status,
              progress: progress,
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusBadge(EdgeModelStatus status, ThemeData theme) {
    final cs = theme.colorScheme;
    switch (status) {
      case EdgeModelStatus.notDownloaded:
        return _badge('Not downloaded', cs.onSurface.withValues(alpha: 0.4));
      case EdgeModelStatus.downloading:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: cs.primary,
              ),
            ),
            const SizedBox(width: 4),
            _badge('Downloading', cs.primary),
          ],
        );
      case EdgeModelStatus.downloaded:
        return _badge('Downloaded', cs.primary);
      case EdgeModelStatus.loading:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: const Color(0xFFFB923C),
              ),
            ),
            const SizedBox(width: 4),
            _badge('Loading', const Color(0xFFFB923C)),
          ],
        );
      case EdgeModelStatus.loaded:
        return _badge('Ready', cs.primary);
      case EdgeModelStatus.error:
        return _badge('Error', cs.error);
    }
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: color,
        ),
      ),
    );
  }
}

class _EdgeModelActions extends StatelessWidget {
  final EdgeModelService model;
  final bool hasModel;
  final EdgeModelStatus status;
  final double progress;

  const _EdgeModelActions({
    required this.model,
    required this.hasModel,
    required this.status,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (status == EdgeModelStatus.downloading) {
      return Column(
        children: [
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(value: progress, minHeight: 6),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${(progress * 100).toStringAsFixed(0)}%',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Downloading... Keep the app open.',
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => model.cancelDownload(),
              icon: const Icon(Icons.cancel_outlined, size: 18),
              label: const Text('Cancel'),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
            ),
          ),
        ],
      );
    }

    if (status == EdgeModelStatus.loading) {
      return const Row(
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 8),
          Text('Loading model...', style: TextStyle(fontSize: 13)),
        ],
      );
    }

    if (status == EdgeModelStatus.error) {
      return Column(
        children: [
          Row(
            children: [
              Icon(
                Icons.error_outline,
                size: 16,
                color: theme.colorScheme.error,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Failed. Check storage and try again.',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (!hasModel) ...[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => model.downloadModel(onProgress: (_) {}),
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Retry'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _scanForModels(context, model),
                icon: const Icon(Icons.search, size: 18),
                label: const Text('Scan Device for Models'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _pickModelFile(context),
                icon: const Icon(Icons.folder_open, size: 18),
                label: const Text('Browse Manually'),
              ),
            ),
          ] else ...[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _deleteModel(context, model),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Remove & Retry'),
                style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _pickModelFile(context),
                icon: const Icon(Icons.folder_open, size: 18),
                label: const Text('Browse Different File'),
              ),
            ),
          ],
        ],
      );
    }

    if (hasModel && status != EdgeModelStatus.loaded) {
      return Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () async {
                await model.loadModel();
              },
              icon: const Icon(Icons.play_arrow, size: 18),
              label: const Text('Load Model'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              onPressed: () => _deleteModel(context, model),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Remove Model'),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
            ),
          ),
        ],
      );
    }

    if (status == EdgeModelStatus.loaded) {
      return Column(
        children: [
          Row(
            children: [
              Icon(
                Icons.check_circle,
                size: 16,
                color: const Color(0xFF34D399),
              ),
              const SizedBox(width: 6),
              Text(
                'Model loaded and ready',
                style: TextStyle(fontSize: 12, color: const Color(0xFF34D399)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                await model.unloadModel();
              },
              icon: const Icon(Icons.unfold_less, size: 18),
              label: const Text('Unload Model'),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => model.downloadModel(onProgress: (_) {}),
            icon: const Icon(Icons.download, size: 18),
            label: const Text('Download ${AppConfig.edgeModelLabel}'),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => _scanForModels(context, model),
            icon: const Icon(Icons.search, size: 18),
            label: const Text('Scan Device for Models'),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => _pickModelFile(context),
            icon: const Icon(Icons.folder_open, size: 18),
            label: const Text('Browse Manually'),
          ),
        ),
      ],
    );
  }

  Future<void> _scanForModels(
    BuildContext context,
    EdgeModelService model,
  ) async {
    final scaffold = ScaffoldMessenger.of(context);

    scaffold.showSnackBar(
      const SnackBar(
        content: Text('Scanning device for models...'),
        duration: Duration(seconds: 2),
      ),
    );

    List<DiscoveredModel> found;
    try {
      found = await EdgeModelService.scanForModels();
    } catch (_) {
      found = [];
    }

    if (!context.mounted) return;

    if (found.isEmpty) {
      if (Platform.isAndroid) {
        final usePicker = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('No Models Found'),
            content: const Text(
              'Android 11+ restricts file access. The scan found nothing.\n\n'
              'Tap "Browse" to pick the model file manually from your phone storage.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Browse'),
              ),
            ],
          ),
        );
        if (usePicker == true) {
          await _pickModelFile(context);
        }
      } else {
        scaffold.showSnackBar(
          const SnackBar(
            content: Text('No .litertlm or .gguf models found on device.'),
          ),
        );
      }
      return;
    }

    final selected = await showModalBottomSheet<DiscoveredModel>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFF2A2A2A),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Found Models',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              '${found.length} model${found.length == 1 ? '' : 's'} found',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: found.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (ctx, i) {
                  final m = found[i];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Theme.of(
                          context,
                        ).colorScheme.primaryContainer.withAlpha(80),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.memory,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    title: Text(
                      m.fileName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    subtitle: Text(
                      '${m.sizeFormatted} • ${m.path}',
                      style: const TextStyle(fontSize: 11),
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right, size: 20),
                    onTap: () => Navigator.pop(ctx, m),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );

    if (selected == null || !context.mounted) return;

    try {
      await model.useExternalModel(selected.path);
      scaffold.showSnackBar(
        SnackBar(content: Text('Loaded ${selected.fileName}')),
      );
    } catch (e) {
      scaffold.showSnackBar(SnackBar(content: Text('Error: $e')));
    }
  }

  Future<void> _pickModelFile(BuildContext context) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
    );
    if (result == null || result.files.isEmpty) return;
    final path = result.files.single.path;
    if (path == null) return;
    try {
      await model.useExternalModel(path);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Loaded ${result.files.single.name}')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  Future<void> _deleteModel(
    BuildContext context,
    EdgeModelService model,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Model'),
        content: const Text(
          'Delete the downloaded ${AppConfig.edgeModelLabel} model?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await model.deleteModel();
    }
  }
}
