import 'dart:async';
import 'package:flutter/material.dart';

import '../data/sample_recipes.dart';
import '../models/grocery_item.dart';
import '../models/recipe.dart';
import '../services/gemini_recipe_service.dart';
import '../services/local_storage_service.dart';
import '../services/share_intent_service.dart';
import '../services/timer_manager.dart';

/// Central application state managing persisted recipes, search/categorization,
/// grocery list, active scaling/unit preferences, timers, and Gemini API config.
class AppState extends ChangeNotifier {
  final LocalStorageService storage;
  final GeminiRecipeService geminiService;
  final TimerManager timerManager;
  final ShareIntentService shareIntentService;

  List<Recipe> _recipes = [];
  List<GroceryItem> _groceryItems = [];
  Map<String, Set<String>> _checkedByRecipe = {};
  ThemeMode _themeMode = ThemeMode.light;
  String _geminiApiKey = '';
  String _backendUrl = LocalStorageService.defaultBackendUrl;
  bool _defaultUseGrams = false;
  bool _isInitialized = false;

  // Library UI filter state
  String _searchQuery = '';
  String _selectedCategory = 'All';
  bool _isGridView = true;

  // Pending incoming shared URL/text from phone Share sheet
  String? _pendingSharePayload;
  StreamSubscription<String>? _shareSub;

  AppState({
    LocalStorageService? storage,
    GeminiRecipeService? geminiService,
    TimerManager? timerManager,
    ShareIntentService? shareIntentService,
  })  : storage = storage ?? LocalStorageService(),
        geminiService = geminiService ?? GeminiRecipeService(),
        timerManager = timerManager ?? TimerManager(storage: storage),
        shareIntentService = shareIntentService ?? ShareIntentService() {
    this.timerManager.setBackendUrlProvider(() => _backendUrl);
  }

  bool get isInitialized => _isInitialized;
  List<Recipe> get recipes => List.unmodifiable(_recipes);
  List<GroceryItem> get groceryItems => List.unmodifiable(_groceryItems);
  ThemeMode get themeMode => _themeMode;
  String get geminiApiKey => _geminiApiKey;
  String get backendUrl => _backendUrl;
  bool get hasGeminiKey => geminiService.resolveApiKey(_geminiApiKey).isNotEmpty;
  bool get defaultUseGrams => _defaultUseGrams;

  String get searchQuery => _searchQuery;
  String get selectedCategory => _selectedCategory;
  bool get isGridView => _isGridView;
  String? get pendingSharePayload => _pendingSharePayload;

  int get uncheckedGroceryCount =>
      _groceryItems.where((item) => !item.isChecked).length;

  /// All unique auto-tags across saved recipes, ordered by frequency.
  List<String> get availableCategories {
    final counts = <String, int>{};
    for (final r in _recipes) {
      for (final c in r.categories) {
        counts[c] = (counts[c] ?? 0) + 1;
      }
    }
    final sorted = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return ['All', ...sorted];
  }

