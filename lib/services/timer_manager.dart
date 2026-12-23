import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../models/active_timer.dart';
import 'local_storage_service.dart';
import 'web_timer_bridge.dart';

/// Background-accurate multi-timer manager:
/// - Persists exact target `endTimestampMs` (epoch ms) in SharedPreferences.
/// - Recalculates remaining seconds from wall clock on every tick,
///   `AppLifecycleState.resumed`, and browser `visibilitychange`.
/// - Drives the optional Floating PiP Mini-Timer canvas stream & Web Audio chime.
/// - Schedules/cancels real Web Push alerts via the Render backend (`POST /timers/schedule`
///   and `DELETE /timers/{timerId}`) so iOS Home Screen PWAs ring even in background.
class TimerManager extends ChangeNotifier with WidgetsBindingObserver {
  final LocalStorageService _storage;
  final WebTimerBridge _webBridge = WebTimerBridge();
  final http.Client? _injectedHttpClient;

  String Function()? _backendUrlProvider;
  Map<String, dynamic>? _pushSubscription;
  final List<ActiveTimer> _timers = [];
  Timer? _ticker;
  void Function()? _removeVisibilityListener;
  bool _isMuted = false;
  bool _observerAttached = false;

  TimerManager({
    LocalStorageService? storage,
    String Function()? backendUrlProvider,
    http.Client? httpClient,
  })  : _storage = storage ?? LocalStorageService(),
        _backendUrlProvider = backendUrlProvider,
        _injectedHttpClient = httpClient;

  void setBackendUrlProvider(String Function() provider) {
    _backendUrlProvider = provider;
  }

  List<ActiveTimer> get timers => List.unmodifiable(_timers);
  bool get hasTimers => _timers.isNotEmpty;
  bool get hasFinishedTimers => _timers.any((t) => t.isFinished);
  bool get isMuted => _isMuted;
  bool get isPipSupported => _webBridge.isPipSupported;
  bool get isPipActive => _webBridge.isPipActive;
  bool get isPushSupported => _webBridge.isPushSupported;
  String get notificationPermission => _webBridge.notificationPermission;
  Map<String, dynamic>? get pushSubscription => _pushSubscription;

  bool get isPushEnabled {
    if (_pushSubscription == null) return false;
    final perm = _webBridge.notificationPermission;
    // Allow tests/VM mocks where subscription is saved explicitly
    return perm == 'granted' || perm == 'unsupported';
  }

  /// Primary timer shown in Floating PiP mini-window (earliest finishing running timer,
  /// or first finished/paused timer).
  ActiveTimer? get primaryTimer {
    if (_timers.isEmpty) return null;
    final running = _timers.where((t) => t.isRunning && !t.isFinished).toList()
      ..sort((a, b) => a.remainingSeconds.compareTo(b.remainingSeconds));
    if (running.isNotEmpty) return running.first;
    return _timers.first;
  }

  String _resolveBackendBase([String? override]) {
    final raw = (override ??
            _backendUrlProvider?.call() ??
            LocalStorageService.defaultBackendUrl)
        .trim();
    return raw.replaceAll(RegExp(r'/+$'), '');
  }

  Future<void> initialize() async {
    if (!_observerAttached) {
      WidgetsBinding.instance.addObserver(this);
      _observerAttached = true;
    }
    _removeVisibilityListener ??= _webBridge.registerVisibilityListener(
      recalculateFromClock,
    );

    // Register push service worker & restore saved subscription
    unawaited(_webBridge.registerPushServiceWorker());
    _pushSubscription = await _storage.loadPushSubscription();
    final browserSub = await _webBridge.getExistingPushSubscriptionJson();
    if (browserSub != null) {
      _pushSubscription = browserSub;
      unawaited(_storage.savePushSubscription(browserSub));
    }

    final saved = await _storage.loadActiveTimers();
    if (saved.isNotEmpty) {
      _timers
        ..clear()
        ..addAll(saved);
      recalculateFromClock(suppressAlert: true);
      if (_timers.any((t) => t.isRunning && !t.isFinished)) {
        _ensureTicker();
      }
      notifyListeners();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      recalculateFromClock();
    }
  }

