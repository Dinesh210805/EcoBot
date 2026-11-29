import 'dart:math' as math;
import 'package:flutter/material.dart';

class EcoBotLogo extends StatelessWidget {
  final double size;
  final bool showAiPulse;

  const EcoBotLogo({super.key, this.size = 120, this.showAiPulse = false});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _EcoBotLogoPainter(showAiPulse: showAiPulse)),
    );
  }
}

class _EcoBotLogoPainter extends CustomPainter {
  final bool showAiPulse;

  _EcoBotLogoPainter({this.showAiPulse = false});

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final cx = size.width / 2;
    final cy = size.height / 2;
    final scale = s / 512;

    void drawCircle(double x, double y, double r, Paint p) =>
        canvas.drawCircle(Offset(x, y), r * scale, p);
    void drawRRect(RRect rrect, Paint p) => canvas.drawRRect(rrect, p);
    void drawPath(Path path, Paint p) => canvas.drawPath(path, p);

    final bgPaint = Paint()
      ..shader = LinearGradient(
        colors: [const Color(0xFF059669), const Color(0xFF0D9488)],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: s / 2));
    final leafPaint = Paint()
      ..shader =
          LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [const Color(0xFF34d399), const Color(0xFF6ee7b7)],
          ).createShader(
            Rect.fromCircle(
              center: Offset(cx, cy + 40 * scale),
              radius: s * 0.4,
            ),
          );
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 18 * scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFFa7f3d0).withAlpha(60);
    final darkPaint = Paint()..color = const Color(0xFF064e3b).withAlpha(200);
    final glowPaint = Paint()..color = const Color(0xFF6ee7b7);

    // Background rounded square
    drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Radius.circular(s * 0.22),
      ),
      bgPaint,
    );

    // Outer recycle arrows
    canvas.save();
    canvas.translate(cx, cy);
    for (int i = 0; i < 3; i++) {
      canvas.rotate(2 * math.pi / 3);
      final p = Path()
        ..moveTo(0, -s * 0.66)
        ..lineTo(0, -s * 0.54)
        ..moveTo(0, -s * 0.66)
        ..relativeLineTo(-20 * scale, 32 * scale)
        ..moveTo(0, -s * 0.66)
        ..relativeLineTo(20 * scale, 32 * scale);
      drawPath(p, ringPaint);
    }
    canvas.restore();

    // Leaf
    canvas.save();
    canvas.translate(cx, cy);
    final leaf = Path()
      ..moveTo(0, s * 0.34)
      ..cubicTo(-s * 0.18, s * 0.22, -s * 0.34, s * 0.04, -s * 0.34, -s * 0.22)
      ..cubicTo(-s * 0.34, -s * 0.46, -s * 0.18, -s * 0.62, 0, -s * 0.66)
      ..cubicTo(s * 0.18, -s * 0.62, s * 0.34, -s * 0.46, s * 0.34, -s * 0.22)
      ..cubicTo(s * 0.34, s * 0.04, s * 0.18, s * 0.22, 0, s * 0.34)
      ..close();
    drawPath(leaf, leafPaint);

    // Leaf vein
    final vein = Path()
      ..moveTo(0, s * 0.34)
      ..cubicTo(-8 * scale, s * 0.16, -12 * scale, 0, 0, -s * 0.66);
    drawPath(
      vein,
      (Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6 * scale
        ..color = const Color(0xFF047857).withAlpha(60)
        ..strokeCap = StrokeCap.round),
    );

    // Robot face
    canvas.translate(0, -s * 0.26);
    drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(-48 * scale, -16 * scale, 32 * scale, 32 * scale),
        Radius.circular(7 * scale),
      ),
      darkPaint,
    );
    drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(16 * scale, -16 * scale, 32 * scale, 32 * scale),
        Radius.circular(7 * scale),
      ),
      darkPaint,
    );
    drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(-44 * scale, -12 * scale, 24 * scale, 24 * scale),
        Radius.circular(5 * scale),
      ),
      glowPaint,
    );
    drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(20 * scale, -12 * scale, 24 * scale, 24 * scale),
        Radius.circular(5 * scale),
      ),
      glowPaint,
    );

    // Smile
    final smile = Path()
      ..moveTo(-24 * scale, 24 * scale)
      ..quadraticBezierTo(0, 44 * scale, 24 * scale, 24 * scale);
    drawPath(
      smile,
      (Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5 * scale
        ..color = darkPaint.color
        ..strokeCap = StrokeCap.round),
    );
    canvas.restore();

    // AI pulse dot
    if (showAiPulse) {
      drawCircle(cx + s * 0.46, cy - s * 0.44, 14 * scale, glowPaint);
      drawCircle(
        cx + s * 0.46,
        cy - s * 0.44,
        10 * scale,
        (Paint()..color = const Color(0xFF34d399)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EcoBotLogoPainter old) =>
      old.showAiPulse != showAiPulse;
}
