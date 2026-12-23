import 'package:flutter/material.dart';

bool get isWebVideoScrubberSupported => false;

/// Non-web stub controller for [WebVideoScrubber].
class WebVideoScrubberController {
  double _currentSeconds = 0;

  double get currentSeconds => _currentSeconds;

  void seekTo(double seconds) {
    _currentSeconds = seconds;
  }

  String? captureFrameDataUrl({int maxWidth = 720}) => null;
}

/// Non-web stub widget for [WebVideoScrubber].
class WebVideoScrubber extends StatelessWidget {
  final String streamUrl;
  final double initialSeconds;
  final bool isPlaying;
  final WebVideoScrubberController controller;
  final ValueChanged<double>? onDurationLoaded;
  final ValueChanged<double>? onTimeUpdate;
  final VoidCallback? onReady;
  final VoidCallback? onError;

  const WebVideoScrubber({
    super.key,
    required this.streamUrl,
    required this.initialSeconds,
    required this.isPlaying,
    required this.controller,
    this.onDurationLoaded,
    this.onTimeUpdate,
    this.onReady,
    this.onError,
  });

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}
