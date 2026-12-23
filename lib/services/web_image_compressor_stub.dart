import 'dart:convert';
import 'dart:typed_data';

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
