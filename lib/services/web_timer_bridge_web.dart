import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'package:web/web.dart' as web;

import '../models/active_timer.dart';

extension _VideoPipExt on web.HTMLVideoElement {
  external bool webkitSupportsPresentationMode(String mode);
  external void webkitSetPresentationMode(String mode);
}

/// Web implementation providing:
/// 1) `visibilitychange` listener to snap timers to exact clock on resume
/// 2) Web Audio API kitchen chime + Notification alert on timer finish
/// 3) Floating PiP Mini-Timer rendering a live `<canvas>` stream into a
///    `playsinline` `<video>.requestPictureInPicture()` (plus Safari iOS
///    `webkitSetPresentationMode('picture-in-picture')` support).
class WebTimerBridge {
  web.AudioContext? _audioCtx;
  web.HTMLCanvasElement? _pipCanvas;
  web.HTMLVideoElement? _pipVideo;
  bool _pipActive = false;
  void Function(bool active)? _pipStateCb;

  bool get isPipSupported {
    final doc = web.document as JSObject;
    final stdEnabled = doc.has('pictureInPictureEnabled') &&
        (doc['pictureInPictureEnabled'] as JSBoolean?)?.toDart == true;
    if (stdEnabled) return true;
    // Safari iOS supports webkitSetPresentationMode on HTMLVideoElement
    final probe = web.HTMLVideoElement();
    return (probe as JSObject).has('webkitSetPresentationMode');
  }

  bool get isPipActive => _pipActive;

  void Function()? registerVisibilityListener(void Function() onVisible) {
    final listener = ((web.Event _) {
      if (web.document.visibilityState == 'visible') {
        onVisible();
      }
    }).toJS;
    web.document.addEventListener('visibilitychange', listener);
    return () => web.document.removeEventListener('visibilitychange', listener);
  }

  /// Must be called inside a user gesture (e.g. Start Timer tap) to unlock
  /// Web Audio playback on iOS Safari.
  void unlockAudio() {
    try {
      _audioCtx ??= web.AudioContext();
      if (_audioCtx!.state == 'suspended') {
        _audioCtx!.resume();
      }
    } catch (_) {}
  }

  Future<void> playCompletionChime({
    required String title,
    required String body,
  }) async {
    // 1. Synthesize warm 3-tone café chime via Web Audio API
    try {
      _audioCtx ??= web.AudioContext();
      final ctx = _audioCtx!;
      if (ctx.state == 'suspended') {
        ctx.resume();
      }
      final now = ctx.currentTime;
      const freqs = [1046.5, 1318.5, 1568.0]; // C6 -> E6 -> G6
      for (var i = 0; i < freqs.length; i++) {
        final osc = ctx.createOscillator();
        final gain = ctx.createGain();
        osc.type = 'sine';
        osc.frequency.value = freqs[i];

        final t0 = now + i * 0.18;
        gain.gain.setValueAtTime(0.001, t0);
        gain.gain.exponentialRampToValueAtTime(0.22, t0 + 0.03);
        gain.gain.exponentialRampToValueAtTime(0.001, t0 + 0.42);

        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.start(t0);
        osc.stop(t0 + 0.45);
      }
    } catch (_) {}

    // 2. Optional browser Notification if permission already granted
    try {
      final win = web.window as JSObject;
      if (win.has('Notification') && web.Notification.permission == 'granted') {
        web.Notification(
          title,
          web.NotificationOptions(body: body),
        );
      }
    } catch (_) {}
  }

  void _ensurePipElements() {
    if (_pipCanvas != null && _pipVideo != null) return;

    final canvas = web.HTMLCanvasElement()
      ..width = 400
      ..height = 220;
    _pipCanvas = canvas;

    final video = web.HTMLVideoElement()
      ..muted = true
      ..autoplay = true
      ..playsInline = true
      ..width = 400
      ..height = 220;
    video.setAttribute('playsinline', '');
    video.setAttribute('webkit-playsinline', '');
    video.style
      ..position = 'fixed'
      ..bottom = '0'
      ..right = '0'
      ..width = '1px'
      ..height = '1px'
      ..opacity = '0.01'
      ..pointerEvents = 'none';

    video.addEventListener(
      'leavepictureinpicture',
      ((web.Event _) {
        _pipActive = false;
        _pipStateCb?.call(false);
      }).toJS,
    );

    web.document.body?.append(video);
    _pipVideo = video;
  }

