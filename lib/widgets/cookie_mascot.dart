import 'dart:math' as math;
import 'package:flutter/material.dart';

import 'kawaii_pot_mascot.dart';

/// Expressive poses/moods for "Chip", Mise's half-eaten chocolate chip cookie mascot.
enum MascotPose {
  /// Cheerful floating cookie with blinking eyes, rosy cheeks, and crumbs.
  happy,

  /// Sideways peeking pose tucked against the right screen edge.
  peek,

  /// Wearing a tiny pleated white chef toque hat for importing & cooking tips.
  chef,

  /// Holding a miniature whisk and mixing bowl for empty library/grocery states.
  empty,
}

/// Custom-drawn animated mascot "Chip" — a golden-brown baked chocolate chip
/// cookie with a scalloped top-right bite, dark chocolate chips, subtle baked
/// texture, big expressive blinking eyes with highlights, rosy cheeks, friendly
/// smile, and floating cookie crumbs.
class CookieMascot extends StatefulWidget {
  final double size;
  final MascotPose pose;
  final bool animate;

  const CookieMascot({
    super.key,
    this.size = 96,
    this.pose = MascotPose.happy,
    this.animate = true,
  });

  @override
  State<CookieMascot> createState() => _CookieMascotState();
}

class _CookieMascotState extends State<CookieMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant CookieMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    final shouldAnimate =
        widget.animate && AmbientAnimationConfig.isEnabled(context);
    if (shouldAnimate) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (_controller.isAnimating) {
      _controller.stop();
      _controller.value = 0.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _CookieMascotPainter(
              t: _controller.value,
              pose: widget.pose,
            ),
          );
        },
      ),
    );
  }
}

class _CookieMascotPainter extends CustomPainter {
  final double t;
  final MascotPose pose;

  const _CookieMascotPainter({
    required this.t,
    required this.pose,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final phase = t * 2 * math.pi;

    // Gentle idle bobbing float
    final bobY = pose == MascotPose.peek
        ? math.sin(phase) * (s * 0.018)
        : math.sin(phase) * (s * 0.032);
    final tilt = pose == MascotPose.peek
        ? -0.22 + math.sin(phase) * 0.035
        : math.sin(phase * 0.5) * 0.03;

    // Periodic smooth blink near t in [0.78, 0.85]
    double blink = 0.0;
    if (t > 0.78 && t < 0.85) {
      blink = math.sin(((t - 0.78) / 0.07) * math.pi).clamp(0.0, 1.0);
    }

    final center = Offset(
      size.width * (pose == MascotPose.peek ? 0.56 : 0.5),
      size.height * (pose == MascotPose.chef ? 0.58 : 0.52) + bobY,
    );
    final radius = s * (pose == MascotPose.chef ? 0.34 : 0.37);

    // 1. Soft ambient ground shadow (skip on edge-peek)
    if (pose != MascotPose.peek) {
      final shadowScale = 1.0 - (bobY / (s * 0.16));
      final shadowPaint = Paint()
        ..color = const Color(0xFF4A2E1B).withValues(alpha: 0.14)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(size.width * 0.5, size.height * 0.91),
          width: radius * 1.45 * shadowScale,
          height: radius * 0.30 * shadowScale,
        ),
        shadowPaint,
      );
    }

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(tilt);

    // 2. Build organic baked cookie circle + scalloped 3-arc bite on top-right
    final cookieBase = _buildOrganicCookiePath(radius);
    final biteCutout = _buildScallopedBitePath(radius);
    final cookieBody = Path.combine(
      PathOperation.difference,
      cookieBase,
      biteCutout,
    );

