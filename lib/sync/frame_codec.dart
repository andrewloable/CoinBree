import 'dart:convert';
import 'dart:typed_data';

/// The largest JSON body a frame may carry.
const maxFrameBytes = 65536;

enum FrameProblem { tooLarge, notJson, notAnObject }

final class FrameException implements Exception {
  const FrameException(this.problem);
  final FrameProblem problem;
}

/// A 4-byte big-endian length, then that many bytes of UTF-8 JSON.
Uint8List encodeFrame(Map<String, Object?> message) {
  final body = utf8.encode(jsonEncode(message));
  if (body.length > maxFrameBytes) {
    throw const FrameException(FrameProblem.tooLarge);
  }
  final out = Uint8List(4 + body.length);
  ByteData.sublistView(out).setUint32(0, body.length);
  out.setRange(4, out.length, body);
  return out;
}

/// Turns chunks of bytes into messages. Dead after its first error.
final class FrameDecoder {
  FrameDecoder({this.maxBytes = maxFrameBytes});

  final int maxBytes;
  var _buffer = Uint8List(0);
  var _dead = false;

  List<Map<String, Object?>> add(Uint8List chunk) {
    if (_dead) throw StateError('the frame decoder failed earlier');
    _buffer = Uint8List.fromList([..._buffer, ...chunk]);
    final out = <Map<String, Object?>>[];
    try {
      while (_buffer.length >= 4) {
        final n = ByteData.sublistView(_buffer).getUint32(0);
        if (n > maxBytes) throw const FrameException(FrameProblem.tooLarge);
        if (_buffer.length < 4 + n) break;
        out.add(_parse(Uint8List.sublistView(_buffer, 4, 4 + n)));
        _buffer = Uint8List.sublistView(_buffer, 4 + n);
      }
    } catch (_) {
      _dead = true;
      _buffer = Uint8List(0);
      rethrow;
    }
    return out;
  }

  static Map<String, Object?> _parse(Uint8List body) {
    final Object? value;
    try {
      value = jsonDecode(utf8.decode(body));
    } on FormatException {
      throw const FrameException(FrameProblem.notJson);
    }
    if (value is! Map<String, Object?>) {
      throw const FrameException(FrameProblem.notAnObject);
    }
    return value;
  }
}
