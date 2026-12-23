import 'dart:convert';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

/// Non-web / Dart VM fallback: encodes raw bytes directly to base64 JPEG.
Future<({Uint8List bytes, String base64Data, String mimeType})>
    compressImageForChat(
  Uint8List rawBytes, {
  int maxDimension = 1024,
  double quality = 0.82,
}) async {
  return (
    bytes: rawBytes,
    base64Data: base64Encode(rawBytes),
    mimeType: 'image/jpeg',
  );
}

/// Non-web / mobile fallback using `ImagePicker.pickMultiImage`.
Future<List<Uint8List>> pickMultipleImagesFromLibrary({
  int maxImages = 4,
}) async {
  final picker = ImagePicker();
  final xfiles = await picker.pickMultiImage(
    maxWidth: 1024,
    maxHeight: 1024,
    imageQuality: 85,
  );
  final out = <Uint8List>[];
  for (final xf in xfiles.take(maxImages)) {
    final bytes = await xf.readAsBytes();
    if (bytes.isNotEmpty) {
      out.add(bytes);
    }
  }
  return out;
}
