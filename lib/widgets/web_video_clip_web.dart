import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

bool get isWebVideoClipSupported => true;

int _videoViewCounter = 0;

/// Real muted `playsinline` HTML5 `<video>` element that streams from the
/// backend's HTTP Range endpoint (`/video-stream?url=...`), seeks to
/// [startSeconds], and loops strictly until [endSeconds].
class WebVideoClip extends StatefulWidget {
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
  State<WebVideoClip> createState() => _WebVideoClipState();
}

class _WebVideoClipState extends State<WebVideoClip> {
  late final String _viewType;
  web.HTMLVideoElement? _video;
  JSFunction? _loadedMetaCb;
  JSFunction? _timeUpdateCb;
  JSFunction? _endedCb;
  JSFunction? _errorCb;
  bool _hasMetadata = false;

  @override
  void initState() {
    super.initState();
    _viewType = 'mise-video-clip-${_videoViewCounter++}';

    final video = web.HTMLVideoElement()
      ..src = widget.streamUrl
      ..muted = widget.isMuted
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
      _hasMetadata = true;
      _seekToStart();
      widget.onReady?.call();
      if (widget.isPlaying) {
        _safePlay();
      }
    }).toJS;

    _timeUpdateCb = ((web.Event _) {
      final v = _video;
      if (v == null) return;
      final current = v.currentTime;
      final start = widget.startSeconds.toDouble();
      final end = widget.endSeconds > widget.startSeconds
          ? widget.endSeconds.toDouble()
          : start + 8.0;

      if (current >= end || current < start - 0.5) {
        try {
          v.currentTime = start;
        } catch (_) {}
        widget.onTimeUpdate?.call(start);
      } else {
        widget.onTimeUpdate?.call(current);
      }
    }).toJS;

    _endedCb = ((web.Event _) {
      _seekToStart();
      if (widget.isPlaying) {
        _safePlay();
      }
    }).toJS;

    _errorCb = ((web.Event _) {
      widget.onError?.call();
    }).toJS;

    video.addEventListener('loadedmetadata', _loadedMetaCb!);
    video.addEventListener('timeupdate', _timeUpdateCb!);
    video.addEventListener('ended', _endedCb!);
    video.addEventListener('error', _errorCb!);

    _video = video;

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) => video,
    );
  }

  void _seekToStart() {
    final v = _video;
    if (v == null) return;
    final target = widget.startSeconds.toDouble();
    final dur = v.duration;
    if (dur.isFinite && dur > 0 && target >= dur) {
      try {
        v.currentTime = 0;
      } catch (_) {}
      return;
    }
    try {
      v.currentTime = target;
    } catch (_) {}
  }

  void _safePlay() {
    final v = _video;
    if (v == null) return;
    try {
      v.play().toDart.catchError((Object _) => null);
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant WebVideoClip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final v = _video;
    if (v == null) return;

    if (oldWidget.streamUrl != widget.streamUrl) {
      _hasMetadata = false;
      v.src = widget.streamUrl;
      v.load();
    } else if (oldWidget.startSeconds != widget.startSeconds ||
        oldWidget.endSeconds != widget.endSeconds) {
      if (_hasMetadata) {
        _seekToStart();
      }
    }

    if (oldWidget.isMuted != widget.isMuted) {
      v.muted = widget.isMuted;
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
      try {
        v.pause();
        if (_loadedMetaCb != null) {
          v.removeEventListener('loadedmetadata', _loadedMetaCb!);
        }
        if (_timeUpdateCb != null) {
          v.removeEventListener('timeupdate', _timeUpdateCb!);
        }
        if (_endedCb != null) {
          v.removeEventListener('ended', _endedCb!);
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
