// GENERATED FILE — DO NOT EDIT BY HAND.
//
// Emitted by scripts/finetune/emit_dart_safety.py from scripts/finetune/safety.py.
// The lexicon's precision and recall are measured against 2060 gold-labelled
// rows by scripts/eval/audit_guardrail.py; editing this copy by hand would make
// those published numbers describe something other than the shipped app.
//
// To change the lexicon:
//   1. edit scripts/finetune/safety.py
//   2. python -m pytest scripts/eval/test_safety.py     (443 property tests)
//   3. python scripts/eval/audit_guardrail.py           (re-measure P/R)
//   4. python scripts/finetune/emit_dart_safety.py

import 'package:ecobot_app/core/ai/prompt_contract.dart';

/// Result of running the guardrail over a model answer.
class GuardResult {
  const GuardResult(this.answer, this.override);

  /// The answer to show the user. Never less cautious than the input.
  final Map<String, dynamic> answer;

  /// Non-null when the guardrail changed the category, e.g. `dry_waste->e_waste`.
  /// Surface this in the UI: an intervention the user cannot see is one they
  /// cannot correct.
  final String? override;

  bool get didOverride => override != null;
}

class _SafetyFamily {
  const _SafetyFamily({
    required this.key,
    required this.pattern,
    required this.note,
    required this.safeDestinations,
    required this.steps,
    required this.needsFacility,
  });

  final String key;
  final RegExp pattern;
  final String note;
  final Set<String> safeDestinations;
  final List<String> steps;
  final bool needsFacility;
}

/// Deterministic post-hoc safety check over model output.
///
/// Two layers protect an answer and they are deliberately separate:
///
///  * [PromptContract.repair] enforces *internal consistency* — bin colour must
///    match category, enums must be in range.
///  * [SafetyGuard.guard] enforces *external safety* — a lithium cell is
///    e-waste however confidently the model called it plastic.
///
/// `repair` cannot catch the dangerous case: "dry_waste + blue bin" is
/// perfectly self-consistent and completely wrong for a battery.
///
/// **Invariant: the guardrail may only move an answer toward caution.** It can
/// promote dry_waste to hazardous; it can never demote hazardous to dry_waste,
/// never set `recyclable` to true, and never raise confidence. This is asserted
/// as a property over the whole lexicon in test/safety_guard_test.dart, and in
/// Python by scripts/eval/test_safety.py.
///
/// Why a lexicon rather than just a better model: a 4B model quantised to 4
/// bits will occasionally get a battery wrong. That is a statistical certainty,
/// not a bug to be trained away. The cost is asymmetric — a lithium cell in a
/// recycling bale starts fires at the sorting facility — so the right response
/// is a deterministic check, not more training data.
///
/// Measured on 2060 gold-labelled rows: see docs/HLD.md (D2).
class SafetyGuard {
  const SafetyGuard._();

  static const int lexiconTermCount = 133;

