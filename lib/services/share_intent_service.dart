import 'dart:async';
import 'package:flutter/services.dart';

/// Listens for incoming text/URL shares from the mobile Share Sheet
/// (TikTok, YouTube, Instagram Reels, Notes, Safari/Chrome) via Android/iOS
/// platform channel (`com.miseai.recipe/share`), plus clipboard inspection.
class ShareIntentService {
  static const _channel = MethodChannel('com.miseai.recipe/share');
  final _controller = StreamController<String>.broadcast();

  Stream<String> get sharedTextStream => _controller.stream;

  Future<void> init() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedText') {
        final text = call.arguments?.toString().trim();
        if (text != null && text.isNotEmpty) {
          _controller.add(text);
        }
      }
    });

    try {
      final initial = await _channel
          .invokeMethod<String>('getInitialSharedText')
          .timeout(const Duration(milliseconds: 300), onTimeout: () => null);
      if (initial != null && initial.trim().isNotEmpty) {
        _controller.add(initial.trim());
      }
    } catch (_) {
      // Expected on desktop/web/tests where native share channel isn't bound
    }
  }

  /// Checks clipboard for a recipe video link from TikTok, YouTube, or Instagram.
  Future<String?> detectClipboardVideoUrl() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (looksLikeVideoUrl(text)) {
        return text;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static bool looksLikeVideoUrl(String text) {
    final lower = text.toLowerCase();
    return lower.startsWith('http') &&
        (lower.contains('tiktok.com') ||
            lower.contains('youtube.com') ||
            lower.contains('youtu.be') ||
            lower.contains('instagram.com') ||
            lower.contains('vimeo.com'));
  }

  void emitSimulatedShare(String urlOrText) {
    if (urlOrText.trim().isNotEmpty) {
      _controller.add(urlOrText.trim());
    }
  }

  void dispose() {
    _controller.close();
  }
}
