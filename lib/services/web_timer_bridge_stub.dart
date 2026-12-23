import '../models/active_timer.dart';

/// Non-web / Dart VM stub for Web Audio chime, visibilitychange, and Canvas PiP.
class WebTimerBridge {
  bool get isPipSupported => false;
  bool get isPipActive => false;

  void Function()? registerVisibilityListener(void Function() onVisible) => null;

  void unlockAudio() {}

  Future<void> playCompletionChime({
    required String title,
    required String body,
  }) async {}

  Future<bool> togglePipTimer(
    ActiveTimer? timer, {
    void Function(bool active)? onPipStateChanged,
  }) async {
    return false;
  }

  void updatePipTimer(ActiveTimer? timer) {}

  Future<void> stopPipTimer() async {}

  void dispose() {}
}
