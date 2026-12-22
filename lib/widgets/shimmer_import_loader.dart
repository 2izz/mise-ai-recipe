import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../services/gemini_recipe_service.dart';
import '../theme/app_theme.dart';
import 'kawaii_pot_mascot.dart';

/// Cute animated AI Import Loader with bouncing food ingredients hopping into
/// Miso the steaming pot, warm cream shimmer skeleton cards, and bouncy
/// step-by-step progress pills ("Reading transcript → Extracting ingredients → Mapping timestamps").
class ShimmerImportLoader extends StatefulWidget {
  final ImportStage currentStage;
  final String sourceLabel;

  const ShimmerImportLoader({
    super.key,
    required this.currentStage,
    required this.sourceLabel,
  });

  @override
  State<ShimmerImportLoader> createState() => _ShimmerImportLoaderState();
}

class _ShimmerImportLoaderState extends State<ShimmerImportLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  static const _bouncingIngredients = ['🍅', '🧄', '🧈', '🌶️', '🌿'];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    )..repeat();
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
    final stages = ImportStage.values;
    final currentIndex = stages.indexOf(widget.currentStage);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Cozy animated bouncing ingredients + progress pills card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: AppTheme.bentoDecoration(
            context,
            color: isDark ? AppTheme.caramelSurfaceAlt : AppTheme.creamSurfaceAlt,
            radius: 22,
            bottomDepth: 3,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const KawaiiPotMascot(
                    size: 52,
                    mood: MascotMood.cooking,
                    animate: true,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Cooking up your recipe… ✨',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Analyzing ${widget.sourceLabel} with Mise AI',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Bouncing ingredients hopping merrily!
              AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (var i = 0; i < _bouncingIngredients.length; i++)
                        Transform.translate(
                          offset: Offset(
                            0,
                            -math
                                    .sin(
                                      ((_controller.value * 2 * math.pi) +
                                              i * 0.95) %
                                          (2 * math.pi),
                                    )
                                    .abs() *
                                8.0,
                          ),
                          child: Container(
                            width: 34,
                            height: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isDark
                                    ? AppTheme.mochaBorder
                                    : AppTheme.toastedBorder,
                              ),
                            ),
                            child: Text(
                              _bouncingIngredients[i],
                              style: const TextStyle(fontSize: 16),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),

              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (var i = 0; i < stages.length; i++) ...[
                    _StagePill(
                      label: stages[i].label,
                      isDone: i < currentIndex,
                      isActive: i == currentIndex,
                    ),
                    if (i < stages.length - 1)
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 14,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
                      ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Warm Café Shimmering Recipe Skeleton Cards
        AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final shimmerX = (_controller.value * 2.4) - 0.7;
            final baseColor = isDark
                ? const Color(0xFF332B26)
                : const Color(0xFFF3E7DA);
            final highlightColor = isDark
                ? const Color(0xFF443932)
                : const Color(0xFFFFFBF7);

            Widget box({
              required double height,
              double? width,
              double radius = 16,
            }) {
              return Container(
                height: height,
                width: width,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  gradient: LinearGradient(
                    begin: Alignment(shimmerX - 0.5, -0.3),
                    end: Alignment(shimmerX + 0.5, 0.3),
                    colors: [baseColor, highlightColor, baseColor],
                  ),
                ),
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                box(height: 126, radius: 24),
                const SizedBox(height: 14),
                box(height: 22, width: 220, radius: 10),
                const SizedBox(height: 8),
                Row(
                  children: [
                    box(height: 26, width: 82, radius: 99),
                    const SizedBox(width: 8),
                    box(height: 26, width: 92, radius: 99),
                    const SizedBox(width: 8),
                    box(height: 26, width: 72, radius: 99),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: AppTheme.bentoDecoration(
                    context,
                    radius: 22,
                    bottomDepth: 3,
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < 4; i++) ...[
                        Row(
                          children: [
                            box(height: 20, width: 20, radius: 7),
                            const SizedBox(width: 12),
                            Expanded(child: box(height: 16, radius: 7)),
                            const SizedBox(width: 12),
                            box(height: 16, width: 54, radius: 7),
                          ],
                        ),
                        if (i < 3) const SizedBox(height: 12),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _StagePill extends StatelessWidget {
  final String label;
  final bool isDone;
  final bool isActive;

  const _StagePill({
    required this.label,
    required this.isDone,
    required this.isActive,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bgColor = isDone
        ? AppTheme.matcha.withValues(alpha: 0.24)
        : isActive
            ? theme.colorScheme.primary
            : theme.colorScheme.surface;
    final fgColor = isDone
        ? AppTheme.matchaDeep
        : isActive
            ? theme.colorScheme.onPrimary
            : theme.colorScheme.onSurface.withValues(alpha: 0.58);

    return AnimatedScale(
      scale: isActive ? 1.04 : 1.0,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutBack,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutBack,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: isActive
                ? AppTheme.coralDeep
                : isDone
                    ? AppTheme.matcha
                    : theme.colorScheme.outlineVariant,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isDone)
              Icon(Icons.check_circle_rounded, size: 14, color: fgColor)
            else if (isActive)
              Icon(Icons.auto_awesome_rounded, size: 14, color: fgColor)
            else
              Icon(Icons.circle_outlined, size: 12, color: fgColor),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: fgColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
