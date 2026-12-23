import 'package:image_picker/image_picker.dart';

import 'web_video_picker.dart';

/// Non-web implementation using `ImagePicker.pickVideo`.
Future<PickedVideoFile?> pickVideoFileForImport() async {
  final picker = ImagePicker();
  final xfile = await picker.pickVideo(source: ImageSource.gallery);
  if (xfile == null) return null;
  final bytes = await xfile.readAsBytes();
  if (bytes.isEmpty) return null;
  final lower = xfile.name.toLowerCase();
  final mime = lower.endsWith('.mov')
      ? 'video/quicktime'
      : lower.endsWith('.webm')
          ? 'video/webm'
          : 'video/mp4';
  return PickedVideoFile(
    name: xfile.name.isNotEmpty ? xfile.name : 'video.mp4',
    bytes: bytes,
    mimeType: mime,
  );
}
