import 'dart:typed_data';

import 'package:sodium/sodium.dart';

/// Seals and opens log entries with XChaCha20-Poly1305 and dataKey. A sealed
/// entry is a fresh random 24-byte nonce followed by the ciphertext and its
/// 16-byte tag.
final class LogCipher {
  LogCipher(this._sodium, Uint8List dataKey)
    : _key = _keyFrom(_sodium, dataKey);

  final Sodium _sodium;
  final SecureKey _key;

  // The key's memory is freed on dispose; touching it afterwards crashes the
  // process, so every use checks this first.
  var _disposed = false;

  static SecureKey _keyFrom(Sodium sodium, Uint8List dataKey) {
    if (dataKey.length != sodium.crypto.aeadXChaCha20Poly1305IETF.keyBytes) {
      throw ArgumentError('the data key must be 32 bytes');
    }
    return sodium.secureCopy(dataKey);
  }

  Aead get _aead => _sodium.crypto.aeadXChaCha20Poly1305IETF;

  Uint8List seal(Uint8List plain) {
    if (_disposed) throw StateError('the log cipher was disposed');
    final nonce = _sodium.randombytes.buf(_aead.nonceBytes);
    final body = _aead.encrypt(message: plain, nonce: nonce, key: _key);
    return Uint8List(nonce.length + body.length)
      ..setAll(0, nonce)
      ..setAll(nonce.length, body);
  }

  /// Null when [sealed] is too short or does not authenticate. Never throws:
  /// a hostile entry must not crash the reader.
  Uint8List? open(Uint8List sealed) {
    final n = _aead.nonceBytes;
    if (_disposed || sealed.length < n + _aead.aBytes) return null;
    try {
      return _aead.decrypt(
        cipherText: Uint8List.sublistView(sealed, n),
        nonce: Uint8List.sublistView(sealed, 0, n),
        key: _key,
      );
    } on Object {
      return null;
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _key.dispose();
  }
}
