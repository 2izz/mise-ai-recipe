import 'dart:math' as math;
import 'package:flutter/material.dart';

import 'kawaii_pot_mascot.dart';

/// Playful animated Canvas confetti overlay for the Dish Complete celebration.
class ConfettiCelebration extends StatefulWidget {
  final bool? animate;

  const ConfettiCelebration({super.key, this.animate});

  @override
  State<ConfettiCelebration> createState() => _ConfettiCelebrationState();
}

class _ConfettiCelebrationState extends State<ConfettiCelebration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_ConfettiPiece> _pieces;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4200),
    );

    final rand = math.Random(42);
    const palette = [
      Color(0xFFFF6B6B), // Coral
      Color(0xFF6BCB77), // Matcha
      Color(0xFFFFD93D), // Butter
      Color(0xFFFF9EBB), // Strawberry milk
      Color(0xFF74C0FC), // Sky cream
    ];

    _pieces = List.generate(34, (i) {
      return _ConfettiPiece(
        x: rand.nextDouble(),
        startY: rand.nextDouble(),
        speed: 0.7 + rand.nextDouble() * 0.75,
        swayAmp: 0.02 + rand.nextDouble() * 0.04,
        swayPhase: rand.nextDouble() * math.pi * 2,
        size: 6 + rand.nextDouble() * 7,
        color: palette[i % palette.length],
        shape: i % 3,
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shouldAnimate = widget.animate ?? AmbientAnimationConfig.isEnabled(context);
    if (shouldAnimate) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
      _controller.value = 0.25;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _ConfettiPainter(
              progress: _controller.value,
              pieces: _pieces,
            ),
            size: Size.infinite,
          );
        },
      ),
    );
  }
}

class _ConfettiPiece {
  final double x;
  final double startY;
  final double speed;
  final double swayAmp;
  final double swayPhase;
  final double size;
  final Color color;
  final int shape; // 0 = ribbon, 1 = circle, 2 = star

  const _ConfettiPiece({
    required this.x,
    required this.startY,
    required this.speed,
    required this.swayAmp,
    required this.swayPhase,
    required this.size,
    required this.color,
    required this.shape,
  });
}

class _ConfettiPainter extends CustomPainter {
  final double progress;
  final List<_ConfettiPiece> pieces;

  _ConfettiPainter({required this.progress, required this.pieces});

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in pieces) {
      final yNorm = (p.startY + progress * p.speed) % 1.15 - 0.1;
      final xNorm = p.x + math.sin(progress * math.pi * 4 + p.swayPhase) * p.swayAmp;
      final cx = xNorm * size.width;
      final cy = yNorm * size.height;
      final alpha = (1.0 - (yNorm.clamp(0.7, 1.05) - 0.7) / 0.35).clamp(0.0, 0.9);

      final paint = Paint()..color = p.color.withValues(alpha: alpha);
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(progress * math.pi * 4 * p.speed + p.swayPhase);

      if (p.shape == 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: p.size * 1.4, height: p.size * 0.65),
            const Radius.circular(3),
          ),
          paint,
        );
      } else if (p.shape == 1) {
        canvas.drawCircle(Offset.zero, p.size * 0.45, paint);
      } else {
        final r = p.size * 0.65;
        final star = Path()
          ..moveTo(0, -r)
          ..quadraticBezierTo(0, 0, r, 0)
          ..quadraticBezierTo(0, 0, 0, r)
          ..quadraticBezierTo(0, 0, -r, 0)
          ..quadraticBezierTo(0, 0, 0, -r)
          ..close();
        canvas.drawPath(star, paint);
      }

      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
