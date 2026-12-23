import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Resizes and compresses an uploaded image on Web via an offscreen HTML5
/// `<canvas>` to at most [maxDimension]px on the longest edge as JPEG at
/// [quality] (default `1024px`, `0.82`).
Future<({Uint8List bytes, String base64Data, String mimeType})>
    compressImageForChat(
  Uint8List rawBytes, {
  int maxDimension = 1024,
  double quality = 0.82,
}) async {
  try {
    final blob = web.Blob(
      <JSAny>[rawBytes.toJS].toJS,
      web.BlobPropertyBag(type: 'image/jpeg'),
    );
    final objectUrl = web.URL.createObjectURL(blob);

    try {
      final img = web.HTMLImageElement();
      final completer = Completer<void>();

      img.onload = ((web.Event _) {
        if (!completer.isCompleted) completer.complete();
      }).toJS;
      img.onerror = ((web.Event _) {
        if (!completer.isCompleted) {
          completer.completeError(Exception('Image decode failed'));
        }
      }).toJS;
      img.src = objectUrl;

      await completer.future.timeout(const Duration(seconds: 10));

      final srcW = img.naturalWidth;
      final srcH = img.naturalHeight;
      if (srcW <= 0 || srcH <= 0) {
        return (
          bytes: rawBytes,
          base64Data: base64Encode(rawBytes),
          mimeType: 'image/jpeg',
        );
      }

      final longest = math.max(srcW, srcH);
      final scale = longest > maxDimension ? maxDimension / longest : 1.0;
      final targetW = (srcW * scale).round().clamp(1, maxDimension);
      final targetH = (srcH * scale).round().clamp(1, maxDimension);

      final canvas = web.HTMLCanvasElement()
        ..width = targetW
        ..height = targetH;
      final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
      if (ctx == null) {
        return (
          bytes: rawBytes,
          base64Data: base64Encode(rawBytes),
          mimeType: 'image/jpeg',
        );
      }

      ctx.drawImage(img, 0, 0, targetW.toDouble(), targetH.toDouble());
      final dataUrl = canvas.toDataURL('image/jpeg', quality.toJS);
      final commaIdx = dataUrl.indexOf(',');
      if (commaIdx != -1 && commaIdx < dataUrl.length - 1) {
        final b64 = dataUrl.substring(commaIdx + 1);
        final outBytes = base64Decode(b64);
        return (
          bytes: outBytes,
          base64Data: b64,
          mimeType: 'image/jpeg',
        );
      }
    } finally {
      web.URL.revokeObjectURL(objectUrl);
    }
  } catch (_) {
    // Graceful fallback to original bytes
  }

  return (
    bytes: rawBytes,
    base64Data: base64Encode(rawBytes),
    mimeType: 'image/jpeg',
  );
}

/// Opens a native multi-select photo picker (`accept="image/*"`, `multiple: true`)
/// on Web / iOS Safari and returns up to [maxImages] selected raw image byte arrays.
Future<List<Uint8List>> pickMultipleImagesFromLibrary({
  int maxImages = 4,
}) async {
  final completer = Completer<List<Uint8List>>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/*'
    ..multiple = true
    ..style.display = 'none';

  void completeOnce(List<Uint8List> value) {
    if (!completer.isCompleted) {
      input.remove();
      completer.complete(value);
    }
  }

  input.addEventListener(
    'change',
    ((web.Event _) {
      final files = input.files;
      if (files == null || files.length == 0) {
        completeOnce(const []);
        return;
      }
      final count = math.min(files.length, maxImages);
      Future<void>(() async {
        final results = <Uint8List>[];
        for (var i = 0; i < count; i++) {
          final file = files.item(i);
          if (file == null) continue;
          try {
            final jsBuf = await file.arrayBuffer().toDart;
            final bytes = jsBuf.toDart.asUint8List();
            if (bytes.isNotEmpty) {
              results.add(bytes);
            }
          } catch (_) {
            // Skip unreadable file cleanly
          }
        }
        completeOnce(results);
      });
    }).toJS,
  );

  input.addEventListener(
    'cancel',
    ((web.Event _) {
      completeOnce(const []);
    }).toJS,
  );

  web.document.body?.append(input);
  input.click();

  return completer.future;
}
