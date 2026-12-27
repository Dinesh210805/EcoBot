import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:ecobot_app/app/theme.dart';
import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/provider_models.dart';
import 'package:ecobot_app/core/data/content_updater.dart';
import 'package:ecobot_app/features/engine/engine_screen.dart';
import 'package:ecobot_app/l10n/app_localizations.dart';
import 'package:ecobot_app/providers.dart';
import 'package:ecobot_app/core/ui/eco_icons.dart';

/// Settings: the engine, the theme, an optional cloud provider, new content,
/// and about with licences.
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
          ListTile(
            leading: const Icon(EcoIcons.engine),
            title: Text(l10n.engine),
            subtitle: Text(l10n.engineExplain),
            trailing: const Icon(EcoIcons.next),
            onTap: () => openEngine(context),
          ),
          _Header(l10n.themeSection),
          const _ThemeSection(),
          // Closed until opened: it is optional, and off without a key.
          ExpansionTile(
            leading: const Icon(EcoIcons.cloud),
            title: Text(l10n.settingsCloud),
            subtitle: Text(
              ref.watch(cloudClassifierProvider).isAvailable
                  ? l10n.cloudOn
                  : l10n.cloudOff,
            ),
            childrenPadding: const EdgeInsets.symmetric(vertical: 8),
            children: const [_CloudSection()],
          ),
          const _ContentRow(),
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

/// "Aa" in [theme]'s colours: a tiny preview.
class _ThemeSample extends StatelessWidget {
  const _ThemeSample(this.theme);

  final AppTheme theme;

  @override
  Widget build(BuildContext context) {
    final data = themeFor(theme);
    return ExcludeSemantics(
      child: Container(
        width: 56,
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: data.scaffoldBackgroundColor,
          border: Border.all(color: Theme.of(context).colorScheme.outline),
          borderRadius: BorderRadius.circular(10),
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.cloudExplain),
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
                icon: Icon(_showKey ? EcoIcons.hide : EcoIcons.show),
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

/// App and data versions, and the licences page.
class _AboutSection extends ConsumerWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final packVersion = ref.watch(packVersionProvider).valueOrNull;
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
            ListTile(
              leading: const Icon(EcoIcons.document),
              title: Text(l10n.licences),
              trailing: const Icon(EcoIcons.next),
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
      leading: const Icon(EcoIcons.refresh),
      title: Text(l10n.checkContent),
      subtitle: Text(_busy ? l10n.contentChecking : l10n.checkContentExplain),
      onTap: _busy ? null : _check,
    );
  }
}
