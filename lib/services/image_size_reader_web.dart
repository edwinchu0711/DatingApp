import 'dart:js_interop';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:web/web.dart';

Future<ui.Size?> readImageSize(Uint8List bytes) async {
  ImageBitmap? bitmap;
  try {
    final blob = Blob(<JSAny>[bytes.toJS].toJS);
    bitmap = await window.createImageBitmap(blob).toDart;
    return ui.Size(bitmap.width.toDouble(), bitmap.height.toDouble());
  } catch (error) {
    debugPrint('Web image size read failed: $error');
    return null;
  } finally {
    bitmap?.close();
  }
}
