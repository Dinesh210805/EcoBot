import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/core/ai/provider_models.dart';
import 'package:ecobot_app/features/evaluation/evaluation_screen.dart';
import 'package:ecobot_app/features/models/models_screen.dart';
import 'package:ecobot_app/core/data/content_updater.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';

/// Settings: the offline model, an optional cloud provider, diagnostics, and
/// about with licences.
///
/// - Contract: cloud stays off until a key is saved; with no key
///   `ApiConfig.applyTo` builds no client (F11).
/// - Writes: `ApiConfig.save` (keys to the keystore, the rest to prefs).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          _Header(l10n.settingsModel),
          const _ModelRow(),
          _Header(l10n.settingsCloud),
          const _CloudSection(),
          _Header(l10n.themeSection),
          const _ThemeSection(),
          _Header(l10n.diagnostics),
          ListTile(
            leading: const Icon(Icons.analytics_rounded),
            title: Text(l10n.diagnostics),
            subtitle: Text(l10n.diagnosticsExplain),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const EvaluationScreen()),
            ),
          ),
          _Header(l10n.about),
          const _AboutSection(),
        ],
      ),
    );
  }
}

/// One row per `AppTheme`; picking one restyles the app at once and is saved.
class _ThemeSection extends ConsumerWidget {
  const _ThemeSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return RadioGroup<AppTheme>(
      groupValue: ref.watch(appThemeProvider),
      onChanged: (theme) {
        if (theme != null) ref.read(appThemeProvider.notifier).select(theme);
      },
      child: Column(
        children: [
          for (final theme in AppTheme.values)
            RadioListTile<AppTheme>(
              value: theme,
              title: Text(l10n.themeName(theme.name)),
              secondary: _ThemeSample(theme),
            ),
        ],
      ),
    );
  }
}

/// "Aa" in [theme]'s heading font, colours and outline: a tiny preview.
class _ThemeSample extends StatelessWidget {
  const _ThemeSample(this.theme);

  final AppTheme theme;

