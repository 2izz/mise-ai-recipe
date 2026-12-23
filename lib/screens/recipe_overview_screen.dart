import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/recipe.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/chip_assistant_sheet.dart';
import '../widgets/delete_recipe_dialog.dart';
import '../widgets/inline_step_text.dart';
import '../widgets/recipe_cover_art.dart';
import '../widgets/substitution_sheet.dart';
import '../widgets/tactile_press.dart';
import '../widgets/thumbnail_picker_modal.dart';
import 'cook_mode_screen.dart';
import 'recipe_editor_screen.dart';

class RecipeOverviewScreen extends StatefulWidget {
  final String recipeId;
  final String? heroTag;

  const RecipeOverviewScreen({
    super.key,
    required this.recipeId,
    this.heroTag,
  });

  @override
  State<RecipeOverviewScreen> createState() => _RecipeOverviewScreenState();
}

class _RecipeOverviewScreenState extends State<RecipeOverviewScreen> {
  double _scale = 1.0;
  bool? _useGramsOverride;

  bool _useGrams(AppState app) => _useGramsOverride ?? app.defaultUseGrams;

  Future<void> _handleSubstitute(
    BuildContext context,
    Recipe recipe,
    RecipeIngredient ingredient,
  ) async {
    final app = AppStateScope.read(context);
    final chosen = await showSubstitutionSheet(
      context: context,
      ingredient: ingredient,
    );
    if (chosen == null || !mounted) return;
    if (chosen == '__REVERT__') {
      await app.applyIngredientSubstitution(
        recipeId: recipe.id,
        ingredientId: ingredient.id,
        substitutionName: null,
      );
    } else {
      await app.applyIngredientSubstitution(
        recipeId: recipe.id,
        ingredientId: ingredient.id,
        substitutionName: chosen,
      );
    }
  }

