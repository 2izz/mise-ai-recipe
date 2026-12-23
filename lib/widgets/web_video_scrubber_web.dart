import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

bool get isWebVideoScrubberSupported => true;

int _scrubberViewCounter = 0;

/// Controller enabling direct frame seeking and optional HTML5 `<canvas>` frame
/// capture on the underlying `<video>` element.
class WebVideoScrubberController {
  web.HTMLVideoElement? _video;
  double _currentSeconds = 0;

  double get currentSeconds => _video?.currentTime ?? _currentSeconds;

  void _attach(web.HTMLVideoElement video) {
    _video = video;
  }

  void _detach(web.HTMLVideoElement video) {
    if (_video == video) {
      _video = null;
    }
  }

  void seekTo(double seconds) {
    _currentSeconds = seconds;
    final v = _video;
    if (v == null) return;
    try {
      final dur = v.duration;
      final clamped = (dur.isFinite && dur > 0)
          ? seconds.clamp(0.0, (dur - 0.05).clamp(0.0, dur))
          : seconds.clamp(0.0, 36000.0);
      v.currentTime = clamped;
    } catch (_) {}
  }

  /// Captures the currently displayed video frame onto an offscreen `<canvas>`
  /// as a compressed `data:image/jpeg;base64,...` URL (returns `null` if the
  /// video is not ready or CORS blocks canvas readback).
  String? captureFrameDataUrl({int maxWidth = 720}) {
    final v = _video;
    if (v == null || v.videoWidth <= 0 || v.videoHeight <= 0) return null;
    try {
      final vw = v.videoWidth;
      final vh = v.videoHeight;
      final scale = vw > maxWidth ? maxWidth / vw : 1.0;
      final targetW = (vw * scale).round().clamp(1, maxWidth);
      final targetH = (vh * scale).round().clamp(1, 1440);

      final canvas = web.HTMLCanvasElement()
        ..width = targetW
        ..height = targetH;
      final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
      if (ctx == null) return null;
      ctx.drawImage(v, 0, 0, targetW.toDouble(), targetH.toDouble());
      final dataUrl = canvas.toDataURL('image/jpeg', 0.85.toJS);
      if (dataUrl.startsWith('data:image/')) {
        return dataUrl;
      }
    } catch (_) {
      // Fallback to server-side GET /video-frame when CORS prevents canvas readback
    }
    return null;
  }
}

/// Interactive HTML5 `<video>` element tailored for smooth frame-by-frame
/// thumbnail scrubbing inside the "Choose Thumbnail from Video" modal.
class WebVideoScrubber extends StatefulWidget {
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
  State<WebVideoScrubber> createState() => _WebVideoScrubberState();
}

class _WebVideoScrubberState extends State<WebVideoScrubber> {
  late final String _viewType;
  web.HTMLVideoElement? _video;
  JSFunction? _loadedMetaCb;
  JSFunction? _timeUpdateCb;
  JSFunction? _errorCb;

  @override
  void initState() {
    super.initState();
    _viewType = 'mise-video-scrubber-${_scrubberViewCounter++}';

    final video = web.HTMLVideoElement()
      ..src = widget.streamUrl
      ..crossOrigin = 'anonymous'
      ..muted = true
      ..defaultMuted = true
      ..playsInline = true
      ..preload = 'auto'
      ..controls = false;
    video.setAttribute('playsinline', 'true');
    video.setAttribute('webkit-playsinline', 'true');
    video.style
      ..width = '100%'
      ..height = '100%'
      ..objectFit = 'cover'
      ..backgroundColor = '#141518'
      ..pointerEvents = 'none';

    _loadedMetaCb = ((web.Event _) {
      final v = _video;
      if (v == null) return;
      final dur = v.duration;
      if (dur.isFinite && dur > 0) {
        widget.onDurationLoaded?.call(dur);
      }
      widget.controller.seekTo(widget.initialSeconds);
      widget.onReady?.call();
      if (widget.isPlaying) {
        _safePlay();
      }
    }).toJS;

    _timeUpdateCb = ((web.Event _) {
      final v = _video;
      if (v == null) return;
      widget.onTimeUpdate?.call(v.currentTime);
    }).toJS;

    _errorCb = ((web.Event _) {
      widget.onError?.call();
    }).toJS;

    video.addEventListener('loadedmetadata', _loadedMetaCb!);
    video.addEventListener('timeupdate', _timeUpdateCb!);
    video.addEventListener('error', _errorCb!);

    _video = video;
    widget.controller._attach(video);

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) => video,
    );
  }

  void _safePlay() {
    final v = _video;
    if (v == null) return;
    try {
      v.play().toDart.catchError((Object _) => null);
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant WebVideoScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    final v = _video;
    if (v == null) return;

    if (oldWidget.streamUrl != widget.streamUrl) {
      v.src = widget.streamUrl;
      v.load();
    }

    if (oldWidget.isPlaying != widget.isPlaying) {
      if (widget.isPlaying) {
        _safePlay();
      } else {
        v.pause();
      }
    }
  }

  @override
  void dispose() {
    final v = _video;
    if (v != null) {
      widget.controller._detach(v);
      try {
        v.pause();
        if (_loadedMetaCb != null) {
          v.removeEventListener('loadedmetadata', _loadedMetaCb!);
        }
        if (_timeUpdateCb != null) {
          v.removeEventListener('timeupdate', _timeUpdateCb!);
        }
        if (_errorCb != null) {
          v.removeEventListener('error', _errorCb!);
        }
        v.removeAttribute('src');
        v.load();
      } catch (_) {}
    }
    _video = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(viewType: _viewType);
  }
}
