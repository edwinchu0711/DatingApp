import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart';

Future<Uint8List> compressWebp(
  Uint8List bytes, {
  required int width,
  required int height,
  required int quality,
}) async {
  ImageBitmap? bitmap;
  try {
    final source = Blob(<JSAny>[bytes.toJS].toJS);
    bitmap = await window.createImageBitmap(source).toDart;

    final canvas = HTMLCanvasElement()
      ..width = width
      ..height = height;
    final context = canvas.getContext('2d') as CanvasRenderingContext2D?;
    if (context == null) {
      throw StateError('Browser 2D canvas is unavailable');
    }
    context.drawImage(bitmap, 0, 0, width, height);

    final encoded = Completer<Blob>();
    final BlobCallback callback = (Blob blob) {
      if (!encoded.isCompleted) encoded.complete(blob);
    }.toJS;
    canvas.toBlob(callback, 'image/webp', (quality / 100).toJS);
    final blob = await encoded.future.timeout(const Duration(seconds: 20));
    if (blob.type.isNotEmpty && blob.type != 'image/webp') {
      throw UnsupportedError('Browser returned ${blob.type} instead of WebP');
    }
    final buffer = await blob.arrayBuffer().toDart;
    return buffer.toDart.asUint8List();
  } finally {
    bitmap?.close();
  }
}
