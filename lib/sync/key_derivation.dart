import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

// The labels are fixed forever: changing one cuts existing devices off.
Uint8List _hmac(Uint8List secret, List<int> message) =>
    Uint8List.fromList(Hmac(sha256, secret).convert(message).bytes);

Uint8List _label(Uint8List secret, String label) =>
    _hmac(secret, utf8.encode(label));

/// Where devices look for each other.
Uint8List deriveTopic(Uint8List secret) => _label(secret, 'coinbree/v1/topic');

/// How devices prove they hold the key.
Uint8List deriveAuthKey(Uint8List secret) => _label(secret, 'coinbree/v1/auth');

/// Encrypts every log entry.
Uint8List deriveDataKey(Uint8List secret) => _label(secret, 'coinbree/v1/data');

/// The name of this device's log for this key.
String deriveLogName(Uint8List secret) {
  final hex = _label(
    secret,
    'coinbree/v1/log',
  ).take(4).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return 'coinbree-log-$hex';
}

/// Bound to both public keys of one connection, so it cannot be replayed.
Uint8List helloProof({
  required Uint8List authKey,
  required Uint8List ownPublicKey,
  required Uint8List remotePublicKey,
}) => _hmac(authKey, [
  ...utf8.encode('hello'),
  ...ownPublicKey,
  ...remotePublicKey,
]);

/// No early exit once the lengths match.
bool constantTimeEquals(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}
