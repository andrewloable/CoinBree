import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../../sync/qr_decode.dart';
import 'qr_scanner_screen.dart';

/// The back camera as a stream of brightness frames. Listening opens the
/// camera; cancelling closes it. Errors arrive as CameraException (a refused
/// permission, or no camera).
final class CameraFrames {
  final _controller = ValueNotifier<CameraController?>(null);

  Stream<ScanFrame> open() {
    late final StreamController<ScanFrame> out;
    out = StreamController<ScanFrame>(
      onListen: () => unawaited(_start(out)),
      onCancel: _stop,
    );
    return out.stream;
  }

  Future<void> _start(StreamController<ScanFrame> out) async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw CameraException('NoCamera', null);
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
      _controller.value = c;
      await c.startImageStream((image) {
        if (!out.isClosed) out.add(_frame(image));
      });
    } on CameraException catch (e) {
      if (!out.isClosed) out.addError(e);
    }
  }

  static ScanFrame _frame(CameraImage image) {
    final p = image.planes.first;
    final luma = image.format.group == ImageFormatGroup.bgra8888
        ? luminanceFromBgra(p.bytes, image.width, image.height, p.bytesPerRow)
        : luminanceFromPlane(p.bytes, image.width, image.height, p.bytesPerRow);
    return ScanFrame(luma, image.width, image.height);
  }

  Future<void> _stop() async {
    final c = _controller.value;
    _controller.value = null;
    if (c == null) return;
    if (c.value.isStreamingImages) await c.stopImageStream();
    await c.dispose();
  }

  Widget preview() => ValueListenableBuilder<CameraController?>(
    valueListenable: _controller,
    builder: (_, c, _) => c == null
        ? const ColoredBox(color: Color(0xFF000000))
        : CameraPreview(c),
  );
}
