import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/recipe.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/bouncy_tap.dart';
import '../widgets/confetti_celebration.dart';
import '../widgets/floating_timer_bar.dart';
import '../widgets/inline_step_text.dart';
import '../widgets/kawaii_pot_mascot.dart';
import '../widgets/video_clip_player.dart';

class CookModeScreen extends StatefulWidget {
  final String recipeId;
  final double initialScale;
  final bool initialUseGrams;

  const CookModeScreen({
    super.key,
    required this.recipeId,
    this.initialScale = 1.0,
    this.initialUseGrams = false,
  });

  @override
  State<CookModeScreen> createState() => _CookModeScreenState();
}

class _CookModeScreenState extends State<CookModeScreen>
    with SingleTickerProviderStateMixin {
  int _currentIndex = 0;
  int _slideDirection = 1; // 1 = forward, -1 = backward
  late double _scale;
  late bool _useGrams;
  bool _showVideoClip = false;
  bool _handsFreeMode = false;
  bool _wakeLockActive = false;
  bool _isComplete = false;
  String? _lastVoiceFeedback;

  // Completion Recap state
  int _rating = 5;
  final _recapNotesCtrl = TextEditingController();
  String? _photoPath;

  late final AnimationController _voicePulseCtrl;

  @override
  void initState() {
    super.initState();
    _scale = widget.initialScale;
    _useGrams = widget.initialUseGrams;
    _voicePulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _enableWakeLock();
  }

  Future<void> _enableWakeLock() async {
    try {
      await WakelockPlus.enable();
      if (mounted) setState(() => _wakeLockActive = true);
    } catch (_) {
      // Safe fallback in headless tests / desktop
    }
  }

  Future<void> _disableWakeLock() async {
    try {
      await WakelockPlus.disable();
    } catch (_) {
      // Safe fallback
    }
  }

  @override
  void dispose() {
    _disableWakeLock();
    _voicePulseCtrl.dispose();
    _recapNotesCtrl.dispose();
    super.dispose();
  }

  void _goNext(Recipe recipe) {
    HapticFeedback.lightImpact();
    if (_currentIndex < recipe.steps.length - 1) {
      setState(() {
        _slideDirection = 1;
        _currentIndex++;
        _showVideoClip = false;
      });
    } else {
      HapticFeedback.heavyImpact();
      setState(() => _isComplete = true);
    }
  }

  void _goPrevious() {
    if (_currentIndex == 0) return;
    HapticFeedback.lightImpact();
    setState(() {
      _slideDirection = -1;
      _currentIndex--;
      _showVideoClip = false;
    });
  }

  void _handleVoiceCommand(String phrase, Recipe recipe) {
    final cmd = phrase.toLowerCase().trim();
    final app = AppStateScope.read(context);
    final step = recipe.steps[_currentIndex];

    setState(() => _lastVoiceFeedback = 'Heard "$phrase"');

    if (cmd.contains('next')) {
      _goNext(recipe);
    } else if (cmd.contains('back') || cmd.contains('previous')) {
      _goPrevious();
    } else if (cmd.contains('timer')) {
      final stepTimers = step.effectiveTimers;
      if (stepTimers.isNotEmpty) {
        final t = stepTimers.first;
        app.timerManager.startTimer(
          id: t.id,
          label: t.label,
          recipeTitle: recipe.title,
          stepNumber: step.stepNumber,
          durationSeconds: t.durationSeconds,
        );
      } else {
        app.timerManager.startTimer(
          id: 'voice_${DateTime.now().millisecondsSinceEpoch}',
          label: 'Quick 3m Timer',
          recipeTitle: recipe.title,
          stepNumber: step.stepNumber,
          durationSeconds: 180,
        );
      }
    } else if (cmd.contains('video') || cmd.contains('show')) {
      if (step.timestamp != null) {
        setState(() => _showVideoClip = !_showVideoClip);
      }
    }
  }

  Future<void> _pickPhoto() async {
    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
      );
      if (xfile != null && mounted) {
        setState(() => _photoPath = xfile.path);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Photo picker unavailable on this platform — saved tag instead.'),
          ),
        );
        setState(() => _photoPath = 'dish_snapshot_logged.jpg');
      }
    }
  }

  Future<void> _finishAndSaveRecap(Recipe recipe) async {
    final app = AppStateScope.read(context);
    await app.recordCookCompletion(
      recipeId: recipe.id,
      rating: _rating,
      notes: _recapNotesCtrl.text,
      photoPath: _photoPath,
    );
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final recipe = app.getRecipeById(widget.recipeId);
    final theme = Theme.of(context);

    if (recipe == null || recipe.steps.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('No cooking steps available')),
      );
    }

    if (_isComplete) {
      return _buildCompletionRecap(context, recipe, theme);
    }

    final step = recipe.steps[_currentIndex];
    final progress = (_currentIndex + 1) / recipe.steps.length;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Top bar: Close, Title, Wake-lock badge, Unit toggle, Hands-free toggle
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Exit Cook Mode',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          recipe.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Row(
                          children: [
                            Text(
                              'Step ${_currentIndex + 1} of ${recipe.steps.length}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (_wakeLockActive) ...[
                              const SizedBox(width: 8),
                              Icon(
                                Icons.wb_sunny_outlined,
                                size: 12,
                                color: theme.colorScheme.secondary,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                'Awake',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontSize: 11,
                                  color: theme.colorScheme.secondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  // Quick Grams / Scale Unit Toggle
                  IconButton.filledTonal(
                    tooltip: _useGrams
                        ? 'Showing grams (tap for cups & spoons)'
                        : 'Switch ingredient amounts to grams (g)',
                    style: IconButton.styleFrom(
                      backgroundColor: _useGrams
                          ? theme.colorScheme.primary.withValues(alpha: 0.16)
                          : null,
                      foregroundColor: _useGrams
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurface,
                    ),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      setState(() => _useGrams = !_useGrams);
                    },
                    icon: const Icon(Icons.scale_rounded, size: 19),
                  ),
                  const SizedBox(width: 4),
                  // Timer Sound Mute / Unmute Speaker Toggle (replaces old 'vol' button)
                  ListenableBuilder(
                    listenable: app.timerManager,
                    builder: (context, _) {
                      final isMuted = app.timerManager.isMuted;
                      return IconButton.filledTonal(
                        tooltip: isMuted
                            ? 'Unmute timer chime'
                            : 'Mute timer chime',
                        style: IconButton.styleFrom(
                          backgroundColor: isMuted
                              ? theme.colorScheme.surfaceContainerHighest
                              : theme.colorScheme.primary
                                  .withValues(alpha: 0.14),
                          foregroundColor: isMuted
                              ? theme.colorScheme.onSurface
                                  .withValues(alpha: 0.6)
                              : theme.colorScheme.primary,
                        ),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          app.timerManager.toggleMute();
                        },
                        icon: Icon(
                          isMuted
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          size: 20,
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 4),
                  // Hands-Free Voice / Tap Anywhere Toggle
                  IconButton.filledTonal(
                    tooltip: 'Toggle Hands-Free Voice & Tap-Anywhere Mode',
                    style: IconButton.styleFrom(
                      backgroundColor: _handsFreeMode
                          ? theme.colorScheme.primary
                          : null,
                      foregroundColor: _handsFreeMode
                          ? theme.colorScheme.onPrimary
                          : null,
                    ),
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      setState(() {
                        _handsFreeMode = !_handsFreeMode;
                        _lastVoiceFeedback = null;
                        if (_handsFreeMode) {
                          _voicePulseCtrl.repeat(reverse: true);
                        } else {
                          _voicePulseCtrl.stop();
                        }
                      });
                    },
                    icon: Icon(
                      _handsFreeMode ? Icons.mic_rounded : Icons.mic_none_rounded,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),

            // Animated Top Progress Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: progress),
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                builder: (context, animatedValue, _) {
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: animatedValue,
                      minHeight: 6,
                      backgroundColor: theme.colorScheme.surfaceContainerHighest,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        theme.colorScheme.primary,
                      ),
                    ),
                  );
                },
              ),
            ),

            // Focused Step Card with Smooth Horizontal Slide-and-Fade Transitions
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapUp: _handsFreeMode
                    ? (details) {
                        final width = MediaQuery.of(context).size.width;
                        if (details.globalPosition.dx < width * 0.28) {
                          _goPrevious();
                        } else {
                          _goNext(recipe);
                        }
                      }
                    : null,
                onHorizontalDragEnd: (details) {
                  final v = details.primaryVelocity ?? 0;
                  if (v < -300) {
                    _goNext(recipe);
                  } else if (v > 300) {
                    _goPrevious();
                  }
                },
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 320),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    final offsetTween = Tween<Offset>(
                      begin: Offset(0.18 * _slideDirection, 0),
                      end: Offset.zero,
                    );
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: offsetTween.animate(animation),
                        child: child,
                      ),
                    );
                  },
                  child: SingleChildScrollView(
                    key: ValueKey('${step.id}_$_useGrams'),
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Cozy Bento Step Card Surface
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(22),
                          decoration: AppTheme.bentoDecoration(
                            context,
                            radius: 28,
                            bottomDepth: 5,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.primary
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      'STEP ${step.stepNumber}',
                                      style: TextStyle(
                                        color: theme.colorScheme.primary,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                        letterSpacing: 0.9,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  if (_scale != 1.0)
                                    Text(
                                      '${formatCompactNumber(_scale)}x scaled',
                                      style: theme.textTheme.labelMedium,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                step.title,
                                style: theme.textTheme.headlineMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 16),

                              // Large High-Contrast Step Typography with Dynamic Bolded Amounts
                              InlineStepText(
                                instruction: step.instruction,
                                scale: _scale,
                                useGrams: _useGrams,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w500,
                                  height: 1.52,
                                ),
                              ),

                              if (step.chefTip != null &&
                                  step.chefTip!.isNotEmpty) ...[
                                const SizedBox(height: 18),
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surfaceContainerHighest
                                        .withValues(alpha: 0.7),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Icon(
                                        Icons.tips_and_updates_outlined,
                                        size: 18,
                                        color: theme.colorScheme.primary,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          step.chefTip!,
                                          style: theme.textTheme.bodySmall?.copyWith(
                                            color: theme.colorScheme.onSurface
                                                .withValues(alpha: 0.85),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              // Smart Auto-Timers Row (One-Tap Start Timer)
                              if (step.effectiveTimers.isNotEmpty) ...[
                                const SizedBox(height: 20),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 10,
                                  children: [
                                    for (final t in step.effectiveTimers)
                                      _AutoTimerActionButton(
                                        config: t,
                                        recipeTitle: recipe.title,
                                        stepNumber: step.stepNumber,
                                      ),
                                  ],
                                ),
                              ],

                              // "Show Me How" Timestamped Video Clip Toggle
                              if (step.timestamp != null) ...[
                                const SizedBox(height: 18),
                                InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(
                                      () => _showVideoClip = !_showVideoClip,
                                    );
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 11,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _showVideoClip
                                          ? theme.colorScheme.primary
                                              .withValues(alpha: 0.12)
                                          : theme.colorScheme
                                              .surfaceContainerHighest
                                              .withValues(alpha: 0.55),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: _showVideoClip
                                            ? theme.colorScheme.primary
                                            : theme.colorScheme.outlineVariant,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          _showVideoClip
                                              ? Icons.videocam_rounded
                                              : Icons.play_circle_fill_rounded,
                                          color: theme.colorScheme.primary,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                _showVideoClip
                                                    ? 'Hide Video Clip'
                                                    : 'Show Me How (Loop Clip)',
                                                style: theme.textTheme.labelLarge,
                                              ),
                                              Text(
                                                'Clip ${step.timestamp!.formattedRange} • ${recipe.sourceType.shortBadge}',
                                                style: theme.textTheme.bodySmall,
                                              ),
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          _showVideoClip
                                              ? Icons.expand_less_rounded
                                              : Icons.expand_more_rounded,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                AnimatedCrossFade(
                                  firstChild: const SizedBox.shrink(),
                                  secondChild: Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: VideoClipPlayer(
                                      recipe: recipe,
                                      clip: step.timestamp!,
                                    ),
                                  ),
                                  crossFadeState: _showVideoClip
                                      ? CrossFadeState.showSecond
                                      : CrossFadeState.showFirst,
                                  duration: const Duration(milliseconds: 280),
                                ),
                              ],
                            ],
                          ),
                        ),

                        // Optional Hands-Free Voice & Tap-Anywhere Bar
                        if (_handsFreeMode) ...[
                          const SizedBox(height: 14),
                          _HandsFreeVoiceDock(
                            pulse: _voicePulseCtrl,
                            lastHeard: _lastVoiceFeedback,
                            onVoiceTrigger: (cmd) =>
                                _handleVoiceCommand(cmd, recipe),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Persistent Floating Multi-Timer Pill Bar
            FloatingTimerBar(timerManager: app.timerManager),

            // Bottom Previous / Next Step Controls
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
              child: Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: OutlinedButton.icon(
                      onPressed: _currentIndex > 0 ? _goPrevious : null,
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: const Text('Previous'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 6,
                    child: FilledButton.icon(
                      onPressed: () => _goNext(recipe),
                      icon: Icon(
                        _currentIndex == recipe.steps.length - 1
                            ? Icons.check_circle_rounded
                            : Icons.arrow_forward_rounded,
                        size: 20,
                      ),
                      label: Text(
                        _currentIndex == recipe.steps.length - 1
                            ? 'Finish Dish'
                            : 'Next Step',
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

  /// Celebratory Completion Recap ("Dish Complete!") with animated Canvas
  /// confetti, cheering Miso pot mascot, cute interactive rating stickers,
  /// cooking notes, and optional photo log.
  Widget _buildCompletionRecap(
    BuildContext context,
    Recipe recipe,
    ThemeData theme,
  ) {
    final isDark = theme.brightness == Brightness.dark;
    const stickers = <(int rating, String emoji, String label)>[
      (1, '🧂', 'Needs Salt'),
      (2, '🥄', 'Okay-ish'),
      (3, '😋', 'Tasty!'),
      (4, '🌟', 'So Good!'),
      (5, '👨‍🍳', "Chef's Kiss!"),
    ];

    final activeSticker = stickers.firstWhere(
      (s) => s.$1 == _rating,
      orElse: () => stickers.last,
    );

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => setState(() => _isComplete = false),
        ),
        title: const Text('Cook Complete 🎉'),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Animated Canvas Confetti Shower
          const ConfettiCelebration(),

          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 32),
              child: Column(
                children: [
                  // Happy Cheering Mascot Badge
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0.65, end: 1.0),
                    duration: const Duration(milliseconds: 520),
                    curve: Curves.elasticOut,
                    builder: (context, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppTheme.butter,
                          width: 3,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.butter.withValues(alpha: 0.35),
                            blurRadius: 24,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: const KawaiiPotMascot(
                        size: 122,
                        mood: MascotMood.cheering,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.matcha.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${recipe.coverEmoji}  YUM! YOU DID IT!',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: AppTheme.matchaDeep,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Dish Complete!',
                    style: theme.textTheme.displaySmall?.copyWith(fontSize: 32),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'You finished ${recipe.title}. Pick a cute rating sticker and jot down any cozy kitchen notes.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.74),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),

                  // Cute Interactive Recipe Rating Stickers
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: AppTheme.bentoDecoration(
                      context,
                      radius: 24,
                      bottomDepth: 4,
                    ),
                    child: Column(
                      children: [
                        Text(
                          '${activeSticker.$2} ${activeSticker.$3} ($_rating/5 ★)',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final (star, emoji, label) in stickers)
                              BouncyTap(
                                pressedScale: 0.9,
                                onTap: () => setState(() => _rating = star),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 240),
                                  curve: Curves.easeOutBack,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _rating == star
                                        ? AppTheme.butter.withValues(
                                            alpha: isDark ? 0.3 : 0.55,
                                          )
                                        : theme
                                            .colorScheme.surfaceContainerHighest
                                            .withValues(alpha: 0.55),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: _rating == star
                                          ? AppTheme.butterDeep
                                          : theme.colorScheme.outlineVariant,
                                      width: _rating == star ? 2 : 1.2,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        emoji,
                                        style: TextStyle(
                                          fontSize: _rating == star ? 24 : 20,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        label,
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                          fontSize: 10.5,
                                          fontWeight: _rating == star
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: _rating == star
                                              ? (isDark
                                                  ? AppTheme.butter
                                                  : AppTheme.butterInk)
                                              : null,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Cooking Notes Input
                  TextField(
                    controller: _recapNotesCtrl,
                    minLines: 3,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'Cooking Notes (optional)',
                      hintText:
                          'e.g., Added extra chili flakes — baked 1 min less…',
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Optional Photo Log Card
                  BouncyTap(
                    onTap: _pickPhoto,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: AppTheme.bentoDecoration(
                        context,
                        borderColor: _photoPath != null ? AppTheme.matcha : null,
                        radius: 20,
                        bottomDepth: 3,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _photoPath != null
                                ? Icons.check_circle_rounded
                                : Icons.add_a_photo_outlined,
                            color: _photoPath != null
                                ? AppTheme.matcha
                                : theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _photoPath != null
                                  ? 'Photo attached to Cook Log 📸'
                                  : 'Add Dish Photo to Cook Log (optional)',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontSize: 14,
                              ),
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  SizedBox(
                    width: double.infinity,
                    child: BouncyTap(
                      onTap: () => _finishAndSaveRecap(recipe),
                      child: FilledButton.icon(
                        onPressed: () => _finishAndSaveRecap(recipe),
                        icon: const Icon(Icons.done_all_rounded),
                        label: const Text('Save Recap & Return'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AutoTimerActionButton extends StatelessWidget {
  final StepTimerConfig config;
  final String recipeTitle;
  final int stepNumber;

  const _AutoTimerActionButton({
    required this.config,
    required this.recipeTitle,
    required this.stepNumber,
  });

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: app.timerManager,
      builder: (context, _) {
        final active = app.timerManager.findById(config.id);
        final isRunning = active != null && active.isRunning;

        return FilledButton.tonalIcon(
          style: FilledButton.styleFrom(
            backgroundColor: isRunning
                ? theme.colorScheme.secondary.withValues(alpha: 0.16)
                : theme.colorScheme.primary.withValues(alpha: 0.12),
            foregroundColor: isRunning
                ? theme.colorScheme.secondary
                : theme.colorScheme.primary,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: () {
            if (active != null && !active.isFinished) {
              app.timerManager.togglePause(config.id);
            } else {
              app.timerManager.startTimer(
                id: config.id,
                label: config.label,
                recipeTitle: recipeTitle,
                stepNumber: stepNumber,
                durationSeconds: config.durationSeconds,
              );
            }
          },
          icon: Icon(
            isRunning ? Icons.pause_circle_outline_rounded : Icons.timer_rounded,
            size: 19,
          ),
          label: Text(
            active != null
                ? '${config.label} • ${active.formattedRemaining}'
                : 'Start Timer • ${config.label} (${config.formattedDuration})',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        );
      },
    );
  }
}

class _HandsFreeVoiceDock extends StatelessWidget {
  final Animation<double> pulse;
  final String? lastHeard;
  final void Function(String command) onVoiceTrigger;

  const _HandsFreeVoiceDock({
    required this.pulse,
    required this.lastHeard,
    required this.onVoiceTrigger,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnimatedBuilder(
                animation: pulse,
                builder: (_, __) => Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.colorScheme.primary
                        .withValues(alpha: 0.4 + 0.6 * pulse.value),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  lastHeard ??
                      'Hands-Free Active • Tap right for Next, left for Back, or speak:',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final cmd in ['Next', 'Back', 'Start timer', 'Show video'])
                ActionChip(
                  avatar: const Icon(Icons.record_voice_over_rounded, size: 14),
                  label: Text('"$cmd"', style: const TextStyle(fontSize: 12)),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onVoiceTrigger(cmd),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
