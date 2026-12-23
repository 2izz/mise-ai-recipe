import 'package:flutter/material.dart';

import '../services/gemini_recipe_service.dart';
import '../theme/app_theme.dart';
import 'cookie_mascot.dart';

/// Editorial shimmer skeleton loader with calm, understated step progress
/// ("Reading link..." -> "Extracting ingredients..." -> "Structuring steps...").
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

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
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
        // Calm progress stepper
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: AppTheme.editorialCard(context, radius: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const CookieMascot(
                    size: 56,
                    pose: MascotPose.chef,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.currentStage.label,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Chip is organizing your recipe from ${widget.sourceLabel}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (var i = 0; i < stages.length; i++) ...[
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        height: 3,
                        decoration: BoxDecoration(
                          color: i <= currentIndex
                              ? theme.colorScheme.primary
                              : theme.colorScheme.outlineVariant,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    if (i < stages.length - 1) const SizedBox(width: 6),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < stages.length; i++)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          i < currentIndex
                              ? Icons.check_rounded
                              : i == currentIndex
                                  ? Icons.circle
                                  : Icons.circle_outlined,
                          size: i == currentIndex ? 8 : 13,
                          color: i <= currentIndex
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurface
                                  .withValues(alpha: 0.3),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          stages[i].label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                            fontWeight: i == currentIndex
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: i <= currentIndex
                                ? theme.colorScheme.onSurface
                                : theme.colorScheme.onSurface
                                    .withValues(alpha: 0.45),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Smooth shimmer skeleton card
        AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final shimmerX = (_controller.value * 2.4) - 0.7;
            final baseColor = isDark
                ? const Color(0xFF26221E)
                : const Color(0xFFEEE9E1);
            final highlightColor = isDark
                ? const Color(0xFF332E29)
                : const Color(0xFFFAF8F5);

            Widget bar({
              required double height,
              double? width,
              double radius = 8,
            }) {
              return Container(
                height: height,
                width: width,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  gradient: LinearGradient(
                    begin: Alignment(shimmerX - 0.5, -0.2),
                    end: Alignment(shimmerX + 0.5, 0.2),
                    colors: [baseColor, highlightColor, baseColor],
                  ),
                ),
              );
            }

            return Container(
              padding: const EdgeInsets.all(14),
              decoration: AppTheme.editorialCard(context, radius: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bar(height: 132, radius: 12),
                  const SizedBox(height: 14),
                  bar(height: 20, width: 210, radius: 6),
                  const SizedBox(height: 8),
                  bar(height: 13, width: 140, radius: 6),
                  const SizedBox(height: 16),
                  const Divider(),
                  const SizedBox(height: 14),
                  for (var i = 0; i < 4; i++) ...[
                    Row(
                      children: [
                        bar(height: 16, width: 16, radius: 4),
                        const SizedBox(width: 12),
                        Expanded(child: bar(height: 14, radius: 5)),
                        const SizedBox(width: 16),
                        bar(height: 14, width: 48, radius: 5),
                      ],
                    ),
                    if (i < 3) const SizedBox(height: 12),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
