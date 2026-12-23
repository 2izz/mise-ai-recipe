import 'package:flutter/material.dart';

/// Non-web stub for [WebVideoClip]; falls back cleanly in VM tests and native builds.
class WebVideoClip extends StatelessWidget {
  final String streamUrl;
  final int startSeconds;
  final int endSeconds;
  final bool isPlaying;
  final bool isMuted;
  final VoidCallback? onReady;
  final VoidCallback? onError;
  final ValueChanged<double>? onTimeUpdate;

  const WebVideoClip({
    super.key,
    required this.streamUrl,
    required this.startSeconds,
    required this.endSeconds,
    required this.isPlaying,
    required this.isMuted,
    this.onReady,
    this.onError,
    this.onTimeUpdate,
  });

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}

bool get isWebVideoClipSupported => false;
