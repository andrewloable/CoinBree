import 'dart:typed_data';

import 'package:coinbree/sync/handshake.dart';
import 'package:coinbree/sync/hello_timeout_policy.dart';
import 'package:coinbree/sync/key_derivation.dart';
import 'package:coinbree/sync/peer_channel.dart';
import 'package:flutter_pear/flutter_pear.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rpc_p2p_port.dart';

const wait = Duration(seconds: 2);
const short = Duration(milliseconds: 100);

Uint8List secret(int n) => Uint8List.fromList(List.filled(16, n));
String hexOf(Uint8List b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

class Side {
  Side(this.port, this.key, this.channel);
  final RpcP2pPort port;
  final PearKey key;
  final PeerChannel channel;
}

void main() {
  late FakeSwarmHub hub;
  late List<RpcP2pPort> ports;
  var topicN = 0;

  setUp(() {
    hub = FakeSwarmHub();
    ports = [];
  });

  tearDown(() async {
    for (final p in ports) {
      await p.dispose();
    }
  });

  RpcP2pPort newPort() {
    final p = RpcP2pPort(FakeBareWorklet(hub: hub));
    ports.add(p);
    return p;
  }

  /// Connects [a] and [b] on a fresh topic and wraps each connection.
  Future<(Side, Side)> pair(RpcP2pPort a, RpcP2pPort b) async {
    final t = PearCrypto.unsafeTopicFromString('hs-${topicN++}');
    final swarmA = await a.join(t);
    final firstA = swarmA.connections.first;
    final swarmB = await b.join(t);
    final firstB = swarmB.connections.first;
    final ca = await firstA.timeout(wait);
    final cb = await firstB.timeout(wait);
    return (
      Side(a, await a.publicKey(), PeerChannel(ca)),
      Side(b, await b.publicKey(), PeerChannel(cb)),
    );
  }

  Future<HandshakeResult> hs(
    Side s,
    Uint8List auth,
    String device,
    String name, {
    Duration timeout = wait,
  }) => runHandshake(
    channel: s.channel,
    authKey: auth,
    ownPublicKey: s.key,
    deviceId: device,
    deviceName: name,
    timeout: timeout,
  );

  test('two devices with the same key accept each other', () async {
    final (a, b) = await pair(newPort(), newPort());
    final auth = deriveAuthKey(secret(1));
    final results = await Future.wait([
      hs(a, auth, 'dev-a', 'Phone'),
      hs(b, auth, 'dev-b', 'Mac'),
    ]);
    final ra = results[0] as HandshakeAccepted;
    final rb = results[1] as HandshakeAccepted;
    expect((ra.remoteDeviceId, ra.remoteName), ('dev-b', 'Mac'));
    expect((rb.remoteDeviceId, rb.remoteName), ('dev-a', 'Phone'));
  });

  test('a device with a different key is rejected', () async {
    final (a, b) = await pair(newPort(), newPort());
    final results = await Future.wait([
      hs(a, deriveAuthKey(secret(1)), 'dev-a', 'A'),
      hs(b, deriveAuthKey(secret(2)), 'dev-b', 'B'),
    ]);
    expect(results[0], isA<HandshakeRejected>());
    expect(results[1], isA<HandshakeRejected>());
  });

  test('a silent peer times out', () async {
    final (a, _) = await pair(newPort(), newPort());
    final watch = Stopwatch()..start();
    final r = await hs(a, deriveAuthKey(secret(1)), 'a', 'A', timeout: short);
    expect(r, isA<HandshakeTimedOut>());
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(90));
  });

  test('a peer that closes at once times out', () async {
    final (a, b) = await pair(newPort(), newPort());
    await b.channel.close();
    final r = await hs(a, deriveAuthKey(secret(1)), 'a', 'A');
    expect(r, isA<HandshakeTimedOut>());
  });

  test('a proof from another connection is rejected', () async {
    final portA = newPort();
    final aKey = await portA.publicKey();
    final (c, b) = await pair(newPort(), newPort());
    final auth = deriveAuthKey(secret(1));
    // The hello A would send to B, replayed by C.
    final replayed = helloProof(
      authKey: auth,
      ownPublicKey: aKey.bytes,
      remotePublicKey: b.key.bytes,
    );
    final result = hs(b, auth, 'dev-b', 'B');
    await c.channel.send({
      't': 'hello',
      'device': 'dev-a',
      'name': 'A',
      'proof': hexOf(replayed),
    });
    expect(await result, isA<HandshakeRejected>());
  });

  test('a hello with a missing field is rejected', () async {
    final auth = deriveAuthKey(secret(1));
    final good = 'ab' * 32;
    final bad = <Map<String, Object?>>[
      {'t': 'hello', 'device': 'd'},
      {'t': 'hello', 'device': 'd', 'name': 'n', 'proof': 'a' * 10},
      {'t': 'hello', 'device': 'd', 'name': 'n', 'proof': '${'a' * 63}g'},
      {'t': 'hello', 'device': 'd', 'name': 'n' * 65, 'proof': good},
      {'t': 'hello', 'device': 5, 'name': 'n', 'proof': good},
      {'t': 'other', 'device': 'd', 'name': 'n', 'proof': good},
    ];
    for (final m in bad) {
      final (a, b) = await pair(newPort(), newPort());
      final result = hs(a, auth, 'a', 'A');
      await b.channel.send(m);
      expect(await result, isA<HandshakeRejected>(), reason: '$m');
    }
  });

  Future<HandshakeAccepted?> admitA(
    Side a,
    Uint8List auth,
    HelloTimeoutPolicy policy, {
    Duration timeout = wait,
    void Function(HandshakeResult)? onResult,
  }) => admit(
    onResult: onResult,
    port: a.port,
    channel: a.channel,
    policy: policy,
    authKey: auth,
    ownPublicKey: a.key,
    deviceId: 'dev-a',
    deviceName: 'A',
    timeout: timeout,
  );

  test('admit returns the result and records success', () async {
    final (a, b) = await pair(newPort(), newPort());
    final auth = deriveAuthKey(secret(1));
    final policy = HelloTimeoutPolicy()..recordTimeout(b.key.hex);
    final results = await Future.wait([
      admitA(a, auth, policy),
      hs(b, auth, 'dev-b', 'B'),
    ]);
    expect(results[0], isNotNull);
    policy.recordTimeout(b.key.hex);
    expect(policy.shouldAttempt(b.key.hex), isTrue);
  });

  test('admit refuses a wrong proof', () async {
    final (a, b) = await pair(newPort(), newPort());
    final results = await Future.wait([
      admitA(a, deriveAuthKey(secret(1)), HelloTimeoutPolicy()),
      hs(b, deriveAuthKey(secret(2)), 'dev-b', 'B'),
    ]);
    expect(results[0], isNull);
    expect(a.port.worklet.refusedPeers, {b.key.hex});
    await expectLater(
      b.channel.next().timeout(wait),
      throwsA(isA<ChannelClosed>()),
    );
  });

  test('admit closes on timeout and does not refuse', () async {
    final (a, b) = await pair(newPort(), newPort());
    final policy = HelloTimeoutPolicy();
    final r = await admitA(a, deriveAuthKey(secret(1)), policy, timeout: short);
    expect(r, isNull);
    expect(a.port.worklet.refusedPeers, isEmpty);
    expect((await b.channel.next())['t'], 'hello');
    await expectLater(
      b.channel.next().timeout(wait),
      throwsA(isA<ChannelClosed>()),
    );
    expect(policy.shouldAttempt(b.key.hex), isTrue);
  });

  test('admit closes at once when the policy says no', () async {
    final (a, b) = await pair(newPort(), newPort());
    final policy = HelloTimeoutPolicy()
      ..recordTimeout(b.key.hex)
      ..recordTimeout(b.key.hex);
    final watch = Stopwatch()..start();
    final r = await admitA(a, deriveAuthKey(secret(1)), policy);
    expect(r, isNull);
    expect(watch.elapsedMilliseconds, lessThan(50));
    await expectLater(
      b.channel.next().timeout(wait),
      throwsA(isA<ChannelClosed>()),
    );
  });

  group('admit reports', () {
    test('an accepted result', () async {
      final (a, b) = await pair(newPort(), newPort());
      final auth = deriveAuthKey(secret(1));
      final seen = <HandshakeResult>[];
      await Future.wait([
        admitA(a, auth, HelloTimeoutPolicy(), onResult: seen.add),
        hs(b, auth, 'dev-b', 'B'),
      ]);
      expect(seen, [isA<HandshakeAccepted>()]);
    });

    test('a rejection', () async {
      final (a, b) = await pair(newPort(), newPort());
      final seen = <HandshakeResult>[];
      await Future.wait([
        admitA(
          a,
          deriveAuthKey(secret(1)),
          HelloTimeoutPolicy(),
          onResult: seen.add,
        ),
        hs(b, deriveAuthKey(secret(2)), 'dev-b', 'B'),
      ]);
      expect(seen, [isA<HandshakeRejected>()]);
    });

    test('a timeout', () async {
      final (a, _) = await pair(newPort(), newPort());
      final seen = <HandshakeResult>[];
      await admitA(
        a,
        deriveAuthKey(secret(1)),
        HelloTimeoutPolicy(),
        timeout: short,
        onResult: seen.add,
      );
      expect(seen, [isA<HandshakeTimedOut>()]);
    });

    test('nothing when the policy says no', () async {
      final (a, b) = await pair(newPort(), newPort());
      final policy = HelloTimeoutPolicy()
        ..recordTimeout(b.key.hex)
        ..recordTimeout(b.key.hex);
      final seen = <HandshakeResult>[];
      await admitA(a, deriveAuthKey(secret(1)), policy, onResult: seen.add);
      expect(seen, isEmpty);
    });
  });
}
