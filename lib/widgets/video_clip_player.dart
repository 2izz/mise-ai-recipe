import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/recipe.dart';
import 'recipe_cover_art.dart';

/// Interactive "Show Me How" looping timestamped video clip player for Cook Mode.
/// Continuously loops the exact [clip] start-to-end window with an animated
/// playhead, visual technique cue overlay, and optional external deep-link jump.
class VideoClipPlayer extends StatefulWidget {
  final Recipe recipe;
  final VideoTimestampClip clip;

  const VideoClipPlayer({
    super.key,
    required this.recipe,
    required this.clip,
  });

  @override
  State<VideoClipPlayer> createState() => _VideoClipPlayerState();
}

class _VideoClipPlayerState extends State<VideoClipPlayer>
    with SingleTickerProviderStateMixin {
  late AnimationController _loopController;
  bool _isPlaying = true;
  bool _isMuted = true;

  @override
  void initState() {
    super.initState();
    _loopController = AnimationController(
      vsync: this,
      duration: Duration(seconds: widget.clip.durationSeconds.clamp(4, 20)),
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant VideoClipPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clip.startSeconds != widget.clip.startSeconds ||
        oldWidget.clip.endSeconds != widget.clip.endSeconds) {
      _loopController.duration =
          Duration(seconds: widget.clip.durationSeconds.clamp(4, 20));
      if (_isPlaying) {
        _loopController.repeat();
      } else {
        _loopController.value = 0;
      }
    }
  }

  @override
  void dispose() {
    _loopController.dispose();
    super.dispose();
  }

  void _togglePlay() {
    setState(() {
      _isPlaying = !_isPlaying;
      if (_isPlaying) {
        _loopController.repeat();
      } else {
        _loopController.stop();
      }
    });
  }

  Future<void> _openOriginalAtTimestamp() async {
    final raw = widget.recipe.sourceUrl;
    if (raw == null || raw.isEmpty) return;
    var target = raw;
    if (widget.recipe.sourceType == RecipeSourceType.youtube &&
        !target.contains('t=')) {
      final sep = target.contains('?') ? '&' : '?';
      target = '$target${sep}t=${widget.clip.startSeconds}s';
    }
    final uri = Uri.tryParse(target);
    if (uri != null) {
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        // Ignore if no browser available in test environment
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        height: 196,
        decoration: BoxDecoration(
          color: const Color(0xFF141518),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Animated subtle Ken Burns motion over cover frame to simulate active loop clip
            AnimatedBuilder(
              animation: _loopController,
              builder: (context, child) {
                final zoom = 1.0 + (0.07 * _loopController.value);
                return Transform.scale(scale: zoom, child: child);
              },
              child: RecipeCoverArt(
                recipe: widget.recipe,
                emojiSize: 54,
                showDarkScrim: true,
              ),
            ),

            // Top badges: Platform + Looping Timestamp Range
            Positioned(
              left: 12,
              right: 12,
              top: 10,
              child: Row(
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.loop_rounded,
                            size: 13,
                            color: Color(0xFFFF7243),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              'LOOP ${widget.clip.formattedRange}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.3,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (widget.recipe.sourceUrl != null)
                    InkWell(
                      onTap: _openOriginalAtTimestamp,
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding:
                            const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.recipe.sourceType.shortBadge,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.open_in_new_rounded,
                              size: 12,
                              color: Colors.white70,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // Center Play/Pause tap surface
            Center(
              child: GestureDetector(
                onTap: _togglePlay,
                child: AnimatedOpacity(
                  opacity: _isPlaying ? 0.82 : 1.0,
                  duration: const Duration(milliseconds: 200),
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white30),
                    ),
                    child: Icon(
                      _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                ),
              ),
            ),

            // Bottom visual cue caption + animated timestamp scrubber
            Positioned(
              left: 12,
              right: 12,
              bottom: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.clip.caption,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Visual cue: ${widget.clip.visualCue}',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11.5,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  AnimatedBuilder(
                    animation: _loopController,
                    builder: (context, _) {
                      final currentSec = widget.clip.startSeconds +
                          (_loopController.value * widget.clip.durationSeconds)
                              .floor();
                      return Row(
                        children: [
                          Text(
                            formatTimestamp(currentSec),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: _loopController.value,
                                minHeight: 4,
                                backgroundColor: Colors.white24,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  theme.colorScheme.primary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatTimestamp(widget.clip.endSeconds),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: () => setState(() => _isMuted = !_isMuted),
                            child: Icon(
                              _isMuted
                                  ? Icons.volume_off_rounded
                                  : Icons.volume_up_rounded,
                              size: 16,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      );
                    },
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
