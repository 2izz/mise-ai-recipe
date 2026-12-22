import 'dart:math' as math;
import 'package:flutter/material.dart';

enum MascotMood { happy, cheering, cooking }

/// Controls whether ambient looping mascot/confetti animations run.
/// Always true in production; tests can turn it off for fast pumpAndSettle flows
/// while leaving it true in dedicated animation tests.
class AmbientAnimationConfig extends InheritedWidget {
  final bool enabled;

  const AmbientAnimationConfig({
    super.key,
    required this.enabled,
    required super.child,
  });

  static bool isEnabled(BuildContext context) {
    final widget =
        context.dependOnInheritedWidgetOfExactType<AmbientAnimationConfig>();
    return widget?.enabled ?? true;
  }

  @override
  bool updateShouldNotify(covariant AmbientAnimationConfig oldWidget) {
    return oldWidget.enabled != enabled;
  }
}

/// Adorable custom-drawn Canvas mascot ("Miso the Pot") — a happy steaming
/// cooking pot with blinking eyes, rosy cheeks, rising steam puffs, and a
/// lively spring bounce animation.
class KawaiiPotMascot extends StatefulWidget {
  final double size;
  final MascotMood mood;
  final bool? animate;

  const KawaiiPotMascot({
    super.key,
    this.size = 136,
    this.mood = MascotMood.happy,
    this.animate,
  });

  @override
  State<KawaiiPotMascot> createState() => _KawaiiPotMascotState();
}

class _KawaiiPotMascotState extends State<KawaiiPotMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant KawaiiPotMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    final shouldAnimate = widget.animate ?? AmbientAnimationConfig.isEnabled(context);
    if (shouldAnimate) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      _controller.stop();
      _controller.value = 0.22; // Cute resting mid-steam pose
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _KawaiiPotPainter(
              t: _controller.value,
              mood: widget.mood,
              isDark: isDark,
            ),
          );
        },
      ),
    );
  }
}

class _KawaiiPotPainter extends CustomPainter {
  final double t;
  final MascotMood mood;
  final bool isDark;

