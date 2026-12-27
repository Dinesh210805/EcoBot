import 'dart:ui';

import 'package:flutter/material.dart';

import 'package:ecobot_app/app/theme.dart';

/// A card that looks like a sheet of glass: a see-through fill that is
/// lighter at the top, a hairline edge and round corners.
///
/// - Why no blur: cards scroll, and blur is drawn again on every frame by the
///   GPU that also runs the model. [GlassBar] blurs, because it stays put.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.margin = const EdgeInsets.symmetric(vertical: 5),
  });

  final Widget child;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final glass = GlassStyle.of(context);
    final radius = BorderRadius.circular(18);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: glass.hairline),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [glass.fillTop, glass.fillBottom],
        ),
      ),
      // A Material, so list tiles and ink splashes inside have a surface.
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// A fixed bar that blurs what scrolls under it.
class GlassBar extends StatelessWidget {
  const GlassBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glass = GlassStyle.of(context);
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: glass.bar,
            border: Border(top: BorderSide(color: glass.hairline)),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// The soft light and dot grid behind the tabs, so glass has something to
/// show through. Painted once.
class Backdrop extends StatelessWidget {
  const Backdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(painter: _Dots(GlassStyle.of(context).glow)),
        ),
        child,
      ],
    );
  }
}

class _Dots extends CustomPainter {
  const _Dots(this.color);

  final Color color;
  static const _gap = 22.0;

  @override
  void paint(Canvas canvas, Size size) {
    final light = Rect.fromCircle(
      center: Offset(size.width * 0.85, size.height * 0.1),
      radius: size.width * 0.9,
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(light),
    );
    final dot = Paint()..color = color;
    for (var y = _gap; y < size.height; y += _gap) {
      for (var x = _gap; x < size.width; x += _gap) {
        canvas.drawCircle(Offset(x, y), 0.8, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_Dots old) => old.color != color;
}