  void _drawTimerFrame(ActiveTimer? timer) {
    final canvas = _pipCanvas;
    if (canvas == null) return;
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
    if (ctx == null) return;

    const w = 400.0;
    const h = 220.0;

    // Warm Cozy Espresso backdrop
    ctx.fillStyle = '#1E1916'.toJS;
    ctx.fillRect(0, 0, w, h);

    // Subtle caramel inner card border
    ctx.strokeStyle = '#473B34'.toJS;
    ctx.lineWidth = 4;
    ctx.strokeRect(8, 8, w - 16, h - 16);

    if (timer == null) {
      ctx.fillStyle = '#FFF6EC'.toJS;
      ctx.font = '700 28px sans-serif';
      ctx.textAlign = 'center';
      ctx.fillText('Mise AI Timer', w / 2, h / 2 + 8);
      return;
    }

    final ringColor = timer.isFinished ? '#6BCB77' : '#FF6B6B';

    // Circular countdown ring on left
    const cx = 92.0;
    const cy = 110.0;
    const r = 56.0;

    ctx.beginPath();
    ctx.arc(cx, cy, r, 0, math.pi * 2);
    ctx.strokeStyle = 'rgba(255,255,255,0.16)'.toJS;
    ctx.lineWidth = 10;
    ctx.stroke();

    final sweep = (1.0 - timer.progress).clamp(0.0, 1.0) * math.pi * 2;
    ctx.beginPath();
    ctx.arc(
      cx,
      cy,
      r,
      -math.pi / 2,
      -math.pi / 2 + (timer.isFinished ? math.pi * 2 : sweep),
    );
    ctx.strokeStyle = ringColor.toJS;
    ctx.lineWidth = 10;
    ctx.lineCap = 'round';
    ctx.stroke();

    // Small status icon text inside ring
    ctx.fillStyle = ringColor.toJS;
    ctx.font = '700 22px sans-serif';
    ctx.textAlign = 'center';
    ctx.fillText(timer.isFinished ? 'DONE' : 'LIVE', cx, cy + 8);

    // Countdown text on right
    ctx.textAlign = 'left';
    ctx.fillStyle = timer.isFinished ? '#6BCB77'.toJS : '#FFF6EC'.toJS;
    ctx.font = '800 56px monospace';
    ctx.fillText(
      timer.isFinished ? '00:00' : timer.formattedRemaining,
      172,
      116,
    );

    // Timer label
    final label = timer.label.length > 20
        ? '${timer.label.substring(0, 19)}…'
        : timer.label;
    ctx.fillStyle = '#FFD93D'.toJS;
    ctx.font = '700 21px sans-serif';
    ctx.fillText(label, 174, 152);

    // Subtle brand footer
    ctx.fillStyle = 'rgba(255,246,236,0.58)'.toJS;
    ctx.font = '600 15px sans-serif';
    ctx.fillText('Mise AI Kitchen • Step ${timer.stepNumber}', 174, 182);
  }

  Future<bool> togglePipTimer(
    ActiveTimer? timer, {
    void Function(bool active)? onPipStateChanged,
  }) async {
    _pipStateCb = onPipStateChanged;
    if (_pipActive) {
      await stopPipTimer();
      return false;
    }

    try {
      _ensurePipElements();
      _drawTimerFrame(timer);

      final video = _pipVideo!;
      final canvas = _pipCanvas!;
      video.srcObject ??= canvas.captureStream(5);

      await video.play().toDart;

      final videoJs = video as JSObject;
      if (videoJs.has('requestPictureInPicture')) {
        await video.requestPictureInPicture().toDart;
        _pipActive = true;
        _pipStateCb?.call(true);
        return true;
      }

      if (videoJs.has('webkitSetPresentationMode') &&
          video.webkitSupportsPresentationMode('picture-in-picture')) {
        video.webkitSetPresentationMode('picture-in-picture');
        _pipActive = true;
        _pipStateCb?.call(true);
        return true;
      }
    } catch (_) {
      _pipActive = false;
      _pipStateCb?.call(false);
    }
    return false;
  }

  void updatePipTimer(ActiveTimer? timer) {
    if (!_pipActive && _pipCanvas == null) return;
    _drawTimerFrame(timer);
  }

  Future<void> stopPipTimer() async {
    try {
      final doc = web.document as JSObject;
      if (doc.has('pictureInPictureElement') &&
          doc['pictureInPictureElement'] != null &&
          doc.has('exitPictureInPicture')) {
        await (doc.callMethod('exitPictureInPicture'.toJS) as JSPromise<JSAny?>)
            .toDart;
      } else if (_pipVideo != null &&
          (_pipVideo! as JSObject).has('webkitSetPresentationMode')) {
        _pipVideo!.webkitSetPresentationMode('inline');
      }
    } catch (_) {}
    _pipActive = false;
    _pipStateCb?.call(false);
  }

  void dispose() {
    _pipVideo?.remove();
    _pipVideo = null;
    _pipCanvas = null;
    _pipActive = false;
  }
}
