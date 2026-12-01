import 'dart:typed_data';

import 'package:zxing2/qrcode.dart';

/// One byte of brightness per pixel, rows [width] bytes apart.
final class _Luma extends LuminanceSource {
  _Luma(this._bytes, super.width, super.height);

  final Uint8List _bytes;

  @override
  Int8List getRow(int y, Int8List? row) {
    final r = (row != null && row.length >= width) ? row : Int8List(width);
    for (var x = 0; x < width; x++) {
      r[x] = _bytes[y * width + x];
    }
    return r;
  }

  @override
  Int8List getMatrix() => Int8List.fromList(_bytes.sublist(0, width * height));
}

/// Reads a QR code from a frame's brightness values with zxing2 (pure Dart,
/// so nothing is sent anywhere). Null when there is no readable code.
String? decodeQr({
  required Uint8List luminance,
  required int width,
  required int height,
}) {
  if (luminance.length < width * height) {
    throw ArgumentError('fewer brightness values than pixels');
  }
  final hints = DecodeHints()..put(DecodeHintType.tryHarder);
  try {
    return QRCodeReader()
        .decode(
          BinaryBitmap(HybridBinarizer(_Luma(luminance, width, height))),
          hints: hints,
        )
        .text;
  } on Object {
    return null;
  }
}

/// Brightness from an iOS frame's 4-byte BGRA pixels.
Uint8List luminanceFromBgra(
  Uint8List bgra,
  int width,
  int height,
  int bytesPerRow,
) {
  final out = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = y * bytesPerRow + x * 4;
      out[y * width + x] =
          (29 * bgra[i] + 150 * bgra[i + 1] + 77 * bgra[i + 2]) >> 8;
    }
  }
  return out;
}

/// An Android frame's Y plane without the padding at the end of each row.
Uint8List luminanceFromPlane(
  Uint8List plane,
  int width,
  int height,
  int bytesPerRow,
) {
  final out = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    out.setRange(y * width, (y + 1) * width, plane, y * bytesPerRow);
  }
  return out;
}
