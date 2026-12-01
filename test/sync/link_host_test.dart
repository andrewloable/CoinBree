import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:coinbree/sync/handshake.dart';
import 'package:coinbree/sync/key_derivation.dart';
import 'package:coinbree/sync/link_guest.dart';
import 'package:coinbree/sync/link_host.dart';
import 'package:coinbree/sync/peer_channel.dart';
import 'package:coinbree/sync/qr_payload.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:coinbree/sync/sync_status.dart';
import 'package:flutter_pear/flutter_pear.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rpc_p2p_port.dart';
import '../support/test_node.dart';

const wait = Duration(seconds: 3);
const short = Duration(milliseconds: 300);

void main() {
  late FakeSwarmHub hub;
  late List<RpcP2pPort> raw;
  late List<TestNode> nodes;
  final key = SyncKey.generate(Random(9));

  setUp(() {
    hub = FakeSwarmHub();
    raw = [];
    nodes = [];
  });
  tearDown(() async {
    for (final n in nodes) {
      await n.engine.stop();
    }
    for (final n in nodes) {
      await n.port.dispose();
      await n.db.close();
    }
    for (final p in raw) {
      await p.dispose();
    }
  });

  RpcP2pPort rawPort() {
    final p = RpcP2pPort(FakeBareWorklet(hub: hub));
    raw.add(p);
    return p;
  }

  TestNode node(String name) {
    final n = TestNode(hub, name: name);
    nodes.add(n);
    return n;
  }

  Future<TestNode> hostNode({bool withKey = true}) async {
    final n = node('Phone');
    if (withKey) await n.useKey(key);
    return n;
  }

  LinkHost host(TestNode n, {Duration lifetime = const Duration(minutes: 2)}) =>
      LinkHost(
        keys: n.keys,
        port: n.port,
        deviceId: 'a' * 64,
        deviceName: 'Phone',
        lifetime: lifetime,
        helloTimeout: short,
      );

  /// A real LinkGuest on its own port; returns its payload and its events.
  Future<(LinkPayload, List<GuestEvent>, RpcP2pPort)> guest() async {
    final p = rawPort();
    final events = <GuestEvent>[];
    LinkGuest(
      portFactory: () async => p,
      deviceName: 'New Mac',
    ).start().listen(events.add);
    while (events.whereType<GuestShowing>().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return (events.whereType<GuestShowing>().single.payload, events, p);
  }

  /// A raw device on the link topic that proves [authCode] and records any
  /// key message it is sent.
  Future<List<Map<String, Object?>>> listener(
    RpcP2pPort p,
    Uint8List code, {
    Uint8List? authCode,
  }) async {
    final got = <Map<String, Object?>>[];
    final swarm = await p.join(PearKey(deriveTopic(code)));
    swarm.connections.listen((c) async {
      final channel = PeerChannel(c);
      final r = await runHandshake(
        channel: channel,
        authKey: deriveAuthKey(authCode ?? code),
        ownPublicKey: await p.publicKey(),
        deviceId: '',
        deviceName: 'X',
        timeout: short,
      );
      if (r is! HandshakeAccepted) return;
      try {
        got.add(await channel.next().timeout(wait));
      } on Object {
        // Closed or nothing sent.
      }
    });
    return got;
  }

  Uint8List code(int seed) =>
      Uint8List.fromList(List.generate(16, (i) => (i * seed) & 0xff));

  test('a linked device hands the key to the device in the code', () async {
    final n = await hostNode();
    final (payload, events, _) = await guest();
    final out = await host(n).give(payload);
    expect((out.result, out.deviceName), (GiveResult.sent, 'New Mac'));
    while (events.last is! GuestLinked) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect((events.last as GuestLinked).key, key);
  });

  test('a device with no key gives nothing and says so', () async {
    final n = await hostNode(withKey: false);
    final (payload, _, _) = await guest();
    final out = await host(n).give(payload);
    expect(out.result, GiveResult.noKeyHere);
    expect(n.port.joins, isEmpty);
  });

  test('a device with the link code but another public key is not sent the '
      'key', () async {
    final n = await hostNode();
    final c = code(3);
    final got = await listener(rawPort(), c);
    final realGuest = await rawPort().publicKey();
    final out = await host(
      n,
      lifetime: short,
    ).give(LinkPayload(c, realGuest.bytes));
    expect(out.result, GiveResult.timedOut);
    expect(got, isEmpty);
  });

  test('the attacker and the real guest together', () async {
    final n = await hostNode();
    final (payload, events, _) = await guest();
    final got = await listener(rawPort(), payload.linkCode);
    final out = await host(n).give(payload);
    expect(out.result, GiveResult.sent);
    await Future<void>.delayed(short);
    expect(got.where((m) => m['t'] == 'key'), isEmpty);
    expect(events.whereType<GuestLinked>(), hasLength(1));
  });

  test('a device that fails the proof is not sent the key', () async {
    final n = await hostNode();
    final c = code(5);
    final p = rawPort();
    final got = await listener(p, c, authCode: code(6));
    final out = await host(
      n,
      lifetime: short,
    ).give(LinkPayload(c, (await p.publicKey()).bytes));
    expect(out.result, GiveResult.timedOut);
    expect(got, isEmpty);
    expect(n.port.refused, isEmpty);
  });

  test('the host joins as a dialler only and leaves the link topic', () async {
    final n = await hostNode();
    final (payload, _, _) = await guest();
    await host(n).give(payload);
    final topic = PearKey(deriveTopic(payload.linkCode)).hex;
    expect(n.port.joins, [(topic, false, false)]);
    // Left: a new announcer on the topic gets no connection from the host.
    final p = rawPort();
    final swarm = await p.join(PearKey(deriveTopic(payload.linkCode)));
    final hostKey = await n.port.publicKey();
    await expectLater(
      swarm.connections
          .firstWhere((c) => c.remotePublicKey == hostKey)
          .timeout(short),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('the code stops working after its lifetime', () async {
    final n = await hostNode();
    final out = await host(
      n,
      lifetime: const Duration(milliseconds: 200),
    ).give(LinkPayload(code(7), (await rawPort().publicKey()).bytes));
    expect(out.result, GiveResult.timedOut);
  });

  test('a scanned code is used once', () async {
    final n = await hostNode();
    final h = host(n);
    final (payload, _, _) = await guest();
    expect((await h.give(payload)).result, GiveResult.sent);
    expect((await h.give(payload)).result, GiveResult.alreadyUsed);
    expect(n.port.joins, hasLength(1));
  });

  test('a connection that arrives through the claim is used', () async {
    final n = await hostNode();
    final g = rawPort();
    final c = code(8);
    // The guest reaches the host on another topic, as on the sync topic.
    final other = PearCrypto.unsafeTopicFromString('elsewhere');
    final hostSide = (await n.port.join(other)).connections.first;
    final guestSide = (await g.join(other)).connections.first;
    final claimed = StreamController<PearConnection>();
    final got = Completer<Map<String, Object?>>();
    unawaited(() async {
      final channel = PeerChannel(await guestSide.timeout(wait));
      await runHandshake(
        channel: channel,
        authKey: deriveAuthKey(c),
        ownPublicKey: await g.publicKey(),
        deviceId: '',
        deviceName: 'New Mac',
      );
      got.complete(await channel.next());
    }());
    claimed.add(await hostSide.timeout(wait));
    final out = await host(n).give(
      LinkPayload(c, (await g.publicKey()).bytes),
      claimed: claimed.stream,
    );
    expect(out.result, GiveResult.sent);
    expect((await got.future.timeout(wait))['key'], key.compact);
    await claimed.close();
  });

  test('the sync session keeps running during a give', () async {
    final a = node('A'), c = node('C');
    await a.useKey(key);
    await c.useKey(key);
    await a.engine.start();
    await c.engine.start();
    await settle([a, c]);
    final states = <SyncState>[];
    a.engine.status.addListener(() => states.add(a.state));
    await LinkHost(
      keys: a.keys,
      port: a.port,
      deviceId: a.engine.deviceId!,
      deviceName: 'A',
      lifetime: short,
    ).give(LinkPayload(code(9), (await rawPort().publicKey()).bytes));
    expect(states.every((s) => s == SyncState.inSync), isTrue);
    expect(a.state, SyncState.inSync);
  });

  test('end to end: a new device links and receives the data', () async {
    final a = node('A');
    await a.addTxn('t1');
    await a.useKey(key);
    await a.engine.start();
    final b = node('B');
    final events = <GuestEvent>[];
    final g = LinkGuest(portFactory: () async => b.port, deviceName: 'B');
    g.start().listen(events.add);
    while (events.whereType<GuestShowing>().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final payload = events.whereType<GuestShowing>().single.payload;
    final claimed = a.engine.claimConnectionsFrom(
      PearKey(Uint8List.fromList(payload.publicKey)),
    );
    final out = await LinkHost(
      keys: a.keys,
      port: a.port,
      deviceId: a.engine.deviceId!,
      deviceName: 'A',
    ).give(payload, claimed: claimed);
    a.engine.releaseClaim(PearKey(Uint8List.fromList(payload.publicKey)));
    expect(out.result, GiveResult.sent);
    while (events.last is! GuestLinked) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(identical(g.port, b.port), isTrue);
    await b.engine.link((events.last as GuestLinked).key);
    await settle([a, b]);
    expect(await b.store.read('txn', 't1'), isNotNull);
  });
}
