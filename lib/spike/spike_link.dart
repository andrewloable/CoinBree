import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_pear/flutter_pear.dart';

import '../sync/handshake.dart';
import '../sync/hello_timeout_policy.dart';
import '../sync/key_derivation.dart';
import '../sync/peer_channel.dart';
import '../sync/qr_payload.dart';
import '../sync/sync_key.dart';
import 'spike_node.dart';

const _linkLife = Duration(minutes: 2);

/// Linking by QR code in both directions. A link code works once and
/// expires after two minutes.
class SpikeLink {
  SpikeLink(this.node);

  final SpikeNode node;
  final _policy = HelloTimeoutPolicy();
  PearSwarm? _swarm;
  Timer? _expiry;
  LinkPayload? _scanned;

  /// While a scanned link is in progress, a connection from the public key
  /// in the QR code belongs to the link flow, whichever swarm it is on.
  bool claims(PearConnection c) {
    final p = _scanned;
    return p != null && _same(c.remotePublicKey.bytes, p.publicKey);
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> _leave() async {
    _expiry?.cancel();
    final s = _swarm;
    _swarm = null;
    await s?.leave();
  }

  // ---- The new device shows a link code ----

  Future<String?> showLinkCode() async {
    final port = node.port;
    final me = node.publicKey;
    if (port == null || me == null) {
      node.log('Not started yet');
      return null;
    }
    await _leave();
    final r = Random.secure();
    final code = Uint8List.fromList(List.generate(16, (_) => r.nextInt(256)));
    final payload = LinkPayload(code, me.bytes).encode();
    final shown = Stopwatch()..start();
    final swarm = await port.join(PearKey(deriveTopic(code)));
    _swarm = swarm;
    swarm.connections.listen((c) => unawaited(_offer(c, code, shown)));
    _expiry = Timer(_linkLife, () async {
      if (_swarm != swarm) return;
      await _leave();
      node.log('link code expired');
    });
    node.log(
      'link code shown: ${payload.length} characters, '
      'starts ${payload.substring(0, 12)}',
    );
    return payload;
  }

  Future<void> _offer(PearConnection c, Uint8List code, Stopwatch shown) async {
    final channel = PeerChannel(c);
    HandshakeResult? outcome;
    final ok = await admit(
      port: node.port!,
      channel: channel,
      policy: _policy,
      authKey: deriveAuthKey(code),
      ownPublicKey: node.publicKey!,
      deviceId: node.publicKey!.hex,
      deviceName: SpikeNode.platformName,
      onResult: (r) => outcome = r,
    );
    if (ok == null) {
      node.log('link handshake: ${outcome?.runtimeType ?? 'blocked'}');
      return;
    }
    try {
      final m = await channel.next().timeout(_linkLife);
      if (m['t'] != 'key' || m['key'] is! String) {
        throw const FormatException('not a key message');
      }
      final key = SyncKey.parse(m['key'] as String);
      node.log(
        'key received from ${ok.remoteName} '
        '${shown.elapsedMilliseconds} ms after the code was shown',
      );
      await channel.close();
      await _leave();
      node.key = key;
      await node.join();
    } on Object {
      node.log('link: no key received');
      await channel.close();
    }
  }

  // ---- A linked device scans ----

  Future<void> onScanned(String text) async {
    final QrPayload payload;
    try {
      payload = QrPayload.parse(text);
    } on QrPayloadException catch (e) {
      node.log(
        e.problem == QrProblem.unknownVersion
            ? 'Update CoinBree on both devices'
            : 'Not a CoinBree code',
      );
      return;
    }
    switch (payload) {
      case KeyPayload(:final key):
        node.key = key;
        node.log('Key scanned');
        await node.join();
      case LinkPayload():
        await _link(payload);
    }
  }

  Future<void> _link(LinkPayload p) async {
    final port = node.port;
    if (port == null) {
      node.log('Not started yet');
      return;
    }
    if (node.key == null) {
      node.log(
        'That device is new too. Set up one of them first, then link the other.',
      );
      return;
    }
    await _leave();
    _scanned = p;
    final swarm = await port.join(
      PearKey(deriveTopic(p.linkCode)),
      announce: false,
      acceptUnannounced: false,
    );
    _swarm = swarm;
    swarm.connections.listen((c) {
      if (claims(c)) {
        unawaited(handleLinkConnection(c, 'link swarm'));
      } else {
        node.log('link swarm: unexpected peer, closed');
        unawaited(c.close());
      }
    });
    _expiry = Timer(_linkLife, () async {
      if (_swarm != swarm) return;
      _scanned = null;
      await _leave();
      node.log('link code expired');
    });
    node.log('link: looking for the new device');
  }

  /// Sends the sync key, but only after an accepted handshake and only to
  /// the public key from the QR code.
  Future<void> handleLinkConnection(PearConnection c, String arrivedOn) async {
    final p = _scanned;
    if (p == null) return;
    node.log('link connection arrived on the $arrivedOn');
    final channel = PeerChannel(c);
    final ok = await admit(
      port: node.port!,
      channel: channel,
      policy: _policy,
      authKey: deriveAuthKey(p.linkCode),
      ownPublicKey: node.publicKey!,
      deviceId: node.publicKey!.hex,
      deviceName: SpikeNode.platformName,
    );
    if (ok != null && _same(channel.remotePublicKey.bytes, p.publicKey)) {
      await channel.send({'t': 'key', 'key': node.key!.compact});
      node.log('key sent to ${ok.remoteName}');
    } else {
      await channel.close();
      node.log('wrong device, key not sent');
    }
    _scanned = null;
    await _leave();
  }
}
