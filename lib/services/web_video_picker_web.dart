import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'web_video_picker.dart';

/// Opens the native browser / iPhone Photos video picker (`accept="video/*"`)
/// and returns the selected video's bytes and metadata, or null if canceled.
Future<PickedVideoFile?> pickVideoFileForImport() async {
  final completer = Completer<PickedVideoFile?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'video/*'
    ..style.display = 'none';

  void cleanup() {
    input.remove();
  }

  void completeOnce(PickedVideoFile? value) {
    if (!completer.isCompleted) {
      cleanup();
      completer.complete(value);
    }
  }

  input.addEventListener(
    'change',
    ((web.Event _) {
      final files = input.files;
      if (files == null || files.length == 0) {
        completeOnce(null);
        return;
      }
      final file = files.item(0);
      if (file == null) {
        completeOnce(null);
        return;
      }
      file.arrayBuffer().toDart.then((jsBuf) {
        final bytes = jsBuf.toDart.asUint8List();
        final mime = file.type.trim().isNotEmpty ? file.type.trim() : 'video/mp4';
        completeOnce(
          PickedVideoFile(
            name: file.name.trim().isNotEmpty ? file.name.trim() : 'video.mp4',
            bytes: bytes,
            mimeType: mime,
          ),
        );
      }).catchError((_) {
        completeOnce(null);
      });
    }).toJS,
  );

  input.addEventListener(
    'cancel',
    ((web.Event _) {
      completeOnce(null);
    }).toJS,
  );

  web.document.body?.append(input);
  input.click();

  return completer.future;
}
