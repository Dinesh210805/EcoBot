import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_gemma_litertlm/flutter_gemma_litertlm.dart';
import 'package:flutter_gemma_embeddings/flutter_gemma_embeddings.dart';

import 'package:ecobot_app/core/ai/hf_token_store.dart';
import 'package:ecobot_app/core/ai/inference_gate.dart';
import 'package:ecobot_app/core/ai/partial_answer.dart';
import 'package:ecobot_app/core/ai/photo_name.dart';
import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/config/app_config.dart';

/// The LiteRT-LM backend to ask for on [operatingSystem] (as
/// `Platform.operatingSystem` names it); null lets the plugin try GPU, then
/// CPU.
///
/// - Why CPU on Windows: the GPU path (`libLiteRtWebGpuAccelerator.dll`)
///   crashes the whole process with an access violation on Intel Iris Xe,
///   and a native crash can't be caught, so the plugin never falls back.
PreferredBackend? preferredBackendFor(String operatingSystem) =>
    operatingSystem == 'windows' ? PreferredBackend.cpu : null;

/// How long a classification waits for the model on [operatingSystem].
///
/// - Why longer on Windows: on a laptop CPU the measured p95 is 36 s
///   (`docs/eval/windows-benchmark.md`), so the phone's 20 s cut off half the
///   answers and the weaker keyword guess answered instead. Windows waits
///   p95 × 2.
Duration generationTimeoutFor(String operatingSystem) =>
    operatingSystem == 'windows'
    ? const Duration(seconds: 72)
    : GemmaService.defaultGenerationTimeout;

/// Owns the on-device Gemma 4 runtime (LiteRT-LM through `flutter_gemma`).
///
/// - Contract: takes over once a checked `.litertlm` is on disk; getting it
///   there is `ModelManager`'s job, and `main.dart` calls [loadFromFile] when
///   the manager reports `ModelReady`.
/// - Reads: the Hugging Face token from [HfTokenStore] on [initialise].
/// - Contract: one generation at a time; a caller waits at most
///   [generationTimeout] and then gets null (see [InferenceGate]).
class GemmaService {
  GemmaService({
    this.maxTokens = 2048,
    this.generationTimeout = defaultGenerationTimeout,
    HfTokenStore? tokenStore,
  }) : _tokenStore = tokenStore ?? const HfTokenStore();

  /// Prefill + decode budget. The prompt is ~600 tokens once RAG notes are in,
  /// and the JSON answer is ~180, so 2048 leaves room for a follow-up turn
  /// without paying for KV cache the phone will never use.
  final int maxTokens;

  /// How long a classification waits for the model before the cascade moves
  /// on. LLD §6 starts at 20 s; set it to the phone's measured p95 × 2.
  static const Duration defaultGenerationTimeout = Duration(seconds: 20);

  /// [defaultGenerationTimeout] in the app; the benchmark raises it to see
  /// the model's real latency instead of the cut-off.
  final Duration generationTimeout;

  late final InferenceGate _gate = InferenceGate(timeout: generationTimeout);

  Future<void>? _initialising;
  bool _modelReady = false;
  bool _embedderReady = false;
  EmbeddingModel? _embedder;
  String? _modelId;
  final HfTokenStore _tokenStore;
  String? _lastError;
  InferenceModel? _model;

  bool get isReady => _modelReady;

  /// The allowlist id of the loaded model (`assets/models.json`); null when
  /// none is loaded.
  String? get modelId => _modelReady ? _modelId : null;

  /// True once EmbeddingGemma is installed and RAG retrieval can work.
  bool get isEmbedderReady => _embedderReady;

  /// Last actionable setup error, for display in Settings. Null when healthy.
  String? get lastError => _lastError;

  /// Registers the engine and backends. Safe to call more than once; a token
  /// saved later takes effect on the next app start.
  ///
  /// Must run before any other flutter_gemma call that touches the engine or
  /// the embedder.
  ///
  /// Why one shared future: `ModelManager`'s installer and the start-up
  /// bootstrap call this at the same time; both must wait for one init.
  Future<void> initialise() {
    return _initialising ??= _initialise().catchError((Object error) {
      _initialising = null; // let the next call retry
      throw error;
    });
  }

