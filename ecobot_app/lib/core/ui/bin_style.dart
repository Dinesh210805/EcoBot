import 'package:flutter/material.dart';

/// How a waste category looks on screen: a bin colour and an icon.
///
/// - Contract: white text on [color] has a contrast ratio of at least 4.5:1,
///   and no two categories share an icon, so a category is never told by
///   colour alone (hazardous and e-waste are both the black bin).
/// - Change together: the categories of `PromptContract.binTable`, and the
///   `binName` select in `lib/l10n/app_en.arb`.
class BinStyle {
  const BinStyle(this.color, this.icon);

  final Color color;
  final IconData icon;
}

/// The four bins used with the SWM Rules, 2026, darkened where needed so white
/// text is readable. Grey is no home bin: building waste is kept separate.
const Map<String, BinStyle> binStyles = {
  'wet_waste': BinStyle(Color(0xFF2E7D32), Icons.compost_rounded),
  'dry_waste': BinStyle(Color(0xFF1565C0), Icons.recycling_rounded),
  'hazardous': BinStyle(Color(0xFF212121), Icons.warning_amber_rounded),
  'e_waste': BinStyle(Color(0xFF212121), Icons.devices_other_rounded),
  'sanitary': BinStyle(Color(0xFFC62828), Icons.clean_hands_rounded),
  'construction': BinStyle(Color(0xFF616161), Icons.construction_rounded),
  'non_recyclable': BinStyle(Color(0xFF1565C0), Icons.delete_rounded),
  'unknown': BinStyle(Color(0xFF6B6B6B), Icons.help_outline_rounded),
};

/// The style for [category]; anything unrecognised looks like `unknown`.
BinStyle binStyleFor(String category) =>
    binStyles[category] ?? binStyles['unknown']!;
