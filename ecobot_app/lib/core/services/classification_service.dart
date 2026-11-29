import 'dart:io';

import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/ai/safety_guard.dart';
import 'package:ecobot_app/core/config/app_config.dart';
import 'package:ecobot_app/core/data/lookup.dart';
import 'package:ecobot_app/core/rag/knowledge_base.dart';
import 'package:ecobot_app/core/search/exa_search.dart';
import 'package:ecobot_app/core/services/connectivity_service.dart';
import 'package:ecobot_app/models/waste_classification.dart';

/// Routes an item through the classification cascade, cheapest first.
///
///   1. **Pack lookup**: an exact name or alias answers at high confidence.
///      A keyword hit is only a substring guess, so it is held back.
///   2. **On-device Gemma 4 + RAG**: offline, private, free.
///   3. **Cloud provider**: only if the user configured one and is online.
///   4. **Web search**: opt-in, off by default. See [allowWebFallback].
///   5. **The held-back keyword guess**, at medium confidence.
///   6. **Ask the user**: `unknown` plus one specific question, never a
///      default bin.
///
/// - Contract: every answer leaves through [classify], which applies
///   `SafetyGuard`.
class ClassificationService {
  ClassificationService({
    required this.lookup,
    required this.gemma,
    required this.knowledgeBase,
    required this.cloudClassifier,
    required this.exaSearch,
    required this.connectivity,
    this.allowCloudFallback = true,
    this.allowWebFallback = false,
  });

  /// The pack index, loaded once (see `lookupIndexProvider`).
  final Future<LookupIndex> Function() lookup;
  final GemmaService gemma;
  final KnowledgeBase knowledgeBase;
  final CloudClassifier cloudClassifier;
  final ExaSearch exaSearch;
  final ConnectivityService connectivity;

  /// Whether to consult a configured cloud provider when on-device fails.
  final bool allowCloudFallback;

  /// Whether to fall back to web search. **Default false.**
  ///
  /// With a hardened on-device model plus local RAG, an unresolved item is
  /// rare, and when it happens a targeted question is a better answer than a
  /// scraped search snippet the user has to interpret themselves. Web search
  /// also needs a key, burns a monthly quota, leaks the query off-device, and
  /// breaks the offline guarantee — four costs for a worse answer.
  final bool allowWebFallback;

  /// Classify [itemName] and apply the safety guardrail to whatever answers.
  ///
  /// The guardrail is applied here, at a single choke point, rather than inside
  /// each classifier. Every tier — SQLite, the bundled keyword table, the
  /// on-device model, a cloud provider — can be wrong about a battery, and a
  /// guardrail that only wrapped the model would leave the other three
  /// unprotected. One entry point means no path can bypass it.
  Future<ClassificationResult> classify(String itemName) async {
    final result = await _classifyInternal(itemName);
    return _applyGuardrail(itemName.trim(), result);
  }

  ClassificationResult _applyGuardrail(String item, ClassificationResult result) {
    final original = result.classification;
    final guarded = SafetyGuard.guard(item, original.toContract());

    // Compare the note's *value*, not `containsKey`: toContract() always writes
    // a 'safety_notes' key (null or not), so a containsKey test is always true
    // and the fast path would never fire.
    final annotated = guarded.answer['safety_notes'] != original.safetyNotes;
    if (!guarded.didOverride && !annotated) return result;

    return result.copyWith(
      classification: WasteClassification.fromContract(
        guarded.answer,
        itemName: original.itemName,
        source: original.source,
        // Keep the original answer's identity; rebuilding from the contract
        // map would otherwise mint a new id and timestamp.
        id: original.id,
        timestamp: original.timestamp,
      ),
      safetyOverride: guarded.override,
    );
  }

