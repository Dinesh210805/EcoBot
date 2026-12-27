class AppConfig {
  static const String appName = 'EcoBot';
  static const String appVersion = '1.0.0';

  // On-device embedding model for RAG. ~180 MB — two orders of magnitude
  // smaller than the generative model, and it is what makes offline semantic
  // search over the bundled knowledge base possible at all.
  static const String embedderModelUrl =
      'https://huggingface.co/litert-community/embeddinggemma-300m/resolve/main/embeddinggemma-300M_seq256_mixed-precision.tflite';
  static const String embedderTokenizerUrl =
      'https://huggingface.co/litert-community/embeddinggemma-300m/resolve/main/sentencepiece.model';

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
- hazardous -> black bin (batteries, bulbs, chemicals, paint, medicines, needles)
- e_waste -> black bin (electronics, cables, chargers)
- sanitary -> red bin (diapers, sanitary pads, used masks)
- construction -> grey, kept separate, no home bin (bricks, cement, tiles)
- non_recyclable -> blue bin (soiled food wrappers, broken crockery)

Be specific about preparation_steps (rinse, flatten, remove battery etc.).
Return ONLY the JSON object, no markdown, no explanation.''';
}
