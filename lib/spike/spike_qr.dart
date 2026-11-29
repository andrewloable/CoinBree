import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:zxing2/qrcode.dart';

/// A QR code for [data], at least 240 logical pixels wide.
Widget qrCode(String data) => QrImageView(
  data: data,
  size: 260,
  backgroundColor: const Color(0xFFFFFFFF),
);

/// A grey image of [width] x [height], one byte per pixel, rows [stride]
/// bytes apart (the camera's Y plane, or luminance made from BGRA).
class _Luma extends LuminanceSource {
  _Luma(this._bytes, this._stride, super.width, super.height);

  final Uint8List _bytes;
  final int _stride;

  @override
  Int8List getRow(int y, Int8List? row) {
    final r = (row != null && row.length >= width) ? row : Int8List(width);
    for (var x = 0; x < width; x++) {
      r[x] = _bytes[y * _stride + x];
    }
    return r;
  }

  @override
  Int8List getMatrix() {
    final m = Int8List(width * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        m[y * width + x] = _bytes[y * _stride + x];
      }
    }
    return m;
  }
}

String? _decode(LuminanceSource source) {
  try {
    return QRCodeReader().decode(BinaryBitmap(HybridBinarizer(source))).text;
  } on ReaderException {
    return null;
  }
}

/// Luminance from 4-byte BGRA pixels.
Uint8List _lumaFromBgra(Uint8List bgra, int stride, int width, int height) {
  final out = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = y * stride + x * 4;
      out[y * width + x] =
          (bgra[i] * 29 + bgra[i + 1] * 150 + bgra[i + 2] * 77) >> 8;
    }
  }
  return out;
}

String? decodeCameraImage(CameraImage image) {
  final p = image.planes.first;
  if (image.format.group == ImageFormatGroup.bgra8888) {
    final luma = _lumaFromBgra(
      p.bytes,
      p.bytesPerRow,
      image.width,
      image.height,
    );
    return _decode(_Luma(luma, image.width, image.width, image.height));
  }
  return _decode(_Luma(p.bytes, p.bytesPerRow, image.width, image.height));
}

/// Draws [data] as a QR code and reads it back with zxing2, so a run can
/// show that the code the spike shows is one the scanner can read.
Future<String?> qrRoundTrip(String data) async {
  final painter = QrPainter(data: data, version: QrVersions.auto);
  final image = await painter.toImage(400);
  final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final rgba = raw!.buffer.asUint8List();
  // rawRgba is RGBA; swap to the BGRA order _lumaFromBgra reads.
  for (var i = 0; i < rgba.length; i += 4) {
    final r = rgba[i];
    rgba[i] = rgba[i + 2];
    rgba[i + 2] = r;
    // A transparent background reads as white.
    if (rgba[i + 3] == 0) rgba.fillRange(i, i + 3, 255);
  }
  final luma = _lumaFromBgra(rgba, image.width * 4, image.width, image.height);
  return _decode(_Luma(luma, image.width, image.width, image.height));
}

/// The back camera, a few frames a second, until the first QR code.
/// Pops with the text, or with null when the camera could not be used.
class ScanPage extends StatefulWidget {
  const ScanPage({super.key, required this.log});
  final void Function(String) log;

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  CameraController? _camera;
  var _busy = false;
  var _done = false;
  var _last = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final cams = await availableCameras();
      final back = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      final c = CameraController(
        back,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isIOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.yuv420,
      );
      await c.initialize();
      if (!mounted) return await c.dispose();
      setState(() => _camera = c);
      await c.startImageStream(_onFrame);
    } on CameraException catch (e) {
      widget.log(
        e.code == 'CameraAccessDenied'
            ? 'Camera permission refused'
            : 'Camera not available: ${e.code}',
      );
      if (mounted) Navigator.pop(context);
    }
  }

  void _onFrame(CameraImage image) {
    final now = DateTime.now();
    if (_busy || _done || now.difference(_last).inMilliseconds < 250) return;
    _busy = true;
    _last = now;
    final text = decodeCameraImage(image);
    _busy = false;
    if (text == null || _done) return;
    _done = true;
    _camera?.stopImageStream();
    if (mounted) Navigator.pop(context, text);
  }

  @override
  void dispose() {
    _camera?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan')),
    body: _camera == null
        ? const Center(child: CircularProgressIndicator())
        : CameraPreview(_camera!),
  );
}
