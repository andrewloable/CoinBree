import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_pear/flutter_pear.dart';

import 'hello_timeout_policy.dart';
import 'key_derivation.dart';
import 'p2p_port.dart';
import 'peer_channel.dart';

sealed class HandshakeResult {
  const HandshakeResult();
}

final class HandshakeAccepted extends HandshakeResult {
  const HandshakeAccepted(this.remoteDeviceId, this.remoteName);
  final String remoteDeviceId;
  final String remoteName;
}

final class HandshakeRejected extends HandshakeResult {
  const HandshakeRejected();
}

final class HandshakeTimedOut extends HandshakeResult {
  const HandshakeTimedOut();
}

final _hex64 = RegExp(r'^[0-9a-f]{64}$');

String _hex(Uint8List b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

Uint8List _unhex(String h) => Uint8List.fromList([
  for (var i = 0; i < h.length; i += 2)
    int.parse(h.substring(i, i + 2), radix: 16),
]);

/// Sends our hello and checks the peer's. Closes nothing.
Future<HandshakeResult> runHandshake({
  required PeerChannel channel,
  required Uint8List authKey,
  required PearKey ownPublicKey,
  required String deviceId,
  required String deviceName,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final Map<String, Object?> m;
  try {
    final proof = helloProof(
      authKey: authKey,
      ownPublicKey: ownPublicKey.bytes,
      remotePublicKey: channel.remotePublicKey.bytes,
    );
    await channel.send({
      't': 'hello',
      'device': deviceId,
      'name': deviceName,
      'proof': _hex(proof),
    });
    m = await channel.next().timeout(timeout);
  } on ChannelClosed {
    return const HandshakeTimedOut();
  } on TimeoutException {
    return const HandshakeTimedOut();
  } on PearException {
    return const HandshakeTimedOut();
  }
  final device = m['device'];
  final name = m['name'];
  final proof = m['proof'];
  if (m['t'] != 'hello' ||
      device is! String ||
      name is! String ||
      name.length > 64 ||
      proof is! String ||
      !_hex64.hasMatch(proof.toLowerCase())) {
    return const HandshakeRejected();
  }
  final expected = helloProof(
    authKey: authKey,
    ownPublicKey: channel.remotePublicKey.bytes,
    remotePublicKey: ownPublicKey.bytes,
  );
  if (!constantTimeEquals(_unhex(proof.toLowerCase()), expected)) {
    return const HandshakeRejected();
  }
  return HandshakeAccepted(device, name);
}

/// Runs the handshake and acts on the result: refuse a wrong proof, back off
/// a peer whose hellos keep timing out. [onResult] hears the result once
/// admit has acted on it; it is not called when the policy says no.
Future<HandshakeAccepted?> admit({
  required P2pPort port,
  required PeerChannel channel,
  required HelloTimeoutPolicy policy,
  required Uint8List authKey,
  required PearKey ownPublicKey,
  required String deviceId,
  required String deviceName,
  Duration timeout = const Duration(seconds: 5),
  void Function(HandshakeResult result)? onResult,
}) async {
  final remote = channel.remotePublicKey;
  if (!policy.shouldAttempt(remote.hex)) {
    await channel.close();
    return null;
  }
  final result = await runHandshake(
    channel: channel,
    authKey: authKey,
    ownPublicKey: ownPublicKey,
    deviceId: deviceId,
    deviceName: deviceName,
    timeout: timeout,
  );
  switch (result) {
    case HandshakeAccepted():
      policy.recordSuccess(remote.hex);
    case HandshakeRejected():
      await channel.close();
      await port.refusePeer(remote);
    case HandshakeTimedOut():
      await channel.close();
      policy.recordTimeout(remote.hex);
  }
  onResult?.call(result);
  return result is HandshakeAccepted ? result : null;
}
