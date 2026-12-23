import 'dart:typed_data';

export 'web_video_picker_stub.dart'
    if (dart.library.js_interop) 'web_video_picker_web.dart';

/// Represents a video file selected from Photos / Files for direct upload.
class PickedVideoFile {
  final String name;
  final Uint8List bytes;
  final String mimeType;

  const PickedVideoFile({
    required this.name,
    required this.bytes,
    this.mimeType = 'video/mp4',
  });

  int get sizeBytes => bytes.length;

  String get formattedSize {
    final mb = sizeBytes / (1024 * 1024);
    if (mb >= 1.0) return '${mb.toStringAsFixed(1)} MB';
    final kb = sizeBytes / 1024;
    return '${kb.round()} KB';
  }
}
