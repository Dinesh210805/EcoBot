import 'dart:io';

import 'package:ecobot_app/core/ai/cloud_classifier.dart';
import 'package:ecobot_app/core/ai/gemma_service.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/ai/safety_guard.dart';
import 'package:ecobot_app/core/data/correction_store.dart';
import 'package:ecobot_app/core/data/lookup.dart';
import 'package:ecobot_app/core/rag/retriever.dart';
import 'package:ecobot_app/core/services/connectivity_service.dart';
import 'package:ecobot_app/models/waste_classification.dart';

/// Routes an item through the classification cascade, cheapest first.
///
///   0. **The user's correction** for this item, if they made one.
///   1. **Pack lookup**: an exact name or alias answers at high confidence.
///      A keyword hit is only a substring guess, so it is held back.
///   2. **On-device Gemma 4 + RAG**: offline, private, free.
///   3. **Cloud provider**: only if the user configured one and is online.
///   4. **The held-back keyword guess**, at medium confidence.
///   5. **Ask the user**: `unknown` plus one specific question, never a
///      default bin.
///
/// - Contract: every answer leaves through [classify], which applies
///   `SafetyGuard`.
class ClassificationService {
  ClassificationService({
    required this.lookup,
    required this.corrections,
    required this.gemma,
    required this.retriever,
    required this.cloudClassifier,
    required this.connectivity,
    this.allowCloudFallback = true,
  });

  /// The pack index, loaded once (see `lookupIndexProvider`).
  final Future<LookupIndex> Function() lookup;
  final CorrectionStore corrections;
  final GemmaService gemma;
  final Retriever retriever;
  final CloudClassifier cloudClassifier;
  final ConnectivityService connectivity;

  /// Whether to consult a configured cloud provider when on-device fails.
  final bool allowCloudFallback;

  /// How many replies to a clarifying question the cascade accepts (F3).
  static const int maxReplies = 2;

  /// Classify [itemName] and apply the safety guardrail to whatever answers.
  ///
  /// [replies] are the user's answers to earlier clarifying questions, oldest
  /// first. They are joined to the item ("cell: AA battery"), and that joined
  /// text goes through the same cascade and the same guard, so a hazard named
  /// only in a reply is still caught. Only the first [maxReplies] are used.
  /// With [maxReplies] replies and still no category, the answer stops asking
  /// (method `clarify_exhausted`).
  ///
  /// The guardrail is applied here, at a single choke point, rather than inside
  /// each classifier. Every tier — SQLite, the bundled keyword table, the
  /// on-device model, a cloud provider — can be wrong about a battery, and a
  /// guardrail that only wrapped the model would leave the other three
  /// unprotected. One entry point means no path can bypass it.
  Future<ClassificationResult> classify(
    String itemName, {
    List<String> replies = const [],
  }) async {
    final used = [
      for (final reply in replies.take(maxReplies))
        if (reply.trim().isNotEmpty) reply.trim(),
    ];
    final query = [itemName.trim(), ...used].join(': ');
    var result = await _classifyInternal(query);
    if (used.length == maxReplies &&
        result.classification.category == PromptContract.unknownCategory) {
      result = _giveUp(query, result.responseTimeMs);
    }
    return _applyGuardrail(query, result);
  }

  /// The last answer after [maxReplies] replies: still unknown, but no more
  /// questions, and one thing the user can do.
  ClassificationResult _giveUp(String query, int elapsedMs) {
    return ClassificationResult(
      classification: WasteClassification.fromContract(
        {
          ...PromptContract.unknownAnswer(''),
          'clarification_question': null,
          'reason': 'EcoBot could not place this item from the details given.',
          'preparation_steps': const [
            'Take it to your local waste collection point and ask there.',
          ],
        },
        itemName: query,
        source: ClassificationSource.local,
      ),
      method: 'clarify_exhausted',
      responseTimeMs: elapsedMs,
    );
  }

