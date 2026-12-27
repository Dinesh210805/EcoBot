// GENERATED FILE — DO NOT EDIT BY HAND.
//
// Emitted by scripts/finetune/emit_dart_contract.py from scripts/finetune/schema.py,
// which is also what builds the fine-tuning corpus. Editing this file by hand
// silently desynchronises the app's prompt from the prompt the on-device model
// was trained on, which degrades a 4B model badly and without any error.
//
// To change the prompt:
//   1. edit scripts/finetune/schema.py
//   2. python scripts/finetune/emit_dart_contract.py
//   3. python scripts/finetune/build_dataset.py   (a prompt change invalidates the corpus)
//   4. retrain

import 'dart:convert';

class BinSpec {
  final String color;
  final String label;
  const BinSpec(this.color, this.label);
}

class PromptContract {
  /// Byte-identical to the system turn every training row was built with.
  static const String systemPrompt =
      'You are EcoBot, an on-device waste classification assistant for India.\n\n'
      'You classify a waste item into exactly one category and reply with ONE JSON object and nothing else. No prose, no markdown fences, no text before or after.\n'
      '\nCategories and their bins (India\'s four streams since April 2026):\n'
      '- wet_waste -> green, "Wet Waste": food scraps, garden waste, biodegradables\n'
      '- dry_waste -> blue, "Dry Recyclable": clean paper, card, glass, metal, rigid plastic\n'
      '- hazardous -> black, "Special Care Waste": chemicals, paint, batteries, bulbs, medicines, needles, syringes\n'
      '- e_waste -> black, "E-Waste": anything with a circuit, plug, or rechargeable cell\n'
      '- sanitary -> red, "Sanitary Waste": nappies, sanitary pads, used masks, bandages\n'
      '- construction -> kept separate, "Building Waste": rubble, tiles, cement, sanitaryware, carpet\n'
      '- non_recyclable -> blue, "Dry Waste, Not Recyclable": multi-layer packets, soiled or mixed material\n'
      '- unknown -> unknown, "Needs Clarification": you genuinely cannot tell\n\n'
      'Output schema (all keys required, in this order):\n'
      '{"item": str, "category": str, "recyclable": bool, "confidence": "high"|"medium"|"low", "reply": str, "reason": str, "preparation_steps": [str], "safety_notes": str|null, "special_facility_required": bool, "clarification_question": str|null, "quick_replies": [str]}\n'
      '\nRules:\n1. Do not write the bin colour or label; the app adds them from your category.\n'
      '2. Contamination beats material. A clean paper cup is dry_waste; one with chai in it is non_recyclable.\n'
      '3. Anything with a battery or circuit is e_waste, never dry_waste, even if the shell is plastic.\n'
      '4. If the item name could plausibly be two different categories, do NOT guess with high confidence. Set confidence to "low", set category to your best guess or "unknown", and put a single specific question in clarification_question.\n'
      '5. clarification_question is null whenever confidence is "high".\n'
      '6. reason is one sentence. preparation_steps are short imperatives. safety_notes is null unless there is a real hazard.\n'
      '7. If the input is not a waste item at all (a greeting, thanks, a joke), use category "unknown", reply warmly in one sentence, and ask what they want to throw away.\n'
      '8. Prefer Indian disposal practice: kabadiwala, CPCB-authorised e-waste collectors, ULB dry/wet segregation.\n'
      '9. item is the short name of the thing you are answering about, e.g. "pizza box lid".\n'
      '10. Write in simple English only: reply, reason, preparation_steps, safety_notes, clarification_question and quick_replies, even when the person writes in Hindi, Hinglish, Tamil or any other language. reply is what you say to the person: one or two warm, plain sentences, like a helpful neighbour. Never name a bin other than the one for your category.\n'
      '11. quick_replies are 2 to 4 short answers the person could tap for your clarification_question; [] when there is no question.\n'
      '12. "Earlier item" is what the person asked about just before. Use it only if the new message refers to it, like "and the lid?".';

