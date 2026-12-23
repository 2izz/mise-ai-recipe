import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../models/active_timer.dart';

extension _VideoPipExt on web.HTMLVideoElement {
  external bool webkitSupportsPresentationMode(String mode);
  external void webkitSetPresentationMode(String mode);
  external String get webkitPresentationMode;
}

/// Web implementation providing:
/// 1) `visibilitychange` listener to snap timers to exact clock on resume
/// 2) Web Audio API kitchen chime + Notification alert on timer finish
/// 3) Web Push Service Worker registration (`push-sw.js`) & `PushManager.subscribe`
/// 4) iOS Safari & Desktop Floating PiP Mini-Timer rendering a live `320x180`
///    `<canvas>` countdown stream into an always-mounted `playsinline muted autoplay`
///    `<video>` (calling `webkitSetPresentationMode('picture-in-picture')` on iOS
///    Safari and `requestPictureInPicture()` on desktop).
class WebTimerBridge {
  web.AudioContext? _audioCtx;
  web.HTMLCanvasElement? _pipCanvas;
  web.HTMLVideoElement? _pipVideo;
  bool _pipActive = false;
  void Function(bool active)? _pipStateCb;

  bool get isPipSupported {
    final probe = web.HTMLVideoElement();
    final probeJs = probe as JSObject;
    if (probeJs.has('webkitSupportsPresentationMode')) {
      try {
        if (probe.webkitSupportsPresentationMode('picture-in-picture')) {
          return true;
        }
      } catch (_) {}
    }
    final doc = web.document as JSObject;
    final stdEnabled = doc.has('pictureInPictureEnabled') &&
        (doc['pictureInPictureEnabled'] as JSBoolean?)?.toDart == true;
    return stdEnabled || probeJs.has('webkitSetPresentationMode');
  }

  bool get isPipActive => _pipActive;

  bool get isPushSupported {
    final nav = web.window.navigator as JSObject;
    final win = web.window as JSObject;
    return nav.has('serviceWorker') &&
        win.has('PushManager') &&
        win.has('Notification');
  }

  String get notificationPermission {
    try {
      final win = web.window as JSObject;
      if (!win.has('Notification')) return 'unsupported';
      return web.Notification.permission;
    } catch (_) {
      return 'unsupported';
    }
  }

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

    // 2. Foreground local Notification fallback when permission is granted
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

  // --- Web Push Service Worker & Subscription ---

  Future<web.ServiceWorkerRegistration?> _getOrRegisterPushSw() async {
    if (!isPushSupported) return null;
    try {
      final sw = web.window.navigator.serviceWorker;
      final reg = await sw.register('push-sw.js'.toJS).toDart;
      await sw.ready.toDart;
      return reg;
    } catch (_) {
      try {
        return await web.window.navigator.serviceWorker.ready.toDart;
      } catch (_) {
        return null;
      }
    }
  }

  Future<void> registerPushServiceWorker() async {
    await _getOrRegisterPushSw();
  }

  Uint8List _decodeBase64Url(String base64Url) {
    final normalized = base64Url.replaceAll('-', '+').replaceAll('_', '/');
    final padded = normalized.padRight(
      normalized.length + ((4 - normalized.length % 4) % 4),
      '=',
    );
    return Uint8List.fromList(base64Decode(padded));
  }

