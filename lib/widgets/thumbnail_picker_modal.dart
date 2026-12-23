import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../models/recipe.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'recipe_cover_art.dart';
import 'web_video_scrubber.dart';

/// Opens the "Choose Thumbnail from Video" modal sheet (with timeline scrubber,
/// quick preset chips, server-side `/video-frame` capture, and "Upload Photo"
/// fallback) and returns the newly saved cover image URL/data-URL if changed.
Future<String?> showThumbnailPickerModal(
  BuildContext context, {
  required Recipe recipe,
  bool persistImmediately = true,
  http.Client? httpClient,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ThumbnailPickerSheet(
      recipe: recipe,
      persistImmediately: persistImmediately,
      httpClient: httpClient,
    ),
  );
}

class _ThumbnailPickerSheet extends StatefulWidget {
  final Recipe recipe;
  final bool persistImmediately;
  final http.Client? httpClient;

  const _ThumbnailPickerSheet({
    required this.recipe,
    required this.persistImmediately,
    this.httpClient,
  });

  @override
  State<_ThumbnailPickerSheet> createState() => _ThumbnailPickerSheetState();
}

class _ThumbnailPickerSheetState extends State<_ThumbnailPickerSheet> {
  final WebVideoScrubberController _scrubberCtrl = WebVideoScrubberController();

  late double _durationSeconds;
  late double _currentSeconds;
  bool _isPlaying = false;
  bool _videoReady = false;
  bool _videoErrored = false;
  bool _isCapturing = false;
  String? _statusMessage;

  bool get _hasSourceVideo {
    final url = widget.recipe.sourceUrl?.trim();
    return url != null &&
        url.isNotEmpty &&
        (url.startsWith('http') || url.startsWith('mise-upload://'));
  }

  double get _finishedDishSeconds {
    final hero = widget.recipe.heroThumbnailSeconds;
    if (hero != null && hero > 0 && hero <= _durationSeconds) {
      return hero;
    }
    return (_durationSeconds * 0.85).clamp(0.0, _durationSeconds);
  }

  @override
  void initState() {
    super.initState();
    // Estimate initial duration from step timestamps until video metadata loads
    var maxStepEnd = 0;
    for (final step in widget.recipe.steps) {
      final end = step.timestamp?.endSeconds ?? 0;
      if (end > maxStepEnd) maxStepEnd = end;
    }
    final hero = widget.recipe.heroThumbnailSeconds ?? 0;
    _durationSeconds = [
      maxStepEnd.toDouble(),
      hero > 0 ? hero + 5.0 : 0.0,
      45.0,
    ].reduce((a, b) => a > b ? a : b);
    _currentSeconds = _finishedDishSeconds;
  }

  String? _resolveBackendBase(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppStateScope>();
    final raw = (scope?.notifier?.backendUrl ?? '').trim();
    if (raw.isEmpty) return null;
    return raw.replaceAll(RegExp(r'/+$'), '');
  }

  void _seekTo(double seconds) {
    final clamped = seconds.clamp(0.0, _durationSeconds);
    setState(() {
      _currentSeconds = clamped;
      _statusMessage = null;
    });
    _scrubberCtrl.seekTo(clamped);
  }

  void _selectPercentPreset(double fraction) {
    HapticFeedback.selectionClick();
    _seekTo(_durationSeconds * fraction);
  }

