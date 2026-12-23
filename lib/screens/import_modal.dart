import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/recipe.dart';
import '../services/gemini_recipe_service.dart';
import '../services/share_intent_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/bouncy_tap.dart';
import '../widgets/recipe_cover_art.dart';
import '../widgets/shimmer_import_loader.dart';
import 'recipe_editor_screen.dart';
import 'recipe_overview_screen.dart';

/// Multi-source AI Recipe Importer modal supporting:
/// 1) Video Link / Share Import (TikTok, YouTube, Instagram Reels)
/// 2) Raw Messy Text Paste Import (notes, blogs, messages)
/// Features bouncy entrance physics, animated Shimmer Loader with bouncing
/// ingredients, and seamless handoff to the Post-Import Editor or Overview.
Future<void> showRecipeImportModal(
  BuildContext context, {
  String? initialSharedPayload,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 400),
      reverseDuration: Duration(milliseconds: 240),
    ),
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
    ),
    builder: (ctx) => _ImportModalBody(
      initialSharedPayload: initialSharedPayload,
    ),
  );
}

class _ImportModalBody extends StatefulWidget {
  final String? initialSharedPayload;

  const _ImportModalBody({this.initialSharedPayload});

  @override
  State<_ImportModalBody> createState() => _ImportModalBodyState();
}

class _ImportModalBodyState extends State<_ImportModalBody> {
  int _tabIndex = 0; // 0 = Video Link, 1 = Raw Text
  final _urlCtrl = TextEditingController();
  final _textCtrl = TextEditingController();

  bool _isExtracting = false;
  ImportStage _stage = ImportStage.readingTranscript;
  RecipeImportResult? _result;
  String? _clipboardUrl;

  @override
  void initState() {
    super.initState();
    final payload = widget.initialSharedPayload;
    if (payload != null && payload.isNotEmpty) {
      if (ShareIntentService.looksLikeVideoUrl(payload)) {
        _tabIndex = 0;
        _urlCtrl.text = payload;
      } else {
        _tabIndex = 1;
        _textCtrl.text = payload;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => _runExtraction());
    } else {
      _checkClipboard();
    }
  }

  Future<void> _checkClipboard() async {
    final app = AppStateScope.read(context);
    final url = await app.shareIntentService.detectClipboardVideoUrl();
    if (mounted && url != null && _urlCtrl.text.isEmpty) {
      setState(() => _clipboardUrl = url);
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _runExtraction() async {
    final app = AppStateScope.read(context);
    final input = _tabIndex == 0 ? _urlCtrl.text.trim() : _textCtrl.text.trim();
    if (input.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _tabIndex == 0
                ? 'Paste a TikTok, YouTube, or Instagram Reels link first.'
                : 'Paste a recipe note or blog text first.',
          ),
        ),
      );
      return;
    }

    FocusScope.of(context).unfocus();
    HapticFeedback.mediumImpact();

    setState(() {
      _isExtracting = true;
      _result = null;
      _stage = ImportStage.readingTranscript;
    });

    final result = _tabIndex == 0
        ? await app.geminiService.importFromVideoUrl(
            url: input,
            apiKey: app.geminiApiKey,
            backendUrl: app.backendUrl,
            onStageChanged: (stage) {
              if (mounted) setState(() => _stage = stage);
            },
          )
        : await app.geminiService.importFromRawText(
            rawText: input,
            apiKey: app.geminiApiKey,
            onStageChanged: (stage) {
              if (mounted) setState(() => _stage = stage);
            },
          );