  Future<ClassificationResult> _classifyInternal(String itemName) async {
    final query = itemName.trim();
    if (query.isEmpty) {
      return _ask(query, 'What item would you like to dispose of?', 'empty');
    }

    final hit = await _timed(() async => (await lookup()).find(query));
    final lookupHit = hit.value;
    if (lookupHit != null && lookupHit.match != LookupMatch.keyword) {
      return ClassificationResult(
        classification: lookupHit.toClassification(query),
        method: 'lookup',
        responseTimeMs: hit.elapsedMs,
      );
    }

    final onDevice = await _classifyOnDevice(query);
    if (onDevice != null) return onDevice;

    if (allowCloudFallback &&
        connectivity.isOnline &&
        cloudClassifier.isAvailable) {
      final cloud = await _timed(() => cloudClassifier.classify(query));
      if (cloud.value != null) {
        return ClassificationResult(
          classification: cloud.value!,
          method: 'cloud',
          responseTimeMs: cloud.elapsedMs,
          modelId: cloudClassifier.sourceName,
        );
      }
    }

    if (allowWebFallback && connectivity.isOnline) {
      final web = await _webFallback(query);
      if (web != null) return web;
    }

    // A keyword guess is better than nothing, but it is surfaced at medium
    // confidence rather than promoted to an answer.
    if (lookupHit != null) {
      return ClassificationResult(
        classification: lookupHit.toClassification(query),
        method: 'lookup_keyword',
        responseTimeMs: hit.elapsedMs,
      );
    }

    return _ask(query, _deadEndQuestion(), 'needs_clarification');
  }

  /// On-device Gemma 4, grounded on retrieved knowledge-base passages.
  ///
  /// A low-confidence answer carrying a clarification question is a *success*,
  /// not a failure — that is the behaviour the model was fine-tuned for — so it
  /// is returned rather than falling through to the cloud. Only a null (no
  /// model, or unparseable output) continues down the cascade.
  Future<ClassificationResult?> _classifyOnDevice(String query) async {
    if (!gemma.isReady) return null;

    final stopwatch = Stopwatch()..start();
    final notes = await knowledgeBase.retrieve(query);
    final answer = await gemma.classify(query, context: notes);
    stopwatch.stop();
    if (answer == null) return null;

    return ClassificationResult(
      classification: WasteClassification.fromContract(
        answer,
        itemName: query,
        source: ClassificationSource.local,
      ),
      method: notes.isEmpty ? 'on_device' : 'on_device_rag',
      responseTimeMs: stopwatch.elapsedMilliseconds,
      retrievedNotes: notes,
      modelId: AppConfig.edgeModelFileName,
    );
  }

  /// Opt-in web lookup. Returns an explicitly unresolved result.
  ///
  /// A search snippet is evidence, not a classification. It is attached as the
  /// reason alongside `unknown` so the user can read the source and decide,
  /// instead of the app inventing a bin colour from a web page it did not
  /// actually understand.
  Future<ClassificationResult?> _webFallback(String query) async {
    final stopwatch = Stopwatch()..start();
    final hit = await exaSearch.search(query);
    stopwatch.stop();
    if (hit == null) return null;

    final answer = PromptContract.unknownAnswer(
      'I found a web reference but could not confirm the category. '
      'Can you describe the material?',
    );
    answer['reason'] = hit['text']?.trim().isNotEmpty == true
        ? hit['text']!
        : 'Found a web reference for this item.';

    return ClassificationResult(
      classification: WasteClassification.fromContract(
        answer,
        itemName: query,
        source: ClassificationSource.exa,
      ),
      method: 'web_reference',
      responseTimeMs: stopwatch.elapsedMilliseconds,
      exaUrl: hit['url'],
    );
  }

