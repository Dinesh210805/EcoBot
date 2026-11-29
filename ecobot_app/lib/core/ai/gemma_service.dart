import 'package:flutter/foundation.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_gemma_litertlm/flutter_gemma_litertlm.dart';
import 'package:flutter_gemma_embeddings/flutter_gemma_embeddings.dart';
import 'package:flutter_gemma_rag_sqlite/flutter_gemma_rag_sqlite.dart';

import 'package:ecobot_app/core/ai/prompt_contract.dart';
import 'package:ecobot_app/core/config/app_config.dart';

/// Owns the on-device Gemma 4 runtime.
///
/// Replaces the `MethodChannel('com.ecobot.ecobot_app/litertlm')` in
/// [EdgeModelService], which had no native implementation behind it — every
/// call would have thrown `MissingPluginException` at runtime. `flutter_gemma`
/// binds the same LiteRT-LM C++ engine Google ships, over `dart:ffi`, with GPU
/// and NPU delegation.
///
/// [EdgeModelService] keeps its job: resumable download, progress, cancel, and
/// discovery of a side-loaded model file. This class only takes over from the
/// point where a `.litertlm` exists on disk.
class GemmaService {
  GemmaService({this.maxTokens = 2048});

  /// Prefill + decode budget. The prompt is ~600 tokens once RAG notes are in,
  /// and the JSON answer is ~180, so 2048 leaves room for a follow-up turn
  /// without paying for KV cache the phone will never use.
  final int maxTokens;

  bool _initialised = false;
  bool _modelReady = false;
  bool _embedderReady = false;
  String _token = '';
  String? _lastError;
  InferenceModel? _model;

  bool get isReady => _modelReady;

  /// True once EmbeddingGemma is installed and RAG retrieval can work.
  bool get isEmbedderReady => _embedderReady;

  /// Last actionable setup error, for display in Settings. Null when healthy.
  String? get lastError => _lastError;

  /// Registers the engine and backends. Safe to call more than once.
  ///
  /// Must run before any other flutter_gemma call, including the knowledge
  /// base seed — the RAG store needs an embedding backend registered or every
  /// `addDocument` fails.
  Future<void> initialise({String huggingFaceToken = ''}) async {
    if (_initialised) return;
    _token = huggingFaceToken;
    await FlutterGemma.initialize(
      // EmbeddingGemma-300M is a gated repo: without a token its download
      // returns HTTP 401 and on-device retrieval never starts. The generative
      // model may also be gated depending on which repo it is pulled from.
      huggingFaceToken: huggingFaceToken.isEmpty ? null : huggingFaceToken,
      inferenceEngines: const [LiteRtLmEngine()],
      embeddingBackends: const [LiteRtEmbeddingBackend()],
      vectorStore: SqliteVectorStore(),
    );
    _initialised = true;
  }

  /// Downloads and installs EmbeddingGemma-300M if it is not already present.
  ///
  /// Without this the vector store has no way to turn text into vectors and
  /// every `addDocument` fails, so [KnowledgeBase.seed] would silently index
  /// nothing and retrieval would return empty forever.
  ///
  /// ~180 MB at seq256 mixed precision, against ~1.1–2.5 GB for the generative
  /// model — worth fetching eagerly on first run, and it is what makes search
  /// work offline. Returns false on failure; the cascade still works without
  /// retrieval, the model just answers unaided.
  Future<bool> installEmbedder() async {
    try {
      await initialise(huggingFaceToken: _token);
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

  /// Loads a `.litertlm` already present on disk.
  ///
  /// Returns false rather than throwing: a missing or corrupt model is an
  /// expected state (the user may never have downloaded it), and the cascade
  /// has to carry on without it.
  Future<bool> loadFromFile(String path) async {
    try {
      await initialise();
      // gemma4, not gemmaIt: `gemmaIt` selects the Gemma 3 `<start_of_turn>`
      // marker family, which this fine-tune has never seen. The difference is
      // silent — no exception, just worse answers.
      await FlutterGemma.installModel(
        modelType: ModelType.gemma4,
      ).fromFile(path).install();
      _model = await FlutterGemma.getActiveModel(maxTokens: maxTokens);
      _modelReady = true;
      return true;
    } on Exception catch (error) {
      debugPrint('[GemmaService] load failed: $error');
      _modelReady = false;
      return false;
    }
  }

  Future<void> unload() async {
    _model = null;
    _modelReady = false;
  }

  /// Classifies [item], optionally grounded on retrieved [context] notes.
  ///
  /// Returns the repaired answer map, or null if the model produced nothing
  /// parseable. Callers must treat null as "no answer", never as a category.
  Future<Map<String, dynamic>?> classify(
    String item, {
    List<String>? context,
  }) async {
    if (!_modelReady) return null;

    // Only the user turn. The system turn is a separate message that the
    // LiteRT-LM SDK renders itself — see _generate.
    final userTurn = PromptContract.buildUserTurn(item, context: context);
    final raw = await _generate(userTurn);
    if (raw == null) return null;

    final parsed = PromptContract.extractJson(raw);
    if (parsed == null) {
      debugPrint(
        '[GemmaService] unparseable output: '
        '${raw.substring(0, raw.length.clamp(0, 160))}',
      );
      return null;
    }

    // Always repair. A quantised 4B model will occasionally emit a category
    // and a bin colour that disagree, and the colour is what the UI shows the
    // user — an unrepaired mismatch routes a battery into the recycling bin.
    final repaired = PromptContract.repair(parsed);
    if (repaired == null) {
      debugPrint('[GemmaService] answer had no valid category: $parsed');
    }
    return repaired;
  }

  Future<String?> _generate(String userTurn) async {
    try {
      final model = _model;
      if (model == null) return null;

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
      final chat = await model.createChat(
        systemInstruction: PromptContract.systemPrompt,
        modelType: ModelType.gemma4,
      );
      await chat.addQueryChunk(Message.text(text: userTurn, isUser: true));
      final response = await chat.generateChatResponse();

      // `ModelResponse` is a sealed hierarchy, NOT a String. Calling
      // `toString()` on it yields 'TextResponse("{...}")' — which the JSON
      // extractor cannot parse, so every on-device answer would silently fall
      // through to the cloud tier. Match on the variant instead.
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
    } on Exception catch (error) {
      debugPrint('[GemmaService] inference failed: $error');
      return null;
    }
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
