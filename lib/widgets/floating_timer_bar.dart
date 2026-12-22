import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../models/active_timer.dart';
import '../services/timer_manager.dart';

/// Persistent floating pill bar for multiple simultaneous cooking timers,
/// featuring circular countdown progress rings that pulse softly when finished.
class FloatingTimerBar extends StatefulWidget {
  final TimerManager timerManager;

  const FloatingTimerBar({super.key, required this.timerManager});

  @override
  State<FloatingTimerBar> createState() => _FloatingTimerBarState();
}

class _FloatingTimerBarState extends State<FloatingTimerBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
    widget.timerManager.addListener(_syncPulseAnimation);
    _syncPulseAnimation();
  }

  void _syncPulseAnimation() {
    if (widget.timerManager.hasFinishedTimers) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat(reverse: true);
      }
    } else if (_pulseController.isAnimating) {
      _pulseController.stop();
      _pulseController.value = 0;
    }
  }

  @override
  void dispose() {
    widget.timerManager.removeListener(_syncPulseAnimation);
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.timerManager,
      builder: (context, _) {
        final timers = widget.timerManager.timers;
        if (timers.isEmpty) return const SizedBox.shrink();

        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;

        return AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          child: Container(
            margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF332A24) : const Color(0xFF33261F),
              borderRadius: BorderRadius.circular(26),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
              border: Border.all(
                color: widget.timerManager.hasFinishedTimers
                    ? const Color(0xFF6BCB77)
                    : Colors.white.withValues(alpha: 0.14),
                width: widget.timerManager.hasFinishedTimers ? 2 : 1.2,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Horizontal pill strip (compact view)
                Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final timer in timers)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: _TimerRingPill(
                                  timer: timer,
                                  pulse: _pulseController,
                                  onTap: () => widget.timerManager.togglePause(timer.id),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: _expanded ? 'Collapse timers' : 'Expand timer controls',
                      onPressed: () => setState(() => _expanded = !_expanded),
                      icon: Icon(
                        _expanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.tune_rounded,
                        color: Colors.white70,
                        size: 20,
                      ),
                    ),
                  ],
                ),

                // Expanded detail controls for each active timer
                if (_expanded) ...[
                  const Divider(color: Colors.white12, height: 14),
                  for (final timer in timers)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          _CircularRing(
                            progress: timer.progress,
                            isFinished: timer.isFinished,
                            pulse: _pulseController,
                            size: 32,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  timer.label,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  timer.isFinished
                                      ? 'Done! Tap check to dismiss'
                                      : 'Step ${timer.stepNumber} • ${timer.formattedRemaining}',
                                  style: TextStyle(
                                    color: timer.isFinished
                                        ? const Color(0xFF4ADE80)
                                        : Colors.white60,
                                    fontSize: 12,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                widget.timerManager.addSeconds(timer.id, 60),
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: const Size(42, 32),
                            ),
                            child: const Text('+1m', style: TextStyle(fontSize: 12)),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                widget.timerManager.togglePause(timer.id),
                            icon: Icon(
                              timer.isFinished
                                  ? Icons.check_circle_rounded
                                  : timer.isRunning
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                              color: timer.isFinished
                                  ? const Color(0xFF4ADE80)
                                  : Colors.white,
                              size: 20,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                widget.timerManager.dismissTimer(timer.id),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white54,
                              size: 18,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TimerRingPill extends StatelessWidget {
  final ActiveTimer timer;
  final Animation<double> pulse;
  final VoidCallback onTap;

  const _TimerRingPill({
    required this.timer,
    required this.pulse,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: pulse,
      builder: (context, child) {
        final glowAlpha = timer.isFinished ? (0.16 + 0.24 * pulse.value) : 0.08;
        final scale = timer.isFinished ? (1.0 + 0.03 * pulse.value) : 1.0;

        return Transform.scale(
          scale: scale,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: timer.isFinished
                    ? const Color(0xFF4ADE80).withValues(alpha: glowAlpha)
                    : Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: timer.isFinished
                      ? const Color(0xFF4ADE80)
                      : Colors.white.withValues(alpha: 0.14),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _CircularRing(
                    progress: timer.progress,
                    isFinished: timer.isFinished,
                    pulse: pulse,
                    size: 24,
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        timer.isFinished ? 'DONE' : timer.formattedRemaining,
                        style: TextStyle(
                          color: timer.isFinished
                              ? const Color(0xFF4ADE80)
                              : Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          height: 1.05,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        timer.label,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10.5,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    timer.isFinished
                        ? Icons.notifications_active_rounded
                        : timer.isRunning
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                    size: 14,
                    color: timer.isFinished
                        ? const Color(0xFF4ADE80)
                        : Colors.white60,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CircularRing extends StatelessWidget {
  final double progress;
  final bool isFinished;
  final Animation<double> pulse;
  final double size;

  const _CircularRing({
    required this.progress,
    required this.isFinished,
    required this.pulse,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: pulse,
      builder: (context, _) {
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _CountdownRingPainter(
              progress: progress,
              color: isFinished
                  ? const Color(0xFF6BCB77)
                  : const Color(0xFFFF6B6B),
              pulseAmount: isFinished ? pulse.value : 0,
            ),
            child: Center(
              child: Icon(
                isFinished ? Icons.check_rounded : Icons.timer_outlined,
                size: size * 0.48,
                color: isFinished ? const Color(0xFF4ADE80) : Colors.white,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CountdownRingPainter extends CustomPainter {
  final double progress;
  final Color color;
  final double pulseAmount;

  _CountdownRingPainter({
    required this.progress,
    required this.color,
    required this.pulseAmount,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 2.2;

    if (pulseAmount > 0) {
      final glowPaint = Paint()
        ..color = color.withValues(alpha: 0.28 * pulseAmount)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5 + 2.5 * pulseAmount;
      canvas.drawCircle(center, radius, glowPaint);
    }

    final trackPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6;
    canvas.drawCircle(center, radius, trackPaint);

    final sweepPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round;

    final sweepAngle = (1.0 - progress).clamp(0.0, 1.0) * 2 * math.pi;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweepAngle == 0 && pulseAmount > 0 ? 2 * math.pi : sweepAngle,
      false,
      sweepPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CountdownRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.pulseAmount != pulseAmount;
  }
}