  Future<void> _saveCoverAndClose(
    String newCoverUrl, {
    double? heroSeconds,
  }) async {
    if (widget.persistImmediately) {
      final app = AppStateScope.read(context);
      final latest = app.getRecipeById(widget.recipe.id) ?? widget.recipe;
      await app.addOrUpdateRecipe(
        latest.copyWith(
          coverImageUrl: newCoverUrl,
          heroThumbnailSeconds: heroSeconds ?? latest.heroThumbnailSeconds,
        ),
      );
    }
    HapticFeedback.mediumImpact();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Recipe cover thumbnail updated! 📸'),
      ),
    );
    Navigator.of(context).pop(newCoverUrl);
  }

  Future<void> _captureSelectedFrame() async {
    if (_isCapturing) return;
    setState(() {
      _isCapturing = true;
      _statusMessage = 'Capturing crisp frame at ${formatTimestamp(_currentSeconds.round())}…';
    });

    final sourceUrl = widget.recipe.sourceUrl?.trim();
    final backendBase = _resolveBackendBase(context);
    String? capturedDataUrl;

    // 1. Primary path: server-side GET /video-frame?url=...&t=...&format=data_url
    //    Guarantees crisp JPEG with zero CORS canvas issues on iOS Safari & Chrome.
    if (sourceUrl != null && sourceUrl.isNotEmpty && backendBase != null) {
      final client = widget.httpClient ?? http.Client();
      try {
        final uri = Uri.parse(
          '$backendBase/video-frame'
          '?url=${Uri.encodeQueryComponent(sourceUrl)}'
          '&t=${_currentSeconds.toStringAsFixed(2)}'
          '&format=data_url',
        );
        final resp = await client.get(uri).timeout(const Duration(seconds: 25));
        if (resp.statusCode == 200) {
          final parsed = jsonDecode(resp.body) as Map<String, dynamic>;
          final url = parsed['dataUrl']?.toString();
          if (url != null && url.startsWith('data:image/')) {
            capturedDataUrl = url;
          }
        }
      } catch (_) {
        // Fall through to HTML5 canvas capture fallback
      } finally {
        if (widget.httpClient == null) {
          client.close();
        }
      }
    }

    // 2. Fallback: direct HTML5 <canvas> frame capture from <video>
    capturedDataUrl ??= _scrubberCtrl.captureFrameDataUrl(maxWidth: 720);

    if (!mounted) return;

    if (capturedDataUrl != null) {
      await _saveCoverAndClose(
        capturedDataUrl,
        heroSeconds: _currentSeconds,
      );
    } else {
      setState(() {
        _isCapturing = false;
        _statusMessage =
            'Could not capture frame from server right now — try Upload Photo below or retry.';
      });
    }
  }

  Future<void> _uploadCustomPhoto() async {
    if (_isCapturing) return;
    setState(() {
      _isCapturing = true;
      _statusMessage = 'Opening photo library…';
    });

    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 900,
        imageQuality: 80,
      );
      if (xfile == null) {
        if (mounted) {
          setState(() {
            _isCapturing = false;
            _statusMessage = null;
          });
        }
        return;
      }
      final bytes = await xfile.readAsBytes();
      if (bytes.isEmpty) {
        if (mounted) {
          setState(() {
            _isCapturing = false;
            _statusMessage = 'Selected photo was empty.';
          });
        }
        return;
      }
      final lowerName = xfile.name.toLowerCase();
      final mime = lowerName.endsWith('.png')
          ? 'image/png'
          : lowerName.endsWith('.webp')
              ? 'image/webp'
              : 'image/jpeg';
      final dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
      if (!mounted) return;
      await _saveCoverAndClose(dataUrl);
    } catch (_) {
      if (mounted) {
        setState(() {
          _isCapturing = false;
          _statusMessage = 'Photo picker unavailable on this platform.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final backendBase = _resolveBackendBase(context);
    final streamUrl = (_hasSourceVideo && backendBase != null)
        ? '$backendBase/video-stream?url=${Uri.encodeQueryComponent(widget.recipe.sourceUrl!.trim())}'
        : null;
    final showLiveVideo =
        isWebVideoScrubberSupported && streamUrl != null && !_videoErrored;

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(
          color: isDark ? AppTheme.mochaBorder : AppTheme.toastedBorder,
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 42,
                height: 4.5,
                decoration: BoxDecoration(
                  color: theme.colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Modal Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.photo_camera_rounded,
                    color: theme.colorScheme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _hasSourceVideo
                            ? 'Choose Thumbnail from Video'
                            : 'Change Cover Photo',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        _hasSourceVideo
                            ? 'Scrub to your favorite finished-dish frame'
                            : 'Upload a tasty photo from your gallery',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Preview Surface (HTML5 Video Scrubber or Current Cover Art)
            ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Container(
                height: 230,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: const Color(0xFF141518),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!_videoReady || !showLiveVideo)
                      RecipeCoverArt(
                        recipe: widget.recipe,
                        emojiSize: 56,
                        showDarkScrim: true,
                      ),
                    if (showLiveVideo)
                      Positioned.fill(
                        child: WebVideoScrubber(
                          streamUrl: streamUrl,
                          initialSeconds: _currentSeconds,
                          isPlaying: _isPlaying,
                          controller: _scrubberCtrl,
                          onDurationLoaded: (dur) {
                            if (!mounted) return;
                            setState(() {
                              _durationSeconds = dur.clamp(1.0, 36000.0);
                              final hero = widget.recipe.heroThumbnailSeconds;
                              _currentSeconds =
                                  (hero != null && hero > 0 && hero <= dur)
                                      ? hero
                                      : (dur * 0.85).clamp(0.0, dur);
                            });
                            _scrubberCtrl.seekTo(_currentSeconds);
                          },
                          onTimeUpdate: (sec) {
                            if (mounted && _isPlaying) {
                              setState(() {
                                _currentSeconds =
                                    sec.clamp(0.0, _durationSeconds);
                              });
                            }
                          },
                          onReady: () {
                            if (mounted && !_videoReady) {
                              setState(() => _videoReady = true);
                            }
                          },
                          onError: () {
                            if (mounted && !_videoErrored) {
                              setState(() {
                                _videoErrored = true;
                                _videoReady = false;
                              });
                            }
                          },
                        ),
                      ),
                    // Top timestamp badge
                    if (_hasSourceVideo)
                      Positioned(
                        left: 12,
                        top: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.68),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _videoReady
                                    ? Icons.videocam_rounded
                                    : Icons.movie_outlined,
                                size: 13,
                                color: _videoReady
                                    ? const Color(0xFF6BCB77)
                                    : AppTheme.butter,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '${formatTimestamp(_currentSeconds.round())} / ${formatTimestamp(_durationSeconds.round())}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    // Center Play/Pause toggle for video scrubbing
                    if (_hasSourceVideo)
                      Center(
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _isPlaying = !_isPlaying);
                          },
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white30),
                            ),
                            child: Icon(
                              _isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // Timeline Scrubber Slider & Quick Presets (for video recipes)
            if (_hasSourceVideo) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(
                    formatTimestamp(_currentSeconds.round()),
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Expanded(
                    child: Slider(
                      value: _currentSeconds.clamp(0.0, _durationSeconds),
                      min: 0.0,
                      max: _durationSeconds > 0 ? _durationSeconds : 1.0,
                      onChanged: (val) {
                        if (_isPlaying) {
                          setState(() => _isPlaying = false);
                        }
                        _seekTo(val);
                      },
                    ),
                  ),
                  Text(
                    formatTimestamp(_durationSeconds.round()),
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),

              // Quick Preset Buttons: 25%, 50%, 75%, 90%, Finished Dish
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _PresetChip(
                    label: '25%',
                    onTap: () => _selectPercentPreset(0.25),
                  ),
                  _PresetChip(
                    label: '50%',
                    onTap: () => _selectPercentPreset(0.50),
                  ),
                  _PresetChip(
                    label: '75%',
                    onTap: () => _selectPercentPreset(0.75),
                  ),
                  _PresetChip(
                    label: '90%',
                    onTap: () => _selectPercentPreset(0.90),
                  ),
                  _PresetChip(
                    label: 'Finished Dish',
                    highlighted: true,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _seekTo(_finishedDishSeconds);
                    },
                  ),
                ],
              ),
            ],

            if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                _statusMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],

            const SizedBox(height: 18),

            // Action Buttons: "Use This Frame" + "Upload Photo"
            if (_hasSourceVideo) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isCapturing ? null : _captureSelectedFrame,
                  icon: _isCapturing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_circle_rounded, size: 20),
                  label: Text(
                    _isCapturing ? 'Capturing Frame…' : 'Use This Frame',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _isCapturing ? null : _uploadCustomPhoto,
                  icon: const Icon(Icons.upload_rounded, size: 19),
                  label: const Text('Upload Photo Instead'),
                ),
              ),
            ] else
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isCapturing ? null : _uploadCustomPhoto,
                  icon: const Icon(Icons.upload_rounded, size: 20),
                  label: const Text('Upload Photo'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  final String label;
  final bool highlighted;
  final VoidCallback onTap;

  const _PresetChip({
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: highlighted
              ? theme.colorScheme.primary.withValues(alpha: 0.14)
              : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: highlighted
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: highlighted
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}
