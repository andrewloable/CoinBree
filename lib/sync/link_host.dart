import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_pear/flutter_pear.dart';

import 'handshake.dart';
import 'key_derivation.dart';
import 'p2p_port.dart';
import 'peer_channel.dart';
import 'qr_payload.dart';
import 'sync_key_store.dart';

enum GiveResult { sent, noKeyHere, timedOut, alreadyUsed }

final class GiveOutcome {
  const GiveOutcome(this.result, [this.deviceName]);
  final GiveResult result;

  /// The new device's name, when the key was sent.
  final String? deviceName;
}

/// The linked device's side of linking: after scanning a new device's code,
/// send it the sync key, but only over a connection from the public key in
/// the code, after the proof handshake. A scanned code is used once.
final class LinkHost {
  LinkHost({
    required this.keys,
    required this.port,
    required this.deviceId,
    required this.deviceName,
    this.lifetime = const Duration(minutes: 2),
    this.helloTimeout = const Duration(seconds: 5),
  });

  final SyncKeyStore keys;
  final P2pPort port;
  final String deviceId;
  final String deviceName;
  final Duration lifetime;
  final Duration helloTimeout;
  final _used = <String>{};

  /// [claimed] carries connections from the new device that arrive on the
  /// sync topic instead (the engine's claimConnectionsFrom).
  Future<GiveOutcome> give(
    LinkPayload payload, {
    Stream<PearConnection>? claimed,
  }) async {
    final key = await keys.read();
    if (key == null) return const GiveOutcome(GiveResult.noKeyHere);
    final code = PearKey(deriveTopic(payload.linkCode)).hex;
    if (_used.contains(code)) return const GiveOutcome(GiveResult.alreadyUsed);
    final ownKey = await port.publicKey();
    final authKey = deriveAuthKey(payload.linkCode);
    final outcome = Completer<GiveOutcome>();
    void finish(GiveOutcome o) {
      if (!outcome.isCompleted) outcome.complete(o);
    }

    Future<void> handle(PearConnection c) async {
      final channel = PeerChannel(c);
      // Someone who photographed the code knows the link code but cannot be
      // this public key.
      if (outcome.isCompleted ||
          !listEquals(c.remotePublicKey.bytes, payload.publicKey)) {
        await channel.close();
        return;
      }
      // A failed link handshake closes the connection and refuses no one.
      final r = await runHandshake(
        channel: channel,
        authKey: authKey,
        ownPublicKey: ownKey,
        deviceId: deviceId,
        deviceName: deviceName,
        timeout: helloTimeout,
      );
      if (r is! HandshakeAccepted || outcome.isCompleted) {
        await channel.close();
        return;
      }
      await channel.send({'t': 'key', 'key': key.compact});
      finish(GiveOutcome(GiveResult.sent, r.remoteName));
    }

    final swarm = await port.join(
      PearKey(deriveTopic(payload.linkCode)),
      announce: false,
      acceptUnannounced: false,
    );
    final subs = [
      swarm.connections.listen((c) => unawaited(handle(c))),
      if (claimed != null) claimed.listen((c) => unawaited(handle(c))),
    ];
    final timer = Timer(
      lifetime,
      () => finish(const GiveOutcome(GiveResult.timedOut)),
    );
    final result = await outcome.future;
    timer.cancel();
    for (final s in subs) {
      await s.cancel();
    }
    await swarm.leave();
    if (result.result == GiveResult.sent) _used.add(code);
    return result;
  }
}
