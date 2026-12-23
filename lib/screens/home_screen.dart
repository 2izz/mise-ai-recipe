import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/recipe.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/bouncy_tap.dart';
import '../widgets/delete_recipe_dialog.dart';
import '../widgets/kawaii_doodles.dart';
import '../widgets/kawaii_pot_mascot.dart';
import '../widgets/recipe_cover_art.dart';
import 'recipe_overview_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onOpenImport;
  final bool favoritesOnly;

  const HomeScreen({
    super.key,
    required this.onOpenImport,
    this.favoritesOnly = false,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _heroTagFor(String recipeId) =>
      '${widget.favoritesOnly ? 'fav' : 'lib'}_recipe_cover_$recipeId';

  void _openRecipe(BuildContext context, Recipe recipe) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 380),
        reverseTransitionDuration: const Duration(milliseconds: 280),
        pageBuilder: (_, animation, __) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: RecipeOverviewScreen(
            recipeId: recipe.id,
            heroTag: _heroTagFor(recipe.id),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final allFiltered = app.filteredRecipes;
    final recipes = widget.favoritesOnly
        ? allFiltered.where((r) => r.isFavorite).toList()
        : allFiltered;
    final categories = app.availableCategories;
    final totalSaved = app.recipes.length;

    return CustomScrollView(
      slivers: [
        // Cozy Kawaii Café Greeting Banner + Mini Mascot Avatar
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: AppTheme.bentoDecoration(
                context,
                color: theme.colorScheme.surface,
                radius: 26,
                bottomDepth: 4,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Cute Mini Mascot Avatar
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppTheme.caramelSurfaceAlt
                          : AppTheme.creamSurfaceAlt,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isDark
                            ? AppTheme.mochaBorder
                            : AppTheme.toastedBorder,
                        width: 1.5,
                      ),
                    ),
                    child: const Center(
                      child: KawaiiPotMascot(
                        size: 50,
                        mood: MascotMood.happy,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),

                  // Playful Greeting + Quick Stats Pill
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.butter.withValues(
                              alpha: isDark ? 0.22 : 0.45,
                            ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            widget.favoritesOnly
                                ? '${recipes.length} Cozy Faves ❤️'
                                : '$totalSaved Saved ${totalSaved == 1 ? 'Recipe' : 'Recipes'} ✨',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: isDark ? AppTheme.butter : AppTheme.butterInk,
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          widget.favoritesOnly
                              ? 'Your Favorite Dishes ❤️'
                              : 'What are we cooking today? 🍳',
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontSize: 18.5,
                            height: 1.18,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Quick Cozy Theme & View Toggles
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MiniBentoIconButton(
                        tooltip: isDark
                            ? 'Switch to Cozy Cream'
                            : 'Switch to Cozy Espresso',
                        icon: isDark
                            ? Icons.wb_sunny_rounded
                            : Icons.nights_stay_rounded,
                        iconColor: isDark ? AppTheme.butter : AppTheme.coral,
                        onTap: () {
                          app.setThemeMode(
                            isDark ? ThemeMode.light : ThemeMode.dark,
                          );
                        },
                      ),
                      const SizedBox(height: 6),
                      _MiniBentoIconButton(
                        tooltip: app.isGridView
                            ? 'Switch to list view'
                            : 'Switch to Bento grid',
                        icon: app.isGridView
                            ? Icons.view_agenda_rounded
                            : Icons.grid_view_rounded,
                        iconColor: theme.colorScheme.onSurface.withValues(alpha: 0.72),
                        onTap: app.toggleGridView,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),

        // Ingredient & Recipe Search Bar
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
            child: TextField(
              controller: _searchCtrl,
              onChanged: app.setSearchQuery,
              decoration: InputDecoration(
                hintText: 'Search recipes or ingredients (garlic, chicken)…',
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: theme.colorScheme.primary,
                ),
                suffixIcon: app.searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchCtrl.clear();
                          app.setSearchQuery('');
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      )
                    : Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppTheme.caramelSurfaceAlt
                                : AppTheme.creamSurfaceAlt,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '🥕 Pantry',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                suffixIconConstraints: const BoxConstraints(minHeight: 32),
              ),
            ),
          ),
        ),

        // Emoji Auto-Category Filter Chips with Bouncy Physics
        SliverToBoxAdapter(
          child: SizedBox(
            height: 48,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 3),
              scrollDirection: Axis.horizontal,
              itemCount: categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final cat = categories[index];
                final selected = app.selectedCategory == cat;
                final emoji = AppTheme.categoryEmoji(cat);

                return BouncyTap(
                  pressedScale: 0.93,
                  onTap: () => app.setSelectedCategory(cat),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutBack,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: selected
                            ? AppTheme.coralDeep
                            : (isDark
                                ? AppTheme.mochaBorder
                                : AppTheme.toastedBorder),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: selected
                              ? AppTheme.coralDeep
                              : AppTheme.cardBottomLip(context),
                          offset: const Offset(0, 3),
                          blurRadius: 0,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(emoji, style: const TextStyle(fontSize: 13.5)),
                        const SizedBox(width: 5),
                        Text(
                          cat,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: selected
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),

        // Subheader count + Quick Import Trigger
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${recipes.length} ${recipes.length == 1 ? 'recipe' : 'recipes'}',
                      style: theme.textTheme.labelMedium,
                    ),
                    if (app.searchQuery.isNotEmpty ||
                        app.selectedCategory != 'All') ...[
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () {
                          _searchCtrl.clear();
                          app.setSearchQuery('');
                          app.setSelectedCategory('All');
                        },
                        child: Text(
                          'Reset',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                InkWell(
                  onTap: widget.onOpenImport,
                  borderRadius: BorderRadius.circular(99),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 14,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Import video / text',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // Cute Empty State or 2-Column Bento Cards
        if (recipes.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(32, 16, 32, 110),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const KawaiiEmptyDoodle(
                    kind: DoodleKind.emptyBowl,
                    size: 118,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    widget.favoritesOnly
                        ? 'No favorites hearted yet!'
                        : 'Nothing in the bowl yet!',
                    style: theme.textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.favoritesOnly
                        ? 'Tap the heart on any recipe card to save your cozy go-to dishes here.'
                        : 'Try another pantry ingredient or paste a TikTok, YouTube, or Reels link.',
                    style: theme.textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 18),
                  BouncyTap(
                    onTap: widget.onOpenImport,
                    child: FilledButton.icon(
                      onPressed: widget.onOpenImport,
                      icon: const Icon(Icons.auto_awesome_rounded),
                      label: const Text('Import a Recipe'),
                    ),
                  ),
                ],
              ),
            ),
          )
        else if (app.isGridView)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 128),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 16,
                crossAxisSpacing: 14,
                childAspectRatio: 0.69,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) => _BentoRecipeCard(
                  recipe: recipes[index],
                  heroTag: _heroTagFor(recipes[index].id),
                  onTap: () => _openRecipe(context, recipes[index]),
                  onToggleFavorite: () => app.toggleFavorite(recipes[index].id),
                  onDelete: () =>
                      confirmAndDeleteRecipe(context, recipes[index]),
                ),
                childCount: recipes.length,
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 128),
            sliver: SliverList.separated(
              itemCount: recipes.length,
              separatorBuilder: (_, __) => const SizedBox(height: 14),
              itemBuilder: (context, index) => _BentoListCard(
                recipe: recipes[index],
                heroTag: _heroTagFor(recipes[index].id),
                onTap: () => _openRecipe(context, recipes[index]),
                onToggleFavorite: () => app.toggleFavorite(recipes[index].id),
                onDelete: () =>
                    confirmAndDeleteRecipe(context, recipes[index]),
              ),
            ),
          ),
      ],
    );
  }
}

