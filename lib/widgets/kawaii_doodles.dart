import 'dart:math' as math;
import 'package:flutter/material.dart';

enum DoodleKind { emptyBowl, emptyBasket }

/// Charming Canvas food doodle illustrations for empty states (empty search,
/// empty favorites, empty grocery basket).
class KawaiiEmptyDoodle extends StatelessWidget {
  final DoodleKind kind;
  final double size;

  const KawaiiEmptyDoodle({
    super.key,
    required this.kind,
    this.size = 112,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _KawaiiDoodlePainter(kind: kind, isDark: isDark),
      ),
    );
  }
}

class _KawaiiDoodlePainter extends CustomPainter {
  final DoodleKind kind;
  final bool isDark;

  _KawaiiDoodlePainter({required this.kind, required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final s = math.min(w, h);

    // Soft pastel backdrop circle
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.52),
      s * 0.42,
      Paint()
        ..color = (isDark ? const Color(0xFF3A2F29) : const Color(0xFFFFEFE0)),
    );

    final stroke = Paint()
      ..color = isDark ? const Color(0xFFFFEBD9) : const Color(0xFF3A2720)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.8, s * 0.026)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (kind == DoodleKind.emptyBowl) {
      // Resting wooden chopsticks on top
      final chopPaint = Paint()
        ..color = const Color(0xFFD99B58)
        ..strokeWidth = s * 0.038
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(w * 0.22, h * 0.36),
        Offset(w * 0.82, h * 0.26),
        chopPaint,
      );
      canvas.drawLine(
        Offset(w * 0.24, h * 0.42),
        Offset(w * 0.84, h * 0.35),
        chopPaint,
      );

      // Cute rounded ceramic bowl
      final bowlRect = Rect.fromLTWH(w * 0.18, h * 0.42, w * 0.64, h * 0.36);
      final bowlPath = Path()
        ..moveTo(bowlRect.left, bowlRect.top)
        ..lineTo(bowlRect.right, bowlRect.top)
        ..quadraticBezierTo(
          bowlRect.right,
          bowlRect.bottom,
          w * 0.5,
          bowlRect.bottom,
        )
        ..quadraticBezierTo(
          bowlRect.left,
          bowlRect.bottom,
          bowlRect.left,
          bowlRect.top,
        )
        ..close();

      canvas.drawPath(bowlPath, Paint()..color = const Color(0xFFFFFFFF));
      canvas.drawPath(bowlPath, stroke);

      // Coral rim stripe
      canvas.drawLine(
        Offset(w * 0.21, h * 0.47),
        Offset(w * 0.79, h * 0.47),
        Paint()
          ..color = const Color(0xFFFF6B6B)
          ..strokeWidth = s * 0.032
          ..strokeCap = StrokeCap.round,
      );

      // Foot base
      final foot = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(w * 0.5, h * 0.8),
          width: w * 0.26,
          height: h * 0.06,
        ),
        Radius.circular(s * 0.03),
      );
      canvas.drawRRect(foot, Paint()..color = const Color(0xFFFFD93D));
      canvas.drawRRect(foot, stroke);

      _drawTinyFace(canvas, w * 0.5, h * 0.61, s);
    } else {
      // Cute café picnic basket
      // Basket arch handle
      final handleRect = Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.44),
        width: w * 0.46,
        height: h * 0.4,
      );
      canvas.drawArc(
        handleRect,
        math.pi,
        math.pi,
        false,
        Paint()
          ..color = const Color(0xFFD99B58)
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.045
          ..strokeCap = StrokeCap.round,
      );

      // Peeking matcha leaf & butter baguette
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(w * 0.66, h * 0.4),
          width: s * 0.14,
          height: s * 0.22,
        ),
        Paint()..color = const Color(0xFFFFD93D),
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(w * 0.36, h * 0.42),
          width: s * 0.16,
          height: s * 0.14,
        ),
        Paint()..color = const Color(0xFF6BCB77),
      );

      // Basket trapezoid body
      final basketPath = Path()
        ..moveTo(w * 0.2, h * 0.45)
        ..lineTo(w * 0.8, h * 0.45)
        ..lineTo(w * 0.72, h * 0.79)
        ..quadraticBezierTo(w * 0.5, h * 0.83, w * 0.28, h * 0.79)
        ..close();
      canvas.drawPath(basketPath, Paint()..color = const Color(0xFFF6C68C));
      canvas.drawPath(basketPath, stroke);

      // Top basket rim
      final rim = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(w * 0.5, h * 0.45),
          width: w * 0.66,
          height: h * 0.09,
        ),
        Radius.circular(s * 0.05),
      );
      canvas.drawRRect(rim, Paint()..color = const Color(0xFFFF6B6B));
      canvas.drawRRect(rim, stroke);

      _drawTinyFace(canvas, w * 0.5, h * 0.63, s);
    }

    // Little butter-yellow sparkles
    _drawMiniSparkle(canvas, Offset(w * 0.18, h * 0.25), s * 0.05, const Color(0xFFFFD93D));
    _drawMiniSparkle(canvas, Offset(w * 0.84, h * 0.22), s * 0.045, const Color(0xFFFF6B6B));
  }

  void _drawTinyFace(Canvas canvas, double cx, double cy, double s) {
    final eyeFill = Paint()..color = const Color(0xFF3A2720);
    final blush = Paint()..color = const Color(0xFFFF9EBB).withValues(alpha: 0.72);

    canvas.drawCircle(Offset(cx - s * 0.095, cy), s * 0.025, eyeFill);
    canvas.drawCircle(Offset(cx + s * 0.095, cy), s * 0.025, eyeFill);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx - s * 0.145, cy + s * 0.035),
        width: s * 0.065,
        height: s * 0.036,
      ),
      blush,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx + s * 0.145, cy + s * 0.035),
        width: s * 0.065,
        height: s * 0.036,
      ),
      blush,
    );

    final smile = Path()
      ..moveTo(cx - s * 0.038, cy + s * 0.03)
      ..quadraticBezierTo(cx, cy + s * 0.065, cx + s * 0.038, cy + s * 0.03);
    canvas.drawPath(
      smile,
      Paint()
        ..color = const Color(0xFF3A2720)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, s * 0.02)
        ..strokeCap = StrokeCap.round,
    );
  }

  void _drawMiniSparkle(Canvas canvas, Offset center, double r, Color color) {
    final path = Path()
      ..moveTo(center.dx, center.dy - r)
      ..quadraticBezierTo(center.dx, center.dy, center.dx + r, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy + r)
      ..quadraticBezierTo(center.dx, center.dy, center.dx - r, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy - r)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _KawaiiDoodlePainter oldDelegate) {
    return oldDelegate.kind != kind || oldDelegate.isDark != isDark;
  }
}
