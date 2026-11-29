import 'dart:typed_data';

import 'sync_key.dart';

enum QrProblem { notCoinBree, unknownVersion, malformed }

final class QrPayloadException implements Exception {
  const QrPayloadException(this.problem);
  final QrProblem problem;

  /// Names the problem only, never the scanned text.
  @override
  String toString() => 'QrPayloadException(${problem.name})';
}

const _malformed = QrPayloadException(QrProblem.malformed);
final _version = RegExp(r'^[a-z][0-9]+$');
final _hex = RegExp(r'^[0-9a-fA-F]{64}$');

/// What a CoinBree QR code carries. The formats are part of the wire format.
sealed class QrPayload {
  const QrPayload();

  String encode();

  static QrPayload parse(String text) {
    final t = text.trim();
    if (!t.startsWith('coinbree:')) {
      throw const QrPayloadException(QrProblem.notCoinBree);
    }
    final rest = t.substring('coinbree:'.length);
    final colon = rest.indexOf(':');
    if (colon < 0) throw _malformed;
    final marker = rest.substring(0, colon);
    final body = rest.substring(colon + 1);
    try {
      switch (marker) {
        case 'k1':
          if (body.length != 28) throw _malformed;
          return KeyPayload(SyncKey.parse(body));
        case 'l1':
          final parts = body.split(':');
          if (parts.length != 2 || !_hex.hasMatch(parts[1])) throw _malformed;
          final code = base32Decode(parts[0], 16);
          final key = Uint8List.fromList([
            for (var i = 0; i < 64; i += 2)
              int.parse(parts[1].substring(i, i + 2), radix: 16),
          ]);
          return LinkPayload(code, key);
      }
    } on FormatException {
      throw _malformed;
    }
    if (_version.hasMatch(marker)) {
      throw const QrPayloadException(QrProblem.unknownVersion);
    }
    throw _malformed;
  }
}

/// coinbree:k1: and the sync key's 28 characters.
final class KeyPayload extends QrPayload {
  const KeyPayload(this.key);
  final SyncKey key;

  @override
  String encode() => 'coinbree:k1:${key.compact}';
}

/// coinbree:l1:, the link code in Base32, :, the public key in hex.
final class LinkPayload extends QrPayload {
  LinkPayload(this.linkCode, this.publicKey) {
    if (linkCode.length != 16 || publicKey.length != 32) {
      throw ArgumentError('a link code is 16 bytes and a public key 32');
    }
  }

  final Uint8List linkCode;
  final Uint8List publicKey;

  @override
  String encode() =>
      'coinbree:l1:${base32Encode(linkCode)}:'
      '${publicKey.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
}