  Map<String, dynamic>? _subscriptionToMap(web.PushSubscription? sub) {
    if (sub == null) return null;
    try {
      final raw = sub.callMethod('toJSON'.toJS)?.dartify();
      if (raw is Map) {
        final endpoint = raw['endpoint']?.toString();
        final rawKeys = raw['keys'];
        if (endpoint != null && endpoint.isNotEmpty && rawKeys is Map) {
          return <String, dynamic>{
            'endpoint': endpoint,
            'expirationTime': raw['expirationTime'],
            'keys': <String, dynamic>{
              'p256dh': rawKeys['p256dh']?.toString() ?? '',
              'auth': rawKeys['auth']?.toString() ?? '',
            },
          };
        }
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> getExistingPushSubscriptionJson() async {
    if (!isPushSupported) return null;
    try {
      final reg = await _getOrRegisterPushSw();
      if (reg == null) return null;
      final sub = await reg.pushManager.getSubscription().toDart;
      return _subscriptionToMap(sub);
    } catch (_) {
      return null;
    }
  }

  Future<({Map<String, dynamic>? subscription, String? error})>
      subscribeToWebPush(String vapidPublicKey) async {
    if (!isPushSupported) {
      return (
        subscription: null,
        error:
            'On iPhone, tap Share → "Add to Home Screen" first, then open Mise AI from your Home Screen to enable background push alerts.',
      );
    }

    try {
      final perm = (await web.Notification.requestPermission().toDart).toDart;
      if (perm != 'granted') {
        return (
          subscription: null,
          error: perm == 'denied'
              ? 'Notifications are blocked in browser/iOS Settings. Allow notifications for Mise AI and try again.'
              : 'Notification permission was not granted.',
        );
      }

      final reg = await _getOrRegisterPushSw();
      if (reg == null) {
        return (
          subscription: null,
          error: 'Could not register push-sw.js service worker.',
        );
      }

      // Reuse existing subscription if present, otherwise create a fresh VAPID subscription
      var sub = await reg.pushManager.getSubscription().toDart;
      if (sub == null) {
        final keyBytes = _decodeBase64Url(vapidPublicKey);
        final options = web.PushSubscriptionOptionsInit(
          userVisibleOnly: true,
          applicationServerKey: keyBytes.toJS,
        );
        sub = await reg.pushManager.subscribe(options).toDart;
      }

      final mapped = _subscriptionToMap(sub);
      if (mapped == null || mapped['endpoint'] == null) {
        return (
          subscription: null,
          error: 'Browser returned an empty PushSubscription.',
        );
      }
      return (subscription: mapped, error: null);
    } catch (e) {
      return (
        subscription: null,
        error: 'Push subscription failed: $e',
      );
    }
  }

  // --- iOS Safari & Desktop Floating PiP Mini-Timer ---

  void _ensurePipElements() {
    if (_pipCanvas != null && _pipVideo != null) return;

    // 320x180 16:9 canvas for crisp iOS Safari & Desktop PiP countdown
    final canvas = web.HTMLCanvasElement()
      ..width = 320
      ..height = 180;
    _pipCanvas = canvas;

    // Keep <video> mounted in DOM (never display: none!) at tiny transparent corner size
    final video = web.HTMLVideoElement()
      ..muted = true
      ..defaultMuted = true
      ..autoplay = true
      ..playsInline = true
      ..width = 320
      ..height = 180;
    video.setAttribute('playsinline', '');
    video.setAttribute('webkit-playsinline', '');
    video.setAttribute('muted', '');
    video.setAttribute('autoplay', '');
    video.style
      ..position = 'fixed'
      ..right = '0'
      ..bottom = '0'
      ..width = '16px'
      ..height = '9px'
      ..opacity = '0.01'
      ..pointerEvents = 'none';

    video.addEventListener(
      'leavepictureinpicture',
      ((web.Event _) {
        _pipActive = false;
        _pipStateCb?.call(false);
      }).toJS,
    );

    video.addEventListener(
      'webkitpresentationmodechanged',
      ((web.Event _) {
        try {
          final mode = video.webkitPresentationMode;
          final nowActive = mode == 'picture-in-picture';
          if (_pipActive != nowActive) {
            _pipActive = nowActive;
            _pipStateCb?.call(nowActive);
          }
        } catch (_) {}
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

    const w = 320.0;
    const h = 180.0;

    // Warm Cozy Espresso backdrop
    ctx.fillStyle = '#1E1916'.toJS;
    ctx.fillRect(0, 0, w, h);

    // Subtle toasted caramel frame border
    ctx.strokeStyle = '#473B34'.toJS;
    ctx.lineWidth = 3;
    ctx.strokeRect(6, 6, w - 12, h - 12);

    if (timer == null) {
      ctx.fillStyle = '#FFF6EC'.toJS;
      ctx.font = '700 24px sans-serif';
      ctx.textAlign = 'center';
      ctx.fillText('Mise AI Timer', w / 2, h / 2 + 8);
      return;
    }

    final ringColor = timer.isFinished ? '#6BCB77' : '#FF6B6B';

    // Circular countdown ring on left
    const cx = 74.0;
    const cy = 90.0;
    const r = 44.0;

    ctx.beginPath();
    ctx.arc(cx, cy, r, 0, math.pi * 2);
    ctx.strokeStyle = 'rgba(255,255,255,0.16)'.toJS;
    ctx.lineWidth = 8;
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
    ctx.lineWidth = 8;
    ctx.lineCap = 'round';
    ctx.stroke();

    // Status label inside ring
    ctx.fillStyle = ringColor.toJS;
    ctx.font = '700 17px sans-serif';
    ctx.textAlign = 'center';
    ctx.fillText(timer.isFinished ? 'DONE' : 'LIVE', cx, cy + 6);

    // Large MM:SS countdown on right
    ctx.textAlign = 'left';
    ctx.fillStyle = timer.isFinished ? '#6BCB77'.toJS : '#FFF6EC'.toJS;
    ctx.font = '800 46px monospace';
    ctx.fillText(
      timer.isFinished ? '00:00' : timer.formattedRemaining,
      138,
      94,
    );

    // Step / timer name
    final label = timer.label.length > 18
        ? '${timer.label.substring(0, 17)}…'
        : timer.label;
    ctx.fillStyle = '#FFD93D'.toJS;
    ctx.font = '700 17px sans-serif';
    ctx.fillText(label, 140, 126);

    // Subtle kitchen footer
    ctx.fillStyle = 'rgba(255,246,236,0.60)'.toJS;
    ctx.font = '600 13px sans-serif';
    ctx.fillText('Mise AI • Step ${timer.stepNumber}', 140, 152);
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
      // Prime 320x180 canvas & mounted video directly inside the user tap gesture
      _ensurePipElements();
      _drawTimerFrame(timer);

      final video = _pipVideo!;
      final canvas = _pipCanvas!;
      video.srcObject ??= canvas.captureStream(5);

      await video.play().toDart;

      final videoJs = video as JSObject;
      // Prefer iOS Safari webkitSetPresentationMode when supported
      if (videoJs.has('webkitSupportsPresentationMode') &&
          video.webkitSupportsPresentationMode('picture-in-picture')) {
        video.webkitSetPresentationMode('picture-in-picture');
        _pipActive = true;
        _pipStateCb?.call(true);
        return true;
      }

      // Desktop Chrome / Edge / Safari standard Picture-in-Picture fallback
      if (videoJs.has('requestPictureInPicture')) {
        await video.requestPictureInPicture().toDart;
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
      final video = _pipVideo;
      if (video != null &&
          (video as JSObject).has('webkitSupportsPresentationMode') &&
          video.webkitSupportsPresentationMode('inline')) {
        video.webkitSetPresentationMode('inline');
      } else {
        final doc = web.document as JSObject;
        if (doc.has('pictureInPictureElement') &&
            doc['pictureInPictureElement'] != null &&
            doc.has('exitPictureInPicture')) {
          await (doc.callMethod('exitPictureInPicture'.toJS)
                  as JSPromise<JSAny?>)
              .toDart;
        }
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
