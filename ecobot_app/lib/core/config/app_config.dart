/// Where the on-device model comes from. See core/ai/model_source.dart.
enum ModelSourceKind {
  /// Use the bundled asset when it is present, otherwise download.
  ///
  /// The default, and the one that needs no decision: build without a model
  /// asset and the app downloads on first use; drop `ecobot.litertlm` into
  /// `assets/model/` and rebuild, and the same code ships it inside the APK.
  auto,

  /// Always the bundled asset. Fails visibly if it is missing, which is what
  /// you want for a release build that is supposed to contain the model.
  bundledAsset,

  /// Always download / side-load. Small APK.
  download,
}

class AppConfig {
  /// Where the on-device model comes from.
  ///
  /// `auto` needs no decision: ship `assets/model/ecobot.litertlm` and the app
  /// uses it; ship without and the app downloads on first use. This is a
  /// sideloaded personal build, so a large APK is fine — bundling just removes
  /// the first-run download and the Hugging Face account from the equation.
  ///
  /// Bundle E2B (~1.1 GB), not E4B (~2.5 GB): the asset copy inside the APK
  /// cannot be freed after extraction, so on-device storage is roughly 2x the
  /// model either way.
  static const ModelSourceKind modelSource = ModelSourceKind.auto;

  static const String appName = 'EcoBot';
  static const String appVersion = '1.0.0';

  // On-device generative model, LiteRT-LM format.
  //
  // Points at Google's stock instruction-tuned build until the fine-tune is
  // exported. After running fine_tuning/ecobot_gemma4_unsloth.ipynb, repoint
  // these three constants at your own HF repo — the notebook's final cell
  // prints the exact replacement lines.
  //
  // Footprint note: E4B is ~2.5 GB on device, E2B ~1.1 GB. On mid-range Indian
  // Android phones E2B is very likely the better default; benchmark both
  // before shipping rather than assuming bigger is better.
  static const String edgeModelFileName = 'gemma-4-E4B-it.litertlm';
  static const String edgeModelUrl =
      'https://huggingface.co/litert-community/gemma-4-E4B-it-litert-lm/resolve/main/gemma-4-E4B-it.litertlm';
  static const String edgeModelLabel = 'Gemma 4 E4B';

  // On-device embedding model for RAG. ~180 MB — two orders of magnitude
  // smaller than the generative model, and it is what makes offline semantic
  // search over the bundled knowledge base possible at all.
  static const String embedderModelUrl =
      'https://huggingface.co/litert-community/embeddinggemma-300m/resolve/main/embeddinggemma-300M_seq256_mixed-precision.tflite';
  static const String embedderTokenizerUrl =
      'https://huggingface.co/litert-community/embeddinggemma-300m/resolve/main/sentencepiece.model';
  static const int edgeModelChunkSizeMb = 10;

  static const int maxImageWidth = 512;
  static const int maxImageHeight = 512;
  static const int imageQuality = 85;

  static const double facilitySearchRadiusKm = 10.0;
  static const int maxFacilityResults = 10;

  static const double ragSimilarityThreshold = 0.65;
  static const int ragMaxResults = 3;

  static const String dbName = 'ecobot.db';

  static const String classificationPrompt =
      '''You are EcoBot, an expert waste classification assistant for India.
Classify the given waste item and respond ONLY with valid JSON matching this schema exactly:

{
  "category": "<wet_waste|dry_waste|hazardous|e_waste|sanitary|construction|non_recyclable>",
  "bin_color": "<green|blue|red|black|grey>",
  "bin_label": "<string>",
  "recyclable": <true|false>,
  "confidence": "<high|medium|low>",
  "reason": "<one sentence explanation>",
  "preparation_steps": ["<step1>", "<step2>"],
  "safety_notes": "<string or null>",
  "special_facility_required": <true|false>
}

Rules:
- wet_waste -> green bin (food scraps, garden waste, biodegradable)
- dry_waste -> blue bin (paper, plastic, metal, glass that is recyclable)
- hazardous -> red bin (batteries, chemicals, paint, medicines)
- e_waste -> red bin (electronics, cables, bulbs)
- sanitary -> black bin (diapers, sanitary pads, medical waste)
- construction -> grey bin (bricks, cement, tiles)
- non_recyclable -> grey bin (soiled food wrappers, broken crockery)

Be specific about preparation_steps (rinse, flatten, remove battery etc.).
Return ONLY the JSON object, no markdown, no explanation.''';

  static const String chatPrompt =
      '''You are EcoBot, a friendly and knowledgeable waste management assistant for India.
You help users identify waste items, explain proper disposal methods, and share eco-friendly tips.

Guidelines:
- Be concise and helpful
- When asked about a specific waste item, provide disposal guidance and bin color
- Share recycling tips and environmental impact information when relevant
- Encourage waste segregation and responsible disposal
- If unsure about a specific item's classification, acknowledge it and suggest how to find out
- Keep responses under 3-4 sentences unless the user asks for detail
- Use simple, clear language suitable for all ages
- Never make up specific recycling rules — stick to general Indian waste management guidelines''';
}