  /// Supports filtering by category AND searching by title, tags, or multiple
  /// comma-separated ingredients the user already has (e.g., "chicken, garlic").
  List<Recipe> get filteredRecipes {
    final query = _searchQuery.trim().toLowerCase();
    final terms = query
        .split(RegExp(r'[,]+'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();

    return _recipes.where((recipe) {
      if (_selectedCategory != 'All' &&
          !recipe.categories.any(
            (c) => c.toLowerCase() == _selectedCategory.toLowerCase(),
          )) {
        return false;
      }

      if (terms.isEmpty) return true;

      final searchableText = [
        recipe.title,
        recipe.subtitle,
        ...recipe.categories,
        ...recipe.ingredients.map((i) => i.displayName),
      ].join(' ').toLowerCase();

      return terms.every((term) => searchableText.contains(term));
    }).toList();
  }

  Future<void> initialize() async {
    final loadedRecipes = await storage.loadRecipes();
    if (loadedRecipes == null || loadedRecipes.isEmpty) {
      _recipes = buildSampleRecipes();
      await storage.saveRecipes(_recipes);
    } else {
      _recipes = loadedRecipes;
    }

    _groceryItems = await storage.loadGroceryList();
    _checkedByRecipe = await storage.loadCheckedIngredients();
    _themeMode = await storage.loadThemeMode();
    _geminiApiKey = await storage.loadGeminiApiKey();
    _backendUrl = await storage.loadBackendUrl();
    _defaultUseGrams = await storage.loadDefaultGrams();
    await timerManager.initialize();

    _shareSub = shareIntentService.sharedTextStream.listen((payload) {
      _pendingSharePayload = payload;
      notifyListeners();
    });
    await shareIntentService.init();

    _isInitialized = true;
    notifyListeners();
  }

  String? consumePendingSharePayload() {
    final payload = _pendingSharePayload;
    _pendingSharePayload = null;
    return payload;
  }

  Recipe? getRecipeById(String id) {
    for (final r in _recipes) {
      if (r.id == id) return r;
    }
    return null;
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  void setSelectedCategory(String category) {
    if (_selectedCategory == category) return;
    _selectedCategory = category;
    notifyListeners();
  }

  void toggleGridView() {
    _isGridView = !_isGridView;
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    await storage.saveThemeMode(mode);
  }

  Future<void> setGeminiApiKey(String key) async {
    _geminiApiKey = key.trim();
    notifyListeners();
    await storage.saveGeminiApiKey(_geminiApiKey);
  }

  Future<void> setBackendUrl(String url) async {
    final cleaned = url.trim().replaceAll(RegExp(r'/+$'), '');
    _backendUrl =
        cleaned.isEmpty ? LocalStorageService.defaultBackendUrl : cleaned;
    notifyListeners();
    await storage.saveBackendUrl(_backendUrl);
  }

  Future<void> setDefaultUseGrams(bool value) async {
    _defaultUseGrams = value;
    notifyListeners();
    await storage.saveDefaultGrams(value);
  }

  // --- Recipe CRUD ---

  Future<void> addOrUpdateRecipe(Recipe recipe) async {
    final idx = _recipes.indexWhere((r) => r.id == recipe.id);
    if (idx >= 0) {
      _recipes[idx] = recipe;
    } else {
      _recipes.insert(0, recipe);
    }
    notifyListeners();
    await storage.saveRecipes(_recipes);
  }

  Future<void> deleteRecipe(String recipeId) async {
    _recipes.removeWhere((r) => r.id == recipeId);
    _checkedByRecipe.remove(recipeId);
    notifyListeners();
    await storage.saveRecipes(_recipes);
    await storage.saveCheckedIngredients(_checkedByRecipe);
  }

  Future<void> toggleFavorite(String recipeId) async {
    final idx = _recipes.indexWhere((r) => r.id == recipeId);
    if (idx == -1) return;
    _recipes[idx] = _recipes[idx].copyWith(isFavorite: !_recipes[idx].isFavorite);
    notifyListeners();
    await storage.saveRecipes(_recipes);
  }

  Future<void> applyIngredientSubstitution({
    required String recipeId,
    required String ingredientId,
    String? substitutionName,
  }) async {
    final idx = _recipes.indexWhere((r) => r.id == recipeId);
    if (idx == -1) return;
    final recipe = _recipes[idx];
    final updatedIngredients = recipe.ingredients.map((ing) {
      if (ing.id != ingredientId) return ing;
      return ing.copyWith(
        activeSubstitution: substitutionName,
        clearSubstitution: substitutionName == null,
      );
    }).toList();
    _recipes[idx] = recipe.copyWith(ingredients: updatedIngredients);
    notifyListeners();
    await storage.saveRecipes(_recipes);
  }

  Future<void> recordCookCompletion({
    required String recipeId,
    required int rating,
    required String notes,
    String? photoPath,
  }) async {
    final idx = _recipes.indexWhere((r) => r.id == recipeId);
    if (idx == -1) return;
    final recipe = _recipes[idx];
    final entry = CookLogEntry(
      id: 'log_${DateTime.now().millisecondsSinceEpoch}',
      cookedAt: DateTime.now(),
      rating: rating,
      notes: notes.trim(),
      photoPath: photoPath,
    );
    final updatedLogs = [entry, ...recipe.cookLogs];
    final avgRating = updatedLogs.fold<double>(0, (sum, l) => sum + l.rating) /
        updatedLogs.length;

    final mergedNotes = notes.trim().isNotEmpty
        ? (recipe.personalNotes.isEmpty
            ? notes.trim()
            : '${recipe.personalNotes}\n• ${notes.trim()}')
        : recipe.personalNotes;

    _recipes[idx] = recipe.copyWith(
      cookLogs: updatedLogs,
      rating: double.parse(avgRating.toStringAsFixed(1)),
      personalNotes: mergedNotes,
    );
    notifyListeners();
    await storage.saveRecipes(_recipes);
  }

  Future<void> resetSampleRecipes() async {
    _recipes = buildSampleRecipes();
    _checkedByRecipe.clear();
    _selectedCategory = 'All';
    _searchQuery = '';
    notifyListeners();
    await storage.saveRecipes(_recipes);
    await storage.saveCheckedIngredients(_checkedByRecipe);
  }

  // --- Ingredient Checklist State ---

  Set<String> checkedIngredientsFor(String recipeId) {
    return _checkedByRecipe[recipeId] ?? const {};
  }

  Future<void> toggleIngredientChecked(String recipeId, String ingredientId) async {
    final set = Set<String>.from(_checkedByRecipe[recipeId] ?? {});
    if (set.contains(ingredientId)) {
      set.remove(ingredientId);
    } else {
      set.add(ingredientId);
    }
    _checkedByRecipe[recipeId] = set;
    notifyListeners();
    await storage.saveCheckedIngredients(_checkedByRecipe);
  }

  Future<void> clearCheckedForRecipe(String recipeId) async {
    _checkedByRecipe.remove(recipeId);
    notifyListeners();
    await storage.saveCheckedIngredients(_checkedByRecipe);
  }

  // --- Grocery List ---

  Future<int> addUncheckedToGroceryList({
    required Recipe recipe,
    required double scale,
    required bool useGrams,
  }) async {
    final checked = checkedIngredientsFor(recipe.id);
    final unchecked =
        recipe.ingredients.where((ing) => !checked.contains(ing.id)).toList();

    var addedCount = 0;
    for (final ing in unchecked) {
      final exists = _groceryItems.any(
        (g) =>
            g.recipeId == recipe.id &&
            g.name.toLowerCase() == ing.displayName.toLowerCase() &&
            !g.isChecked,
      );
      if (exists) continue;
      _groceryItems.add(
        GroceryItem(
          id: 'groc_${DateTime.now().microsecondsSinceEpoch}_$addedCount',
          name: ing.displayName,
          amountDisplay: ing.formattedAmount(scale: scale, useGrams: useGrams),
          aisle: ing.aisle,
          recipeId: recipe.id,
          recipeTitle: recipe.title,
        ),
      );
      addedCount++;
    }

    if (addedCount > 0) {
      notifyListeners();
      await storage.saveGroceryList(_groceryItems);
    }
    return addedCount;
  }

  Future<void> addCustomGroceryItem({
    required String name,
    String amountDisplay = '1',
    String aisle = 'Pantry',
  }) async {
    if (name.trim().isEmpty) return;
    _groceryItems.insert(
      0,
      GroceryItem(
        id: 'groc_${DateTime.now().microsecondsSinceEpoch}',
        name: name.trim(),
        amountDisplay: amountDisplay.trim().isEmpty ? '1' : amountDisplay.trim(),
        aisle: aisle,
      ),
    );
    notifyListeners();
    await storage.saveGroceryList(_groceryItems);
  }

  Future<void> toggleGroceryItem(String id) async {
    final idx = _groceryItems.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    _groceryItems[idx] =
        _groceryItems[idx].copyWith(isChecked: !_groceryItems[idx].isChecked);
    notifyListeners();
    await storage.saveGroceryList(_groceryItems);
  }

  Future<void> removeGroceryItem(String id) async {
    _groceryItems.removeWhere((e) => e.id == id);
    notifyListeners();
    await storage.saveGroceryList(_groceryItems);
  }

  Future<void> clearCheckedGroceryItems() async {
    _groceryItems.removeWhere((e) => e.isChecked);
    notifyListeners();
    await storage.saveGroceryList(_groceryItems);
  }

  @override
  void dispose() {
    _shareSub?.cancel();
    timerManager.dispose();
    shareIntentService.dispose();
    super.dispose();
  }
}

/// Lightweight InheritedNotifier scope so all screens access [AppState]
/// cleanly without external state-management boilerplate.
class AppStateScope extends InheritedNotifier<AppState> {
  const AppStateScope({
    super.key,
    required AppState state,
    required super.child,
  }) : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppStateScope>();
    assert(scope != null, 'AppStateScope not found in widget tree');
    return scope!.notifier!;
  }

  static AppState read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppStateScope>();
    assert(scope != null, 'AppStateScope not found in widget tree');
    return scope!.notifier!;
  }
}
