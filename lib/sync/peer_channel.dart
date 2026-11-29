import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter_pear/flutter_pear.dart';

import 'frame_codec.dart';

/// The connection ended, or the peer sent a bad frame.
final class ChannelClosed implements Exception {
  const ChannelClosed();
}

/// Framed messages over one connection, read one at a time with [next].
final class PeerChannel {
  PeerChannel(this.connection, {int maxBytes = maxFrameBytes})
    : _decoder = FrameDecoder(maxBytes: maxBytes) {
    _sub = connection.data.listen(_onData, onDone: _onEnd);
  }

  final PearConnection connection;
  final FrameDecoder _decoder;
  late final StreamSubscription<Uint8List> _sub;
  final _queue = ListQueue<Map<String, Object?>>();
  Completer<Map<String, Object?>>? _waiting;
  var _ended = false;
  var _closed = false;

  PearKey get remotePublicKey => connection.remotePublicKey;

  Future<void> send(Map<String, Object?> message) =>
      connection.write(encodeFrame(message));

  Future<Map<String, Object?>> next() {
    if (_waiting != null) throw StateError('next() is already waiting');
    if (_queue.isNotEmpty) return Future.value(_queue.removeFirst());
    if (_ended) return Future.error(const ChannelClosed());
    return (_waiting = Completer()).future;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _queue.clear();
    _onEnd();
    await _sub.cancel();
    await connection.close();
  }

  void _onData(Uint8List chunk) {
    final List<Map<String, Object?>> messages;
    try {
      messages = _decoder.add(chunk);
    } on FrameException {
      unawaited(close());
      return;
    }
    for (final m in messages) {
      final w = _waiting;
      if (w != null) {
        _waiting = null;
        w.complete(m);
      } else {
        _queue.add(m);
      }
    }
  }

  void _onEnd() {
    _ended = true;
    final w = _waiting;
    if (w != null) {
      _waiting = null;
      w.completeError(const ChannelClosed());
    }
  }
}
