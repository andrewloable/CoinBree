import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/sync/device_registry.dart';
import 'package:coinbree/sync/handshake.dart';
import 'package:coinbree/sync/key_derivation.dart';
import 'package:coinbree/sync/peer_channel.dart';
import 'package:coinbree/sync/sync_engine.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:coinbree/sync/sync_status.dart';
import 'package:flutter_pear/flutter_pear.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rpc_p2p_port.dart';
import '../support/test_node.dart';

void main() {
  late FakeSwarmHub hub;
  late List<TestNode> nodes;
  late List<RpcP2pPort> rawPorts;
  final key = SyncKey.generate(Random(1));

  setUp(() {
    hub = FakeSwarmHub();
    nodes = [];
    rawPorts = [];
  });
  tearDown(() async {
    for (final n in nodes) {
      await n.engine.stop();
    }
    for (final n in nodes) {
      await n.port.dispose();
      await n.db.close();
    }
    for (final p in rawPorts) {
      await p.dispose();
    }
  });

  TestNode node(String name, {SyncKey? withKey, bool keyless = false}) {
    final n = TestNode(hub, name: name);
    nodes.add(n);
    return n;
  }

  Future<TestNode> started(String name, {SyncKey? withKey}) async {
    final n = node(name);
    await n.useKey(withKey ?? key);
    await n.engine.start();
    return n;
  }

  test('a device with no key starts nothing', () async {
    final a = node('A');
    await a.engine.start();
    expect(a.factoryCalls, 0);
    expect(a.state, SyncState.notLinked);
    expect(a.store.deviceId, isNull);
  });

  test('a linked device gets an ID and registers itself', () async {
    final a = await started('A');
    final id = a.engine.deviceId!;
    expect(isDeviceId(id), isTrue);
    expect(a.store.deviceId, id);
    expect(a.engine.port, a.port);
    final row = (await a.store.read('device', id))!;
    expect((row.row['name'], row.row['platform']), ('A', 'android'));
  });

  test('a change on one device reaches the other', () async {
    final a = await started('A'), b = await started('B');
    await a.addTxn('t1');
    await settle([a, b]);
    expect(await b.store.read('txn', 't1'), isNotNull);
  });

  test('changes flow both ways', () async {
    final a = await started('A'), b = await started('B');
    await a.addTxn('ta');
    await b.addTxn('tb');
    await settle([a, b]);
    expect(await a.txnCount(), 2);
  });

  test('a device used alone and then joined delivers what it held', () async {
    final a = node('A');
    for (var i = 0; i < 20; i++) {
      await a.addTxn('t$i');
    }
    await a.useKey(key);
    await a.engine.start();
    final b = await started('B');
    await settle([a, b]);
    expect(await b.txnCount(), 20);
  });

  test('a change made while alone is delivered later', () async {
    final a = await started('A');
    await a.addTxn('t1');
    final b = await started('B');
    await settle([a, b]);
    expect(await b.store.read('txn', 't1'), isNotNull);
  });

  test(
    "a third device receives a stopped device's changes through another",
    () async {
      final a = await started('A'), b = await started('B');
      await a.addTxn('t1');
      await settle([a, b]);
      await a.engine.stop();
      final c = await started('C');
      await settle([b, c]);
      expect(await c.store.read('txn', 't1'), isNotNull);
    },
  );

  test('each device lists the other with its name', () async {
    final a = await started('A'), b = await started('B');
    await settle([a, b]);
    final devices = DeviceRegistry(a.db, a.store);
    await until(() async {
      final list = await devices.watch(selfId: a.engine.deviceId).first;
      return list.length == 2 &&
          list[1].name == 'B' &&
          list[1].lastSeenMs != null;
    });
    expect(b.engine.deviceId, isNotNull);
  });

  test('the status follows the connection', () async {
    final a = await started('A');
    expect(a.state, SyncState.searching);
    final b = await started('B');
    await settle([a, b]);
    expect(a.engine.status.value.devices, 1);
    expect(statusText(a.engine.status.value), 'In sync with 1 device');
    await b.engine.stop();
    await until(() => a.state == SyncState.searching);
  });

  test('a first sync reports progress', () async {
    final a = await started('A');
    for (var i = 0; i < 30; i++) {
      await a.addTxn('t$i');
    }
    final b = node('B');
    final seen = <SyncStatus>[];
    b.engine.status.addListener(() => seen.add(b.engine.status.value));
    await b.useKey(key);
    await b.engine.start();
    await settle([a, b]);
    expect(
      seen.any((s) => s.state == SyncState.receiving && s.applied < s.total),
      isTrue,
    );
    expect(seen.last.state, SyncState.inSync);
  });

  test('a device with another key gets nothing', () async {
    final a = await started('A');
    await a.addTxn('t1');
    final c = await started('C', withKey: SyncKey.generate(Random(2)));
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(c.state, isNot(SyncState.inSync));
    expect(await c.txnCount(), 0);
  });

  /// A raw port that proves [key] with [deviceId] on the sync topic, then
  /// keeps the connection open.
  Future<PeerChannel> impostor(String deviceId, {bool prove = true}) async {
    final p = RpcP2pPort(FakeBareWorklet(hub: hub));
    rawPorts.add(p);
    final swarm = await p.join(PearKey(deriveTopic(key.bytes)));
    final channel = PeerChannel(
      await swarm.connections.first.timeout(const Duration(seconds: 3)),
    );
    if (prove) {
      await runHandshake(
        channel: channel,
        authKey: deriveAuthKey(key.bytes),
        ownPublicKey: await p.publicKey(),
        deviceId: deviceId,
        deviceName: 'X',
      );
    } else {
      await channel.send({
        't': 'hello',
        'device': '',
        'name': 'X',
        'proof': '0' * 64,
      });
    }
    return channel;
  }

  test(
    'a second connection to the same device does not make a second session',
    () async {
      final a = await started('A'), b = await started('B');
      await settle([a, b]);
      await impostor(b.engine.deviceId!);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(a.engine.status.value.devices, 1);
    },
  );

  test('a peer whose hello carries no device ID gets no session', () async {
    final a = await started('A');
    final x = await impostor('');
    final closed = Completer<void>();
    unawaited(
      x.next().catchError((Object _) {
        closed.complete();
        return <String, Object?>{};
      }),
    );
    await closed.future.timeout(const Duration(seconds: 3));
    expect(a.engine.status.value.devices, 0);
  });

  test('a claimed public key is routed to the claim and not refused', () async {
    final a = await started('A');
    final p = RpcP2pPort(FakeBareWorklet(hub: hub));
    rawPorts.add(p);
    final x = await p.publicKey();
    final claimed = a.engine.claimConnectionsFrom(x).first;
    final topic = PearKey(deriveTopic(key.bytes));
    final swarm = await p.join(topic);
    final mine = swarm.connections.first;
    expect(
      (await claimed.timeout(const Duration(seconds: 3))).remotePublicKey,
      x,
    );
    expect(a.port.refused, isEmpty);

    a.engine.releaseClaim(x);
    final channel = PeerChannel(await mine);
    await channel.close();
    await swarm.leave();
    final again = await p.join(topic);
    final second = PeerChannel(
      await again.connections.first.timeout(const Duration(seconds: 3)),
    );
    await second.send({
      't': 'hello',
      'device': '',
      'name': 'X',
      'proof': '0' * 64,
    });
    await until(() => a.port.refused.contains(x.hex));
  });

  test('stop ends everything', () async {
    final a = await started('A'), b = await started('B');
    await settle([a, b]);
    final id = a.engine.deviceId;
    await a.engine.stop();
    expect(a.store.deviceId, id, reason: 'kept: the device is still linked');
    await a.addTxn('late');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(await b.store.read('txn', 'late'), isNull);
  });

  test('a restart with the same storage continues the same log', () async {
    final a = await started('A'), b = await started('B');
    await a.addTxn('t1');
    await settle([a, b]);
    final id = a.engine.deviceId;
    final length = a.engine.ownLog!.length;
    await a.engine.stop();
    final again = TestNode(
      hub,
      name: 'A',
      db: a.db,
      secrets: a.secrets,
      port: a.port,
    );
    nodes.add(again);
    await again.engine.start();
    expect(again.engine.deviceId, id);
    expect(again.engine.ownLog!.length, length);
    await again.addTxn('t2');
    await settle([again, b]);
    expect(await b.store.read('txn', 't2'), isNotNull);
  });

  test('lost P2P storage leads to a new snapshot and no duplicates', () async {
    final a = await started('A'), b = await started('B');
    for (var i = 0; i < 5; i++) {
      await a.addTxn('t$i');
    }
    await settle([a, b]);
    final before = await b.txnCount();
    final id = a.engine.deviceId;
    await a.engine.stop();
    final fresh = TestNode(hub, name: 'A', db: a.db, secrets: a.secrets);
    nodes.add(fresh);
    await fresh.engine.start();
    expect(fresh.engine.deviceId, isNot(id));
    await settle([fresh, b]);
    expect(await b.txnCount(), before);
  });

  test('an undecryptable entry is skipped and the rest applies', () async {
    final a = await started('A'), b = await started('B');
    await a.addTxn('t1');
    await a.engine.ownLog!.append([
      Uint8List.fromList(List.generate(64, (i) => i * 3)),
    ]);
    await a.addTxn('t2');
    await settle([a, b]);
    expect(await b.txnCount(), 2);
    expect(b.engine.status.value.undecryptable, 1);
  });

  test('flush after a save empties the outbox', () async {
    final a = await started('A');
    await a.addTxn('t1');
    expect(await a.store.outboxCount(), 0);
  });

  test('a failed read is retried', () async {
    final a = await started('A'), b = await started('B');
    await settle([a, b]);
    await b.db.customStatement(
      "CREATE TRIGGER boom BEFORE INSERT ON txn WHEN NEW.id = 'boom' "
      "BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    await a.addTxn('boom');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(await b.store.read('txn', 'boom'), isNull);
    await b.db.customStatement('DROP TRIGGER boom');
    await until(() async => await b.store.read('txn', 'boom') != null);
  });

  test('stop closes an open claim', () async {
    final a = await started('A');
    final p = RpcP2pPort(FakeBareWorklet(hub: hub));
    rawPorts.add(p);
    final done = a.engine.claimConnectionsFrom(await p.publicKey()).toList();
    await a.engine.stop();
    expect(await done.timeout(const Duration(seconds: 3)), isEmpty);
  });

  test(
    'two connections from one device admitted together make one session',
    () async {
      final a = await started('A');
      final id = 'f' * 64;
      final channels = await Future.wait([impostor(id), impostor(id)]);
      Future<bool> isClosed(PeerChannel c) async {
        var pending = c.next();
        final w = Stopwatch()..start();
        while (w.elapsedMilliseconds < 500) {
          try {
            await pending.timeout(const Duration(milliseconds: 100));
            pending = c.next();
          } on ChannelClosed {
            return true;
          } on TimeoutException {
            // Still open; keep waiting on the same read.
          }
        }
        pending.ignore();
        return false;
      }

      final closed = await Future.wait(channels.map(isClosed));
      expect(a.engine.status.value.devices, 1);
      expect(closed.where((c) => c), hasLength(1));
    },
  );

  test(
    'a save while the engine is stopped is published on the next start',
    () async {
      final a = await started('A'), b = await started('B');
      await settle([a, b]);
      final length = a.engine.ownLog!.length;
      await a.engine.stop();
      await a.addTxn('while-stopped');
      expect(await a.store.outboxCount(), 1);
      await a.engine.start();
      await settle([a, b]);
      expect(await b.store.read('txn', 'while-stopped'), isNotNull);
      expect(a.engine.ownLog!.length, length + 1);
    },
  );

  test('a save before start on a relaunched app is published', () async {
    final a = await started('A'), b = await started('B');
    await settle([a, b]);
    await a.engine.stop();
    final again = TestNode(
      hub,
      name: 'A',
      db: a.db,
      secrets: a.secrets,
      port: a.port,
    );
    nodes.add(again);
    // What startApp does for a linked device.
    again.store.deviceId = await SettingsStore(a.db).get(ownDeviceIdSetting);
    await again.addTxn('before-start');
    await again.engine.start();
    await settle([again, b]);
    expect(await b.store.read('txn', 'before-start'), isNotNull);
  });

  test('an adopted port is used and the factory is not called', () async {
    final a = node('A');
    final other = CountingPort(RpcP2pPort(FakeBareWorklet(hub: hub)));
    rawPorts.add(other.inner);
    a.engine.adoptPort(other);
    await a.useKey(key);
    await a.engine.start();
    expect(a.factoryCalls, 0);
    expect(identical(a.engine.port, other), isTrue);
  });
}