  Future<void> _initialise() async {
    final token = await _tokenStore.read();
    await FlutterGemma.initialize(
      // EmbeddingGemma-300M is a gated repo: without a token its download
      // returns HTTP 401 and on-device retrieval never starts. The generative
      // model may also be gated depending on which repo it is pulled from.
      huggingFaceToken: token,
      inferenceEngines: const [LiteRtLmEngine()],
      embeddingBackends: const [LiteRtEmbeddingBackend()],
    );
  }

  /// Downloads and installs EmbeddingGemma-300M if it is not already present.
  ///
  /// Without this, no vectors are available and [Retriever] answers from BM25
  /// alone (passages still come from the pack).
  ///
  /// ~180 MB at seq256 mixed precision, against ~1.1–2.5 GB for the generative
  /// model — worth fetching eagerly on first run, and it is what makes search
  /// work offline. Returns false on failure; the cascade still works without
  /// retrieval, the model just answers unaided.
  Future<bool> installEmbedder() async {
    try {
      await initialise();
      await FlutterGemma.installEmbedder()
          .modelFromNetwork(AppConfig.embedderModelUrl)
          .tokenizerFromNetwork(AppConfig.embedderTokenizerUrl)
          .install();
      _embedderReady = true;
      return true;
    } on Exception catch (error) {
      final message = error.toString();
      if (message.contains('401') || message.contains('Authentication')) {
        // The single most likely first-run failure, so name the fix rather
        // than logging a stack trace nobody can act on.
        _lastError =
            'Hugging Face rejected the embedder download (HTTP 401). '
            'EmbeddingGemma is a gated model: accept its licence at '
            'huggingface.co/litert-community/embeddinggemma-300m, then paste a '
            'read-only access token into Settings. Classification still works '
            'without it — only knowledge-base retrieval is disabled.';
      } else {
        _lastError = 'Embedder install failed: $message';
      }
      debugPrint('[GemmaService] $_lastError');
      _embedderReady = false;
      return false;
    }
  }

  /// Embeds [texts] with the installed EmbeddingGemma model: one vector per
  /// text, in order. [asQuery] picks the query or passage task prefix.
  ///
  /// - Fails: throws (an [Exception] from the plugin) when no embedder is
  ///   installed. [Retriever.addVectors] and [Retriever.retrieve] catch it.
  /// - Reads: the active embedding model, cached after the first call.
  Future<List<List<double>>> embedTexts(
    List<String> texts, {
    required bool asQuery,
  }) async {
    final model = _embedder ??= await FlutterGemma.getActiveEmbedder(
      preferredBackend: preferredBackendFor(Platform.operatingSystem),
    );
    return model.generateEmbeddings(
      texts,
      taskType: asQuery ? TaskType.retrievalQuery : TaskType.retrievalDocument,
    );
  }

  /// Loads a `.litertlm` already present on disk.
  ///
  /// Returns false rather than throwing: a missing or corrupt model is an
  /// expected state (the user may never have downloaded it), and the cascade
  /// has to carry on without it.
  Future<bool> loadFromFile(String path, {required String modelId}) async {
    try {
      await initialise();
      // gemma4, not gemmaIt: `gemmaIt` selects the Gemma 3 `<start_of_turn>`
      // marker family, which this fine-tune has never seen. The difference is
      // silent — no exception, just worse answers.
      await FlutterGemma.installModel(
        modelType: ModelType.gemma4,
        fileType: ModelFileType.litertlm,
      ).fromFile(path).install();
      // Vision on: `describe` needs it, and the vision encoder inside the
      // `.litertlm` loads only when an image is sent.
      _model = await FlutterGemma.getActiveModel(
        maxTokens: maxTokens,
        preferredBackend: preferredBackendFor(Platform.operatingSystem),
        supportImage: true,
        maxNumImages: 1,
      );
      _modelId = modelId;
      _modelReady = true;
      return true;
    } on Exception catch (error) {
      debugPrint('[GemmaService] load failed: $error');
      _modelReady = false;
      return false;
    }
  }

  /// Frees the model's native memory (weights and KV cache).
  ///
  /// - Why close: `getActiveModel` closes the old instance only when a
  ///   different model is loaded; after Delete nothing replaces it, and a
  ///   dropped reference would keep ~2.6 GB resident.
  Future<void> unload() async {
    final model = _model;
    _model = null;
    _modelReady = false;
    await model?.close();
  }