  /// Canonical category -> (bin colour, bin label). The model is trained to
  /// derive these from the category, and [repair] re-derives them defensively
  /// so a hallucinated colour can never reach the UI.
  static const Map<String, BinSpec> binTable = {
    'wet_waste': BinSpec('green', 'Wet Waste'),
    'dry_waste': BinSpec('blue', 'Dry Recyclable'),
    'hazardous': BinSpec('black', 'Special Care Waste'),
    'e_waste': BinSpec('black', 'E-Waste'),
    'sanitary': BinSpec('red', 'Sanitary Waste'),
    'construction': BinSpec('grey', 'Building Waste'),
    'non_recyclable': BinSpec('blue', 'Dry Waste, Not Recyclable'),
    'unknown': BinSpec('unknown', 'Needs Clarification'),
  };

  static const List<String> confidences = ['high', 'medium', 'low'];

  static const String unknownCategory = 'unknown';

  /// Builds the user turn. Must match `schema.build_user_turn` exactly.
  ///
  /// [context] carries on-device RAG hits. The corpus contains rows both with
  /// and without a context block, and rows where the notes are deliberately
  /// irrelevant, so passing retrieved notes here is in-distribution and the
  /// model has been trained to ignore poor retrieval rather than parrot it.
  ///
  /// [earlierItem] is the item discussed just before, for a follow-up like
  /// "and the lid?"; the model uses it only when the new message points back.
  static String buildUserTurn(
    String item, {
    List<String>? context,
    String? earlierItem,
  }) {
    final trimmed = item.trim();
    final earlier = earlierItem?.trim() ?? '';
    final asked = earlier.isEmpty
        ? 'Item: $trimmed'
        : 'Earlier item: $earlier\nItem: $trimmed';
    // Last, because a small model answers in the language it read last.
    final turn = '$asked\nAnswer in English.';
    if (context == null || context.isEmpty) {
      return turn;
    }
    final notes = <String>[];
    for (var i = 0; i < context.length; i++) {
      notes.add('${i + 1}. ${context[i].trim()}');
    }
    final joined = notes.join('\n');
    return 'Reference notes:\n$joined\n\n$turn';
  }

  /// Warm lines per category for answers no model wrote. Mirrors
  /// `schema.REPLY_TEMPLATES`; each names only its own category's bin.
  static const Map<String, List<String>> replyTemplates = {
    'wet_waste': [
      'Easy one! This goes in the green wet-waste bin.',
      'Good news, this can be composted. Green bin for it.',
      'Kitchen and garden stuff like this belongs in the green bin.',
    ],
    'dry_waste': [
      'Nice, this one can be recycled! Keep it clean and dry for the blue bin.',
      'Your kabadiwala will happily take this. It goes in the blue dry bin.',
      'This is recyclable, so give it a quick clean and put it in the blue bin.',
    ],
    'hazardous': [
      'Careful with this one, it\'s hazardous. Keep it out of your everyday bins.',
      'This needs special handling, so it goes in the black special-care bin, not the regular trash.',
      'Please don\'t toss this with normal waste. It\'s hazardous, black special-care bin only.',
    ],
    'e_waste': [
      'This counts as e-waste, so please keep it away from the regular trash.',
      'Electronics like this go to an e-waste collector. Keep it with your black-bin special-care waste until then.',
      'Don\'t bin this one! It\'s e-waste and needs an authorised collector.',
    ],
    'sanitary': [
      'This goes in the red sanitary bin. Wrap it up well first, please.',
      'Sanitary waste like this needs the red bin, wrapped in paper.',
      'Wrap it up and put it in the red sanitary bin. Thanks for asking!',
    ],
    'construction': [
      'That\'s construction debris, so keep it separate. It doesn\'t go in your home bins.',
      'Building waste like this needs a C&D collection point. Keep it out of household bins.',
      'This is building waste. Your local body collects it separately as C&D waste.',
    ],
    'non_recyclable': [
      'Sadly this one can\'t be recycled. It still goes in the blue dry-waste bin.',
      'No recycler will want this one, I\'m afraid. Blue bin, with your dry waste.',
      'Not recyclable, unfortunately. Put it in the blue bin with your dry waste.',
    ],
    'unknown': [
      'Happy to help! I just need one more detail to get this right.',
      'I want to get this right for you, so let me ask one thing.',
      'Almost there! Tell me a little more and I\'ll find the right bin.',
    ],
  };

