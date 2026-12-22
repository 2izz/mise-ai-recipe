import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/recipe.dart';
import '../services/gemini_recipe_service.dart';

/// Bottom sheet allowing the user to tap-to-substitute a missing ingredient
/// with AI-suggested or custom swaps, updating the recipe live.
Future<String?> showSubstitutionSheet({
  required BuildContext context,
  required RecipeIngredient ingredient,
}) {
  final options = ingredient.substitutions.isNotEmpty
      ? ingredient.substitutions
      : GeminiRecipeService.suggestCommonSubstitutions(ingredient.name);

  return showModalBottomSheet<String?>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => _SubstitutionSheetBody(
      ingredient: ingredient,
      options: options,
    ),
  );
}

class _SubstitutionSheetBody extends StatefulWidget {
  final RecipeIngredient ingredient;
  final List<IngredientSubstitution> options;

  const _SubstitutionSheetBody({
    required this.ingredient,
    required this.options,
  });

  @override
  State<_SubstitutionSheetBody> createState() => _SubstitutionSheetBodyState();
}

class _SubstitutionSheetBodyState extends State<_SubstitutionSheetBody> {
  final _customCtrl = TextEditingController();

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.swap_horiz_rounded,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Substitute Ingredient',
                      style: theme.textTheme.titleLarge,
                    ),
                    Text(
                      'Missing ${widget.ingredient.name}?',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (widget.ingredient.activeSubstitution != null) ...[
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
              leading: const Icon(Icons.undo_rounded),
              title: Text('Revert to original (${widget.ingredient.name})'),
              onTap: () {
                HapticFeedback.lightImpact();
                Navigator.pop(context, '__REVERT__');
              },
            ),
            const SizedBox(height: 10),
          ],

          if (widget.options.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                'No preset swaps for this item yet — enter your own pantry substitute below.',
                style: theme.textTheme.bodySmall,
              ),
            )
          else
            for (final opt in widget.options)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () {
                    HapticFeedback.lightImpact();
                    Navigator.pop(context, opt.name);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: widget.ingredient.activeSubstitution == opt.name
                          ? theme.colorScheme.primary.withValues(alpha: 0.1)
                          : theme.colorScheme.surfaceContainerHighest
                              .withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: widget.ingredient.activeSubstitution == opt.name
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outlineVariant,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      opt.name,
                                      style: theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.surface,
                                      borderRadius: BorderRadius.circular(99),
                                      border: Border.all(
                                        color: theme.colorScheme.outlineVariant,
                                      ),
                                    ),
                                    child: Text(
                                      opt.ratio,
                                      style: theme.textTheme.labelMedium,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(opt.note, style: theme.textTheme.bodySmall),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: theme.colorScheme.primary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _customCtrl,
                  decoration: const InputDecoration(
                    hintText: 'Or type custom substitute…',
                    isDense: true,
                  ),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (val) {
                    if (val.trim().isNotEmpty) {
                      Navigator.pop(context, val.trim());
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  if (_customCtrl.text.trim().isNotEmpty) {
                    HapticFeedback.lightImpact();
                    Navigator.pop(context, _customCtrl.text.trim());
                  }
                },
                child: const Text('Use'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
