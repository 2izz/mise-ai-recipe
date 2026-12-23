import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/recipe.dart';
import '../state/app_state.dart';

/// Shows a cozy confirmation dialog and deletes [recipe] from local storage.
/// Returns `true` if the user confirmed and deleted the recipe.
Future<bool> confirmAndDeleteRecipe(
  BuildContext context,
  Recipe recipe,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      return AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Icon(
              Icons.delete_outline_rounded,
              color: theme.colorScheme.error,
            ),
            const SizedBox(width: 8),
            const Expanded(child: Text('Delete Recipe?')),
          ],
        ),
        content: Text(
          'Remove "${recipe.title}" from your saved recipes? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.delete_rounded, size: 18),
            label: const Text('Delete'),
          ),
        ],
      );
    },
  );

  if (confirmed != true || !context.mounted) return false;

  HapticFeedback.mediumImpact();
  await AppStateScope.read(context).deleteRecipe(recipe.id);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Deleted "${recipe.title}"'),
      ),
    );
  }
  return true;
}
