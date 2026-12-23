import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/recipe.dart';
import '../services/gemini_recipe_service.dart';
import '../state/app_state.dart';
import '../widgets/recipe_cover_art.dart';
import '../widgets/thumbnail_picker_modal.dart';

/// Post-import & post-save recipe editor allowing edits to metadata, categories,
/// personal cooking notes, ingredients (with gram equivalents), and steps.
class RecipeEditorScreen extends StatefulWidget {
  final Recipe recipe;

  const RecipeEditorScreen({super.key, required this.recipe});

  @override
  State<RecipeEditorScreen> createState() => _RecipeEditorScreenState();
}

class _RecipeEditorScreenState extends State<RecipeEditorScreen> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _subtitleCtrl;
  late final TextEditingController _prepCtrl;
  late final TextEditingController _cookCtrl;
  late final TextEditingController _servingsCtrl;
  late final TextEditingController _categoriesCtrl;
  late final TextEditingController _notesCtrl;

  late RecipeDifficulty _difficulty;
  late List<RecipeIngredient> _ingredients;
  late List<RecipeStep> _steps;
  String? _coverImageUrl;

  @override
  void initState() {
    super.initState();
    final r = widget.recipe;
    _titleCtrl = TextEditingController(text: r.title);
    _subtitleCtrl = TextEditingController(text: r.subtitle);
    _prepCtrl = TextEditingController(text: '${r.prepMinutes}');
    _cookCtrl = TextEditingController(text: '${r.cookMinutes}');
    _servingsCtrl = TextEditingController(text: '${r.servings}');
    _categoriesCtrl = TextEditingController(text: r.categories.join(', '));
    _notesCtrl = TextEditingController(text: r.personalNotes);
    _difficulty = r.difficulty;
    _ingredients = List<RecipeIngredient>.from(r.ingredients);
    _steps = List<RecipeStep>.from(r.steps);
    _coverImageUrl = r.coverImageUrl;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _subtitleCtrl.dispose();
    _prepCtrl.dispose();
    _cookCtrl.dispose();
    _servingsCtrl.dispose();
    _categoriesCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveChanges() async {
    final app = AppStateScope.read(context);
    final categories = _categoriesCtrl.text
        .split(',')
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();

    final renumberedSteps = <RecipeStep>[
      for (var i = 0; i < _steps.length; i++) _steps[i].copyWith(stepNumber: i + 1),
    ];

    final updated = widget.recipe.copyWith(
      title: _titleCtrl.text.trim().isEmpty
          ? widget.recipe.title
          : _titleCtrl.text.trim(),
      subtitle: _subtitleCtrl.text.trim(),
      coverImageUrl: _coverImageUrl,
      prepMinutes: int.tryParse(_prepCtrl.text) ?? widget.recipe.prepMinutes,
      cookMinutes: int.tryParse(_cookCtrl.text) ?? widget.recipe.cookMinutes,
      servings: (int.tryParse(_servingsCtrl.text) ?? widget.recipe.servings)
          .clamp(1, 50),
      difficulty: _difficulty,
      categories: categories.isEmpty ? ['Homemade'] : categories,
      personalNotes: _notesCtrl.text.trim(),
      ingredients: _ingredients,
      steps: renumberedSteps,
    );

    await app.addOrUpdateRecipe(updated);
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    Navigator.of(context).pop(updated);
  }

  Future<void> _editIngredient({int? index}) async {
    final existing = index != null ? _ingredients[index] : null;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final qtyCtrl = TextEditingController(
      text: existing != null ? formatCompactNumber(existing.quantity) : '1',
    );
    final unitCtrl = TextEditingController(text: existing?.unit ?? 'tbsp');
    final gramsCtrl = TextEditingController(
      text: existing?.grams != null ? formatCompactNumber(existing!.grams!) : '',
    );

    final saved = await showDialog<RecipeIngredient>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Ingredient' : 'Edit Ingredient'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Ingredient Name'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Qty'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: unitCtrl,
                      decoration: const InputDecoration(labelText: 'Unit'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: gramsCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Gram Equivalent (g)',
                  hintText: 'Optional — auto-calculated if blank',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              if (name.isEmpty) return;
              final qty = double.tryParse(qtyCtrl.text.trim()) ?? 1;
              final unit = unitCtrl.text.trim();
              final grams = double.tryParse(gramsCtrl.text.trim()) ??
                  GeminiRecipeService.estimateGrams(qty, unit, name);
              Navigator.pop(
                ctx,
                RecipeIngredient(
                  id: existing?.id ??
                      'ing_${DateTime.now().microsecondsSinceEpoch}',
                  name: name,
                  quantity: qty,
                  unit: unit,
                  grams: grams,
                  aisle: existing?.aisle ?? GeminiRecipeService.inferAisle(name),
                  substitutions: existing?.substitutions ??
                      GeminiRecipeService.suggestCommonSubstitutions(name),
                ),
              );
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved != null) {
      setState(() {
        if (index != null) {
          _ingredients[index] = saved;
        } else {
          _ingredients.add(saved);
        }
      });
    }
  }

  Future<void> _editStep({int? index}) async {
    final existing = index != null ? _steps[index] : null;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final instrCtrl = TextEditingController(text: existing?.instruction ?? '');
    final timerMinCtrl = TextEditingController(
      text: existing != null && existing.timers.isNotEmpty
          ? '${(existing.timers.first.durationSeconds / 60).round()}'
          : '',
    );

    final saved = await showDialog<RecipeStep>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Step' : 'Edit Step ${index! + 1}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'Step Headline'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: instrCtrl,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Instruction',
                  helperText: 'Tip: Mention durations like "bake 12 min" for auto-timers.',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: timerMinCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Timer Duration (minutes, optional)',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final text = instrCtrl.text.trim();
              if (text.isEmpty) return;
              final stepId = existing?.id ??
                  'step_${DateTime.now().microsecondsSinceEpoch}';
              final manualMins = int.tryParse(timerMinCtrl.text.trim());
              final timers = manualMins != null && manualMins > 0
                  ? [
                      StepTimerConfig(
                        id: '${stepId}_t0',
                        label: titleCtrl.text.trim().isEmpty
                            ? 'Step Timer'
                            : titleCtrl.text.trim(),
                        durationSeconds: manualMins * 60,
                      ),
                    ]
                  : GeminiRecipeService.detectTimersInText(text, stepId);

              Navigator.pop(
                ctx,
                RecipeStep(
                  id: stepId,
                  stepNumber: existing?.stepNumber ?? (_steps.length + 1),
                  title: titleCtrl.text.trim().isEmpty
                      ? 'Step ${_steps.length + 1}'
                      : titleCtrl.text.trim(),
                  instruction: text,
                  timestamp: existing?.timestamp,
                  timers: timers,
                  chefTip: existing?.chefTip,
                ),
              );
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved != null) {
      setState(() {
        if (index != null) {
          _steps[index] = saved;
        } else {
          _steps.add(saved);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Recipe'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saveChanges,
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 60),
        children: [
          // Cover Thumbnail Preview + Change Cover Action
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(
              height: 156,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RecipeCoverArt(
                    recipe: widget.recipe,
                    imageUrlOverride: _coverImageUrl,
                    emojiSize: 48,
                  ),
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final newUrl = await showThumbnailPickerModal(
                          context,
                          recipe: widget.recipe.copyWith(
                            coverImageUrl: _coverImageUrl,
                          ),
                          persistImmediately: true,
                        );
                        if (newUrl != null && mounted) {
                          setState(() => _coverImageUrl = newUrl);
                        }
                      },
                      icon: const Icon(Icons.photo_camera_rounded, size: 18),
                      label: const Text('Change Cover'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _titleCtrl,
            decoration: const InputDecoration(labelText: 'Recipe Title'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _subtitleCtrl,
            decoration: const InputDecoration(labelText: 'Short Description'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _prepCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Prep (min)'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _cookCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Cook (min)'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _servingsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Servings'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text('Difficulty', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          SegmentedButton<RecipeDifficulty>(
            segments: [
              for (final d in RecipeDifficulty.values)
                ButtonSegment(value: d, label: Text(d.label)),
            ],
            selected: {_difficulty},
            onSelectionChanged: (set) => setState(() => _difficulty = set.first),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _categoriesCtrl,
            decoration: const InputDecoration(
              labelText: 'Categories (comma-separated)',
              hintText: 'Quick Meals, Chicken, Baking',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notesCtrl,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Personal Cooking Notes',
              hintText: 'Add tweaks, favorite brands, or oven notes…',
            ),
          ),
          const SizedBox(height: 22),

          // Ingredients section
          Row(
            children: [
              Text('Ingredients (${_ingredients.length})',
                  style: theme.textTheme.titleLarge),
              const Spacer(),
              TextButton.icon(
                onPressed: () => _editIngredient(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < _ingredients.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  title: Text(_ingredients[i].name),
                  subtitle: Text(
                    '${_ingredients[i].formattedAmount(scale: 1, useGrams: false)}'
                    '${_ingredients[i].grams != null ? ' • ${formatCompactNumber(_ingredients[i].grams!)} g' : ''}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        onPressed: () => _editIngredient(index: i),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded, size: 19),
                        onPressed: () => setState(() => _ingredients.removeAt(i)),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          const SizedBox(height: 18),

          // Steps section
          Row(
            children: [
              Text('Steps (${_steps.length})', style: theme.textTheme.titleLarge),
              const Spacer(),
              TextButton.icon(
                onPressed: () => _editStep(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < _steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: CircleAvatar(
                    radius: 14,
                    backgroundColor:
                        theme.colorScheme.primary.withValues(alpha: 0.14),
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  title: Text(_steps[i].title),
                  subtitle: Text(
                    _steps[i].instruction,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 19),
                        onPressed: () => _editStep(index: i),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded, size: 19),
                        onPressed: () => setState(() => _steps.removeAt(i)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