  Future<void> _addUncheckedToGrocery(BuildContext context, Recipe recipe) async {
    final app = AppStateScope.read(context);
    final added = await app.addUncheckedToGroceryList(
      recipe: recipe,
      scale: _scale,
      useGrams: _useGrams(app),
    );
    HapticFeedback.mediumImpact();
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          added > 0
              ? 'Added $added unchecked ${added == 1 ? 'item' : 'items'} to Grocery List'
              : 'All unchecked items are already in your Grocery List',
        ),
      ),
    );
  }

  void _startCookMode(BuildContext context, Recipe recipe) {
    final app = AppStateScope.read(context);
    ScaffoldMessenger.of(context).clearSnackBars();
    HapticFeedback.mediumImpact();
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => CookModeScreen(
          recipeId: recipe.id,
          initialScale: _scale,
          initialUseGrams: _useGrams(app),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final recipe = app.getRecipeById(widget.recipeId);
    final theme = Theme.of(context);

    if (recipe == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Recipe not found')),
      );
    }

    final useGrams = _useGrams(app);
    final checkedIds = app.checkedIngredientsFor(recipe.id);
    final uncheckedCount =
        recipe.ingredients.where((i) => !checkedIds.contains(i.id)).length;
    final scaledServings = formatCompactNumber(recipe.servings * _scale);

    return Scaffold(
      body: Stack(
        children: [
          CustomScrollView(
        slivers: [
          // Hero Cover Header
          SliverAppBar(
            expandedHeight: 270,
            pinned: true,
            stretch: true,
            leading: Padding(
              padding: const EdgeInsets.all(8),
              child: CircleAvatar(
                backgroundColor: Colors.black.withValues(alpha: 0.48),
                child: IconButton(
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: CircleAvatar(
                  backgroundColor: Colors.black.withValues(alpha: 0.48),
                  child: IconButton(
                    tooltip: 'Change Cover',
                    icon: const Icon(
                      Icons.photo_camera_outlined,
                      color: Colors.white,
                      size: 20,
                    ),
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      showThumbnailPickerModal(context, recipe: recipe);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: CircleAvatar(
                  backgroundColor: Colors.black.withValues(alpha: 0.48),
                  child: IconButton(
                    tooltip: 'Favorite',
                    icon: Icon(
                      recipe.isFavorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: recipe.isFavorite
                          ? const Color(0xFFFF5A5F)
                          : Colors.white,
                    ),
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      app.toggleFavorite(recipe.id);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: CircleAvatar(
                  backgroundColor: Colors.black.withValues(alpha: 0.48),
                  child: IconButton(
                    tooltip: 'Edit Recipe',
                    icon: const Icon(Icons.edit_outlined, color: Colors.white),
                    onPressed: () {
                      Navigator.of(context).push(
                        CupertinoPageRoute<void>(
                          builder: (_) => RecipeEditorScreen(recipe: recipe),
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(right: 12, top: 8, bottom: 8),
                child: CircleAvatar(
                  backgroundColor: Colors.black.withValues(alpha: 0.48),
                  child: IconButton(
                    tooltip: 'Delete Recipe',
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: Colors.white,
                    ),
                    onPressed: () async {
                      final deleted =
                          await confirmAndDeleteRecipe(context, recipe);
                      if (deleted && context.mounted) {
                        Navigator.of(context).pop();
                      }
                    },
                  ),
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(
                    tag: widget.heroTag ?? 'lib_recipe_cover_${recipe.id}',
                    child: RecipeCoverArt(
                      recipe: recipe,
                      emojiSize: 64,
                    ),
                  ),
                  Positioned(
                    left: 20,
                    right: 20,
                    bottom: 18,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  recipe.sourceCreator != null
                                      ? '${recipe.sourceType.shortBadge} • ${recipe.sourceCreator}'
                                      : recipe.sourceType.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            if (recipe.rating != null) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.55),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.star_rounded,
                                      size: 13,
                                      color: Color(0xFFFBBF24),
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      recipe.rating!.toStringAsFixed(1),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 8),
                        Hero(
                          tag: '${widget.heroTag ?? 'lib_recipe_cover_${recipe.id}'}_title',
                          child: Material(
                            type: MaterialType.transparency,
                            child: Text(
                              recipe.title,
                              style: theme.textTheme.headlineMedium?.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Summary Header & Controls
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (recipe.subtitle.isNotEmpty) ...[
                    Text(
                      recipe.subtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.78),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // 4-Stat Summary Row: Prep, Cook, Difficulty, Servings
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
                    decoration: AppTheme.bentoDecoration(
                      context,
                      radius: 24,
                      bottomDepth: 4,
                    ),
                    child: Row(
                      children: [
                        _MetaCell(
                          label: 'PREP',
                          value: '${recipe.prepMinutes}m',
                          icon: Icons.cut_rounded,
                        ),
                        _VerticalHairline(),
                        _MetaCell(
                          label: 'COOK',
                          value: '${recipe.cookMinutes}m',
                          icon: Icons.local_fire_department_rounded,
                        ),
                        _VerticalHairline(),
                        _MetaCell(
                          label: 'LEVEL',
                          value: recipe.difficulty.label,
                          icon: Icons.signal_cellular_alt_rounded,
                        ),
                        _VerticalHairline(),
                        _MetaCell(
                          label: 'YIELD',
                          value: scaledServings,
                          icon: Icons.restaurant_rounded,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Editorial Category Tags
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final cat in recipe.categories)
                        Chip(
                          label: Text(
                            cat,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Serving Scaler (0.5x / 1x / 2x) & Unit Converter (Vol <-> Grams)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: AppTheme.bentoDecoration(
                      context,
                      color: theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.7),
                      radius: 24,
                      bottomDepth: 3.5,
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        // Scaler pills
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'SCALE SERVINGS',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontSize: 10.5,
                                letterSpacing: 0.7,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final factor in [0.5, 1.0, 2.0])
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: _ScaleChip(
                                      label: '${formatCompactNumber(factor)}x',
                                      selected: _scale == factor,
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        setState(() => _scale = factor);
                                      },
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                        // Unit Converter Toggle (Volume <-> Grams)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'UNITS',
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontSize: 10.5,
                                letterSpacing: 0.7,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: theme.colorScheme.outlineVariant,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _UnitToggleButton(
                                    label: 'Cups',
                                    selected: !useGrams,
                                    onTap: () {
                                      setState(() => _useGramsOverride = false);
                                    },
                                  ),
                                  _UnitToggleButton(
                                    label: 'Metric (g)',
                                    selected: useGrams,
                                    onTap: () {
                                      setState(() => _useGramsOverride = true);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 22),

                  // Ingredients Header
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          'Ingredients',
                          style: theme.textTheme.headlineSmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '${checkedIds.length}/${recipe.ingredients.length} ready',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (checkedIds.isNotEmpty)
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () => app.clearCheckedForRecipe(recipe.id),
                          child: const Text('Reset'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tap to check off • Tap swap icon for instant substitutions',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                ],
              ),
            ),
          ),

          // Tactile Ingredient Checklist
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverList.separated(
              itemCount: recipe.ingredients.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final ing = recipe.ingredients[index];
                final isChecked = checkedIds.contains(ing.id);
                return _TactileIngredientTile(
                  ingredient: ing,
                  amountText:
                      ing.formattedAmount(scale: _scale, useGrams: useGrams),
                  isChecked: isChecked,
                  onToggle: () {
                    HapticFeedback.lightImpact();
                    app.toggleIngredientChecked(recipe.id, ing.id);
                  },
                  onSubstitute: () => _handleSubstitute(context, recipe, ing),
                );
              },
            ),
          ),

          // Numbered Steps Preview (with Dynamic Inline Bolded Amounts)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 26, 20, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Preparation Steps',
                      style: theme.textTheme.headlineSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${recipe.steps.length} ${recipe.steps.length == 1 ? 'step' : 'steps'}',
                    style: theme.textTheme.labelMedium,
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverList.separated(
              itemCount: recipe.steps.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final step = recipe.steps[index];
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '${step.stepNumber}',
                                style: TextStyle(
                                  color: theme.colorScheme.onPrimary,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                step.title,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (step.timestamp != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.play_circle_outline_rounded,
                                      size: 13,
                                      color: theme.colorScheme.primary,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      step.timestamp!.formattedRange,
                                      style: theme.textTheme.labelMedium?.copyWith(
                                        fontSize: 11,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        InlineStepText(
                          instruction: step.instruction,
                          scale: _scale,
                          useGrams: useGrams,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            height: 1.55,
                          ),
                        ),
                        if (step.effectiveTimers.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final t in step.effectiveTimers)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.secondary
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.timer_outlined,
                                        size: 13,
                                        color: theme.colorScheme.secondary,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        '${t.label} • ${t.formattedDuration}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: theme.colorScheme.secondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // Personal Notes & Cook History
          if (recipe.personalNotes.isNotEmpty || recipe.cookLogs.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (recipe.personalNotes.isNotEmpty) ...[
                      Text('Chef Notes', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: theme.colorScheme.primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Text(
                          recipe.personalNotes,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    ],
                    if (recipe.cookLogs.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Text('Cook Log', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 8),
                      for (final log in recipe.cookLogs.take(3))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Card(
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: const Color(0xFFFBBF24)
                                    .withValues(alpha: 0.18),
                                child: Text(
                                  '${log.rating}★',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                    color: Color(0xFFD97706),
                                  ),
                                ),
                              ),
                              title: Text(
                                log.notes.isEmpty
                                    ? 'Completed dish'
                                    : log.notes,
                              ),
                              subtitle: Text(
                                DateFormat.yMMMd().format(log.cookedAt),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),

          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
          PeekingChipOverlay(currentRecipe: recipe),
        ],
      ),

      // Pinned Bottom Action Bar: Grocery List + Prominent Start Cooking CTA
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(
              top: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 5,
                child: TactilePress(
                  onTap: () => _addUncheckedToGrocery(context, recipe),
                  child: OutlinedButton.icon(
                    onPressed: () => _addUncheckedToGrocery(context, recipe),
                    icon: const Icon(Icons.shopping_basket_outlined, size: 18),
                    label: Text(
                      uncheckedCount == 0
                          ? 'All Ready'
                          : 'Add $uncheckedCount to List',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 6,
                child: TactilePress(
                  onTap: () => _startCookMode(context, recipe),
                  child: FilledButton.icon(
                    onPressed: () => _startCookMode(context, recipe),
                    icon: const Icon(Icons.play_arrow_rounded, size: 22),
                    label: const Text('Start Cooking'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TactileIngredientTile extends StatelessWidget {
  final RecipeIngredient ingredient;
  final String amountText;
  final bool isChecked;
  final VoidCallback onToggle;
  final VoidCallback onSubstitute;

  const _TactileIngredientTile({
    required this.ingredient,
    required this.amountText,
    required this.isChecked,
    required this.onToggle,
    required this.onSubstitute,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return TactilePress(
      onTap: onToggle,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: isChecked ? 0.52 : 1.0,
        child: Container(
          decoration: AppTheme.editorialCard(
            context,
            borderColor: isChecked
                ? theme.colorScheme.secondary.withValues(alpha: 0.45)
                : null,
            radius: 14,
            elevated: false,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                // Animated Tactile Checkbox
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: isChecked
                        ? theme.colorScheme.secondary
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isChecked
                          ? theme.colorScheme.secondary
                          : theme.colorScheme.outlineVariant,
                      width: 1.4,
                    ),
                  ),
                  child: isChecked
                      ? const Icon(
                          Icons.check_rounded,
                          size: 15,
                          color: Colors.white,
                        )
                      : null,
                ),
                const SizedBox(width: 12),

                // Ingredient Name + Animated Strike-Through
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 180),
                        style: theme.textTheme.bodyMedium!.copyWith(
                          fontWeight: FontWeight.w500,
                          decoration: isChecked
                              ? TextDecoration.lineThrough
                              : TextDecoration.none,
                          decorationThickness: 1.5,
                        ),
                        child: Text(ingredient.displayName),
                      ),
                      if (ingredient.activeSubstitution != null)
                        Text(
                          'Swapped for ${ingredient.name}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w500,
                          ),
                        )
                      else if (ingredient.prepNote != null &&
                          ingredient.prepNote!.isNotEmpty)
                        Text(
                          ingredient.prepNote!,
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),

                const SizedBox(width: 8),

                // Dynamic Scaled / Metric Amount
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: Text(
                    amountText,
                    key: ValueKey(amountText),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 4),

                // Tap-to-Substitute Icon Button
                IconButton(
                  tooltip: 'Substitute ingredient',
                  visualDensity: VisualDensity.compact,
                  onPressed: onSubstitute,
                  icon: Icon(
                    Icons.swap_horiz_rounded,
                    size: 18,
                    color: ingredient.activeSubstitution != null
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurface.withValues(alpha: 0.42),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetaCell extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;

  const _MetaCell({
    required this.label,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: [
          Icon(icon, size: 17, color: theme.colorScheme.primary),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              fontSize: 14.5,
            ),
          ),
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              fontSize: 10,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }
}

class _VerticalHairline extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 34,
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}

class _ScaleChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ScaleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TactilePress(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primary
              : theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? theme.colorScheme.primary
                : AppTheme.hairline(context),
            width: 0.5,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: selected
                ? theme.colorScheme.onPrimary
                : theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

class _UnitToggleButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _UnitToggleButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TactilePress(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? theme.colorScheme.primary
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected
                ? theme.colorScheme.onPrimary
                : theme.colorScheme.onSurface.withValues(alpha: 0.68),
          ),
        ),
      ),
    );
  }
}