    // Warm golden-brown baked cookie gradient
    final bodyPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.28, -0.28),
        radius: 1.05,
        colors: const [
          Color(0xFFF0C284), // golden warm top-left highlight
          Color(0xFFDDA15E), // rich baked cookie body
          Color(0xFFC27F40), // toasted biscuit edge
        ],
        stops: const [0.0, 0.62, 1.0],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius));

    canvas.drawPath(cookieBody, bodyPaint);

    // Subtle crisp baked outline & inner crumb edge along the bite
    final outlinePaint = Paint()
      ..color = const Color(0xFF8C5324)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, s * 0.022)
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(cookieBody, outlinePaint);

    // Clip interior details strictly inside the bitten cookie silhouette
    canvas.save();
    canvas.clipPath(cookieBody);

    // Subtle baked sugar/crumb speckles
    final specklePaint = Paint()
      ..color = const Color(0xFFA0632F).withValues(alpha: 0.24);
    const speckles = <Offset>[
      Offset(-0.55, -0.45),
      Offset(-0.72, 0.08),
      Offset(-0.42, 0.58),
      Offset(0.18, 0.66),
      Offset(0.62, 0.35),
      Offset(-0.10, -0.68),
      Offset(-0.26, -0.34),
      Offset(0.45, 0.56),
      Offset(-0.66, 0.42),
    ];
    for (var i = 0; i < speckles.length; i++) {
      final p = speckles[i];
      canvas.drawCircle(
        Offset(p.dx * radius, p.dy * radius),
        radius * (i.isEven ? 0.032 : 0.022),
        specklePaint,
      );
    }

    // Rich dark chocolate chips placed away from face features
    _drawChocolateChip(canvas, Offset(-0.54 * radius, -0.48 * radius), radius * 0.145, 0.2);
    _drawChocolateChip(canvas, Offset(-0.70 * radius, 0.16 * radius), radius * 0.135, -0.35);
    _drawChocolateChip(canvas, Offset(-0.34 * radius, 0.62 * radius), radius * 0.15, 0.4);
    _drawChocolateChip(canvas, Offset(0.32 * radius, 0.60 * radius), radius * 0.14, -0.2);
    _drawChocolateChip(canvas, Offset(0.66 * radius, 0.22 * radius), radius * 0.135, 0.3);
    _drawChocolateChip(canvas, Offset(-0.08 * radius, -0.68 * radius), radius * 0.125, -0.15);

    // 3. Rosy cheeks
    final cheekPaint = Paint()
      ..color = const Color(0xFFE67E6E).withValues(alpha: 0.55)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2);
    final faceOffsetX = pose == MascotPose.peek ? -radius * 0.10 : -radius * 0.04;
    final eyeY = radius * 0.04;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(faceOffsetX - radius * 0.42, eyeY + radius * 0.21),
        width: radius * 0.25,
        height: radius * 0.15,
      ),
      cheekPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(faceOffsetX + radius * 0.36, eyeY + radius * 0.21),
        width: radius * 0.25,
        height: radius * 0.15,
      ),
      cheekPaint,
    );

    // 4. Big expressive blinking eyes with glossy white catchlights
    _drawEye(
      canvas,
      Offset(faceOffsetX - radius * 0.25, eyeY),
      radius * 0.17,
      blink,
      lookLeft: pose == MascotPose.peek,
    );
    _drawEye(
      canvas,
      Offset(faceOffsetX + radius * 0.21, eyeY),
      radius * 0.17,
      blink,
      lookLeft: pose == MascotPose.peek,
    );

    // 5. Friendly warm smile
    final smilePaint = Paint()
      ..color = const Color(0xFF2B1810)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.6, radius * 0.068)
      ..strokeCap = StrokeCap.round;

    final smileCenterX = faceOffsetX - radius * 0.02;
    final smileY = eyeY + radius * 0.21;
    final smilePath = Path()
      ..moveTo(smileCenterX - radius * 0.15, smileY)
      ..quadraticBezierTo(
        smileCenterX,
        smileY + radius * 0.17,
        smileCenterX + radius * 0.15,
        smileY,
      );
    canvas.drawPath(smilePath, smilePaint);

    canvas.restore(); // end cookie clip

    // 6. Floating cookie crumbs drifting near the top-right bite
    final crumbDrift = math.sin(phase * 1.2) * (radius * 0.08);
    final crumbPaint = Paint()..color = const Color(0xFFDDA15E);
    final crumbStroke = Paint()
      ..color = const Color(0xFF8C5324)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, s * 0.012);

    void drawCrumb(Offset pos, double r) {
      canvas.drawCircle(pos, r, crumbPaint);
      canvas.drawCircle(pos, r, crumbStroke);
    }

    drawCrumb(
      Offset(radius * 0.72, -radius * 0.78 + crumbDrift),
      radius * 0.075,
    );
    drawCrumb(
      Offset(radius * 0.96, -radius * 0.48 - crumbDrift * 0.8),
      radius * 0.055,
    );
    drawCrumb(
      Offset(radius * 0.88, -radius * 0.94 - crumbDrift * 0.5),
      radius * 0.042,
    );

    // 7. Pose-specific accessories
    if (pose == MascotPose.chef) {
      _drawChefHat(canvas, radius);
    } else if (pose == MascotPose.empty) {
      _drawBowlAndWhisk(canvas, radius);
    } else if (pose == MascotPose.peek) {
      _drawPeekingPaws(canvas, radius);
    }

    canvas.restore();
  }

  Path _buildOrganicCookiePath(double r) {
    final path = Path();
    const steps = 48;
    for (var i = 0; i <= steps; i++) {
      final angle = (i / steps) * 2 * math.pi;
      // Subtle organic hand-baked edge wobble
      final wobble = 1.0 +
          0.032 * math.sin(angle * 5 + 0.4) +
          0.018 * math.cos(angle * 7 - 0.8);
      final x = math.cos(angle) * r * wobble;
      final y = math.sin(angle) * r * wobble;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  /// Scalloped 3-arc bite taken cleanly out of the top-right corner of the cookie.
  Path _buildScallopedBitePath(double r) {
    final p = Path();
    p.addOval(
      Rect.fromCircle(
        center: Offset(r * 0.58, -r * 0.72),
        radius: r * 0.30,
      ),
    );
    p.addOval(
      Rect.fromCircle(
        center: Offset(r * 0.80, -r * 0.46),
        radius: r * 0.30,
      ),
    );
    p.addOval(
      Rect.fromCircle(
        center: Offset(r * 0.86, -r * 0.82),
        radius: r * 0.34,
      ),
    );
    return p;
  }

  void _drawChocolateChip(
    Canvas canvas,
    Offset pos,
    double chipR,
    double angle,
  ) {
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(angle);

    final chipRect = Rect.fromCenter(
      center: Offset.zero,
      width: chipR * 2.1,
      height: chipR * 1.65,
    );
    canvas.drawOval(chipRect, Paint()..color = const Color(0xFF3E2216));

    // Tiny glossy chocolate highlight
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(-chipR * 0.28, -chipR * 0.24),
        width: chipR * 0.55,
        height: chipR * 0.32,
      ),
      Paint()..color = const Color(0xFF7B4C35).withValues(alpha: 0.7),
    );
    canvas.restore();
  }

  void _drawEye(
    Canvas canvas,
    Offset center,
    double eyeR,
    double blink, {
    bool lookLeft = false,
  }) {
    if (blink > 0.6) {
      // Happy blinking curved eyelash arc
      final arcPaint = Paint()
        ..color = const Color(0xFF1C1917)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.8, eyeR * 0.34)
        ..strokeCap = StrokeCap.round;
      final path = Path()
        ..moveTo(center.dx - eyeR * 0.9, center.dy + eyeR * 0.1)
        ..quadraticBezierTo(
          center.dx,
          center.dy - eyeR * 0.65,
          center.dx + eyeR * 0.9,
          center.dy + eyeR * 0.1,
        );
      canvas.drawPath(path, arcPaint);
      return;
    }

    final openFactor = (1.0 - blink * 0.85).clamp(0.18, 1.0);
    final irisRect = Rect.fromCenter(
      center: center,
      width: eyeR * 1.9,
      height: eyeR * 2.15 * openFactor,
    );
    canvas.drawOval(irisRect, Paint()..color = const Color(0xFF1C1917));

    // Expressive glossy white twin highlights
    final shiftX = lookLeft ? -eyeR * 0.28 : -eyeR * 0.22;
    canvas.drawCircle(
      Offset(center.dx + shiftX, center.dy - eyeR * 0.34 * openFactor),
      eyeR * 0.36,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      Offset(center.dx + shiftX + eyeR * 0.44, center.dy + eyeR * 0.24 * openFactor),
      eyeR * 0.17,
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );
  }

  /// Cute pleated white chef toque hat perched on the top-left of Chip.
  void _drawChefHat(Canvas canvas, double r) {
    canvas.save();
    canvas.translate(-r * 0.18, -r * 0.92);
    canvas.rotate(-0.18);

    final hatWhite = Paint()..color = const Color(0xFFFFFFFF);
    final hatBorder = Paint()
      ..color = const Color(0xFF8C5324)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.2, r * 0.048)
      ..strokeJoin = StrokeJoin.round;

    // Puffy toque clouds
    final puffPath = Path()
      ..addOval(Rect.fromCircle(center: Offset(-r * 0.24, -r * 0.16), radius: r * 0.22))
      ..addOval(Rect.fromCircle(center: Offset(0, -r * 0.25), radius: r * 0.26))
      ..addOval(Rect.fromCircle(center: Offset(r * 0.24, -r * 0.16), radius: r * 0.22))
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(0, r * 0.05),
            width: r * 0.68,
            height: r * 0.28,
          ),
          Radius.circular(r * 0.08),
        ),
      );

    canvas.drawPath(puffPath, hatWhite);
    canvas.drawPath(puffPath, hatBorder);

    // Terracotta band across the hat rim
    final bandRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(0, r * 0.11),
        width: r * 0.68,
        height: r * 0.11,
      ),
      Radius.circular(r * 0.04),
    );
    canvas.drawRRect(bandRect, Paint()..color = const Color(0xFFC85A32));

    canvas.restore();
  }

  /// Tiny ceramic mixing bowl + wire whisk for empty library & grocery states.
  void _drawBowlAndWhisk(Canvas canvas, double r) {
    // Mini whisk tucked at bottom-left
    canvas.save();
    canvas.translate(-r * 0.78, r * 0.44);
    canvas.rotate(-0.55);

    final handlePaint = Paint()
      ..color = const Color(0xFFC85A32)
      ..strokeWidth = math.max(2.0, r * 0.11)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, r * 0.28), Offset(0, -r * 0.02), handlePaint);

    final wirePaint = Paint()
      ..color = const Color(0xFF78716C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.1, r * 0.036);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(0, -r * 0.22),
        width: r * 0.24,
        height: r * 0.42,
      ),
      wirePaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(0, -r * 0.22),
        width: r * 0.12,
        height: r * 0.40,
      ),
      wirePaint,
    );
    canvas.restore();

    // Cute miniature ceramic bowl at bottom-right
    final bowlCenter = Offset(r * 0.68, r * 0.66);
    final bowlRect = Rect.fromCenter(
      center: bowlCenter,
      width: r * 0.62,
      height: r * 0.44,
    );
    final bowlPath = Path()
      ..arcTo(bowlRect, 0, math.pi, false)
      ..close();
    canvas.drawPath(bowlPath, Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawPath(
      bowlPath,
      Paint()
        ..color = const Color(0xFF8C5324)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, r * 0.044),
    );
    // Terracotta stripe across the bowl rim
    canvas.drawLine(
      Offset(bowlRect.left + r * 0.04, bowlCenter.dy + r * 0.04),
      Offset(bowlRect.right - r * 0.04, bowlCenter.dy + r * 0.04),
      Paint()
        ..color = const Color(0xFFC85A32)
        ..strokeWidth = math.max(1.8, r * 0.065)
        ..strokeCap = StrokeCap.round,
    );
  }

  /// Cute little cookie paws gripping the screen edge in peek pose.
  void _drawPeekingPaws(Canvas canvas, double r) {
    final pawPaint = Paint()..color = const Color(0xFFE6AE6F);
    final pawStroke = Paint()
      ..color = const Color(0xFF8C5324)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.2, r * 0.045);

    for (final yOff in [-r * 0.42, r * 0.44]) {
      final pawRect = Rect.fromCenter(
        center: Offset(-r * 0.88, yOff),
        width: r * 0.26,
        height: r * 0.20,
      );
      canvas.drawOval(pawRect, pawPaint);
      canvas.drawOval(pawRect, pawStroke);
    }
  }

  @override
  bool shouldRepaint(covariant _CookieMascotPainter oldDelegate) {
    return oldDelegate.t != t || oldDelegate.pose != pose;
  }
}
