import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/recipe.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/delete_recipe_dialog.dart';
import '../widgets/recipe_cover_art.dart';
import '../widgets/tactile_press.dart';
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
      CupertinoPageRoute<void>(
        builder: (_) => RecipeOverviewScreen(
          recipeId: recipe.id,
          heroTag: _heroTagFor(recipe.id),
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
    final libraryIsCompletelyEmpty = !widget.favoritesOnly && totalSaved == 0;

    return CustomScrollView(
      slivers: [
        // Editorial Masthead
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.favoritesOnly ? 'Favorites' : 'Recipes',
                        style: theme.textTheme.displaySmall,
                      ),
                      if (totalSaved > 0) ...[
                        const SizedBox(height: 2),
                        Text(
                          widget.favoritesOnly
                              ? '${recipes.length} saved ${recipes.length == 1 ? 'favorite' : 'favorites'}'
                              : '$totalSaved ${totalSaved == 1 ? 'recipe' : 'recipes'} in your kitchen',
                          style: AppTheme.tabular(theme.textTheme.bodySmall),
                        ),
                      ],
                    ],
                  ),
                ),
                _EditorialIconButton(
                  tooltip: isDark ? 'Switch to Light' : 'Switch to Dark',
                  icon: isDark
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                  onTap: () {
                    app.setThemeMode(
                      isDark ? ThemeMode.light : ThemeMode.dark,
                    );
                  },
                ),
                if (totalSaved > 0) ...[
                  const SizedBox(width: 8),
                  _EditorialIconButton(
                    tooltip: app.isGridView ? 'List view' : 'Grid view',
                    icon: app.isGridView
                        ? Icons.view_agenda_outlined
                        : Icons.grid_view_outlined,
                    onTap: app.toggleGridView,
                  ),
                ],
              ],
            ),
          ),
        ),

        // Search & Category Filters (only shown when recipes exist)
        if (!libraryIsCompletelyEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
              child: TextField(
                controller: _searchCtrl,
                onChanged: app.setSearchQuery,
                decoration: InputDecoration(
                  hintText: 'Search recipes or ingredients',
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.45),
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
                      : null,
                ),
              ),
            ),
          ),

          if (categories.length > 1)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 40,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  scrollDirection: Axis.horizontal,
                  itemCount: categories.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final cat = categories[index];
                    final selected = app.selectedCategory == cat;

                    return TactilePress(
                      onTap: () => app.setSelectedCategory(cat),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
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
                                ? theme.colorScheme.primary
                                : AppTheme.hairline(context),
                            width: 0.5,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          cat,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontSize: 12.5,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w500,
                            color: selected
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
        ],

        // Empty State or Editorial Recipe Grid / List
        if (recipes.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(32, 24, 32, 120),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: AppTheme.editorialCard(context, radius: 20),
                    child: Icon(
                      widget.favoritesOnly
                          ? Icons.favorite_border_rounded
                          : Icons.menu_book_outlined,
                      size: 28,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    libraryIsCompletelyEmpty
                        ? 'Your Kitchen Is Empty'
                        : widget.favoritesOnly
                            ? 'No Favorites Yet'
                            : 'No Matching Recipes',
                    style: theme.textTheme.headlineMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    libraryIsCompletelyEmpty
                        ? 'Save recipes from cooking videos or paste your own notes to build your collection.'
                        : widget.favoritesOnly
                            ? 'Heart any recipe to keep your favorites close at hand.'
                            : 'Try another ingredient or clear your active filter.',
                    style: theme.textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  if (libraryIsCompletelyEmpty)
                    TactilePress(
                      onTap: widget.onOpenImport,
                      child: FilledButton(
                        onPressed: widget.onOpenImport,
                        child: const Text('Import Your First Recipe'),
                      ),
                    )
                  else if (app.searchQuery.isNotEmpty ||
                      app.selectedCategory != 'All')
                    TactilePress(
                      onTap: () {
                        _searchCtrl.clear();
                        app.setSearchQuery('');
                        app.setSelectedCategory('All');
                      },
                      child: OutlinedButton(
                        onPressed: () {
                          _searchCtrl.clear();
                          app.setSearchQuery('');
                          app.setSelectedCategory('All');
                        },
                        child: const Text('Reset Filters'),
                      ),
                    ),
                ],
              ),
            ),
          )
        else if (app.isGridView)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 128),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 16,
                crossAxisSpacing: 14,
                childAspectRatio: 0.72,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) => _EditorialRecipeCard(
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
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 128),
            sliver: SliverList.separated(
              itemCount: recipes.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) => _EditorialListCard(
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

class _EditorialRecipeCard extends StatelessWidget {
  final Recipe recipe;
  final String heroTag;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final VoidCallback onDelete;

  const _EditorialRecipeCard({
    required this.recipe,
    required this.heroTag,
    required this.onTap,
    required this.onToggleFavorite,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return TactilePress(
      onTap: onTap,
      child: Container(
        decoration: AppTheme.editorialCard(context, radius: 16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Hero Cover Image
            Expanded(
              flex: 12,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(
                    tag: heroTag,
                    child: RecipeCoverArt(
                      recipe: recipe,
                      emojiSize: 36,
                    ),
                  ),
                  Positioned(
                    right: 8,
                    top: 8,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _OverlayCircleAction(
                          tooltip: 'Favorite',
                          icon: recipe.isFavorite
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          iconColor: recipe.isFavorite
                              ? AppTheme.terracotta
                              : Colors.white,
                          onTap: onToggleFavorite,
                        ),
                        const SizedBox(width: 6),
                        _OverlayCircleAction(
                          tooltip: 'Delete Recipe',
                          icon: Icons.delete_outline_rounded,
                          iconColor: Colors.white,
                          onTap: onDelete,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Editorial Metadata Footer
            Expanded(
              flex: 8,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Hero(
                      tag: '${heroTag}_title',
                      flightShuttleBuilder: (
                        _,
                        __,
                        ___,
                        ____,
                        toHeroContext,
                      ) =>
                          DefaultTextStyle(
                        style: DefaultTextStyle.of(toHeroContext).style,
                        child: toHeroContext.widget,
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        child: Text(
                          recipe.title,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 15,
                            height: 1.2,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${recipe.totalMinutes} min · ${recipe.difficulty.label}',
                      style: AppTheme.tabular(theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                      )),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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

class _EditorialListCard extends StatelessWidget {
  final Recipe recipe;
  final String heroTag;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final VoidCallback onDelete;

  const _EditorialListCard({
    required this.recipe,
    required this.heroTag,
    required this.onTap,
    required this.onToggleFavorite,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return TactilePress(
      onTap: onTap,
      child: Container(
        height: 108,
        decoration: AppTheme.editorialCard(context, radius: 16),
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: SizedBox(
                width: 88,
                height: 88,
                child: Hero(
                  tag: heroTag,
                  child: RecipeCoverArt(
                    recipe: recipe,
                    emojiSize: 30,
                    showDarkScrim: false,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Hero(
                          tag: '${heroTag}_title',
                          child: Material(
                            type: MaterialType.transparency,
                            child: Text(
                              recipe.title,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontSize: 16,
                                height: 1.2,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          onToggleFavorite();
                        },
                        child: Icon(
                          recipe.isFavorite
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 19,
                          color: recipe.isFavorite
                              ? theme.colorScheme.primary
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
                            size: 19,
                            color: theme.colorScheme.onSurface
                                .withValues(alpha: 0.42),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    '${recipe.totalMinutes} min · ${recipe.difficulty.label}${recipe.categories.isNotEmpty ? ' · ${recipe.categories.first}' : ''}',
                    style: AppTheme.tabular(theme.textTheme.bodySmall),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverlayCircleAction extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final Color iconColor;
  final VoidCallback onTap;

  const _OverlayCircleAction({
    required this.tooltip,
    required this.icon,
    required this.iconColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.45),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 15, color: iconColor),
        ),
      ),
    );
  }
}

class _EditorialIconButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  const _EditorialIconButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: tooltip,
      child: TactilePress(
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          decoration: AppTheme.editorialCard(
            context,
            radius: 12,
            elevated: false,
          ),
          child: Icon(
            icon,
            size: 19,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.78),
          ),
        ),
      ),
    );
  }
}
