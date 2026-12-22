import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/kawaii_pot_mascot.dart';

/// Adorable animated startup splash screen featuring Miso the steaming pot
/// mascot, spring-in Fredoka typography, and a playful food-icon loading bar.
class SplashScreen extends StatefulWidget {
  final VoidCallback onFinished;
  final Duration duration;

  const SplashScreen({
    super.key,
    required this.onFinished,
    this.duration = const Duration(milliseconds: 2400),
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _mascotScale;
  late final Animation<double> _titleSlide;
  late final Animation<double> _titleOpacity;
  late final Animation<double> _progressAnim;
  bool _completed = false;

  static const _foodIcons = ['🍳', '🍜', '🍪', '🍓', '✨'];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);

    _mascotScale = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.34, curve: Curves.easeOutBack),
    );
    _titleSlide = Tween<double>(begin: 24, end: 0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.14, 0.44, curve: Curves.easeOutBack),
      ),
    );
    _titleOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.14, 0.36, curve: Curves.easeOut),
    );
    _progressAnim = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.22, 0.94, curve: Curves.easeInOutCubic),
    );

    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && !_completed) {
        _finish();
      }
    });
    _controller.forward();
  }

  void _finish() {
    if (_completed) return;
    _completed = true;
    widget.onFinished();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _finish,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Cozy pastel café ambient bubbles
            Positioned(
              top: -70,
              right: -50,
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.butter.withValues(alpha: isDark ? 0.08 : 0.25),
                ),
              ),
            ),
            Positioned(
              bottom: -80,
              left: -60,
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.coral.withValues(alpha: isDark ? 0.1 : 0.14),
                ),
              ),
            ),
            Positioned(
              top: 180,
              left: -30,
              child: Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.matcha.withValues(alpha: isDark ? 0.08 : 0.16),
                ),
              ),
            ),

            // Centerpiece Mascot + Typography + Food Loading Bar
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 36),
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final progress = _progressAnim.value;
                    final statusText = progress < 0.35
                        ? 'Warming up the stove…'
                        : progress < 0.72
                            ? 'Prepping cozy recipes…'
                            : 'Ready to cook! ✨';

                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Spacer(flex: 3),

                        // Spring-in Cute Mascot Badge
                        ScaleTransition(
                          scale: _mascotScale,
                          child: Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isDark
                                    ? AppTheme.mochaBorder
                                    : AppTheme.toastedBorder,
                                width: 2.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: AppTheme.cardBottomLip(context),
                                  offset: const Offset(0, 7),
                                  blurRadius: 0,
                                ),
                                BoxShadow(
                                  color: AppTheme.coral.withValues(alpha: 0.14),
                                  blurRadius: 28,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: const KawaiiPotMascot(
                              size: 148,
                              mood: MascotMood.happy,
                              animate: true,
                            ),
                          ),
                        ),
                        const SizedBox(height: 26),

                        // Bouncy Spring-In App Title
                        Transform.translate(
                          offset: Offset(0, _titleSlide.value),
                          child: Opacity(
                            opacity: _titleOpacity.value.clamp(0.0, 1.0),
                            child: Column(
                              children: [
                                Text(
                                  'Mise AI',
                                  style: theme.textTheme.displaySmall?.copyWith(
                                    fontSize: 38,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.butter.withValues(
                                      alpha: isDark ? 0.22 : 0.42,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    'Your Cozy AI Cooking Buddy ✨',
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      color: isDark
                                          ? AppTheme.butter
                                          : AppTheme.butterInk,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        const Spacer(flex: 2),

                        // Cute Food Icons Popping Above Loading Bar
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            for (var i = 0; i < _foodIcons.length; i++)
                              _BouncingFoodIcon(
                                emoji: _foodIcons[i],
                                active: progress >= (i / _foodIcons.length),
                                phase: (progress * 5 - i).clamp(0.0, 1.0),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // Rounded Tactile Loading Progress Bar
                        Container(
                          height: 14,
                          padding: const EdgeInsets.all(2.5),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surface,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: isDark
                                  ? AppTheme.mochaBorder
                                  : AppTheme.toastedBorder,
                              width: 1.5,
                            ),
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: progress.clamp(0.08, 1.0),
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(99),
                                  gradient: const LinearGradient(
                                    colors: [
                                      AppTheme.coral,
                                      Color(0xFFFF9A62),
                                      AppTheme.butter,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          statusText,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BouncingFoodIcon extends StatelessWidget {
  final String emoji;
  final bool active;
  final double phase;

  const _BouncingFoodIcon({
    required this.emoji,
    required this.active,
    required this.phase,
  });

  @override
  Widget build(BuildContext context) {
    final hop = active ? -math.sin(phase * math.pi) * 8.0 : 0.0;
    return Transform.translate(
      offset: Offset(0, hop),
      child: AnimatedScale(
        scale: active ? 1.12 : 0.78,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: active ? 1.0 : 0.35,
          duration: const Duration(milliseconds: 220),
          child: Text(emoji, style: const TextStyle(fontSize: 22)),
        ),
      ),
    );
  }
}