  _KawaiiPotPainter({
    required this.t,
    required this.mood,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final s = math.min(w, h);

    final bounceFreq = mood == MascotMood.cheering ? 4.0 : 2.0;
    final wave = math.sin(t * math.pi * 2 * bounceFreq);
    final bounceAmp = mood == MascotMood.cheering ? 0.055 : 0.025;
    final bounceOffsetY = -wave.abs() * s * bounceAmp;

    // Periodic quick blink around t = 0.72..0.79
    final isBlinking = t > 0.72 && t < 0.79;

    // 1. Soft ground shadow
    final shadowScale = 1.0 - (wave.abs() * 0.14);
    final shadowPaint = Paint()
      ..color = (isDark ? Colors.black : const Color(0xFF9E7B5D))
          .withValues(alpha: isDark ? 0.42 : 0.2);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.9),
        width: s * 0.54 * shadowScale,
        height: s * 0.1 * shadowScale,
      ),
      shadowPaint,
    );

    // 2. Gently rising steam puffs above the lid
    _drawSteamPuffs(canvas, w, h, s);

    // 3. Celebratory sparkles if cheering
    if (mood == MascotMood.cheering) {
      _drawSparkles(canvas, w, h, s);
    }

    canvas.save();
    canvas.translate(0, bounceOffsetY);

    // Outline color — warm deep cocoa
    final outlinePaint = Paint()
      ..color = const Color(0xFF3A2720)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.8, s * 0.028)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // 4. Pot side handles (slightly tilted up when cheering!)
    final handleTilt = mood == MascotMood.cheering ? -s * 0.04 : 0.0;
    final handleFill = Paint()..color = const Color(0xFFFFD93D);

    final leftHandle = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w * 0.17, h * 0.54 + handleTilt),
        width: s * 0.14,
        height: s * 0.11,
      ),
      Radius.circular(s * 0.06),
    );
    final rightHandle = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w * 0.83, h * 0.54 + handleTilt),
        width: s * 0.14,
        height: s * 0.11,
      ),
      Radius.circular(s * 0.06),
    );
    canvas.drawRRect(leftHandle, handleFill);
    canvas.drawRRect(leftHandle, outlinePaint);
    canvas.drawRRect(rightHandle, handleFill);
    canvas.drawRRect(rightHandle, outlinePaint);

    // 5. Pot main rounded body (Strawberry Coral Dutch Oven)
    final bodyRect = Rect.fromLTWH(w * 0.19, h * 0.44, w * 0.62, h * 0.42);
    final bodyRRect = RRect.fromRectAndCorners(
      bodyRect,
      topLeft: Radius.circular(s * 0.08),
      topRight: Radius.circular(s * 0.08),
      bottomLeft: Radius.circular(s * 0.24),
      bottomRight: Radius.circular(s * 0.24),
    );

    final bodyGradient = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFF7A7A), Color(0xFFFF5E5E)],
      ).createShader(bodyRect);
    canvas.drawRRect(bodyRRect, bodyGradient);

    // Subtle cream enamel belly sheen
    final sheenPaint = Paint()..color = Colors.white.withValues(alpha: 0.25);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.24, h * 0.5, w * 0.07, h * 0.18),
        Radius.circular(s * 0.05),
      ),
      sheenPaint,
    );

    // Bottom warm glaze shadow band
    canvas.save();
    canvas.clipRRect(bodyRRect);
    canvas.drawRect(
      Rect.fromLTWH(w * 0.18, h * 0.78, w * 0.64, h * 0.12),
      Paint()..color = const Color(0xFFD94444).withValues(alpha: 0.35),
    );
    canvas.restore();

    canvas.drawRRect(bodyRRect, outlinePaint);

    // 6. Slightly jiggling domed lid + butter yellow knob
    final lidLift = (mood == MascotMood.cheering
            ? -s * 0.035 * wave.abs()
            : -s * 0.015 * math.max(0.0, math.sin(t * math.pi * 4)))
        .toDouble();
    final lidAngle = math.sin(t * math.pi * 4) *
        (mood == MascotMood.cheering ? 0.08 : 0.035);

    canvas.save();
    canvas.translate(w * 0.5, h * 0.43 + lidLift);
    canvas.rotate(lidAngle);

    // Butter knob on top of lid
    final knobCenter = Offset(0, -s * 0.13);
    canvas.drawCircle(
      knobCenter,
      s * 0.055,
      Paint()..color = const Color(0xFFFFD93D),
    );
    canvas.drawCircle(knobCenter, s * 0.055, outlinePaint);

    // Cream enamel lid dome
    final domePath = Path()
      ..moveTo(-w * 0.31, 0)
      ..quadraticBezierTo(-w * 0.29, -h * 0.12, 0, -h * 0.12)
      ..quadraticBezierTo(w * 0.29, -h * 0.12, w * 0.31, 0)
      ..close();
    canvas.drawPath(domePath, Paint()..color = const Color(0xFFFFF6EB));
    canvas.drawPath(domePath, outlinePaint);

    // Lid rim lip
    final rimRRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: w * 0.68, height: s * 0.07),
      Radius.circular(s * 0.04),
    );
    canvas.drawRRect(rimRRect, Paint()..color = const Color(0xFFFFE9D4));
    canvas.drawRRect(rimRRect, outlinePaint);

    canvas.restore();

    // 7. Adorable Kawaii Face (Blinking Eyes, Rosy Cheeks, Happy Smile)
    final eyeY = h * 0.62;
    final leftEyeX = w * 0.39;
    final rightEyeX = w * 0.61;

    // Rosy blushing cheeks
    final cheekPaint = Paint()
      ..color = const Color(0xFFFFB3C6).withValues(alpha: 0.78);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.32, h * 0.675),
        width: s * 0.105,
        height: s * 0.06,
      ),
      cheekPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.68, h * 0.675),
        width: s * 0.105,
        height: s * 0.06,
      ),
      cheekPaint,
    );

    final faceStroke = Paint()
      ..color = const Color(0xFF3A2720)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.8, s * 0.026)
      ..strokeCap = StrokeCap.round;

    if (mood == MascotMood.cheering || isBlinking) {
      // Happy curved `^ ^` eyes!
      for (final cx in [leftEyeX, rightEyeX]) {
        final arcRect = Rect.fromCenter(
          center: Offset(cx, eyeY + s * 0.01),
          width: s * 0.09,
          height: s * 0.075,
        );
        canvas.drawArc(arcRect, math.pi * 1.12, math.pi * 0.76, false, faceStroke);
      }
    } else {
      // Big glossy dark cocoa eyes with bright white catchlights
      final eyeFill = Paint()..color = const Color(0xFF3A2720);
      final shineFill = Paint()..color = Colors.white;
      final eyeR = s * 0.044;

      for (final cx in [leftEyeX, rightEyeX]) {
        canvas.drawCircle(Offset(cx, eyeY), eyeR, eyeFill);
        canvas.drawCircle(
          Offset(cx - eyeR * 0.32, eyeY - eyeR * 0.32),
          eyeR * 0.36,
          shineFill,
        );
        canvas.drawCircle(
          Offset(cx + eyeR * 0.28, eyeY + eyeR * 0.28),
          eyeR * 0.16,
          shineFill,
        );
      }
    }

    // Mouth
    if (mood == MascotMood.cheering) {
      // Joyful open smile
      final mouthRect = Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.67),
        width: s * 0.12,
        height: s * 0.09,
      );
      canvas.drawArc(
        mouthRect,
        0,
        math.pi,
        true,
        Paint()..color = const Color(0xFF3A2720),
      );
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(w * 0.5, h * 0.695),
          width: s * 0.07,
          height: s * 0.04,
        ),
        0,
        math.pi,
        true,
        Paint()..color = const Color(0xFFFF8FA3),
      );
    } else {
      // Cozy little kawaii `w` / `u` smile
      final smilePath = Path()
        ..moveTo(w * 0.455, h * 0.665)
        ..quadraticBezierTo(w * 0.5, h * 0.715, w * 0.545, h * 0.665);
      canvas.drawPath(smilePath, faceStroke);
    }

    canvas.restore();
  }

  void _drawSteamPuffs(Canvas canvas, double w, double h, double s) {
    final puffs = <(double xFrac, double phase, double radiusScale)>[
      (0.38, 0.0, 0.052),
      (0.51, 0.35, 0.062),
      (0.63, 0.68, 0.048),
    ];

    for (final (xFrac, phase, rScale) in puffs) {
      final p = (t + phase) % 1.0;
      final y = h * (0.28 - p * 0.22);
      final driftX = math.sin(p * math.pi * 2) * s * 0.03;
      final alpha = (math.sin(p * math.pi)).clamp(0.0, 1.0) * 0.72;
      final r = s * rScale * (0.75 + p * 0.5);

      final steamPaint = Paint()
        ..color = (isDark ? const Color(0xFFFFF3E4) : const Color(0xFFFFFFFF))
            .withValues(alpha: alpha);

      final cx = w * xFrac + driftX;
      canvas.drawCircle(Offset(cx, y), r, steamPaint);
      canvas.drawCircle(Offset(cx + r * 0.55, y + r * 0.2), r * 0.68, steamPaint);
      canvas.drawCircle(Offset(cx - r * 0.5, y + r * 0.22), r * 0.6, steamPaint);
    }
  }

  void _drawSparkles(Canvas canvas, double w, double h, double s) {
    final twinkle = 0.6 + 0.4 * math.sin(t * math.pi * 6);
    final spots = <(double, double, Color, double)>[
      (0.14, 0.26, const Color(0xFFFFD93D), s * 0.065),
      (0.86, 0.24, const Color(0xFF6BCB77), s * 0.06),
      (0.88, 0.44, const Color(0xFFFF85A1), s * 0.045),
      (0.12, 0.45, const Color(0xFFFFD93D), s * 0.045),
    ];

    for (final (xf, yf, col, r) in spots) {
      final paint = Paint()..color = col.withValues(alpha: twinkle);
      final cx = w * xf;
      final cy = h * yf;
      final path = Path()
        ..moveTo(cx, cy - r)
        ..quadraticBezierTo(cx, cy, cx + r, cy)
        ..quadraticBezierTo(cx, cy, cx, cy + r)
        ..quadraticBezierTo(cx, cy, cx - r, cy)
        ..quadraticBezierTo(cx, cy, cx, cy - r)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _KawaiiPotPainter oldDelegate) {
    return oldDelegate.t != t ||
        oldDelegate.mood != mood ||
        oldDelegate.isDark != isDark;
  }
}
