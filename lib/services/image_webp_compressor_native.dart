import 'dart:typed_data';

import 'package:flutter_image_compress/flutter_image_compress.dart';

Future<Uint8List> compressWebp(
  Uint8List bytes, {
  required int width,
  required int height,
  required int quality,
}) {
  return FlutterImageCompress.compressWithList(
    bytes,
    minWidth: width,
    minHeight: height,
    quality: quality,
    format: CompressFormat.webp,
    keepExif: false,
    autoCorrectionAngle: true,
  );
}
