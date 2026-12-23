import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/recipe.dart';
import '../services/gemini_recipe_service.dart';
import '../services/share_intent_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/recipe_cover_art.dart';
import '../widgets/shimmer_import_loader.dart';
import '../widgets/tactile_press.dart';
import 'recipe_editor_screen.dart';
import 'recipe_overview_screen.dart';

/// Multi-source recipe importer sheet supporting:
/// 1) Video Link (TikTok, YouTube, Instagram Reels)
/// 2) Paste Text (notes, blogs, messages)
/// Validates links before network requests, never fabricates fake fallback
/// recipes, and preserves user input with crisp inline error feedback.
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
      duration: Duration(milliseconds: 320),
      reverseDuration: Duration(milliseconds: 220),
    ),
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
  int _tabIndex = 0; // 0 = Video Link, 1 = Paste Text
  final _urlCtrl = TextEditingController();
  final _textCtrl = TextEditingController();

  bool _isExtracting = false;
  ImportStage _stage = ImportStage.readingTranscript;
  RecipeImportResult? _result;
  String? _inlineError;
  String? _errorDetail;
  bool _suggestPasteText = false;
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

    // Upfront client-side validation before any network call
    if (_tabIndex == 0) {
      final urlErr = GeminiRecipeService.validateVideoUrl(input);
      if (urlErr != null) {
        HapticFeedback.lightImpact();
        setState(() {
          _inlineError = urlErr;
          _errorDetail = null;
          _suggestPasteText = true;
          _result = null;
        });
        return;
      }
    } else if (input.length < 12) {
      HapticFeedback.lightImpact();
      setState(() {
        _inlineError = 'Paste a recipe with ingredients and instructions to format it.';
        _errorDetail = null;
        _suggestPasteText = false;
        _result = null;
      });
      return;
    }

    FocusScope.of(context).unfocus();
    HapticFeedback.lightImpact();

    setState(() {
      _isExtracting = true;
      _result = null;
      _inlineError = null;
      _errorDetail = null;
      _suggestPasteText = false;
      _stage = ImportStage.readingTranscript;
    });

    try {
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
    } on RecipeImportException catch (e) {
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() {
        _isExtracting = false;
        _result = null;
        _inlineError = e.message;
        _errorDetail = e.technicalDetail;
        _suggestPasteText = e.suggestPasteText;
      });
    } catch (_) {
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() {
        _isExtracting = false;
        _result = null;
        _inlineError = GeminiRecipeService.defaultLinkErrorMessage;
        _errorDetail = null;
        _suggestPasteText = _tabIndex == 0;
      });
    }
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
        CupertinoPageRoute<void>(
          builder: (_) => RecipeEditorScreen(recipe: extracted),
        ),
      );
    } else {
      nav.push(
        CupertinoPageRoute<void>(
          builder: (_) => RecipeOverviewScreen(recipeId: extracted.id),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Editorial Header
            Text('Import Recipe', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 4),
            Text(
              'Save from a cooking video link or paste recipe notes.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 18),

            // Segmented mode switcher
            if (!_isExtracting && _result == null) ...[
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.hairline(context),
                    width: 0.5,
                  ),
                ),
                child: Row(
                  children: [
                    _SegmentButton(
                      label: 'Video Link',
                      selected: _tabIndex == 0,
                      onTap: () => setState(() {
                        _tabIndex = 0;
                        _inlineError = null;
                        _errorDetail = null;
                      }),
                    ),
                    _SegmentButton(
                      label: 'Paste Text',
                      selected: _tabIndex == 1,
                      onTap: () => setState(() {
                        _tabIndex = 1;
                        _inlineError = null;
                        _errorDetail = null;
                      }),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              if (_tabIndex == 0) _buildVideoTab(theme) else _buildTextTab(theme),

              if (_inlineError != null) ...[
                const SizedBox(height: 12),
                _InlineErrorBanner(
                  message: _inlineError!,
                  detail: _errorDetail,
                  showSwitchToPaste: _suggestPasteText && _tabIndex == 0,
                  onSwitchToPaste: () {
                    setState(() {
                      _tabIndex = 1;
                      _inlineError = null;
                      _errorDetail = null;
                    });
                  },
                ),
              ],

              const SizedBox(height: 18),
              TactilePress(
                onTap: _runExtraction,
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _runExtraction,
                    child: Text(
                      _tabIndex == 0 ? 'Import Recipe' : 'Format Recipe',
                    ),
                  ),
                ),
              ),
            ],

            // Smooth Editorial Shimmer Skeleton Loader during extraction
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
    final hasError = _inlineError != null;
    final errorBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: theme.colorScheme.error, width: 1.5),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_clipboardUrl != null) ...[
          TactilePress(
            onTap: () {
              setState(() {
                _urlCtrl.text = _clipboardUrl!;
                _clipboardUrl = null;
                _inlineError = null;
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: AppTheme.editorialCard(
                context,
                color: theme.colorScheme.surfaceContainerHighest,
                radius: 12,
                elevated: false,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.content_paste_rounded,
                    size: 16,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Paste link from clipboard',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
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
          key: const Key('import_video_url_field'),
          controller: _urlCtrl,
          onChanged: (_) {
            if (_inlineError != null) {
              setState(() {
                _inlineError = null;
                _errorDetail = null;
              });
            }
          },
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _runExtraction(),
          decoration: InputDecoration(
            labelText: 'Recipe video URL',
            hintText: 'https://www.tiktok.com/... or YouTube / Reels link',
            prefixIcon: Icon(
              Icons.link_rounded,
              color: hasError ? theme.colorScheme.error : null,
            ),
            enabledBorder: hasError ? errorBorder : null,
            focusedBorder: hasError ? errorBorder : null,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Supports public TikTok, YouTube, and Instagram Reels links.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildTextTab(ThemeData theme) {
    final hasError = _inlineError != null;
    final errorBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: theme.colorScheme.error, width: 1.5),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const Key('import_raw_text_field'),
          controller: _textCtrl,
          onChanged: (_) {
            if (_inlineError != null) {
              setState(() {
                _inlineError = null;
                _errorDetail = null;
              });
            }
          },
          minLines: 6,
          maxLines: 10,
          decoration: InputDecoration(
            hintText: 'Paste a recipe caption, note, or ingredients and steps...',
            alignLabelWithHint: true,
            enabledBorder: hasError ? errorBorder : null,
            focusedBorder: hasError ? errorBorder : null,
          ),
        ),
      ],
    );
  }

  Widget _buildResultPreview(ThemeData theme) {
    final result = _result!;
    final recipe = result.recipe;
    final timerCount =
        recipe.steps.fold<int>(0, (s, step) => s + step.effectiveTimers.length);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: AppTheme.editorialCard(context, radius: 16),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 156,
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
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: Colors.white,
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
                    Text(
                      '${recipe.totalMinutes} min · ${recipe.ingredients.length} ingredients · ${recipe.steps.length} steps${timerCount > 0 ? ' · $timerCount timers' : ''}',
                      style: AppTheme.tabular(theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w500,
                      )),
                    ),
                    if (recipe.categories.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final cat in recipe.categories)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                cat,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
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
              child: TactilePress(
                onTap: () => _saveAndOpen(openEditor: true),
                child: OutlinedButton(
                  onPressed: () => _saveAndOpen(openEditor: true),
                  child: const Text('Edit Details'),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: TactilePress(
                onTap: () => _saveAndOpen(openEditor: false),
                child: FilledButton(
                  onPressed: () => _saveAndOpen(openEditor: false),
                  child: const Text('Save Recipe'),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _InlineErrorBanner extends StatelessWidget {
  final String message;
  final String? detail;
  final bool showSwitchToPaste;
  final VoidCallback onSwitchToPaste;

  const _InlineErrorBanner({
    required this.message,
    this.detail,
    required this.showSwitchToPaste,
    required this.onSwitchToPaste,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final errColor = theme.colorScheme.error;

    return Container(
      key: const Key('import_inline_error_banner'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: errColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: errColor.withValues(alpha: 0.35), width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline_rounded, color: errColor, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: errColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (detail != null &&
              detail!.trim().isNotEmpty &&
              detail!.trim() != message.trim()) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Text(
                detail!,
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
          if (showSwitchToPaste) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: GestureDetector(
                onTap: onSwitchToPaste,
                child: Text(
                  'Switch to Paste Text',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: TactilePress(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? theme.colorScheme.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onSurface.withValues(alpha: 0.58),
            ),
          ),
        ),
      ),
    );
  }
}
