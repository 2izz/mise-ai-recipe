import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/recipe.dart';

/// Lightweight in-memory LRU cache for decoded base64 cover frames so scrolling
/// and Hero transitions never flicker or re-decode JPEG bytes.
final Map<String, Uint8List> _decodedDataUrlCache = <String, Uint8List>{};

Uint8List? _decodeDataUrlImage(String url) {
  final cached = _decodedDataUrlCache[url];
  if (cached != null) return cached;
  final commaIdx = url.indexOf(',');
  if (commaIdx == -1 || commaIdx >= url.length - 1) return null;
  try {
    final bytes = base64Decode(url.substring(commaIdx + 1).trim());
    if (_decodedDataUrlCache.length >= 24) {
      _decodedDataUrlCache.remove(_decodedDataUrlCache.keys.first);
    }
    _decodedDataUrlCache[url] = bytes;
    return bytes;
  } catch (_) {
    return null;
  }
}

/// Displays a recipe's cover image (either an inline `data:image/...;base64,...`
/// frame captured from video/upload or a standard `http(s)` image URL) with a
/// smooth fade-in and a rich culinary gradient + emoji emblem fallback.
class RecipeCoverArt extends StatelessWidget {
  final Recipe recipe;
  final BorderRadius? borderRadius;
  final double emojiSize;
  final bool showDarkScrim;
  final String? imageUrlOverride;

  const RecipeCoverArt({
    super.key,
    required this.recipe,
    this.borderRadius,
    this.emojiSize = 44,
    this.showDarkScrim = true,
    this.imageUrlOverride,
  });

  Widget? _buildCoverImage(String? rawUrl) {
    final url = rawUrl?.trim();
    if (url == null || url.isEmpty) return null;

    if (url.startsWith('data:image/')) {
      final bytes = _decodeDataUrlImage(url);
      if (bytes == null || bytes.isEmpty) return null;
      return Image.memory(
        bytes,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    }

    return Image.network(
      url,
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
    );
  }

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

    final coverImage = _buildCoverImage(imageUrlOverride ?? recipe.coverImageUrl);

    Widget content = Stack(
      fit: StackFit.expand,
      children: [
        fallback,
        if (coverImage != null) coverImage,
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
