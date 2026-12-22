import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/active_timer.dart';

/// Manages multiple simultaneous cooking timers with periodic ticks,
/// sound + vibration/haptic alerts on completion, and quick +1m / pause controls.
class TimerManager extends ChangeNotifier {
  final List<ActiveTimer> _timers = [];
  Timer? _ticker;

  List<ActiveTimer> get timers => List.unmodifiable(_timers);
  bool get hasTimers => _timers.isNotEmpty;
  bool get hasFinishedTimers => _timers.any((t) => t.isFinished);

  void startTimer({
    required String id,
    required String label,
    required String recipeTitle,
    required int stepNumber,
    required int durationSeconds,
  }) {
    final existingIdx = _timers.indexWhere((t) => t.id == id);
    if (existingIdx != -1) {
      // Restart or resume existing timer
      final existing = _timers[existingIdx];
      _timers[existingIdx] = existing.copyWith(
        remainingSeconds: existing.isFinished ? durationSeconds : existing.remainingSeconds,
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
          isRunning: true,
          isFinished: false,
        ),
      );
    }

    HapticFeedback.mediumImpact();
    _ensureTicker();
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
    _timers[idx] = current.copyWith(isRunning: !current.isRunning);
    HapticFeedback.selectionClick();
    notifyListeners();
  }

  void addSeconds(String id, int extraSeconds) {
    final idx = _timers.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    final current = _timers[idx];
    final nextRemaining = (current.remainingSeconds + extraSeconds).clamp(1, 36000);
    final nextTotal =
        nextRemaining > current.totalSeconds ? nextRemaining : current.totalSeconds;
    _timers[idx] = current.copyWith(
      remainingSeconds: nextRemaining,
      totalSeconds: nextTotal,
      isFinished: false,
      isRunning: true,
    );
    HapticFeedback.lightImpact();
    _ensureTicker();
    notifyListeners();
  }

  void resetTimer(String id) {
    final idx = _timers.indexWhere((t) => t.id == id);
    if (idx == -1) return;
    final current = _timers[idx];
    _timers[idx] = current.copyWith(
      remainingSeconds: current.totalSeconds,
      isRunning: true,
      isFinished: false,
    );
    _ensureTicker();
    notifyListeners();
  }

  void dismissTimer(String id) {
    _timers.removeWhere((t) => t.id == id);
    if (_timers.isEmpty) {
      _ticker?.cancel();
      _ticker = null;
    }
    notifyListeners();
  }

  ActiveTimer? findById(String id) {
    for (final t in _timers) {
      if (t.id == id) return t;
    }
    return null;
  }

  void _ensureTicker() {
    if (_ticker != null && _ticker!.isActive) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void _onTick() {
    if (_timers.isEmpty) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }

    var changed = false;
    var anyJustFinished = false;

    for (var i = 0; i < _timers.length; i++) {
      final t = _timers[i];
      if (!t.isRunning || t.isFinished) continue;

      final nextRemaining = t.remainingSeconds - 1;
      if (nextRemaining <= 0) {
        _timers[i] = t.copyWith(
          remainingSeconds: 0,
          isRunning: false,
          isFinished: true,
        );
        anyJustFinished = true;
      } else {
        _timers[i] = t.copyWith(remainingSeconds: nextRemaining);
      }
      changed = true;
    }

    if (anyJustFinished) {
      _triggerCompletionAlert();
    }

    if (changed) {
      notifyListeners();
    }
  }

  Future<void> _triggerCompletionAlert() async {
    try {
      await SystemSound.play(SystemSoundType.alert);
      await HapticFeedback.heavyImpact();
      await Future<void>.delayed(const Duration(milliseconds: 220));
      await HapticFeedback.heavyImpact();
      await Future<void>.delayed(const Duration(milliseconds: 220));
      await SystemSound.play(SystemSoundType.alert);
    } catch (_) {
      // Safe no-op in headless/test environments
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}