  /// Classifies [item], optionally grounded on retrieved [context] notes.
  ///
  /// Returns the repaired answer map, or null if the model produced nothing
  /// parseable. Callers must treat null as "no answer", never as a category.
  ///
  /// [earlierItem] is the item discussed just before, so a follow-up like
  /// "and the lid?" can be answered (`PromptContract.buildUserTurn`).
  ///
  /// [onPartial] hears the answer while it is written, each time a field
  /// changes; it is not called after the cut-off. See [answerFrom] for what
  /// a cut-off returns.
  Future<Map<String, dynamic>?> classify(
    String item, {
    List<String>? context,
    String? earlierItem,
    void Function(PartialAnswer partial)? onPartial,
  }) async {
    if (!_modelReady) return null;

    // Only the user turn. The system turn is a separate message that the
    // LiteRT-LM SDK renders itself — see _generate.
    final userTurn = PromptContract.buildUserTurn(
      item,
      context: context,
      earlierItem: earlierItem,
    );
    final call = _Call(onPartial);
    final finished = await _generate(
      Message.text(text: userTurn, isUser: true),
      call,
      systemInstruction: PromptContract.systemPrompt,
    );
    return answerFrom(finished, call.text.toString());
  }

  /// The answer to use from a generation: the [finished] text when the model
  /// completed, else what it had written by the cut-off ([soFar]).
  ///
  /// - Contract: always repaired (`PromptContract.repair`), so the bin comes
  ///   from the category, never from the model. A cut-off or broken answer
  ///   still counts once its category is decided (`PartialAnswer.toAnswer`);
  ///   null means no usable answer, never a category.
  /// - Why keep a cut-off answer: on a phone the slow model often has the bin
  ///   long before it finishes the steps; dropping it handed the person the
  ///   weaker keyword guess instead.
  static Map<String, dynamic>? answerFrom(String? finished, String soFar) {
    // A cut-off that lands after the last brace still has a whole answer.
    final text = finished ?? soFar;
    final parsed = PromptContract.extractJson(text);
    if (parsed == null) {
      debugPrint(
        '[GemmaService] unfinished output: '
        '${text.substring(0, text.length.clamp(0, 160))}',
      );
      return PartialAnswer.parse(text).toAnswer();
    }
    final repaired = PromptContract.repair(parsed);
    if (repaired == null) {
      debugPrint('[GemmaService] answer had no valid category: $parsed');
    }
    return repaired;
  }

  /// Writes a plain-text answer to [prompt], for `GuideChat`.
  ///
  /// - Contract: null when no model is loaded, or nothing was written before an
  ///   error. `finished` is false when [generationTimeout] cut the text, which
  ///   then holds what was written by that moment.
  /// - [onText] hears the text so far after each piece, not after the cut-off.
  Future<({String text, bool finished})?> explain({
    required String systemPrompt,
    required String prompt,
    void Function(String soFar)? onText,
  }) async {
    if (!_modelReady) return null;
    final call = _Call(null, onText: onText);
    final finished = await _generate(
      Message.text(text: prompt, isUser: true),
      call,
      systemInstruction: systemPrompt,
    );
    final text = finished ?? call.text.toString();
    if (text.trim().isEmpty) return null;
    return (text: text, finished: finished != null);
  }

  /// The everyday name of the main item in [image] (JPEG or PNG bytes), for
  /// the user to confirm before it is classified.
  ///
  /// - Contract: null means "no name" (no model, unknown, unparseable,
  ///   error or [generationTimeout]); never a guess. See [itemNameFromReply].
  Future<String?> describe(Uint8List image) async {
    if (!_modelReady) return null;
    final raw = await _generate(
      Message.withImage(text: photoNamePrompt, imageBytes: image, isUser: true),
      _Call(null),
      image: true,
    );
    return raw == null ? null : itemNameFromReply(raw);
  }

  /// One generation through [_gate]: queued behind any running one, stopped
  /// after [generationTimeout]. The text written so far is in [call].
  Future<String?> _generate(
    Message message,
    _Call call, {
    String? systemInstruction,
    bool image = false,
  }) {
    final model = _model;
    if (model == null) return Future.value();
    return _gate.run(
      () => _generateNow(
        model,
        message,
        call,
        systemInstruction: systemInstruction,
        image: image,
      ),
      onTimeout: () {
        call.timedOut = true;
        unawaited(call.chat?.stopGeneration());
      },
    );
  }