  void toggleMute() {
    _isMuted = !_isMuted;
    HapticFeedback.selectionClick();
    notifyListeners();
  }

  Future<bool> togglePip() async {
    if (_timers.isEmpty) return false;
    _webBridge.unlockAudio();
    final active = await _webBridge.togglePipTimer(
      primaryTimer,
      onPipStateChanged: (_) => notifyListeners(),
    );
    notifyListeners();
    return active;
  }

  /// Requests Notification permission, subscribes via `push-sw.js` + VAPID public key,
  /// saves the subscription on the backend (`POST /push/subscribe`), and schedules
  /// any currently running timers.
  Future<({bool ok, String message})> enableBackgroundAlerts({
    String? backendUrlOverride,
    Map<String, dynamic>? mockSubscription,
  }) async {
    final backendBase = _resolveBackendBase(backendUrlOverride);
    final client = _injectedHttpClient ?? http.Client();
    try {
      // 1. Fetch persistent VAPID public key from Render backend
      final keyRes = await client
          .get(Uri.parse('$backendBase/push/vapid-public-key'))
          .timeout(const Duration(seconds: 20));
      if (keyRes.statusCode != 200) {
        return (
          ok: false,
          message:
              'Backend push key unavailable (HTTP ${keyRes.statusCode}). Check Backend URL in Settings.',
        );
      }
      final keyJson = jsonDecode(keyRes.body) as Map<String, dynamic>;
      final publicKey = (keyJson['publicKey'] ?? '').toString().trim();
      if (publicKey.isEmpty) {
        return (ok: false, message: 'Backend returned an empty VAPID public key.');
      }

      // 2. Request permission & subscribe via Service Worker PushManager
      Map<String, dynamic>? sub = mockSubscription;
      if (sub == null) {
        final subRes = await _webBridge.subscribeToWebPush(publicKey);
        if (subRes.subscription == null) {
          return (
            ok: false,
            message: subRes.error ?? 'Could not enable push notifications.',
          );
        }
        sub = subRes.subscription;
      }

      // 3. Register PushSubscription with backend
      final regRes = await client
          .post(
            Uri.parse('$backendBase/push/subscribe'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'subscription': sub}),
          )
          .timeout(const Duration(seconds: 20));
      if (regRes.statusCode != 200) {
        return (
          ok: false,
          message: 'Backend rejected push subscription (HTTP ${regRes.statusCode}).',
        );
      }

      _pushSubscription = sub;
      await _storage.savePushSubscription(sub);
      notifyListeners();

      // Immediately schedule any already-running timers on the server
      for (final t in _timers) {
        if (t.isRunning && !t.isFinished && t.endTimestampMs != null) {
          unawaited(_scheduleRemotePush(t, backendUrlOverride: backendBase));
        }
      }

      return (
        ok: true,
        message: 'Background Timer Alerts enabled! Timers will notify you even when switching apps. 🔔',
      );
    } catch (e) {
      return (ok: false, message: 'Could not enable background alerts: $e');
    } finally {
      if (_injectedHttpClient == null) {
        client.close();
      }
    }
  }

  /// Sends an immediate test Web Push notification via `POST /push/test`.
  Future<({bool ok, String message})> sendTestPushNotification({
    String? backendUrlOverride,
  }) async {
    if (_pushSubscription == null) {
      return (
        ok: false,
        message: 'Tap "Enable Background Timer Alerts" first to register this device.',
      );
    }
    final backendBase = _resolveBackendBase(backendUrlOverride);
    final client = _injectedHttpClient ?? http.Client();
    try {
      final res = await client
          .post(
            Uri.parse('$backendBase/push/test'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'subscription': _pushSubscription,
              'label': 'Test Kitchen Timer',
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (res.statusCode == 200) {
        return (
          ok: true,
          message: 'Test push sent! Watch for the Mise Timer banner. 🔔',
        );
      }
      return (
        ok: false,
        message: 'Test notification failed (HTTP ${res.statusCode}): ${res.body}',
      );
    } catch (e) {
      return (ok: false, message: 'Test notification request failed: $e');
    } finally {
      if (_injectedHttpClient == null) {
        client.close();
      }
    }
  }

  Future<void> _scheduleRemotePush(
    ActiveTimer timer, {
    String? backendUrlOverride,
  }) async {
    if (_pushSubscription == null || timer.endTimestampMs == null) return;
    final backendBase = _resolveBackendBase(backendUrlOverride);
    if (backendBase.isEmpty) return;

    final client = _injectedHttpClient ?? http.Client();
    try {
      await client
          .post(
            Uri.parse('$backendBase/timers/schedule'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'timerId': timer.id,
              'label': timer.label,
              'endTimestampMs': timer.endTimestampMs,
              'subscription': _pushSubscription,
            }),
          )
          .timeout(const Duration(seconds: 12));
    } catch (_) {
      // Non-fatal: local clock timer still runs cleanly if offline
    } finally {
      if (_injectedHttpClient == null) {
        client.close();
      }
    }
  }

  Future<void> _cancelRemotePush(String timerId) async {
    if (_pushSubscription == null) return;
    final backendBase = _resolveBackendBase();
    if (backendBase.isEmpty) return;

    final client = _injectedHttpClient ?? http.Client();
    try {
      await client
          .delete(
            Uri.parse('$backendBase/timers/${Uri.encodeComponent(timerId)}'),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      // Non-fatal
    } finally {
      if (_injectedHttpClient == null) {
        client.close();
      }
    }
  }

  void startTimer({
    required String id,
    required String label,
    required String recipeTitle,
    required int stepNumber,
    required int durationSeconds,
  }) {
    _webBridge.unlockAudio();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final existingIdx = _timers.indexWhere((t) => t.id == id);

    late ActiveTimer updatedTimer;
    if (existingIdx != -1) {
      final existing = _timers[existingIdx];
      final nextRem =
          existing.isFinished ? durationSeconds : existing.remainingSeconds;
      updatedTimer = existing.copyWith(
        remainingSeconds: nextRem,
        endTimestampMs: nowMs + nextRem * 1000,
        isRunning: true,
        isFinished: false,
      );
      _timers[existingIdx] = updatedTimer;
    } else {
      updatedTimer = ActiveTimer(
        id: id,
        label: label,
        recipeTitle: recipeTitle,
        stepNumber: stepNumber,
        totalSeconds: durationSeconds,
        remainingSeconds: durationSeconds,
        endTimestampMs: nowMs + durationSeconds * 1000,
        isRunning: true,
        isFinished: false,
      );
      _timers.add(updatedTimer);
    }

    HapticFeedback.mediumImpact();
    _ensureTicker();
    _webBridge.updatePipTimer(primaryTimer);
    _persistTimers();
    unawaited(_scheduleRemotePush(updatedTimer));
    notifyListeners();
  }

  void togglePause(String id) {
    final idx = _timers.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    final current = _timers[idx];
    if (current.isFinished) {
      dismissTimer(id);
      return;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (current.isRunning) {
      final rem = current.computeRemainingAt(nowMs);
      _timers[idx] = current.copyWith(
        remainingSeconds: rem,
        isRunning: false,
        clearEndTimestamp: true,
      );
      unawaited(_cancelRemotePush(id));
    } else {
      _webBridge.unlockAudio();
      final resumed = current.copyWith(
        isRunning: true,
        endTimestampMs: nowMs + current.remainingSeconds * 1000,
      );
      _timers[idx] = resumed;
      _ensureTicker();
      unawaited(_scheduleRemotePush(resumed));
    }

    HapticFeedback.selectionClick();
    _webBridge.updatePipTimer(primaryTimer);
    _persistTimers();
    notifyListeners();
  }

  void addSeconds(String id, int extraSeconds) {
    final idx = _timers.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    final current = _timers[idx];
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final baseRem = current.isRunning
        ? current.computeRemainingAt(nowMs)
        : current.remainingSeconds;
    final nextRemaining = (baseRem + extraSeconds).clamp(1, 36000);
    final nextTotal =
        nextRemaining > current.totalSeconds ? nextRemaining : current.totalSeconds;

    final updated = current.copyWith(
      remainingSeconds: nextRemaining,
      totalSeconds: nextTotal,
      endTimestampMs: nowMs + nextRemaining * 1000,
      isFinished: false,
      isRunning: true,
    );
    _timers[idx] = updated;
    HapticFeedback.lightImpact();
    _ensureTicker();
    _webBridge.updatePipTimer(primaryTimer);
    _persistTimers();
    unawaited(_scheduleRemotePush(updated));
    notifyListeners();
  }

  void resetTimer(String id) {
    final idx = _timers.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    final current = _timers[idx];
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final updated = current.copyWith(
      remainingSeconds: current.totalSeconds,
      endTimestampMs: nowMs + current.totalSeconds * 1000,
      isRunning: true,
      isFinished: false,
    );
    _timers[idx] = updated;
    _ensureTicker();
    _webBridge.updatePipTimer(primaryTimer);
    _persistTimers();
    unawaited(_scheduleRemotePush(updated));
    notifyListeners();
  }

  void dismissTimer(String id) {
    _timers.removeWhere((t) => t.id == id);
    unawaited(_cancelRemotePush(id));
    if (_timers.isEmpty) {
      _ticker?.cancel();
      _ticker = null;
      _webBridge.stopPipTimer();
    } else {
      _webBridge.updatePipTimer(primaryTimer);
    }
    _persistTimers();
    notifyListeners();
  }

  ActiveTimer? findById(String id) {
    for (final t in _timers) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Recalculates all running timers directly against the system wall clock
  /// using `endTimestampMs`, ensuring zero drift across backgrounding.
  void recalculateFromClock({bool suppressAlert = false, int? nowOverrideMs}) {
    if (_timers.isEmpty) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }

    final nowMs = nowOverrideMs ?? DateTime.now().millisecondsSinceEpoch;
    var changed = false;
    ActiveTimer? finishedTimer;

    for (var i = 0; i < _timers.length; i++) {
      final t = _timers[i];
      if (!t.isRunning || t.isFinished) continue;

      final nextRemaining = t.endTimestampMs != null
          ? t.computeRemainingAt(nowMs)
          : (t.remainingSeconds - 1).clamp(0, t.totalSeconds);

      if (nextRemaining <= 0) {
        _timers[i] = t.copyWith(
          remainingSeconds: 0,
          isRunning: false,
          isFinished: true,
          clearEndTimestamp: true,
        );
        finishedTimer = _timers[i];
        changed = true;
      } else if (nextRemaining != t.remainingSeconds) {
        _timers[i] = t.copyWith(remainingSeconds: nextRemaining);
        changed = true;
      }
    }

    _webBridge.updatePipTimer(primaryTimer);

    if (finishedTimer != null) {
      _persistTimers();
      if (!suppressAlert) {
        _triggerCompletionAlert(finishedTimer);
      }
    }

    if (changed) {
      notifyListeners();
    }
  }

  void _ensureTicker() {
    if (_ticker != null && _ticker!.isActive) return;
    _ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => recalculateFromClock(),
    );
  }

  void _persistTimers() {
    unawaited(_storage.saveActiveTimers(_timers));
  }

  Future<void> _triggerCompletionAlert(ActiveTimer timer) async {
    if (_isMuted) return;
    try {
      await _webBridge.playCompletionChime(
        title: '⏰ ${timer.label} is done!',
        body: '${timer.recipeTitle} — Step ${timer.stepNumber}',
      );
      await SystemSound.play(SystemSoundType.alert);
      await HapticFeedback.heavyImpact();
      await Future<void>.delayed(const Duration(milliseconds: 220));
      await HapticFeedback.heavyImpact();
    } catch (_) {
      // Safe no-op in headless/test environments
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _removeVisibilityListener?.call();
    if (_observerAttached) {
      WidgetsBinding.instance.removeObserver(this);
    }
    _webBridge.dispose();
    super.dispose();
  }
}
