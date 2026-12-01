import 'dart:math';
import 'dart:typed_data';

import 'package:coinbree/sync/qr_decode.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr/qr.dart';

/// [text] as a brightness image: each module a square of [scale] pixels,
/// dark 0 and light 255, with a light border of four modules.
({Uint8List luma, int size}) qrImage(String text, int scale) {
  final image = QrImage(
    QrCode.fromData(data: text, errorCorrectLevel: QrErrorCorrectLevel.L),
  );
  final modules = image.moduleCount + 8;
  final size = modules * scale;
  final luma = Uint8List(size * size)..fillRange(0, size * size, 255);
  for (var y = 0; y < image.moduleCount; y++) {
    for (var x = 0; x < image.moduleCount; x++) {
      if (!image.isDark(y, x)) continue;
      for (var dy = 0; dy < scale; dy++) {
        final row = ((y + 4) * scale + dy) * size;
        luma.fillRange(row + (x + 4) * scale, row + (x + 5) * scale, 0);
      }
    }
  }
  return (luma: luma, size: size);
}

String? decode(({Uint8List luma, int size}) i) =>
    decodeQr(luminance: i.luma, width: i.size, height: i.size);

void main() {
  const keyText = 'coinbree:k1:000G40R40M30E209185GR38E1W73';
  final linkText = 'coinbree:l1:${'A' * 26}:${'0123456789abcdef' * 4}';

  test('decodes a key payload', () {
    expect(decode(qrImage(keyText, 6)), keyText);
  });

  test('decodes a link payload', () {
    expect(linkText, hasLength(103));
    expect(decode(qrImage(linkText, 4)), linkText);
  });

  test('decodes a large image', () {
    expect(decode(qrImage(keyText, 12)), keyText);
  });

  test('a blank image gives null', () {
    final luma = Uint8List(200 * 200)..fillRange(0, 200 * 200, 255);
    expect(decodeQr(luminance: luma, width: 200, height: 200), isNull);
  });

  test('a small image is read row by row and gives null', () {
    // Under 40 pixels a side zxing2 reads the image a row at a time.
    final luma = Uint8List(30 * 30)..fillRange(0, 30 * 30, 255);
    expect(decodeQr(luminance: luma, width: 30, height: 30), isNull);
  });

  test('noise gives null', () {
    final r = Random(4);
    final luma = Uint8List.fromList(
      List.generate(200 * 200, (_) => r.nextInt(256)),
    );
    expect(decodeQr(luminance: luma, width: 200, height: 200), isNull);
  });

  test('too few bytes is an error', () {
    expect(
      () => decodeQr(luminance: Uint8List(10), width: 4, height: 4),
      throwsArgumentError,
    );
  });

  test('luminanceFromBgra', () {
    final bgra = Uint8List(12)
      ..setAll(0, [255, 255, 255, 255])
      ..setAll(4, [0, 0, 0, 255]);
    final out = luminanceFromBgra(bgra, 2, 1, 12);
    expect(out, hasLength(2));
    expect(out[0], greaterThanOrEqualTo(254));
    expect(out[1], 0);
  });

  test('luminanceFromBgra drops row padding', () {
    const white = [255, 255, 255, 255], black = [0, 0, 0, 255];
    final bgra = Uint8List.fromList([
      ...white, ...black, 7, 7, 7, 7, //
      ...black, ...white, 7, 7, 7, 7,
    ]);
    final out = luminanceFromBgra(bgra, 2, 2, 12);
    expect(out[0], greaterThanOrEqualTo(254));
    expect((out[1], out[2]), (0, 0));
    expect(out[3], greaterThanOrEqualTo(254));
  });

  test('a code decoded through luminanceFromBgra', () {
    final i = qrImage(keyText, 5);
    final stride = i.size * 4 + 16;
    final bgra = Uint8List(stride * i.size);
    for (var y = 0; y < i.size; y++) {
      for (var x = 0; x < i.size; x++) {
        final v = i.luma[y * i.size + x];
        bgra.setAll(y * stride + x * 4, [v, v, v, 255]);
      }
    }
    final luma = luminanceFromBgra(bgra, i.size, i.size, stride);
    expect(decodeQr(luminance: luma, width: i.size, height: i.size), keyText);
  });

  test('luminanceFromPlane drops row padding', () {
    final plane = Uint8List.fromList([1, 2, 9, 9, 3, 4, 9, 9]);
    expect(luminanceFromPlane(plane, 2, 2, 4), [1, 2, 3, 4]);
  });

  test('a code decoded through luminanceFromPlane', () {
    final i = qrImage(keyText, 5);
    const pad = 16;
    final stride = i.size + pad;
    final plane = Uint8List(stride * i.size);
    for (var y = 0; y < i.size; y++) {
      plane.setRange(y * stride, y * stride + i.size, i.luma, y * i.size);
    }
    final luma = luminanceFromPlane(plane, i.size, i.size, stride);
    expect(decodeQr(luminance: luma, width: i.size, height: i.size), keyText);
  });
}