  Future<String?> _generateNow(
    InferenceModel model,
    Message message,
    _Call call, {
    String? systemInstruction,
    required bool image,
  }) async {
    if (call.timedOut) return null; // gave up while queued
    try {
      // A fresh chat per classification. Sessions are stateless by design here
      // — carrying KV cache across unrelated items would let a previous answer
      // bias the next one, and each classification is independent.
      //
      // `systemInstruction` is not a convenience: the corpus was built with a
      // real `system` turn, and for a `.litertlm` bundle off iOS flutter_gemma
      // passes message text through untouched while the LiteRT-LM SDK applies
      // the chat template. So this is the only route by which a system turn
      // reaches the model — hand-building `<|turn>system…` into the query
      // chunk instead would get wrapped a second time by the SDK.
      //
      // `supportImage` must match the message: flutter_gemma throws on an
      // image sent to a chat created without it.
      final chat = await model.createChat(
        systemInstruction: systemInstruction,
        modelType: ModelType.gemma4,
        supportImage: image,
      );
      call.chat = chat;
      try {
        // The timeout may have fired while the chat was being created.
        if (call.timedOut) return null;
        await chat.addQueryChunk(message);
        // A cut-off during the chunk had nothing to stop; don't start now.
        if (call.timedOut) return null;
        // Streamed, so the chat can show the bin before the steps are written.
        await for (final response in chat.generateChatResponseAsync()) {
          final token = _textOf(response);
          if (token == null) return null;
          call.add(token);
        }
        if (call.timedOut) return null;
        return call.text.toString();
      } finally {
        // Each chat opens its own native session; close it or it leaks.
        await chat.close();
      }
    } on Exception catch (error) {
      debugPrint('[GemmaService] inference failed: $error');
      return null;
    }
  }

  /// The answer text, or null for any response kind EcoBot does not expect.
  ///
  /// - Why a switch: `ModelResponse` is a sealed hierarchy, not a String;
  ///   `toString()` gives 'TextResponse("{...}")', which the JSON extractor
  ///   cannot parse, so every on-device answer would fall through.
  String? _textOf(ModelResponse response) {
    return switch (response) {
      TextResponse(:final token) => token,
      // Guarded against, not supported: the corpus is trained on the
      // non-thinking template, so a thinking block means the wrong chat
      // template is in play. Surface it rather than parsing reasoning as an
      // answer.
      ThinkingResponse(:final content) => _rejectThinking(content),
      FunctionCallResponse() ||
      ParallelFunctionCallResponse() => _rejectUnexpected('function call'),
    };
  }

  String? _rejectThinking(String content) {
    debugPrint(
      '[GemmaService] model emitted a thinking block — the deployed '
      'model is using a thinking chat template, but the fine-tune targets '
      'the non-thinking one. Re-export with "gemma-4", not '
      '"gemma-4-thinking". Content: '
      '${content.substring(0, content.length.clamp(0, 120))}',
    );
    return null;
  }

  String? _rejectUnexpected(String kind) {
    debugPrint(
      '[GemmaService] unexpected $kind response; EcoBot does not '
      'register any tools for classification',
    );
    return null;
  }
}

/// One generation's state, shared by the gate's action and its timeout.
class _Call {
  _Call(this.onPartial, {this.onText});

  final void Function(PartialAnswer partial)? onPartial;
  final void Function(String soFar)? onText;
  final StringBuffer text = StringBuffer();

  /// From the call, queue time included: what the person waits.
  final Stopwatch clock = Stopwatch()..start();
  bool timedOut = false;
  InferenceChat? chat;
  PartialAnswer? _lastPartial;

  /// Appends [token] and tells [onPartial] when a field it reads changed.
  void add(String token) {
    text.write(token);
    if (!timedOut) onText?.call(text.toString());
    final listener = onPartial;
    if (listener == null || timedOut) return;
    final partial = PartialAnswer.parse(text.toString());
    if (_sameFields(partial, _lastPartial)) return;
    if (partial.category != null && _lastPartial?.category == null) {
      // Read from logcat to time the early card on a phone.
      debugPrint('[GemmaService] early answer ${clock.elapsedMilliseconds} ms');
    }
    _lastPartial = partial;
    try {
      listener(partial);
    } on Exception catch (error) {
      // A display problem must not cost the answer still being written.
      debugPrint('[GemmaService] onPartial failed: $error');
    }
  }

  static bool _sameFields(PartialAnswer a, PartialAnswer? b) =>
      b != null &&
      a.item == b.item &&
      a.category == b.category &&
      a.confidence == b.confidence &&
      a.replySoFar == b.replySoFar &&
      a.replyClosed == b.replyClosed;
}
