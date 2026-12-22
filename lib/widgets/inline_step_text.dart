import 'package:flutter/material.dart';

import '../models/recipe.dart';

/// Parses `{{amt:<qty>|<unit>|<gramsOrEmpty>|<label>}}` tokens inside step prose
/// and renders crisp **inline bolded ingredient amounts** that dynamically scale
/// with [scale] (`0.5x`, `1x`, `2x`) and switch to grams when [useGrams] is true.
class InlineStepText extends StatelessWidget {
  final String instruction;
  final double scale;
  final bool useGrams;
  final TextStyle? style;
  final bool highlightPills;

  const InlineStepText({
    super.key,
    required this.instruction,
    required this.scale,
    required this.useGrams,
    this.style,
    this.highlightPills = true,
  });

  static final RegExp tokenPattern = RegExp(r'\{\{amt:([^}]+)\}\}');

  /// Converts a tokenized instruction into clean plain text (e.g., for editing).
  static String toPlainReadable(
    String instruction, {
    double scale = 1.0,
    bool useGrams = false,
  }) {
    return instruction.replaceAllMapped(tokenPattern, (m) {
      final parsed = _parseToken(m.group(1) ?? '', scale: scale, useGrams: useGrams);
      return '${parsed.amount} ${parsed.label}'.trim();
    });
  }

  static ({String amount, String label}) _parseToken(
    String raw, {
    required double scale,
    required bool useGrams,
  }) {
    final parts = raw.split('|');
    final qty = parts.isNotEmpty ? (double.tryParse(parts[0].trim()) ?? 1) : 1.0;
    final unit = parts.length > 1 ? parts[1].trim() : '';
    final grams = parts.length > 2 ? double.tryParse(parts[2].trim()) : null;
    final label = parts.length > 3 ? parts[3].trim() : '';

    String amount;
    if (useGrams && grams != null && grams > 0) {
      amount = '${formatCompactNumber(grams * scale)} g';
    } else {
      final qtyStr = formatCulinaryQuantity(qty * scale);
      amount = unit.isEmpty ? qtyStr : '$qtyStr $unit';
    }

    return (amount: amount, label: label);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = style ?? theme.textTheme.bodyLarge!;
    final spans = <InlineSpan>[];

    var cursor = 0;
    for (final match in tokenPattern.allMatches(instruction)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(
            text: instruction.substring(cursor, match.start),
            style: baseStyle,
          ),
        );
      }

      final parsed = _parseToken(
        match.group(1) ?? '',
        scale: scale,
        useGrams: useGrams,
      );

      final amountText = parsed.amount;
      final labelText = parsed.label;

      if (highlightPills) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(
                  alpha: theme.brightness == Brightness.dark ? 0.22 : 0.12,
                ),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                amountText,
                style: baseStyle.copyWith(
                  fontWeight: FontWeight.w800,
                  color: theme.colorScheme.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        );
        if (labelText.isNotEmpty) {
          spans.add(
            TextSpan(
              text: ' $labelText',
              style: baseStyle.copyWith(fontWeight: FontWeight.w700),
            ),
          );
        }
      } else {
        spans.add(
          TextSpan(
            text: labelText.isEmpty ? amountText : '$amountText $labelText',
            style: baseStyle.copyWith(
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.primary,
            ),
          ),
        );
      }

      cursor = match.end;
    }

    if (cursor < instruction.length) {
      spans.add(
        TextSpan(
          text: instruction.substring(cursor),
          style: baseStyle,
        ),
      );
    }

    return Text.rich(TextSpan(children: spans));
  }
}