  @override
  Widget build(BuildContext context) {
    final data = themeFor(theme);
    final retro = data.extension<RetroStyle>()!;
    return ExcludeSemantics(
      child: Container(
        width: 56,
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: data.scaffoldBackgroundColor,
          border: Border.all(color: retro.ink, width: 1.5),
          borderRadius: BorderRadius.circular(retro.radius.clamp(0, 10)),
        ),
        child: FittedBox(
          child: Text(
            'Aa',
            style: data.textTheme.titleLarge?.copyWith(
              color: data.colorScheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

/// The offline model's state in words; opens the Models screen.
class _ModelRow extends ConsumerWidget {
  const _ModelRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final (title, status) = switch (ref.watch(modelManagerProvider)) {
      ModelChecking() => (l10n.settingsModel, l10n.modelChecking),
      ModelAbsent(:final entry) => (entry.name, l10n.modelNotDownloaded),
      ModelDownloading(:final entry, :final percent) => (
        entry.name,
        l10n.modelDownloading(percent),
      ),
      ModelNeedsToken(:final entry) => (entry.name, l10n.modelNeedsToken),
      ModelVerifying(:final entry) => (entry.name, l10n.modelChecking),
      ModelReady(:final entry) => (entry.name, l10n.modelReady),
      ModelFailed(:final entry) => (entry.name, l10n.modelProblem),
    };
    return ListTile(
      leading: const Icon(Icons.memory_rounded),
      title: Text(title),
      subtitle: Text(status),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const ModelsScreen())),
    );
  }
}

/// Provider, key and model name for the optional cloud tier.
class _CloudSection extends ConsumerStatefulWidget {
  const _CloudSection();

  @override
  ConsumerState<_CloudSection> createState() => _CloudSectionState();
}

class _CloudSectionState extends ConsumerState<_CloudSection> {
  static const _names = {
    CloudProviderType.groq: 'Groq',
    CloudProviderType.gemini: 'Google Gemini',
    CloudProviderType.openai: 'OpenAI',
    CloudProviderType.openrouter: 'OpenRouter',
    CloudProviderType.together: 'Together AI',
    CloudProviderType.custom: 'OpenAI-compatible (custom URL)',
  };

  late CloudProviderType _provider;
  final _key = TextEditingController();
  final _model = TextEditingController();
  final _baseUrl = TextEditingController();
  bool _showKey = false;

  @override
  void initState() {
    super.initState();
    final config = ref.read(apiConfigProvider);
    _provider = config.activeProvider;
    _baseUrl.text = config.openaiBaseUrl;
    _fillFrom(_provider);
  }

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    _baseUrl.dispose();
    super.dispose();
  }

  /// Shows the saved key and model for [type].
  void _fillFrom(CloudProviderType type) {
    final config = ref.read(apiConfigProvider);
    final (key, model) = switch (type) {
      CloudProviderType.groq => (config.groqApiKey, config.groqModel),
      CloudProviderType.gemini => (config.geminiApiKey, config.geminiModel),
      _ => (config.openaiApiKey, config.openaiModel),
    };
    _key.text = key;
    _model.text = model.isEmpty ? ProviderModels.defaultModel(type) : model;
  }

  Future<void> _save() async {
    final config = ref.read(apiConfigProvider);
    final key = _key.text.trim();
    final model = _model.text.trim();
    config.activeProvider = _provider;
    switch (_provider) {
      case CloudProviderType.groq:
        config.groqApiKey = key;
        config.groqModel = model;
      case CloudProviderType.gemini:
        config.geminiApiKey = key;
        config.geminiModel = model;
      case CloudProviderType.openai ||
          CloudProviderType.openrouter ||
          CloudProviderType.together ||
          CloudProviderType.custom:
        config.openaiApiKey = key;
        config.openaiModel = model;
        config.openaiBaseUrl = _baseUrl.text.trim();
    }
    await config.save();
    await config.applyTo(ref.read(cloudClassifierProvider));
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).saved)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cloudOn = ref.read(cloudClassifierProvider).isAvailable;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(cloudOn ? l10n.cloudExplain : l10n.cloudOff),
          const SizedBox(height: 12),
          DropdownButtonFormField<CloudProviderType>(
            initialValue: _provider,
            decoration: InputDecoration(labelText: l10n.provider),
            items: [
              for (final entry in _names.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: (type) {
              if (type == null) return;
              setState(() => _provider = type);
              _fillFrom(type);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _key,
            obscureText: !_showKey,
            decoration: InputDecoration(
              labelText: l10n.apiKey,
              suffixIcon: IconButton(
                tooltip: l10n.showKey,
                icon: Icon(
                  _showKey
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                ),
                onPressed: () => setState(() => _showKey = !_showKey),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _model,
            decoration: InputDecoration(labelText: l10n.modelName),
          ),
          if (_provider == CloudProviderType.custom) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _baseUrl,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(labelText: l10n.baseUrl),
            ),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton(onPressed: _save, child: Text(l10n.save)),
          ),
        ],
      ),
    );
  }
}

/// App, data and model versions, and the licences page.
class _AboutSection extends ConsumerWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final packVersion = ref.watch(packVersionProvider).valueOrNull;
    final modelId = ref.watch(gemmaServiceProvider).modelId;
    return FutureBuilder<PackageInfo>(
      future: PackageInfo.fromPlatform(),
      builder: (context, info) {
        final version = info.data?.version ?? '';
        return Column(
          children: [
            ListTile(title: Text(l10n.appVersion), subtitle: Text(version)),
            ListTile(
              title: Text(l10n.dataVersion),
              subtitle: Text(packVersion?.toString() ?? l10n.none),
            ),
            const _ContentRow(),
            ListTile(
              title: Text(l10n.modelId),
              subtitle: Text(modelId ?? l10n.none),
            ),
            ListTile(
              leading: const Icon(Icons.description_rounded),
              title: Text(l10n.licences),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => showLicensePage(
                context: context,
                applicationName: l10n.appTitle,
                applicationVersion: version,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// "Check for new content": the only thing in EcoBot that looks for updates,
/// and only when tapped.
class _ContentRow extends ConsumerStatefulWidget {
  const _ContentRow();

  @override
  ConsumerState<_ContentRow> createState() => _ContentRowState();
}

class _ContentRowState extends ConsumerState<_ContentRow> {
  bool _busy = false;

  Future<void> _check() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final outcome = await ref.read(contentUpdateProvider)();
    if (mounted) setState(() => _busy = false);
    final message = switch (outcome) {
      ContentUpdate.updated => l10n.contentUpdated,
      ContentUpdate.upToDate => l10n.contentUpToDate,
      ContentUpdate.failed => l10n.contentFailed,
    };
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListTile(
      leading: const Icon(Icons.sync_rounded),
      title: Text(l10n.checkContent),
      subtitle: Text(_busy ? l10n.contentChecking : l10n.checkContentExplain),
      onTap: _busy ? null : _check,
    );
  }
}
