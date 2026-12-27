import 'package:flutter/material.dart';
import 'package:ecobot_app/core/ui/eco_icons.dart';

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
  'wet_waste': BinStyle(Color(0xFF2E7D32), EcoIcons.wet),
  'dry_waste': BinStyle(Color(0xFF1565C0), EcoIcons.dry),
  'hazardous': BinStyle(Color(0xFF212121), EcoIcons.danger),
  'e_waste': BinStyle(Color(0xFF212121), EcoIcons.eWaste),
  'sanitary': BinStyle(Color(0xFFC62828), EcoIcons.sanitary),
  'construction': BinStyle(Color(0xFF616161), EcoIcons.building),
  'non_recyclable': BinStyle(Color(0xFF1565C0), EcoIcons.reject),
  'unknown': BinStyle(Color(0xFF6B6B6B), EcoIcons.unknown),
};

/// The style for [category]; anything unrecognised looks like `unknown`.
BinStyle binStyleFor(String category) =>
    binStyles[category] ?? binStyles['unknown']!;

/// The bin as a small tile: its colour, an outline and a white icon.
///
/// - Why an outline: the black bin must stay visible on the black theme.
class BinTile extends StatelessWidget {
  const BinTile(this.category, {super.key, this.size = 40});

  final String category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = binStyleFor(category);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: style.color,
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: const Color(0x8CFFFFFF)),
      ),
      child: Icon(style.icon, color: Colors.white, size: size * 0.52),
    );
  }
}