class _BentoRecipeCard extends StatelessWidget {
  final Recipe recipe;
  final String heroTag;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final VoidCallback onDelete;

  const _BentoRecipeCard({
    required this.recipe,
    required this.heroTag,
    required this.onTap,
    required this.onToggleFavorite,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final firstCat = recipe.categories.isNotEmpty ? recipe.categories.first : 'Cozy';
    final catEmoji = AppTheme.categoryEmoji(firstCat);

    return BouncyTap(
      pressedScale: 0.955,
      onTap: onTap,
      child: Container(
        decoration: AppTheme.bentoDecoration(
          context,
          radius: 24,
          bottomDepth: 4.5,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Hero Cover Artwork
            Expanded(
              flex: 11,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(19),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Hero(
                        tag: heroTag,
                        child: RecipeCoverArt(
                          recipe: recipe,
                          emojiSize: 40,
                        ),
                      ),
                      // Top row: Source badge + Favorite Heart
                      Positioned(
                        left: 8,
                        right: 6,
                        top: 8,
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.52),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _sourceIcon(recipe.sourceType),
                                    size: 11,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    recipe.sourceType.shortBadge,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            GestureDetector(
                              onTap: () {
                                HapticFeedback.lightImpact();
                                onToggleFavorite();
                              },
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  recipe.isFavorite
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  size: 16,
                                  color: recipe.isFavorite
                                      ? AppTheme.coral
                                      : const Color(0xFF8B7668),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Bottom row: cozy prep time pill + Delete button
                      Positioned(
                        left: 8,
                        right: 6,
                        bottom: 8,
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.butter,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.schedule_rounded,
                                    size: 11.5,
                                    color: AppTheme.butterInk,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    '${recipe.totalMinutes}m',
                                    style: const TextStyle(
                                      color: AppTheme.butterInk,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Spacer(),
                            Tooltip(
                              message: 'Delete Recipe',
                              child: GestureDetector(
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  onDelete();
                                },
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.56),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 15,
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
            ),

            // Bento Card Details Footer
            Expanded(
              flex: 8,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(11, 9, 11, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipe.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        _DifficultyPill(difficulty: recipe.difficulty),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            '$catEmoji $firstCat',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BentoListCard extends StatelessWidget {
  final Recipe recipe;
  final String heroTag;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final VoidCallback onDelete;

  const _BentoListCard({
    required this.recipe,
    required this.heroTag,
    required this.onTap,
    required this.onToggleFavorite,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final firstCat = recipe.categories.isNotEmpty ? recipe.categories.first : 'Cozy';

    return BouncyTap(
      pressedScale: 0.97,
      onTap: onTap,
      child: Container(
        height: 118,
        decoration: AppTheme.bentoDecoration(
          context,
          radius: 24,
          bottomDepth: 4,
        ),
        padding: const EdgeInsets.all(8),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                width: 102,
                height: 102,
                child: Hero(
                  tag: heroTag,
                  child: RecipeCoverArt(
                    recipe: recipe,
                    emojiSize: 34,
                    showDarkScrim: false,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            recipe.title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            onToggleFavorite();
                          },
                          child: Icon(
                            recipe.isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 20,
                            color: recipe.isFavorite
                                ? AppTheme.coral
                                : theme.colorScheme.onSurface
                                    .withValues(alpha: 0.38),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: 'Delete Recipe',
                          child: GestureDetector(
                            onTap: () {
                              HapticFeedback.lightImpact();
                              onDelete();
                            },
                            child: Icon(
                              Icons.delete_outline_rounded,
                              size: 20,
                              color: theme.colorScheme.onSurface
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      recipe.subtitle,
                      style: theme.textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.butter.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '⏱ ${recipe.totalMinutes}m',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.butterInk,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _DifficultyPill(difficulty: recipe.difficulty),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${AppTheme.categoryEmoji(firstCat)} $firstCat',
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontSize: 11,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniBentoIconButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final Color iconColor;
  final VoidCallback onTap;

  const _MiniBentoIconButton({
    required this.tooltip,
    required this.icon,
    required this.iconColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: tooltip,
      child: BouncyTap(
        pressedScale: 0.9,
        onTap: onTap,
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: isDark ? AppTheme.caramelSurfaceAlt : AppTheme.creamSurfaceAlt,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? AppTheme.mochaBorder : AppTheme.toastedBorder,
            ),
          ),
          child: Icon(icon, size: 18, color: iconColor),
        ),
      ),
    );
  }
}

class _DifficultyPill extends StatelessWidget {
  final RecipeDifficulty difficulty;

  const _DifficultyPill({required this.difficulty});

  @override
  Widget build(BuildContext context) {
    final color = switch (difficulty) {
      RecipeDifficulty.easy => AppTheme.matchaDeep,
      RecipeDifficulty.medium => const Color(0xFFD97706),
      RecipeDifficulty.hard => AppTheme.coralDeep,
    };
    final bg = switch (difficulty) {
      RecipeDifficulty.easy => AppTheme.matcha.withValues(alpha: 0.2),
      RecipeDifficulty.medium => AppTheme.butter.withValues(alpha: 0.38),
      RecipeDifficulty.hard => AppTheme.coral.withValues(alpha: 0.18),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        difficulty.label,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

IconData _sourceIcon(RecipeSourceType type) {
  return switch (type) {
    RecipeSourceType.tiktok => Icons.music_note_rounded,
    RecipeSourceType.youtube => Icons.play_arrow_rounded,
    RecipeSourceType.instagram => Icons.camera_alt_outlined,
    RecipeSourceType.webVideo => Icons.ondemand_video_rounded,
    RecipeSourceType.textPaste => Icons.notes_rounded,
    RecipeSourceType.manual => Icons.edit_note_rounded,
  };
}
