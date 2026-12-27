// Row layout, token field and licence links adapted from flutter_gemma's
// example/lib/model_download_screen.dart:
//
// Copyright (c) 2024 Sasha Denisov
// Licensed under the MIT License (see THIRD_PARTY_NOTICES.md).

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ecobot_app/core/ai/model_catalog.dart';
import 'package:ecobot_app/core/ai/model_manager.dart';
import 'package:ecobot_app/core/ai/model_state.dart';
import 'package:ecobot_app/core/ui/glass_card.dart';
import 'package:ecobot_app/core/ui/eco_icons.dart';

const _tokensUrl = 'https://huggingface.co/settings/tokens';

/// Settings → On-device model: one row per allowlisted model, "use a file
/// already on this phone", and the optional Hugging Face token.
///
/// - Contract: holds no model logic; every button calls `ModelManager`, and
///   every row is drawn from `ModelState`.
class ModelsScreen extends ConsumerWidget {
  const ModelsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(modelCatalogProvider);
    final state = ref.watch(modelManagerProvider);
    final ram = ref.watch(deviceFactsProvider).valueOrNull?.totalRamBytes;
    final busy = state is ModelDownloading || state is ModelVerifying;

    return Scaffold(
      appBar: AppBar(title: const Text('On-device model')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const Text(
            'The model runs on this phone, offline. One model is kept at a '
            'time; a new one replaces the old one once its file is checked. '
            'Without a model, EcoBot still answers items it knows.',
          ),
          const SizedBox(height: 16),
          for (final entry in catalog.entries)
            _ModelCard(
              entry: entry,
              state: entryOf(state)?.id == entry.id ? state : null,
              lowMemory: ram != null && entry.isLowMemory(ram),
              busy: busy,
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(EcoIcons.folder),
            label: const Text('Use a model file already on this phone'),
            onPressed: busy ? null : () => _importFile(ref),
          ),
          const SizedBox(height: 24),
          const _TokenCard(),
        ],
      ),
    );
  }

  Future<void> _importFile(WidgetRef ref) async {
    final picked = await FilePicker.platform.pickFiles();
    final path = picked?.files.single.path;
    if (path == null) return;
    await ref.read(modelManagerProvider.notifier).importFile(path);
    // Phone pickers copy the file into the cache; a match was moved out of it
    // already, so this only frees a rejected copy. Desktop pickers hand over
    // the user's own file and have no cache (the call throws there).
    if (Platform.isAndroid || Platform.isIOS) {
      await FilePicker.platform.clearTemporaryFiles();
    }
  }
}

/// One model: name, size, RAM warning, and the action its state allows.
/// [state] is null when the manager's state is about another model.
class _ModelCard extends ConsumerWidget {
  const _ModelCard({
    required this.entry,
    required this.state,
    required this.lowMemory,
    required this.busy,
  });

  final ModelEntry entry;
  final ModelState? state;
  final bool lowMemory;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.read(modelManagerProvider.notifier);
    final theme = Theme.of(context);
    final sizeGb = (entry.sizeInBytes / 1000000000).toStringAsFixed(1);

    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(entry.name, style: theme.textTheme.titleMedium),
                ),
                Text('$sizeGb GB', style: theme.textTheme.bodySmall),
              ],
            ),
            if (lowMemory)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '⚠ Needs ${entry.minDeviceMemoryInGb} GB of RAM; it may '
                  'be slow or close on this phone.',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            const SizedBox(height: 10),
            _body(context, manager),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, ModelManager manager) {
    final download = FilledButton(
      onPressed: busy ? null : () => manager.download(entry),
      child: const Text('Download'),
    );
    return switch (state) {
      null || ModelAbsent() => download,
      ModelChecking() => const LinearProgressIndicator(),
      ModelDownloading(:final percent) => Row(
        children: [
          Expanded(
            child: LinearProgressIndicator(
              value: percent > 0 ? percent / 100 : null,
            ),
          ),
          const SizedBox(width: 12),
          Text('$percent%'),
          TextButton(onPressed: manager.cancel, child: const Text('Cancel')),
        ],
      ),
      ModelNeedsToken() => _NeedsToken(entry: entry, retry: download),
      ModelVerifying() => const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Checking the file…'),
          SizedBox(height: 6),
          LinearProgressIndicator(),
        ],
      ),
      ModelReady() => Row(
        children: [
          Icon(EcoIcons.check, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          const Expanded(child: Text('Ready')),
          TextButton(
            onPressed: () => _confirmDelete(context, manager),
            child: const Text('Delete'),
          ),
        ],
      ),
      ModelFailed(:final message) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          const SizedBox(height: 8),
          download,
        ],
      ),
    };
  }

  Future<void> _confirmDelete(
    BuildContext context,
    ModelManager manager,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${entry.name}?'),
        content: const Text(
          'EcoBot keeps working on items it knows. Getting the model back '
          'means downloading it again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) await manager.delete();
  }
}

/// Shown after a 401/403: what to do on Hugging Face, then retry.
class _NeedsToken extends StatelessWidget {
  const _NeedsToken({required this.entry, required this.retry});

  final ModelEntry entry;
  final Widget retry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'This model needs a Hugging Face token. Accept its licence on the '
          'model page, then paste a read token below and tap Download.',
        ),
        TextButton(
          onPressed: () => _open(entry.licenseUrl),
          child: const Text('Open the model page'),
        ),
        retry,
      ],
    );
  }
}

/// The optional Hugging Face token, kept in the keystore. Gated models need
/// it, and so does the current knowledge-base embedder.
class _TokenCard extends ConsumerStatefulWidget {
  const _TokenCard();

  @override
  ConsumerState<_TokenCard> createState() => _TokenCardState();
}

class _TokenCardState extends ConsumerState<_TokenCard> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final token = await ref.read(hfTokenStoreProvider).read();
    if (mounted && token != null) _controller.text = token;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final store = ref.read(hfTokenStoreProvider);
    final token = _controller.text.trim();
    if (token.isEmpty) {
      await store.clear();
    } else {
      await store.save(token);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Token saved on this phone.')));
  }

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Hugging Face token (optional)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              'Needed for gated models and for knowledge-base search. It is '
              'stored in the phone\'s keystore and sent only to '
              'huggingface.co. Search picks it up on the next app start.',
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _controller,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'hf_…',
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: IconButton(
                  icon: const Icon(EcoIcons.save),
                  tooltip: 'Save token',
                  onPressed: _save,
                ),
              ),
            ),
            TextButton(
              onPressed: () => _open(_tokensUrl),
              child: const Text('Create a read token on Hugging Face'),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _open(String url) =>
    launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
