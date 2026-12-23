import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

import '../models/active_timer.dart';
import 'local_storage_service.dart';
import 'web_timer_bridge.dart';

/// Background-accurate multi-timer manager:
/// - Persists exact target `endTimestampMs` (epoch ms) in SharedPreferences.
/// - Recalculates remaining seconds from wall clock on every tick,
///   `AppLifecycleState.resumed`, and browser `visibilitychange`.
/// - Drives the optional Floating PiP Mini-Timer canvas stream & Web Audio chime.
class TimerManager extends ChangeNotifier with WidgetsBindingObserver {
  final LocalStorageService _storage;
  final WebTimerBridge _webBridge = WebTimerBridge();

  final List<ActiveTimer> _timers = [];
  Timer? _ticker;
  void Function()? _removeVisibilityListener;
  bool _isMuted = false;
  bool _observerAttached = false;

  TimerManager({LocalStorageService? storage})
      : _storage = storage ?? LocalStorageService();

  List<ActiveTimer> get timers => List.unmodifiable(_timers);
  bool get hasTimers => _timers.isNotEmpty;
  bool get hasFinishedTimers => _timers.any((t) => t.isFinished);
  bool get isMuted => _isMuted;
  bool get isPipSupported => _webBridge.isPipSupported;
  bool get isPipActive => _webBridge.isPipActive;

  /// Primary timer shown in Floating PiP mini-window (earliest finishing running timer,
  /// or first finished/paused timer).
  ActiveTimer? get primaryTimer {
    if (_timers.isEmpty) return null;
    final running = _timers.where((t) => t.isRunning && !t.isFinished).toList()
      ..sort((a, b) => a.remainingSeconds.compareTo(b.remainingSeconds));
    if (running.isNotEmpty) return running.first;
    return _timers.first;
  }

  Future<void> initialize() async {
    if (!_observerAttached) {
      WidgetsBinding.instance.addObserver(this);
      _observerAttached = true;
    }
    _removeVisibilityListener ??= _webBridge.registerVisibilityListener(
      recalculateFromClock,
    );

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

    if (existingIdx != -1) {
      final existing = _timers[existingIdx];
      final nextRem =
          existing.isFinished ? durationSeconds : existing.remainingSeconds;
      _timers[existingIdx] = existing.copyWith(
        remainingSeconds: nextRem,
        endTimestampMs: nowMs + nextRem * 1000,
        isRunning: true,
        isFinished: false,
      );
    } else {
      _timers.add(
        ActiveTimer(
          id: id,
          label: label,
          recipeTitle: recipeTitle,
          stepNumber: stepNumber,
          totalSeconds: durationSeconds,
          remainingSeconds: durationSeconds,
          endTimestampMs: nowMs + durationSeconds * 1000,
          isRunning: true,
          isFinished: false,
        ),
      );
    }

    HapticFeedback.mediumImpact();
    _ensureTicker();
    _webBridge.updatePipTimer(primaryTimer);
    _persistTimers();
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
    } else {
      _webBridge.unlockAudio();
      _timers[idx] = current.copyWith(
        isRunning: true,
        endTimestampMs: nowMs + current.remainingSeconds * 1000,
      );
      _ensureTicker();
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

    _timers[idx] = current.copyWith(
      remainingSeconds: nextRemaining,
      totalSeconds: nextTotal,
      endTimestampMs: nowMs + nextRemaining * 1000,
      isFinished: false,
      isRunning: true,
    );
    HapticFeedback.lightImpact();
    _ensureTicker();
    _webBridge.updatePipTimer(primaryTimer);
    _persistTimers();
    notifyListeners();
  }

  void resetTimer(String id) {
    final idx = _timers.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    final current = _timers[idx];
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _timers[idx] = current.copyWith(
      remainingSeconds: current.totalSeconds,
      endTimestampMs: nowMs + current.totalSeconds * 1000,
      isRunning: true,
      isFinished: false,
    );
    _ensureTicker();
    _webBridge.updatePipTimer(primaryTimer);
    _persistTimers();
    notifyListeners();
  }

  void dismissTimer(String id) {
    _timers.removeWhere((t) => t.id == id);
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
