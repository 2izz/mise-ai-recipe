import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../models/recipe.dart';
import '../screens/cook_mode_screen.dart';
import '../screens/recipe_overview_screen.dart';
import '../services/gemini_recipe_service.dart';
import '../services/web_image_compressor.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'cookie_mascot.dart';
import 'tactile_press.dart';

/// Peeking side-edge "Chip" cookie anchored along the right edge of the screen.
/// Vertically draggable so it never obstructs buttons or navigation, and taps
/// open the "Ask Chip" multimodal + function-calling assistant bottom sheet.
class PeekingChipOverlay extends StatefulWidget {
  final Recipe? currentRecipe;

  const PeekingChipOverlay({super.key, this.currentRecipe});

  @override
  State<PeekingChipOverlay> createState() => _PeekingChipOverlayState();
}

class _PeekingChipOverlayState extends State<PeekingChipOverlay> {
  double? _topOffset;
  bool _isDragging = false;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final minTop = mq.padding.top + 88.0;
    final maxTop = (mq.size.height - mq.padding.bottom - 196.0).clamp(
      minTop + 40.0,
      double.infinity,
    );
    final currentTop =
        (_topOffset ?? (mq.size.height * 0.60)).clamp(minTop, maxTop);

    return Positioned(
      right: -14,
      top: currentTop,
      child: GestureDetector(
        key: const Key('peeking_chip_button'),
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (_) {
          setState(() => _isDragging = true);
        },
        onVerticalDragUpdate: (details) {
          setState(() {
            _topOffset = (currentTop + details.delta.dy).clamp(minTop, maxTop);
          });
        },
        onVerticalDragEnd: (_) {
          setState(() => _isDragging = false);
        },
        onTap: () {
          if (_isDragging) return;
          HapticFeedback.lightImpact();
          showChipAssistantSheet(
            context,
            currentRecipe: widget.currentRecipe,
          );
        },
        child: Tooltip(
          message: 'Ask Chip',
          child: AnimatedScale(
            scale: _isDragging ? 1.06 : 1.0,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            child: Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 12,
                    offset: const Offset(-2, 4),
                  ),
                ],
              ),
              child: const CookieMascot(
                size: 68,
                pose: MascotPose.peek,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Optional photo picker override for testing without native platform channels.
typedef ChipPhotoPickerOverride = Future<Uint8List?> Function(
  ImageSource source,
);

/// Opens the sleek "Ask Chip" editorial bottom-sheet kitchen chatbot supporting
/// multimodal photo inspection and full Gemini Function Calling app control.
Future<void> showChipAssistantSheet(
  BuildContext context, {
  Recipe? currentRecipe,
  ChipPhotoPickerOverride? photoPickerOverride,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _ChipAssistantSheetBody(
      currentRecipe: currentRecipe,
      photoPickerOverride: photoPickerOverride,
    ),
  );
}

class _AttachedPhoto {
  final Uint8List bytes;
  final String base64Data;
  final String mimeType;

  const _AttachedPhoto({
    required this.bytes,
    required this.base64Data,
    required this.mimeType,
  });
}

class _ChatMessage {
  final String role; // 'user' | 'chip'
  final String text;
  final _AttachedPhoto? photo;
  final List<String> actionPills;

  const _ChatMessage({
    required this.role,
    required this.text,
    this.photo,
    this.actionPills = const [],
  });
}

class _ChipAssistantSheetBody extends StatefulWidget {
  final Recipe? currentRecipe;
  final ChipPhotoPickerOverride? photoPickerOverride;

  const _ChipAssistantSheetBody({
    this.currentRecipe,
    this.photoPickerOverride,
  });

  @override
  State<_ChipAssistantSheetBody> createState() =>
      _ChipAssistantSheetBodyState();
}

class _ChipAssistantSheetBodyState extends State<_ChipAssistantSheetBody> {
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final List<_ChatMessage> _messages = [];
  _AttachedPhoto? _pendingPhoto;
  bool _isTyping = false;
  bool _isAttachingPhoto = false;
  VoidCallback? _deferredNavigation;

  static const _suggestions = <String>[
    'Substitutes for an ingredient',
    'Tips for my saved recipes',
    'How do I use Mise?',
  ];

  @override
  void initState() {
    super.initState();
    final greeting = widget.currentRecipe != null
        ? 'Hey! I\'m Chip. Send me a photo of your dish, ask about ${widget.currentRecipe!.title}, or tell me to start a timer, add groceries, or change settings.'
        : 'Hey! I\'m Chip, your Mise kitchen buddy. Send a photo of a bake or ingredients, ask cooking questions, or tell me to create recipes, start timers, manage groceries, or change app settings.';
    _messages.add(_ChatMessage(role: 'chip', text: greeting));
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _showPhotoSourcePicker() async {
    if (_isAttachingPhoto || _isTyping) return;
    HapticFeedback.lightImpact();

    if (widget.photoPickerOverride != null) {
      await _pickAndCompressPhoto(ImageSource.gallery);
      return;
    }

    final chosen = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from Photo Library'),
                onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Take a Live Photo'),
                onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
              ),
            ],
          ),
        ),
      ),
    );

    if (chosen != null && mounted) {
      await _pickAndCompressPhoto(chosen);
    }
  }

  Future<void> _pickAndCompressPhoto(ImageSource source) async {
    setState(() => _isAttachingPhoto = true);
    try {
      Uint8List? rawBytes;
      if (widget.photoPickerOverride != null) {
        rawBytes = await widget.photoPickerOverride!(source);
      } else {
        final picker = ImagePicker();
        final xfile = await picker.pickImage(
          source: source,
          maxWidth: 1024,
          maxHeight: 1024,
          imageQuality: 85,
        );
        if (xfile != null) {
          rawBytes = await xfile.readAsBytes();
        }
      }

      if (rawBytes == null || rawBytes.isEmpty) {
        if (mounted) setState(() => _isAttachingPhoto = false);
        return;
      }

      final compressed = await compressImageForChat(
        rawBytes,
        maxDimension: 1024,
        quality: 0.82,
      );
      if (!mounted) return;
      setState(() {
        _isAttachingPhoto = false;
        _pendingPhoto = _AttachedPhoto(
          bytes: compressed.bytes,
          base64Data: compressed.base64Data,
          mimeType: compressed.mimeType,
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isAttachingPhoto = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Could not access camera or photo library on this device.'),
        ),
      );
    }
  }

  Recipe? _findRecipe(AppState app, String? titleOrId) {
    final query = (titleOrId ?? '').trim();
    if (query.isEmpty) return widget.currentRecipe;
    final byId = app.getRecipeById(query);
    if (byId != null) return byId;

    final lower = query.toLowerCase();
    for (final r in app.recipes) {
      if (r.title.toLowerCase() == lower) return r;
    }
    for (final r in app.recipes) {
      if (r.title.toLowerCase().contains(lower) ||
          lower.contains(r.title.toLowerCase())) {
        return r;
      }
    }
    return widget.currentRecipe;
  }

  ({int servings, String unit}) _parseYieldText(String? yieldText) {
    final raw = (yieldText ?? '').trim();
    if (raw.isEmpty) return (servings: 4, unit: 'servings');
    final match = RegExp(r'(\d+)\s*(.*)').firstMatch(raw);
    if (match != null) {
      final n = (int.tryParse(match.group(1) ?? '4') ?? 4).clamp(1, 50);
      final rest = (match.group(2) ?? '').trim();
      return (servings: n, unit: rest.isEmpty ? 'servings' : rest);
    }
    return (servings: 4, unit: raw);
  }

  List<RecipeIngredient> _parseToolIngredients(
    List<dynamic> rawList,
    String recipeId,
  ) {
    final out = <RecipeIngredient>[];
    for (var i = 0; i < rawList.length; i++) {
      if (rawList[i] is! Map) continue;
      final item = Map<String, dynamic>.from(rawList[i] as Map);
      final name = (item['name'] ?? 'Ingredient').toString().trim();
      if (name.isEmpty) continue;
      final qty = (item['quantity'] is num)
          ? (item['quantity'] as num).toDouble()
          : double.tryParse('${item['quantity'] ?? ''}') ?? 1.0;
      final unit = (item['unit'] ?? '').toString().trim();
      final grams = (item['grams'] is num)
          ? (item['grams'] as num).toDouble()
          : double.tryParse('${item['grams'] ?? ''}') ??
              GeminiRecipeService.estimateGrams(qty, unit, name);
      final aisle = (item['aisle']?.toString().trim().isNotEmpty == true)
          ? item['aisle'].toString().trim()
          : GeminiRecipeService.inferAisle(name);
      out.add(
        RecipeIngredient(
          id: '${recipeId}_ing_$i',
          name: name,
          quantity: qty,
          unit: unit,
          grams: grams,
          aisle: aisle,
          prepNote: item['prepNote']?.toString(),
          substitutions: GeminiRecipeService.suggestCommonSubstitutions(name),
        ),
      );
    }
    return out;
  }

  List<RecipeStep> _parseToolSteps(List<dynamic> rawList, String recipeId) {
    final out = <RecipeStep>[];
    for (var i = 0; i < rawList.length; i++) {
      if (rawList[i] is! Map) continue;
      final item = Map<String, dynamic>.from(rawList[i] as Map);
      final title = (item['title'] ?? 'Step ${i + 1}').toString().trim();
      final instruction = (item['instruction'] ?? '').toString().trim();
      if (instruction.isEmpty) continue;

      final timers = <StepTimerConfig>[];
      final rawTimerSec = item['timerSeconds'];
      if (rawTimerSec is num && rawTimerSec.toInt() >= 10) {
        timers.add(
          StepTimerConfig(
            id: '${recipeId}_s${i + 1}_t0',
            label: title.isNotEmpty ? title : 'Step ${i + 1}',
            durationSeconds: rawTimerSec.toInt(),
          ),
        );
      } else {
        timers.addAll(
          detectStepTimersInText('$title. $instruction', '${recipeId}_s${i + 1}'),
        );
      }

      out.add(
        RecipeStep(
          id: '${recipeId}_step_${i + 1}',
          stepNumber: i + 1,
          title: title,
          instruction: instruction,
          timers: timers,
          chefTip: item['chefTip']?.toString(),
        ),
      );
    }
    return out;
  }

  /// Executes a Gemini Function Calling tool directly against live Mise state.
  Future<({Map<String, dynamic> response, String? confirmationPill})>
      _executeChipTool(
    String toolName,
    Map<String, dynamic> args,
  ) async {
    final app = AppStateScope.read(context);

    switch (toolName) {
      case 'set_theme_mode':
        final rawMode = (args['mode'] ?? 'system').toString().toLowerCase();
        final mode = rawMode == 'dark'
            ? ThemeMode.dark
            : rawMode == 'light'
                ? ThemeMode.light
                : ThemeMode.system;
        await app.setThemeMode(mode);
        final label = mode == ThemeMode.dark
            ? 'Switched to Dark Mode'
            : mode == ThemeMode.light
                ? 'Switched to Light Mode'
                : 'Switched to System Theme';
        return (
          response: {'ok': true, 'themeMode': rawMode},
          confirmationPill: label,
        );

      case 'set_default_metric':
        final enabled = args['enabled'] == true;
        await app.setDefaultUseGrams(enabled);
        return (
          response: {'ok': true, 'defaultMetricGrams': enabled},
          confirmationPill:
              enabled ? 'Defaulted to Metric (g)' : 'Defaulted to Cups',
        );

      case 'create_and_save_recipe':
        final now = DateTime.now();
        final recipeId = 'rec_${now.millisecondsSinceEpoch}';
        final title = (args['title'] ?? 'New Recipe').toString().trim();
        final desc = (args['description'] ?? '').toString().trim();
        final prep = (args['prepMinutes'] is num)
            ? (args['prepMinutes'] as num).toInt().clamp(1, 600)
            : 10;
        final cook = (args['cookMinutes'] is num)
            ? (args['cookMinutes'] as num).toInt().clamp(1, 600)
            : 15;
        final parsedYield = _parseYieldText(args['yieldText']?.toString());
        final diff = RecipeDifficultyX.fromString(args['difficulty']?.toString());
        final tags = (args['tags'] as List<dynamic>? ?? [])
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
        final ings = _parseToolIngredients(
          args['ingredients'] as List<dynamic>? ?? const [],
          recipeId,
        );
        final steps = _parseToolSteps(
          args['steps'] as List<dynamic>? ?? const [],
          recipeId,
        );

        final recipe = Recipe(
          id: recipeId,
          title: title.isEmpty ? 'Untitled Recipe' : title,
          subtitle: desc.isNotEmpty ? desc : 'Created with Chip',
          sourceType: RecipeSourceType.textPaste,
          prepMinutes: prep,
          cookMinutes: cook,
          difficulty: diff,
          servings: parsedYield.servings,
          servingUnit: parsedYield.unit,
          categories: tags.isEmpty ? ['Homemade'] : tags,
          ingredients: ings,
          steps: steps,
          createdAt: now,
        );
        await app.addOrUpdateRecipe(recipe);
        return (
          response: {
            'ok': true,
            'recipeId': recipe.id,
            'title': recipe.title,
            'ingredientCount': recipe.ingredients.length,
            'stepCount': recipe.steps.length,
          },
          confirmationPill: 'Saved "${recipe.title}" to Recipes',
        );

      case 'import_recipe_url':
        final url = (args['url'] ?? '').toString().trim();
        try {
          final res = await app.geminiService.importFromVideoUrl(
            url: url,
            apiKey: app.geminiApiKey,
            backendUrl: app.backendUrl,
            simulateLatency: false,
          );
          await app.addOrUpdateRecipe(res.recipe);
          return (
            response: {
              'ok': true,
              'recipeId': res.recipe.id,
              'title': res.recipe.title,
            },
            confirmationPill: 'Imported "${res.recipe.title}"',
          );
        } catch (e) {
          return (
            response: {'ok': false, 'error': e.toString()},
            confirmationPill: null,
          );
        }

      case 'update_recipe':
        final target = _findRecipe(app, args['recipeTitleOrId']?.toString());
        if (target == null) {
          return (
            response: {'ok': false, 'error': 'Recipe not found in library.'},
            confirmationPill: null,
          );
        }
        final upd = args['updates'] is Map
            ? Map<String, dynamic>.from(args['updates'] as Map)
            : <String, dynamic>{};
        final parsedYield = upd['yieldText'] != null
            ? _parseYieldText(upd['yieldText']?.toString())
            : null;
        final updatedIngs = upd['ingredients'] is List
            ? _parseToolIngredients(upd['ingredients'] as List, target.id)
            : target.ingredients;
        final updatedSteps = upd['steps'] is List
            ? _parseToolSteps(upd['steps'] as List, target.id)
            : target.steps;

        final updated = target.copyWith(
          title: (upd['title']?.toString().trim().isNotEmpty == true)
              ? upd['title'].toString().trim()
              : target.title,
          subtitle: upd['description']?.toString() ?? target.subtitle,
          prepMinutes: (upd['prepMinutes'] is num)
              ? (upd['prepMinutes'] as num).toInt()
              : target.prepMinutes,
          cookMinutes: (upd['cookMinutes'] is num)
              ? (upd['cookMinutes'] as num).toInt()
              : target.cookMinutes,
          servings: parsedYield?.servings ?? target.servings,
          servingUnit: parsedYield?.unit ?? target.servingUnit,
          difficulty: upd['difficulty'] != null
              ? RecipeDifficultyX.fromString(upd['difficulty'].toString())
              : target.difficulty,
          personalNotes:
              upd['personalNotes']?.toString() ?? target.personalNotes,
          ingredients: updatedIngs,
          steps: updatedSteps,
        );
        await app.addOrUpdateRecipe(updated);
        return (
          response: {'ok': true, 'recipeId': updated.id, 'title': updated.title},
          confirmationPill: 'Updated "${updated.title}"',
        );

      case 'delete_recipe':
        final target = _findRecipe(app, args['recipeTitleOrId']?.toString());
        if (target == null) {
          return (
            response: {'ok': false, 'error': 'Recipe not found in library.'},
            confirmationPill: null,
          );
        }
        await app.deleteRecipe(target.id);
        return (
          response: {'ok': true, 'deletedTitle': target.title},
          confirmationPill: 'Deleted "${target.title}"',
        );

      case 'toggle_favorite_recipe':
        final target = _findRecipe(app, args['recipeTitleOrId']?.toString());
        if (target == null) {
          return (
            response: {'ok': false, 'error': 'Recipe not found in library.'},
            confirmationPill: null,
          );
        }
        final desired = args['isFavorite'] is bool
            ? args['isFavorite'] as bool
            : !target.isFavorite;
        if (target.isFavorite != desired) {
          await app.toggleFavorite(target.id);
        }
        return (
          response: {'ok': true, 'title': target.title, 'isFavorite': desired},
          confirmationPill: desired
              ? 'Favorited "${target.title}"'
              : 'Unfavorited "${target.title}"',
        );

      case 'manage_groceries':
        final action = (args['action'] ?? '').toString().toLowerCase();
        if (action == 'clear_checked') {
          await app.clearCheckedGroceryItems();
          return (
            response: {'ok': true, 'action': 'clear_checked'},
            confirmationPill: 'Cleared checked groceries',
          );
        }
        if (action == 'add_from_recipe') {
          final target = _findRecipe(app, args['recipeTitleOrId']?.toString());
          if (target == null) {
            return (
              response: {'ok': false, 'error': 'Recipe not found.'},
              confirmationPill: null,
            );
          }
          final added = await app.addUncheckedToGroceryList(
            recipe: target,
            scale: 1.0,
            useGrams: app.defaultUseGrams,
          );
          return (
            response: {'ok': true, 'addedCount': added, 'title': target.title},
            confirmationPill: 'Added "${target.title}" to Groceries',
          );
        }
        // add_items
        final rawItems = args['items'] as List<dynamic>? ?? const [];
        var count = 0;
        for (final entry in rawItems) {
          if (entry is Map) {
            final name = (entry['name'] ?? '').toString().trim();
            if (name.isEmpty) continue;
            final amt = (entry['amount'] ?? '1').toString().trim();
            final aisle = (entry['aisle']?.toString().trim().isNotEmpty == true)
                ? entry['aisle'].toString().trim()
                : GeminiRecipeService.inferAisle(name);
            await app.addCustomGroceryItem(
              name: name,
              amountDisplay: amt.isEmpty ? '1' : amt,
              aisle: aisle,
            );
            count++;
          } else if (entry is String && entry.trim().isNotEmpty) {
            await app.addCustomGroceryItem(
              name: entry.trim(),
              amountDisplay: '1',
              aisle: GeminiRecipeService.inferAisle(entry.trim()),
            );
            count++;
          }
        }
        return (
          response: {'ok': true, 'addedCount': count},
          confirmationPill:
              'Added $count ${count == 1 ? 'item' : 'items'} to Groceries',
        );

      case 'start_timer':
        final label = (args['label'] ?? 'Kitchen Timer').toString().trim();
        final dur = (args['durationSeconds'] is num)
            ? (args['durationSeconds'] as num).toInt().clamp(5, 36000)
            : 60;
        final timerId = 'chip_timer_${DateTime.now().millisecondsSinceEpoch}';
        app.timerManager.startTimer(
          id: timerId,
          label: label.isEmpty ? 'Kitchen Timer' : label,
          recipeTitle: widget.currentRecipe?.title ?? 'Mise Kitchen',
          stepNumber: 1,
          durationSeconds: dur,
        );
        final formatted = formatTimestamp(dur);
        return (
          response: {'ok': true, 'timerId': timerId, 'durationSeconds': dur},
          confirmationPill: 'Started $formatted Timer',
        );

      case 'navigate_app':
        final dest = (args['destination'] ?? 'recipes').toString().toLowerCase();
        if (dest == 'recipes') {
          app.setActiveTabIndex(0);
          return (
            response: {'ok': true, 'destination': 'recipes'},
            confirmationPill: 'Opened Recipes',
          );
        }
        if (dest == 'favorites') {
          app.setActiveTabIndex(1);
          return (
            response: {'ok': true, 'destination': 'favorites'},
            confirmationPill: 'Opened Favorites',
          );
        }
        if (dest == 'groceries') {
          app.setActiveTabIndex(2);
          return (
            response: {'ok': true, 'destination': 'groceries'},
            confirmationPill: 'Opened Groceries',
          );
        }
        if (dest == 'settings') {
          app.setActiveTabIndex(3);
          return (
            response: {'ok': true, 'destination': 'settings'},
            confirmationPill: 'Opened Settings',
          );
        }
        final target = _findRecipe(app, args['recipeTitleOrId']?.toString());
        if (target == null) {
          return (
            response: {'ok': false, 'error': 'Recipe not found to open.'},
            confirmationPill: null,
          );
        }
        if (dest == 'cook_mode') {
          _deferredNavigation = () {
            if (!mounted) return;
            final nav = Navigator.of(context);
            nav.pop();
            nav.push(
              CupertinoPageRoute<void>(
                builder: (_) => CookModeScreen(
                  recipeId: target.id,
                  initialUseGrams: app.defaultUseGrams,
                ),
              ),
            );
          };
          return (
            response: {'ok': true, 'destination': 'cook_mode', 'title': target.title},
            confirmationPill: 'Opened Cook Mode for "${target.title}"',
          );
        }
        // recipe_detail
        _deferredNavigation = () {
          if (!mounted) return;
          final nav = Navigator.of(context);
          nav.pop();
          nav.push(
            CupertinoPageRoute<void>(
              builder: (_) => RecipeOverviewScreen(recipeId: target.id),
            ),
          );
        };
        return (
          response: {'ok': true, 'destination': 'recipe_detail', 'title': target.title},
          confirmationPill: 'Opened "${target.title}"',
        );

      default:
        return (
          response: {'ok': false, 'error': 'Unknown tool: $toolName'},
          confirmationPill: null,
        );
    }
  }

  Future<void> _sendMessage([String? preset]) async {
    final text = (preset ?? _inputCtrl.text).trim();
    final photo = _pendingPhoto;
    if ((text.isEmpty && photo == null) || _isTyping) return;

    final app = AppStateScope.read(context);
    final history = _messages
        .map(
          (m) => ChipChatTurn(
            role: m.role == 'user' ? 'user' : 'model',
            text: m.text,
            imageBase64: m.photo?.base64Data,
            imageMimeType: m.photo?.mimeType,
          ),
        )
        .toList();

    _inputCtrl.clear();
    HapticFeedback.lightImpact();
    _deferredNavigation = null;

    setState(() {
      _messages.add(
        _ChatMessage(
          role: 'user',
          text: text.isNotEmpty ? text : 'Take a look at this photo!',
          photo: photo,
        ),
      );
      _pendingPhoto = null;
      _isTyping = true;
    });
    _scrollToBottom();

    try {
      final res = await app.geminiService.askChipKitchenAssistant(
        userMessage: text,
        history: history,
        apiKey: app.geminiApiKey,
        savedRecipes: app.recipes,
        currentRecipe: widget.currentRecipe,
        imageBase64: photo?.base64Data,
        imageMimeType: photo?.mimeType ?? 'image/jpeg',
        onExecuteTool: _executeChipTool,
      );
      if (!mounted) return;
      setState(() {
        _isTyping = false;
        _messages.add(
          _ChatMessage(
            role: 'chip',
            text: res.reply,
            actionPills: res.actionPills,
          ),
        );
      });
      _scrollToBottom();

      final pendingNav = _deferredNavigation;
      _deferredNavigation = null;
      if (pendingNav != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => pendingNav());
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isTyping = false;
        _messages.add(
          _ChatMessage(
            role: 'chip',
            text: e.toString().replaceFirst('Exception: ', ''),
          ),
        );
      });
      _scrollToBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mq = MediaQuery.of(context);
    final sheetHeight = (mq.size.height * 0.76).clamp(420.0, 700.0);

    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: SizedBox(
        height: sheetHeight,
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
              child: Row(
                children: [
                  const CookieMascot(size: 46, pose: MascotPose.chef),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Ask Chip', style: theme.textTheme.headlineSmall),
                        Text(
                          widget.currentRecipe != null
                              ? 'Helping with ${widget.currentRecipe!.title}'
                              : 'Cooking help, photos & app actions',
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),

            // Message list
            Expanded(
              child: ListView.builder(
                controller: _scrollCtrl,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                itemCount: _messages.length + (_isTyping ? 1 : 0),
                itemBuilder: (context, index) {
                  if (_isTyping && index == _messages.length) {
                    return const _ChipTypingBubble();
                  }
                  final msg = _messages[index];
                  return _MessageBubble(message: msg);
                },
              ),
            ),

            // Quick suggestion pills (shown before user sends first prompt)
            if (_messages.length <= 1 && !_isTyping)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final prompt in _suggestions)
                        TactilePress(
                          onTap: () => _sendMessage(prompt),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: AppTheme.editorialCard(
                              context,
                              radius: 999,
                              elevated: false,
                            ),
                            child: Text(
                              prompt,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurface,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

            // Removable Attached Photo Preview Chip above input bar
            if (_pendingPhoto != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    key: const Key('chip_photo_preview_chip'),
                    padding: const EdgeInsets.all(6),
                    decoration: AppTheme.editorialCard(
                      context,
                      radius: 14,
                      elevated: false,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: Image.memory(
                            _pendingPhoto!.bytes,
                            width: 48,
                            height: 48,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Photo attached',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: 'Remove photo',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          onPressed: () => setState(() => _pendingPhoto = null),
                          icon: const Icon(Icons.close_rounded, size: 17),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Input bar with Photo / Camera button on the left
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 14, 16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: AppTheme.hairline(context),
                    width: 0.5,
                  ),
                ),
              ),
              child: Row(
                children: [
                  TactilePress(
                    onTap: (_isTyping || _isAttachingPhoto)
                        ? null
                        : _showPhotoSourcePicker,
                    child: Tooltip(
                      message: 'Attach photo or take picture',
                      child: Container(
                        key: const Key('chip_attach_photo_button'),
                        width: 42,
                        height: 42,
                        decoration: AppTheme.editorialCard(
                          context,
                          radius: 12,
                          elevated: false,
                        ),
                        child: _isAttachingPhoto
                            ? Padding(
                                padding: const EdgeInsets.all(11),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: theme.colorScheme.primary,
                                ),
                              )
                            : Icon(
                                Icons.add_a_photo_outlined,
                                size: 20,
                                color: _pendingPhoto != null
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurface
                                        .withValues(alpha: 0.72),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const Key('chip_chat_input'),
                      controller: _inputCtrl,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: const InputDecoration(
                        hintText: 'Ask Chip anything...',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TactilePress(
                    onTap: _isTyping ? null : () => _sendMessage(),
                    child: Container(
                      key: const Key('chip_send_button'),
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: _isTyping
                            ? theme.colorScheme.primary.withValues(alpha: 0.4)
                            : theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.arrow_upward_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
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

class _MessageBubble extends StatelessWidget {
  final _ChatMessage message;

  const _MessageBubble({required this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isUser = message.role == 'user';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisAlignment:
            isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isUser) ...[
            const CookieMascot(size: 30, pose: MascotPose.happy, animate: false),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment:
                  isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                if (!isUser && message.actionPills.isNotEmpty) ...[
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final pill in message.actionPills)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.secondary
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: theme.colorScheme.secondary
                                  .withValues(alpha: 0.35),
                              width: 0.5,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                size: 13,
                                color: theme.colorScheme.secondary,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  pill,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontSize: 11.5,
                                    color: theme.colorScheme.secondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: isUser
                      ? BoxDecoration(
                          color: theme.colorScheme.primary,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(16),
                            topRight: Radius.circular(16),
                            bottomLeft: Radius.circular(16),
                            bottomRight: Radius.circular(4),
                          ),
                        )
                      : BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(16),
                            topRight: Radius.circular(16),
                            bottomRight: Radius.circular(16),
                            bottomLeft: Radius.circular(4),
                          ),
                          border: Border.all(
                            color: AppTheme.hairline(context),
                            width: 0.5,
                          ),
                        ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (message.photo != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: 210,
                              maxHeight: 180,
                            ),
                            child: Image.memory(
                              message.photo!.bytes,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        if (message.text.isNotEmpty) const SizedBox(height: 8),
                      ],
                      if (message.text.isNotEmpty)
                        Text(
                          message.text,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 14,
                            height: 1.45,
                            color: isUser
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChipTypingBubble extends StatelessWidget {
  const _ChipTypingBubble();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const CookieMascot(size: 32, pose: MascotPose.chef),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppTheme.hairline(context),
                width: 0.5,
              ),
            ),
            child: Text(
              'Chip is thinking...',
              style: theme.textTheme.bodySmall?.copyWith(
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
