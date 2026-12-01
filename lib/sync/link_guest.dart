import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_pear/flutter_pear.dart';

import 'handshake.dart';
import 'key_derivation.dart';
import 'p2p_port.dart';
import 'peer_channel.dart';
import 'qr_payload.dart';
import 'sync_key.dart';

sealed class GuestEvent {
  const GuestEvent();
}

/// The runtime is starting (on a first desktop launch, with a download).
final class GuestPreparing extends GuestEvent {
  const GuestPreparing();
}

final class GuestShowing extends GuestEvent {
  const GuestShowing(this.payload, this.expiresAt);
  final LinkPayload payload;
  final DateTime expiresAt;
}

final class GuestLinked extends GuestEvent {
  const GuestLinked(this.key, this.linkedBy);
  final SyncKey key;

  /// The name of the device that sent the key, from its hello.
  final String linkedBy;
}

final class GuestExpired extends GuestEvent {
  const GuestExpired();
}

final class GuestFailed extends GuestEvent {
  const GuestFailed();
}

/// The new device's side of linking: show a one-time link code, wait on the
/// topic derived from it for a device that proves the code and sends the
/// sync key. The code works once and expires after [lifetime].
final class LinkGuest {
  LinkGuest({
    required this.portFactory,
    required this.deviceName,
    Random? random,
    this.lifetime = const Duration(minutes: 2),
    this.helloTimeout = const Duration(seconds: 5),
    this.keyWait = const Duration(seconds: 10),
  }) : _random = random ?? Random.secure();

  final Future<P2pPort> Function() portFactory;
  final String deviceName;
  final Random _random;
  final Duration lifetime;
  final Duration helloTimeout;

  /// How long an admitted device has to send the key.
  final Duration keyWait;

  final _events = StreamController<GuestEvent>();
  P2pPort? _port;
  PearSwarm? _swarm;
  StreamSubscription<PearConnection>? _sub;
  Timer? _timer;
  var _done = false;

  /// The started port, handed on to the engine so the runtime is not started
  /// twice. Linking never disposes it.
  P2pPort? get port => _port;

  Stream<GuestEvent> start() {
    unawaited(_run());
    return _events.stream;
  }

  Future<void> _run() async {
    _events.add(const GuestPreparing());
    final PearKey ownKey;
    final Uint8List code;
    try {
      final port = _port = await portFactory();
      ownKey = await port.publicKey();
      code = Uint8List.fromList(List.generate(16, (_) => _random.nextInt(256)));
      _swarm = await port.join(PearKey(deriveTopic(code)));
    } on Object {
      await _finish(const GuestFailed());
      return;
    }
    if (_done) return;
    _events.add(
      GuestShowing(
        LinkPayload(code, ownKey.bytes),
        DateTime.now().add(lifetime),
      ),
    );
    final authKey = deriveAuthKey(code);
    _sub = _swarm!.connections.listen(
      (c) => unawaited(_onConnection(c, authKey, ownKey)),
    );
    _timer = Timer(lifetime, () => unawaited(_finish(const GuestExpired())));
  }

  Future<void> _onConnection(
    PearConnection c,
    Uint8List authKey,
    PearKey ownKey,
  ) async {
    final channel = PeerChannel(c);
    // A failed link handshake only closes the connection: the peer may be one
    // of the user's devices on another path, so it is never refused.
    final result = await runHandshake(
      channel: channel,
      authKey: authKey,
      ownPublicKey: ownKey,
      deviceId: '',
      deviceName: deviceName,
      timeout: helloTimeout,
    );
    if (result is! HandshakeAccepted || _done) {
      await channel.close();
      return;
    }
    SyncKey? key;
    try {
      final m = await channel.next().timeout(keyWait);
      final text = m['key'];
      if (m['t'] == 'key' && text is String) key = SyncKey.parse(text);
    } on Object {
      key = null;
    }
    await channel.close();
    if (key != null && !_done) {
      await _finish(GuestLinked(key, result.remoteName));
    }
  }

  /// Leaves the link topic, so the code cannot be used again, then emits
  /// [event] (none for a cancel) and closes the stream.
  Future<void> _finish(GuestEvent? event) async {
    if (_done) return;
    _done = true;
    _timer?.cancel();
    await _sub?.cancel();
    await _swarm?.leave();
    if (event != null) _events.add(event);
    await _events.close();
  }

  Future<void> cancel() => _finish(null);
}