  ClassificationResult _applyGuardrail(
    String item,
    ClassificationResult result,
  ) {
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

    final index = await lookup();
    final corrected = await _timed(
      () => corrections.categoryFor(index.canonicalKey(query)),
    );
    final category = corrected.value;
    if (category != null) {
      return ClassificationResult(
        classification: WasteClassification.fromContract(
          correctionAnswer(category),
          itemName: query,
          source: ClassificationSource.correction,
        ),
        method: 'correction',
        responseTimeMs: corrected.elapsedMs,
      );
    }

    final hit = await _timed(() async => index.find(query));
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

  /// Stores the user's [category] for [item], unless the safety guard would
  /// overrule it.
  ///
  /// - Contract: a refused correction stores nothing. A saved one answers
  ///   [item] and its aliases from then on, still through the guard in
  ///   [classify], so a later lexicon change wins over an old correction.
  /// - Fails: throws [ArgumentError] for `unknown` or a category not in
  ///   `PromptContract.binTable` (a caller bug; the UI offers only real bins).
  Future<CorrectionOutcome> correct(String item, String category) async {
    if (category == PromptContract.unknownCategory ||
        !PromptContract.binTable.containsKey(category)) {
      throw ArgumentError.value(category, 'category', 'not a bin category');
    }
    final query = item.trim();
    final guarded = SafetyGuard.guard(query, correctionAnswer(category));
    if (guarded.didOverride) {
      return CorrectionRefused(
        keptCategory: guarded.answer['category'] as String,
        reason: guarded.answer['reason'] as String,
      );
    }
    final index = await lookup();
    await corrections.save(index.canonicalKey(query), category);
    return const CorrectionSaved();
  }

  /// The answer a correction gives: the user's bin, high confidence, no steps.
  ///
  /// - Why no steps and `recyclable: false`: the user picked a bin, not how to
  ///   prepare the item, and the pack's steps belong to the pack's category.
  ///   The guard adds a safety note where one applies.
  static Map<String, dynamic> correctionAnswer(String category) {
    final spec = PromptContract.binTable[category]!;
    return <String, dynamic>{
      'category': category,
      'bin_color': spec.color,
      'bin_label': spec.label,
      'recyclable': false,
      'confidence': 'high',
      'reason': 'You marked this as ${spec.label}.',
      'preparation_steps': const <String>[],
      'safety_notes': null,
      'special_facility_required':
          category == 'hazardous' || category == 'e_waste',
      'clarification_question': null,
    };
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
    final notes = await retriever.retrieve(query);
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
      modelId: gemma.modelId,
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
    this.retrievedNotes = const [],
    this.safetyOverride,
    this.modelId,
  });

  /// Which model answered (`GemmaService.modelId` on device, the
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
    List<String>? retrievedNotes,
    String? safetyOverride,
    String? modelId,
  }) {
    return ClassificationResult(
      classification: classification ?? this.classification,
      method: method ?? this.method,
      responseTimeMs: responseTimeMs ?? this.responseTimeMs,
      retrievedNotes: retrievedNotes ?? this.retrievedNotes,
      safetyOverride: safetyOverride ?? this.safetyOverride,
      modelId: modelId ?? this.modelId,
    );
  }

  final WasteClassification classification;

  /// Which stage answered: `lookup`, `lookup_keyword`, `on_device`,
  /// `on_device_rag`, `cloud`, `needs_clarification`, …
  final String method;
  final int responseTimeMs;

  /// Knowledge-base passages shown to the model. Surfacing these in a "why?"
  /// panel is what makes an on-device answer auditable instead of a black box.
  final List<String> retrievedNotes;

  /// True when this ran without touching the network at all.
  bool get isFullyOffline => offlineMethods.contains(method);

  /// The [method] values whose answer never touched the network.
  static const Set<String> offlineMethods = {
    'clarify_exhausted',
    'correction',
    'lookup',
    'lookup_keyword',
    'on_device',
    'on_device_rag',
  };
}
