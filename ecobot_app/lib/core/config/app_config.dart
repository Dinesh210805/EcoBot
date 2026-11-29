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
