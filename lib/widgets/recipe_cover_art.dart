import 'package:flutter/material.dart';

import '../models/recipe.dart';

/// Displays a recipe's cover image with a smooth fade-in and a rich culinary
/// gradient + typographic/emoji emblem fallback when offline or without a URL.
class RecipeCoverArt extends StatelessWidget {
  final Recipe recipe;
  final BorderRadius? borderRadius;
  final double emojiSize;
  final bool showDarkScrim;

  const RecipeCoverArt({
    super.key,
    required this.recipe,
    this.borderRadius,
    this.emojiSize = 44,
    this.showDarkScrim = true,
  });

  @override
  Widget build(BuildContext context) {
    final c1 = recipe.accentGradientColors.isNotEmpty
        ? Color(recipe.accentGradientColors.first)
        : const Color(0xFFE85D2F);
    final c2 = recipe.accentGradientColors.length > 1
        ? Color(recipe.accentGradientColors[1])
        : const Color(0xFF6E1D13);

    final fallback = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c1, c2],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            right: -24,
            top: -24,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ),
          Positioned(
            left: -30,
            bottom: -30,
            child: Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.12),
              ),
            ),
          ),
          Center(
            child: Text(
              recipe.coverEmoji,
              style: TextStyle(fontSize: emojiSize),
            ),
          ),
        ],
      ),
    );

    Widget content = Stack(
      fit: StackFit.expand,
      children: [
        fallback,
        if (recipe.coverImageUrl != null && recipe.coverImageUrl!.isNotEmpty)
          Image.network(
            recipe.coverImageUrl!,
            fit: BoxFit.cover,
            frameBuilder: (context, child, frame, wasSync) {
              if (wasSync) return child;
              return AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOut,
                child: child,
              );
            },
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
        if (showDarkScrim)
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.14),
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.62),
                ],
                stops: const [0.0, 0.45, 1.0],
              ),
            ),
          ),
      ],
    );

    if (borderRadius != null) {
      content = ClipRRect(borderRadius: borderRadius!, child: content);
    }
    return content;
  }
}
