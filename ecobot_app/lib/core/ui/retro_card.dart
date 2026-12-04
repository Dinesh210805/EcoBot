import 'package:flutter/material.dart';

import 'package:ecobot_app/app/theme.dart';

/// A card drawn from the theme's [RetroStyle]: an ink outline, square or
/// round corners, and a hard (unblurred) offset shadow.
///
/// - Contract: with a zero border and shadow (Modern) it is a plain filled
///   surface like Material's card; the outline is painted over [child], so a
///   full-bleed child (the bin block) never covers it.
/// - Why not `Card`: `Card` only draws blurred elevation shadows, and the
///   hard offset shadow is the main mark of the Poster and Pixel themes.
class RetroCard extends StatelessWidget {
  const RetroCard({
    super.key,
    required this.child,
    this.color,
    this.margin = const EdgeInsets.all(4),
  });

  final Widget child;

  /// The fill; defaults to the theme's card colour.
  final Color? color;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final retro = RetroStyle.of(context);
    final radius = BorderRadius.circular(retro.radius);
    final offset = retro.shadowOffset;
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          if (offset > 0)
            BoxShadow(
              color: retro.ink,
              offset: Offset(offset, offset),
              blurRadius: 0,
            ),
        ],
      ),
      foregroundDecoration: retro.borderWidth > 0
          ? BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: retro.ink, width: retro.borderWidth),
            )
          : null,
      // The fill is a Material, as in Card, so list tiles and ink splashes
      // inside have a surface to paint on.
      child: Material(
        color:
            color ??
            theme.cardTheme.color ??
            theme.colorScheme.surfaceContainerLow,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}