    if (!mounted) return;
    HapticFeedback.lightImpact();
    setState(() {
      _isExtracting = false;
      _result = result;
    });
  }

  Future<void> _saveAndOpen({required bool openEditor}) async {
    final extracted = _result?.recipe;
    if (extracted == null) return;
    final app = AppStateScope.read(context);
    await app.addOrUpdateRecipe(extracted);
    if (!mounted) return;

    final nav = Navigator.of(context);
    nav.pop();

    if (openEditor) {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => RecipeEditorScreen(recipe: extracted),
        ),
      );
    } else {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => RecipeOverviewScreen(recipeId: extracted.id),
        ),
      );
    }
  }

  static const _sampleMessyText = '''
Grandma's 15-Min Lemon Garlic Butter Pasta (serves 2)
Ingredients:
- 8 oz spaghetti
- 3 tbsp unsalted butter
- 4 cloves garlic minced
- 1/2 cup grated parmesan cheese
- 2 tbsp fresh lemon juice
- 1/4 cup heavy cream

Instructions:
1. Boil spaghetti in salted water for 9 minutes until al dente, save a mug of pasta water.
2. Melt butter in a skillet and saute garlic for 1 minute until fragrant.
3. Stir in heavy cream and simmer for 2 minutes, then toss with spaghetti, parmesan, and lemon juice until glossy.
''';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final app = AppStateScope.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Smart AI Importer', style: theme.textTheme.headlineSmall),
                      Text(
                        app.hasGeminiKey
                            ? 'Connected to Gemini 3.5 Flash-Lite Structured Output'
                            : 'Offline Smart Extractor ready • Add Gemini key in Settings',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Segmented mode switcher
            if (!_isExtracting && _result == null) ...[
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    _SegmentButton(
                      label: 'Video Link / Share',
                      icon: Icons.play_circle_outline_rounded,
                      selected: _tabIndex == 0,
                      onTap: () => setState(() => _tabIndex = 0),
                    ),
                    _SegmentButton(
                      label: 'Paste Raw Text',
                      icon: Icons.notes_rounded,
                      selected: _tabIndex == 1,
                      onTap: () => setState(() => _tabIndex = 1),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              if (_tabIndex == 0) _buildVideoTab(theme) else _buildTextTab(theme),

              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _runExtraction,
                  icon: const Icon(Icons.auto_awesome_rounded),
                  label: Text(
                    _tabIndex == 0
                        ? 'Extract Recipe & Timestamps'
                        : 'Format & Convert to Grams',
                  ),
                ),
              ),
            ],

            // Animated Shimmer Loader during extraction
            if (_isExtracting)
              ShimmerImportLoader(
                currentStage: _stage,
                sourceLabel: _tabIndex == 0
                    ? RecipeSourceTypeX.detectFromUrl(_urlCtrl.text).label
                    : 'recipe text',
              ),

            // Extracted Result Preview Card
            if (!_isExtracting && _result != null) _buildResultPreview(theme),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoTab(ThemeData theme) {
    final detectedPlatform = _urlCtrl.text.trim().isEmpty
        ? null
        : RecipeSourceTypeX.detectFromUrl(_urlCtrl.text);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_clipboardUrl != null) ...[
          InkWell(
            onTap: () {
              setState(() {
                _urlCtrl.text = _clipboardUrl!;
                _clipboardUrl = null;
              });
            },
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: theme.colorScheme.primary.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.content_paste_go_rounded,
                      size: 18, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Paste copied link: $_clipboardUrl',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: _urlCtrl,
          onChanged: (_) => setState(() {}),
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            labelText: 'TikTok, YouTube, or Instagram Reels URL',
            hintText: 'https://www.tiktok.com/@chef/video/…',
            prefixIcon: const Icon(Icons.link_rounded),
            suffixIcon: detectedPlatform != null
                ? Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Chip(
                      label: Text(
                        detectedPlatform.shortBadge,
                        style: const TextStyle(fontSize: 11),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Try a sample social video link:',
          style: theme.textTheme.labelMedium,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.music_note_rounded, size: 15),
              label: const Text('TikTok: Chili Oil Noodles'),
              onPressed: () {
                setState(() {
                  _urlCtrl.text =
                      'https://www.tiktok.com/@noodle.lab/video/7402918471234';
                });
              },
            ),
            ActionChip(
              avatar: const Icon(Icons.camera_alt_outlined, size: 15),
              label: const Text('Reels: Vodka Rigatoni'),
              onPressed: () {
                setState(() {
                  _urlCtrl.text = 'https://www.instagram.com/reel/C9VodkaRigatoni/';
                });
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        Builder(
          builder: (context) {
            final app = AppStateScope.of(context);
            return Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.dns_outlined,
                    size: 15,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Extractor: ${app.backendUrl}/extract-video',
                      style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildTextTab(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _textCtrl,
          minLines: 6,
          maxLines: 10,
          decoration: const InputDecoration(
            hintText:
                'Paste messy notes, blog recipes, or WhatsApp messages here…\nMise AI will extract gram weights, inline amounts, and step timers.',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () {
              setState(() => _textCtrl.text = _sampleMessyText.trim());
            },
            icon: const Icon(Icons.description_outlined, size: 16),
            label: const Text('Load Messy Text Example'),
          ),
        ),
      ],
    );
  }

  Widget _buildResultPreview(ThemeData theme) {
    final result = _result!;
    final recipe = result.recipe;
    final timerCount = recipe.steps.fold<int>(0, (s, step) => s + step.timers.length);
    final clipCount = recipe.steps.where((s) => s.timestamp != null).length;
    final isWarningFallback = !result.usedLiveGemini;

    final bannerBg = isWarningFallback
        ? (result.wasPlatformBlocked
            ? AppTheme.coral.withValues(alpha: 0.14)
            : const Color(0xFFF59E0B).withValues(alpha: 0.16))
        : theme.colorScheme.secondary.withValues(alpha: 0.14);
    final bannerBorder = isWarningFallback
        ? (result.wasPlatformBlocked
            ? AppTheme.coral.withValues(alpha: 0.45)
            : const Color(0xFFD97706).withValues(alpha: 0.45))
        : theme.colorScheme.secondary.withValues(alpha: 0.35);
    final bannerIcon = isWarningFallback
        ? (result.wasPlatformBlocked
            ? Icons.error_outline_rounded
            : Icons.warning_amber_rounded)
        : Icons.check_circle_rounded;
    final bannerColor = isWarningFallback
        ? (result.wasPlatformBlocked
            ? AppTheme.coralDeep
            : const Color(0xFFD97706))
        : theme.colorScheme.secondary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: bannerBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: bannerBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(bannerIcon, color: bannerColor, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isWarningFallback)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text(
                              result.wasPlatformBlocked
                                  ? 'Platform Blocked Video Extraction'
                                  : 'Offline Fallback Preview',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: bannerColor,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        Text(
                          result.statusNote,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (isWarningFallback && _tabIndex == 0) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _result = null;
                        _tabIndex = 1;
                      });
                    },
                    icon: const Icon(Icons.notes_rounded, size: 16),
                    label: const Text('Paste Caption in Text Import'),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 136,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RecipeCoverArt(recipe: recipe),
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: 12,
                      child: Text(
                        recipe.title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _StatTag(
                          icon: Icons.schedule_rounded,
                          label: '${recipe.totalMinutes} min',
                        ),
                        _StatTag(
                          icon: Icons.scale_rounded,
                          label: '${recipe.ingredients.length} ingredients (g ready)',
                        ),
                        _StatTag(
                          icon: Icons.timer_outlined,
                          label: '$timerCount auto-timers',
                        ),
                        if (clipCount > 0)
                          _StatTag(
                            icon: Icons.movie_outlined,
                            label: '$clipCount video clips',
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final cat in recipe.categories)
                          Chip(
                            label: Text(
                              '${AppTheme.categoryEmoji(cat)} $cat',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _saveAndOpen(openEditor: true),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Edit Details'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: () => _saveAndOpen(openEditor: false),
                icon: const Icon(Icons.bookmark_added_rounded, size: 18),
                label: const Text('Save & Open Recipe'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SegmentButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: BouncyTap(
        pressedScale: 0.95,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutBack,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? theme.colorScheme.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: selected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurface.withValues(alpha: 0.55),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: selected
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.onSurface.withValues(alpha: 0.6),
                    ),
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

class _StatTag extends StatelessWidget {
  final IconData icon;
  final String label;

  const _StatTag({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: theme.colorScheme.primary),
          const SizedBox(width: 5),
          Text(label, style: theme.textTheme.labelMedium),
        ],
      ),
    );
  }
}