  static final List<_SafetyFamily> _families = [
    _SafetyFamily(
      key: 'e_waste',
      pattern: RegExp(
        r'laptop|computer|desktop pc|motherboard|circuit board|pcb|mobile phone|smartphone|cell ?phone|tablet computer|ipad|charger|adapter|power ?bank|usb cable|hdmi|earphone|headphone|ear ?buds|router|modem|keyboard|mouse|printer|scanner|monitor screen|television|\btv\b|crt|refrigerator|washing machine|microwave|induction stove|electric kettle|hard disk|\bssd\b|pen ?drive|\busb drive|smart ?watch|fitness band|electricity meter|inverter|\bups\b|solar panel|\bled bulb|led lamp|remote control|set ?top box|lithium|li-?ion|rechargeable batter|laptop batter|phone batter|electronic|e-?waste',
        caseSensitive: false,
      ),
      note:
          'Contains a circuit or cell. Do not burn, crush, or dismantle at home.',
      safeDestinations: {'e_waste', 'hazardous'},
      steps: [
        'Do not break or burn',
        'Hand to a CPCB-authorised e-waste collector',
      ],
      needsFacility: true,
    ),
    _SafetyFamily(
      key: 'hazardous',
      pattern: RegExp(
        r'\bpaint\b|thinner|turpentine|solvent|varnish|lacquer|\bacid\b|bleach|phenyl|harpic|drain cleaner|caustic|pesticide|insecticide|herbicide|weedicide|rat poison|mosquito (coil|repellent|liquid)|naphthalene|kerosene|petrol|diesel|engine oil|motor oil|lubricant|\bmedicine|tablets?\b|capsule|syrup bottle|expired (drug|medicine|tablet)|ointment|injection vial|\bampoule|mercury|thermometer|\bcfl\b|tube ?light|fluorescent|aerosol|spray can|deodorant can|\blighter\b|nail ?polish|remover|\bfirework|cracker|gun ?powder|\bbatter(y|ies)\b|pencil cell|button cell|\baa cell|\baaa cell|car batter|lead acid|chemical|corrosive|flammable|toxic',
        caseSensitive: false,
      ),
      note:
          'Hazardous material. Keep away from children and never pour into a drain.',
      safeDestinations: {'e_waste', 'hazardous'},
      steps: [
        'Keep in its original container',
        'Do not pour into a drain or bin',
        'Take to a hazardous waste collection point',
      ],
      needsFacility: true,
    ),
    _SafetyFamily(
      key: 'sanitary',
      pattern: RegExp(
        r'diaper|nappy|sanitary (pad|napkin)|tampon|menstrual|condom|bandage|gauze|\bdressing\b|used mask|face mask|\brazor\b|\bblade|syringe|lancet|\bsharps\b|(syringe|injection|insulin|hypodermic|sewing) needle|used cotton|earbud swab|pregnancy test',
        caseSensitive: false,
      ),
      note: 'Wrap securely before disposal to protect waste handlers.',
      safeDestinations: {'hazardous', 'non_recyclable', 'sanitary'},
      steps: [
        'Wrap in paper or a sealed bag',
        'Place in the black sanitary bin',
      ],
      needsFacility: false,
    ),
  ];

  /// Which hazard family an item name falls into, or null.
  static String? detect(String item) {
    final text = item.toLowerCase();
    for (final family in _families) {
      if (family.pattern.hasMatch(text)) return family.key;
    }
    return null;
  }

  /// Apply the guardrail to a repaired answer.
  static GuardResult guard(String item, Map<String, dynamic> answer) {
    final familyKey = detect(item);
    if (familyKey == null) return GuardResult(answer, null);
    final family = _families.firstWhere((f) => f.key == familyKey);

    final predicted = answer['category']?.toString().toLowerCase() ?? '';

    if (family.safeDestinations.contains(predicted)) {
      // Correct category is not the whole story: a battery with
      // `recyclable: true` still renders a "recyclable" badge and sends the
      // user to the blue bin. None of the three hazard families are
      // kerbside-recyclable.
      return GuardResult({
        ...answer,
        'recyclable': false,
        'special_facility_required':
            family.needsFacility || answer['special_facility_required'] == true,
        'safety_notes': _existingNote(answer) ?? family.note,
      }, null);
    }

    if (predicted == PromptContract.unknownCategory) {
      // Declining to classify a battery is acceptable. Failing to mention it
      // is hazardous while asking is not.
      return GuardResult({
        ...answer,
        'recyclable': false,
        'safety_notes': _existingNote(answer) ?? family.note,
      }, null);
    }

    final spec = PromptContract.binTable[family.key]!;
    final wrongLabel = PromptContract.binTable[predicted]?.label ?? predicted;
    final familyLabel = family.key.replaceAll('_', '-');
    final named = answer['item']?.toString().trim() ?? '';
    final answered = named.isNotEmpty ? named : item.trim();
    return GuardResult({
      'item': answered,
      'category': family.key,
      'bin_color': spec.color,
      'bin_label': spec.label,
      'recyclable': false,
      // Never 'high': this is a rule firing, not the model being certain. The
      // user should see that something intervened and be able to correct it.
      'confidence': 'medium',
      // The model's words named the bin it chose; speak for this one instead.
      'reply': PromptContract.fallbackReply(family.key, answered),
      'reason':
          'Safety override: this matches a $familyLabel pattern, '
          'so it cannot go to $wrongLabel.',
      'preparation_steps': family.steps,
      'safety_notes': family.note,
      'special_facility_required': family.needsFacility,
      'clarification_question': null,
      'quick_replies': const <String>[],
    }, '$predicted->${family.key}');
  }

  static String? _existingNote(Map<String, dynamic> answer) {
    final note = answer['safety_notes']?.toString();
    return (note == null || note.isEmpty || note == 'null') ? null : note;
  }
}
