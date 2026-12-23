import '../models/active_timer.dart';

/// Non-web / Dart VM stub for Web Audio chime, visibilitychange, Web Push, and Canvas PiP.
class WebTimerBridge {
  bool get isPipSupported => false;
  bool get isPipActive => false;
  bool get isPushSupported => false;
  String get notificationPermission => 'unsupported';

  void Function()? registerVisibilityListener(void Function() onVisible) => null;

  void unlockAudio() {}

  Future<void> playCompletionChime({
    required String title,
    required String body,
  }) async {}

  Future<void> registerPushServiceWorker() async {}

  Future<Map<String, dynamic>?> getExistingPushSubscriptionJson() async => null;

  Future<({Map<String, dynamic>? subscription, String? error})>
      subscribeToWebPush(String vapidPublicKey) async {
    return (
      subscription: null,
      error: 'Web Push notifications are supported in Safari (Home Screen PWA) and desktop browsers.',
    );
  }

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