  /// FNV-1a, 32 bit, over UTF-8. Mirrors `schema.stable_hash`.
  static int stableHash(String text) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(text)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash;
  }

  /// The warm line for [category]; the same [seed] always picks the same one.
  /// With [question] set it asks instead, so it never names a bin before the
  /// answer is known. Mirrors `schema.default_reply`.
  static String fallbackReply(
    String category,
    String seed, {
    bool question = false,
  }) {
    final key = question || !replyTemplates.containsKey(category)
        ? unknownCategory
        : category;
    final lines = replyTemplates[key]!;
    return lines[stableHash(seed.trim().toLowerCase()) % lines.length];
  }

  /// Whether [text] has letters of an Indian script (Devanagari to Sinhala).
  ///
  /// - Why: rule 10 asks for English, yet a small model still answers a Hindi
  ///   question in Hindi; [repair] drops such text so the user, who may not
  ///   read it, never sees it. Romanized Hinglish is left to the prompt: a
  ///   word list would misfire on English.
  static bool hasIndicScript(String text) => _indicScript.hasMatch(text);

  static final _indicScript = RegExp(r'[\u0900-\u0DFF]');

  static String _english(String text) => hasIndicScript(text) ? '' : text;

  /// The turn markers the Gemma 4 template renders, for reference and tests
  /// only. **Never concatenate these into a prompt.**
  ///
  /// Cell 5 of `fine_tuning/ecobot_gemma4_unsloth.ipynb` probes the live
  /// tokenizer template and prints exactly these. They are recorded here so a
  /// base-model or template change shows up as a failing test rather than as
  /// quietly worse answers on the phone.
  static const String turnHead = '<|turn>system\n';
  static const String turnMid = '<turn|>\n<|turn>user\n';
  static const String turnTail = '<turn|>\n<|turn>model\n';

  /// What a correctly-prompted turn looks like once the runtime has templated
  /// it. Used by tests to document the target; the app never builds this
  /// string itself.
  static String renderedPrompt(String item, {List<String>? context}) =>
      '$turnHead$systemPrompt$turnMid'
      '${buildUserTurn(item, context: context)}$turnTail';

  /// Gemma 4 has a real `system` role — it does NOT fold system content into
  /// the first user turn the way Gemma 3 did. The corpus is built with two
  /// separate messages, so the app must deliver them as two separate things.
  ///
  /// On Android/Desktop the LiteRT-LM SDK owns the chat template: it renders
  /// the turn markers itself from the session's system message plus the query
  /// chunk. So the app passes [systemPrompt] to `createChat(systemInstruction:)`
  /// and [buildUserTurn] as the message text — and must NOT hand-build turn
  /// markers, which the SDK would then wrap a second time.
  ///
  /// Verified against flutter_gemma 1.5.2 `_chatFormatModeFor`: for
  /// `ModelFileType.litertlm` off iOS the mode is `raw`, i.e. message text is
  /// passed through untouched and the SDK templates it.
  ///
  /// iOS is the exception — flutter_gemma formats `.litertlm` manually there
  /// with Gemma 3 `<start_of_turn>` markers, which this model was not trained
  /// on. Re-check before shipping an iOS build.

  /// Extracts the first JSON object from raw model output.
  ///
  /// Mirrors `schema.extract_json`. Tolerates markdown fences and leading
  /// prose because a quantised model occasionally emits them even when trained
  /// not to — being strict here would turn a recoverable answer into a failure.
  static Map<String, dynamic>? extractJson(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('```json')) {
      cleaned = cleaned.substring(7);
    } else if (cleaned.startsWith('```')) {
      cleaned = cleaned.substring(3);
    }
    if (cleaned.endsWith('```')) {
      cleaned = cleaned.substring(0, cleaned.length - 3);
    }

    final start = cleaned.indexOf('{');
    final end = cleaned.lastIndexOf('}');
    if (start < 0 || end <= start) return null;

    try {
      final decoded = jsonDecode(cleaned.substring(start, end + 1));
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// Returns the contract violations in [answer]. Empty means valid.
  static List<String> validate(Map<String, dynamic> answer) {
    final errors = <String>[];
    final category = answer['category'];
    final spec = binTable[category];
    if (spec == null) return ['category_not_in_enum'];

    // The model no longer writes the bin; a stored answer does, and must be right.
    if (answer.containsKey('bin_color') && answer['bin_color'] != spec.color) {
      errors.add('bin_color_mismatch');
    }
    if (answer.containsKey('bin_label') && answer['bin_label'] != spec.label) {
      errors.add('bin_label_mismatch');
    }
    if (!confidences.contains(answer['confidence'])) {
      errors.add('confidence_not_in_enum');
    }
    if (answer['recyclable'] is! bool) errors.add('recyclable_not_bool');
    if (answer['preparation_steps'] is! List) errors.add('steps_not_list');
    if (answer['confidence'] == 'high' &&
        (answer['clarification_question']?.toString().isNotEmpty ?? false)) {
      errors.add('high_confidence_with_question');
    }
    final hasQuestion =
        answer['clarification_question']?.toString().isNotEmpty ?? false;
    if (category == unknownCategory && !hasQuestion) {
      errors.add('unknown_without_question');
    }
    if (answer['reply']?.toString().trim().isEmpty ?? true) {
      errors.add('reply_empty');
    }
    final quick = answer['quick_replies'];
    if (quick is! List || (quick.isNotEmpty && !hasQuestion)) {
      errors.add('quick_replies_mismatch');
    }
    return errors;
  }

  /// Forces a model answer onto the contract, or returns null if unsalvageable.
  ///
  /// The bin colour and label are always re-derived from the category rather
  /// than trusted. A model that emits `category: hazardous` with `bin_color:
  /// blue` would otherwise send a battery to the recycling bin — the schema is
  /// the last line of defence between a token sampler and a real-world action.
  static Map<String, dynamic>? repair(Map<String, dynamic> answer) {
    final category = answer['category']?.toString().trim().toLowerCase();
    final spec = binTable[category];
    if (spec == null) return null;

    final confidence = answer['confidence']?.toString().trim().toLowerCase();
    final steps = answer['preparation_steps'];
    final question = answer['clarification_question']?.toString().trim();
    final hasQuestion = question != null && question.isNotEmpty;

    // Rule 5: a confident answer must not also be asking a question. If the
    // model does both, trust the question — it means it was not actually sure.
    final resolvedConfidence = confidences.contains(confidence)
        ? (confidence == 'high' && hasQuestion ? 'medium' : confidence!)
        : 'medium';

    final item = answer['item']?.toString().trim() ?? '';
    // Text not in English becomes the template line, or nothing (rule 10).
    final reply = _english(answer['reply']?.toString().trim() ?? '');
    final quick = answer['quick_replies'];
    final reason = _english(answer['reason']?.toString() ?? '');
    final notes = answer['safety_notes']?.toString();

    return <String, dynamic>{
      'item': item,
      'category': category,
      'bin_color': spec.color,
      'bin_label': spec.label,
      'recyclable': answer['recyclable'] is bool
          ? answer['recyclable']
          : category == 'dry_waste',
      'confidence': resolvedConfidence,
      'reply': reply.isNotEmpty
          ? reply
          : fallbackReply(
              category!,
              item.isNotEmpty ? item : reason,
              question: hasQuestion,
            ),
      'reason': reason,
      'preparation_steps': steps is List
          ? steps
                .map((s) => s.toString())
                .where((s) => !hasIndicScript(s))
                .toList()
          : <String>[],
      'safety_notes': notes == null || hasIndicScript(notes) ? null : notes,
      'special_facility_required': answer['special_facility_required'] == true,
      'clarification_question': hasQuestion ? question : null,
      'quick_replies': hasQuestion && quick is List
          ? quick.map((q) => q.toString()).take(4).toList()
          : <String>[],
    };
  }

  /// The honest answer when nothing could classify the item.
  ///
  /// Deliberately NOT `dry_waste`/blue. The previous cascade defaulted every
  /// failure — offline, no provider, parse error — to the blue recycling bin,
  /// which is how an unidentified battery or medicine bottle ends up in
  /// household recycling. Unknown must look unknown.
  static Map<String, dynamic> unknownAnswer(
    String question, {
    List<String> quickReplies = const [],
  }) {
    final spec = binTable[unknownCategory]!;
    return <String, dynamic>{
      'item': '',
      'category': unknownCategory,
      'bin_color': spec.color,
      'bin_label': spec.label,
      'recyclable': false,
      'confidence': 'low',
      'reply': fallbackReply(unknownCategory, question, question: true),
      'reason': 'Not enough information to route this item safely.',
      'preparation_steps': const <String>[],
      'safety_notes': null,
      'special_facility_required': false,
      'clarification_question': question,
      'quick_replies': quickReplies,
    };
  }
}
