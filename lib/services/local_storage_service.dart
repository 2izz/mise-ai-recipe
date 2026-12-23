import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/active_timer.dart';
import '../models/grocery_item.dart';
import '../models/recipe.dart';

/// Local persistent storage backed by SharedPreferences JSON documents.
/// Cleanly isolates all persistence so upgrading to SQLite/Isar is trivial.
class LocalStorageService {
  static const _recipesKey = 'mise_ai_recipes_v1';
  static const _groceryKey = 'mise_ai_grocery_v1';
  static const _checkedMapKey = 'mise_ai_checked_ingredients_v1';
  static const _activeTimersKey = 'mise_ai_active_timers_v1';
  static const _pushSubscriptionKey = 'mise_ai_push_subscription_v1';
  static const _themeModeKey = 'mise_ai_theme_mode_v1';
  static const _geminiKey = 'mise_ai_gemini_api_key_v1';
  static const _backendUrlKey = 'mise_ai_backend_url_v1';
  static const _defaultGramsKey = 'mise_ai_default_grams_v1';

  static const defaultBackendUrl = 'http://localhost:8000';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<List<Recipe>?> loadRecipes() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_recipesKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((e) => Recipe.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<void> saveRecipes(List<Recipe> recipes) async {
    final prefs = await _prefs;
    final payload = jsonEncode(recipes.map((r) => r.toJson()).toList());
    await prefs.setString(_recipesKey, payload);
  }

  Future<List<GroceryItem>> loadGroceryList() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_groceryKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((e) => GroceryItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveGroceryList(List<GroceryItem> items) async {
    final prefs = await _prefs;
    final payload = jsonEncode(items.map((e) => e.toJson()).toList());
    await prefs.setString(_groceryKey, payload);
  }

  Future<Map<String, Set<String>>> loadCheckedIngredients() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_checkedMapKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map(
        (key, value) => MapEntry(
          key,
          (value as List<dynamic>).map((e) => e.toString()).toSet(),
        ),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> saveCheckedIngredients(Map<String, Set<String>> map) async {
    final prefs = await _prefs;
    final serializable = map.map((k, v) => MapEntry(k, v.toList()));
    await prefs.setString(_checkedMapKey, jsonEncode(serializable));
  }

  Future<List<ActiveTimer>> loadActiveTimers() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_activeTimersKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((e) => ActiveTimer.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveActiveTimers(List<ActiveTimer> timers) async {
    final prefs = await _prefs;
    if (timers.isEmpty) {
      await prefs.remove(_activeTimersKey);
      return;
    }
    final payload = jsonEncode(timers.map((t) => t.toJson()).toList());
    await prefs.setString(_activeTimersKey, payload);
  }

  Future<ThemeMode> loadThemeMode() async {
    final prefs = await _prefs;
    final value = prefs.getString(_themeModeKey);
    return switch (value) {
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light, // Cozy Cream is the default Kawaii Café theme
    };
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    final prefs = await _prefs;
    await prefs.setString(_themeModeKey, mode.name);
  }

  Future<String> loadGeminiApiKey() async {
    final prefs = await _prefs;
    return prefs.getString(_geminiKey) ?? '';
  }

  Future<void> saveGeminiApiKey(String key) async {
    final prefs = await _prefs;
    await prefs.setString(_geminiKey, key.trim());
  }

  Future<String> loadBackendUrl() async {
    final prefs = await _prefs;
    final saved = prefs.getString(_backendUrlKey)?.trim();
    if (saved == null || saved.isEmpty) return defaultBackendUrl;
    return saved;
  }

  Future<void> saveBackendUrl(String url) async {
    final prefs = await _prefs;
    final cleaned = url.trim().replaceAll(RegExp(r'/+$'), '');
    await prefs.setString(
      _backendUrlKey,
      cleaned.isEmpty ? defaultBackendUrl : cleaned,
    );
  }

  Future<bool> loadDefaultGrams() async {
    final prefs = await _prefs;
    return prefs.getBool(_defaultGramsKey) ?? false;
  }

  Future<void> saveDefaultGrams(bool value) async {
    final prefs = await _prefs;
    await prefs.setBool(_defaultGramsKey, value);
  }

  Future<Map<String, dynamic>?> loadPushSubscription() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_pushSubscriptionKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<void> savePushSubscription(Map<String, dynamic>? subscription) async {
    final prefs = await _prefs;
    if (subscription == null || subscription.isEmpty) {
      await prefs.remove(_pushSubscriptionKey);
    } else {
      await prefs.setString(_pushSubscriptionKey, jsonEncode(subscription));
    }
  }
}