  Future<ClassificationResult> classifyImageFile(File imageFile) async {
    // TODO(on-device vision): Gemma 4 E2B/E4B accept image input natively via
    // LiteRT-LM, so this should route through GemmaService once flutter_gemma's
    // multimodal path is wired up — that removes the last hard dependency on a
    // cloud provider. Until then, image classification needs the cloud.
    final stopwatch = Stopwatch()..start();

    if (connectivity.isOnline && cloudClassifier.isAvailable) {
      final result = await cloudClassifier.classifyImage(imageFile);
      stopwatch.stop();
      if (result != null) {
        return ClassificationResult(
          classification: result,
          method: 'cloud_vision',
          responseTimeMs: stopwatch.elapsedMilliseconds,
        );
      }
    }
    stopwatch.stop();

    final question = !connectivity.isOnline
        ? 'Photo recognition needs a connection right now. '
              'Can you type what the item is instead?'
        : !cloudClassifier.isAvailable
        ? 'No image provider is set up yet. '
              'What is the item? You can also add a provider in Settings.'
        : 'I could not identify that photo. What is the item?';

    return _ask(
      'Item from photo',
      question,
      'image_unresolved',
      elapsedMs: stopwatch.elapsedMilliseconds,
    );
  }

  String _deadEndQuestion() {
    if (!gemma.isReady) {
      return 'The on-device model is not downloaded yet, and this item is not '
          'in the offline database. What material is it mainly made of?';
    }
    if (!connectivity.isOnline) {
      return 'I could not place this one offline. '
          'What material is it mainly made of?';
    }
    return 'I could not place this one confidently. '
        'What material is it mainly made of?';
  }

  ClassificationResult _ask(
    String itemName,
    String question,
    String method, {
    int elapsedMs = 0,
  }) {
    return ClassificationResult(
      classification: WasteClassification.fromContract(
        PromptContract.unknownAnswer(question),
        itemName: itemName,
        source: ClassificationSource.local,
      ),
      method: method,
      responseTimeMs: elapsedMs,
    );
  }

  Future<_Timed<T>> _timed<T>(Future<T> Function() action) async {
    final stopwatch = Stopwatch()..start();
    final value = await action();
    stopwatch.stop();
    return _Timed(value, stopwatch.elapsedMilliseconds);
  }
}

class _Timed<T> {
  const _Timed(this.value, this.elapsedMs);
  final T value;
  final int elapsedMs;
}

class ClassificationResult {
  ClassificationResult({
    required this.classification,
    required this.method,
    required this.responseTimeMs,
    this.exaUrl,
    this.retrievedNotes = const [],
    this.safetyOverride,
    this.modelId,
  });

  /// Which model answered (`AppConfig.edgeModelFileName` on device, the
  /// provider name in the cloud); null for lookup and question answers.
  final String? modelId;

  /// Non-null when [SafetyGuard] changed the answer, e.g. `dry_waste->e_waste`.
  /// The UI shows this: an intervention the user cannot see is one they cannot
  /// correct, and silently overriding a model is its own kind of dishonesty.
  final String? safetyOverride;

  ClassificationResult copyWith({
    WasteClassification? classification,
    String? method,
    int? responseTimeMs,
    String? exaUrl,
    List<String>? retrievedNotes,
    String? safetyOverride,
    String? modelId,
  }) {
    return ClassificationResult(
      classification: classification ?? this.classification,
      method: method ?? this.method,
      responseTimeMs: responseTimeMs ?? this.responseTimeMs,
      exaUrl: exaUrl ?? this.exaUrl,
      retrievedNotes: retrievedNotes ?? this.retrievedNotes,
      safetyOverride: safetyOverride ?? this.safetyOverride,
      modelId: modelId ?? this.modelId,
    );
  }

  final WasteClassification classification;

  /// Which stage answered: `lookup`, `lookup_keyword`, `on_device`,
  /// `on_device_rag`, `cloud`, `web_reference`, `needs_clarification`, …
  final String method;
  final int responseTimeMs;
  final String? exaUrl;

  /// Knowledge-base passages shown to the model. Surfacing these in a "why?"
  /// panel is what makes an on-device answer auditable instead of a black box.
  final List<String> retrievedNotes;

  /// True when this ran without touching the network at all.
  bool get isFullyOffline => offlineMethods.contains(method);

  /// The [method] values whose answer never touched the network.
  static const Set<String> offlineMethods = {
    'lookup',
    'lookup_keyword',
    'on_device',
    'on_device_rag',
  };
}
