import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'chat_image_picker_sheet.dart';

Future<XFile?> pickAvatarImage(BuildContext context) async {
  final selected = await ChatImagePickerSheet.pick(context);
  if (selected == null || !context.mounted) return null;
  final bytes = await selected.readAsBytes();
  if (!context.mounted) return null;
  return Navigator.of(context).push<XFile>(
    MaterialPageRoute(
      builder: (_) => _AvatarPreview(file: selected, bytes: bytes),
    ),
  );
}

class _AvatarPreview extends StatefulWidget {
  final XFile file;
  final Uint8List bytes;
  const _AvatarPreview({required this.file, required this.bytes});
  @override
  State<_AvatarPreview> createState() => _AvatarPreviewState();
}

class _AvatarPreviewState extends State<_AvatarPreview> {
  late XFile _file = widget.file;
  late Uint8List _bytes = widget.bytes;
  bool _busy = false;
  Future<void> _crop() async {
    final result = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(builder: (_) => AvatarCropPage(bytes: _bytes)),
    );
    if (result == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final XFile next;
      if (kIsWeb) {
        next = XFile.fromData(
          result,
          name: 'profile.png',
          mimeType: 'image/png',
        );
      } else {
        final dir = await Directory.systemTemp.createTemp('folks_avatar_');
        final file = await File('${dir.path}/profile.png').writeAsBytes(result);
        next = XFile(file.path, name: 'profile.png', mimeType: 'image/png');
      }
      if (mounted) {
        setState(() {
          _bytes = result;
          _file = next;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('預覽頭像')),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipOval(
                child: Image.memory(
                  _bytes,
                  width: 240,
                  height: 240,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
              const SizedBox(height: 20),
              TextButton.icon(
                onPressed: _busy ? null : _crop,
                icon: const Icon(Icons.crop),
                label: const Text('調整裁切（選用）'),
              ),
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  '確認後，按個人資料的儲存或註冊按鈕才會上傳。',
                  textAlign: TextAlign.center,
                ),
              ),
              FilledButton(
                onPressed: _busy ? null : () => Navigator.pop(context, _file),
                child: const Text('使用這張照片'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Crop coordinates are in decoded image pixels, independent of screen density.
class AvatarCropPage extends StatefulWidget {
  final Uint8List bytes;
  const AvatarCropPage({super.key, required this.bytes});
  @override
  State<AvatarCropPage> createState() => _AvatarCropPageState();
}

class _AvatarCropPageState extends State<AvatarCropPage> {
  ui.Image? _image;
  double _zoom = 1;
  double _startZoom = 1;
  Offset _center = Offset.zero;
  Offset _lastFocal = Offset.zero;
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _decode();
  }

  Future<void> _decode() async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(widget.bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final ratio = math.min(
        1.0,
        2048 / math.max(descriptor.width, descriptor.height),
      );
      final codec = await descriptor.instantiateCodec(
        targetWidth: (descriptor.width * ratio).round(),
        targetHeight: (descriptor.height * ratio).round(),
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() {
        _image = frame.image;
        _center = Offset(frame.image.width / 2, frame.image.height / 2);
      });
    } catch (_) {
      if (mounted) setState(() => _error = '無法裁切此照片，可返回使用原圖或另選照片。');
    }
  }

  Rect get _source {
    final image = _image!;
    final side = math.min(image.width, image.height) / _zoom;
    return Rect.fromCenter(
      center: Offset(
        _center.dx.clamp(side / 2, image.width - side / 2),
        _center.dy.clamp(side / 2, image.height - side / 2),
      ),
      width: side,
      height: side,
    );
  }

  Future<void> _save() async {
    if (_image == null || _saving) return;
    setState(() => _saving = true);
    try {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawImageRect(
        _image!,
        _source,
        const Rect.fromLTWH(0, 0, 800, 800),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(800, 800);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      picture.dispose();
      image.dispose();
      if (mounted && data != null) {
        Navigator.pop(context, data.buffer.asUint8List());
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('調整頭像'),
      actions: [
        TextButton(
          onPressed: _saving || _image == null ? null : _save,
          child: const Text('確定'),
        ),
      ],
    ),
    body: _error != null
        ? Center(child: Text(_error!))
        : _image == null
        ? const Center(child: CircularProgressIndicator())
        : SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = math
                    .min(
                      constraints.maxWidth - 32,
                      math.max(80.0, constraints.maxHeight - 120),
                    )
                    .clamp(80.0, 400.0);
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureDetector(
                        onScaleStart: (d) {
                          _startZoom = _zoom;
                          _lastFocal = d.localFocalPoint;
                        },
                        onScaleUpdate: (d) => setState(() {
                          _zoom = (_startZoom * d.scale).clamp(1, 4);
                          final delta = d.localFocalPoint - _lastFocal;
                          _center -= delta * (_source.width / size);
                          _center = _source.center;
                          _lastFocal = d.localFocalPoint;
                        }),
                        child: CustomPaint(
                          size: Size.square(size),
                          painter: _CropPainter(_image!, _source),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text('拖曳移動照片，雙指或滑桿縮放'),
                      Slider(
                        value: _zoom,
                        min: 1,
                        max: 4,
                        label: '${_zoom.toStringAsFixed(1)}×',
                        onChanged: (value) => setState(() {
                          _zoom = value;
                          _center = _source.center;
                        }),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
  );
}

class _CropPainter extends CustomPainter {
  final ui.Image image;
  final Rect source;
  _CropPainter(this.image, this.source);
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawImageRect(
      image,
      source,
      bounds,
      Paint()..filterQuality = FilterQuality.high,
    );
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect(bounds),
      Path()..addOval(bounds),
    );
    canvas.drawPath(outside, Paint()..color = const Color(0x66000000));
    canvas.drawOval(
      bounds.deflate(1),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      source != old.source || image != old.image;
}
