import 'dart:async';
import 'dart:typed_data';

import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/sync/device_registry.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/log_book.dart';
import 'package:coinbree/sync/peer_channel.dart';
import 'package:coinbree/sync/peer_session.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_pear/flutter_pear.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rpc_p2p_port.dart';

const wait = Duration(seconds: 3);

/// One device: a fake network port, its own database, registry and logs.
final class Node {
  Node(FakeSwarmHub hub, this.name)
    : port = RpcP2pPort(FakeBareWorklet(hub: hub)),
      db = AppDatabase.forTesting(NativeDatabase.memory()) {
    store = RowStore(db, HlcClock(nowMs: () => 1000));
    devices = DeviceRegistry(db, store);
    book = LogBook(port);
  }

  final String name;
  final RpcP2pPort port;
  final AppDatabase db;
  late final RowStore store;
  late final DeviceRegistry devices;
  late final LogBook book;
  var changed = 0;

  Future<void> start() async =>
      store.deviceId = (await book.openOwn(name)).key.hex;
  String get id => book.ownId;

  Future<void> stop() async {
    await book.close();
    await port.dispose();
    await db.close();
  }
}

Future<void> until(FutureOr<bool> Function() ok) async {
  final w = Stopwatch()..start();
  while (!await ok()) {
    if (w.elapsed > wait) throw TimeoutException('condition not met');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late FakeSwarmHub hub;
  late List<Node> nodes;
  late List<PeerSession> sessions;
  var topics = 0;

  setUp(() {
    hub = FakeSwarmHub();
    nodes = [];
    sessions = [];
  });
  tearDown(() async {
    for (final s in sessions) {
      await s.close();
    }
    for (final n in nodes) {
      await n.stop();
    }
  });

  Future<Node> node(String name) async {
    final n = Node(hub, name);
    nodes.add(n);
    await n.start();
    return n;
  }

  /// Connects [a] and [b] and returns their two channels.
  Future<(PeerChannel, PeerChannel)> channels(Node a, Node b) async {
    final t = PearCrypto.unsafeTopicFromString('t${topics++}');
    final sa = await a.port.join(t);
    final firstA = sa.connections.first;
    final sb = await b.port.join(t);
    final firstB = sb.connections.first;
    return (
      PeerChannel(await firstA.timeout(wait)),
      PeerChannel(await firstB.timeout(wait)),
    );
  }

  PeerSession session(Node n, PeerChannel c, String remote) {
    final s = PeerSession(
      channel: c,
      remoteDeviceId: remote,
      logs: n.book,
      devices: n.devices,
      nowMs: () => 4242,
      onChanged: () => n.changed++,
    );
    sessions.add(s);
    return s;
  }

  /// Sessions on both sides of a new connection, running.
  Future<(PeerSession, PeerSession, Future<void>, Future<void>)> connect(
    Node a,
    Node b,
  ) async {
    final (ca, cb) = await channels(a, b);
    final sa = session(a, ca, b.id), sb = session(b, cb, a.id);
    return (sa, sb, sa.run(), sb.run());
  }

  Future<void> append(Node n, int count) async {
    final own = await n.book.open(n.id);
    await own.append([
      for (var i = 0; i < count; i++) Uint8List.fromList([i]),
    ]);
  }

  Future<List<int>> readAll(Node reader, String logId, int count) async {
    final log = await reader.book.open(logId);
    await until(() => log.length >= count);
    return [for (var i = 0; i < count; i++) (await log.get(i)).single];
  }

  test("each side learns the other's device and marks it seen", () async {
    final a = await node('a'), b = await node('b');
    await connect(a, b);
    await until(() async => (await a.devices.knownIds()).contains(b.id));
    await until(() async => (await b.devices.knownIds()).contains(a.id));
    final seen = await a.db.select(a.db.syncCursors).getSingle();
    expect(seen.lastSeen, 4242);
  });

  test('entries written by one side can be read by the other', () async {
    final a = await node('a'), b = await node('b');
    await append(a, 2);
    await connect(a, b);
    expect(await readAll(b, a.id, 2), [0, 1]);
  });

  test("a third device's log is passed on", () async {
    final a = await node('a'), b = await node('b'), c = await node('c');
    await append(c, 3);
    final (sa, sc, _, _) = await connect(a, c);
    expect(await readAll(a, c.id, 3), [0, 1, 2]);
    await sa.close();
    await sc.close();

    await connect(a, b);
    await until(() async => (await b.devices.knownIds()).contains(c.id));
    expect(await readAll(b, c.id, 3), [0, 1, 2]);
  });

  test('a device learned later is announced', () async {
    final a = await node('a'), b = await node('b'), c = await node('c');
    final (sa, _, _, _) = await connect(a, b);
    await until(() async => (await b.devices.knownIds()).contains(a.id));
    await a.devices.addKnown([c.id], selfId: a.id);
    await sa.announce();
    await until(() async => (await b.devices.knownIds()).contains(c.id));
    await until(() => b.changed > 0);
  });

  group('messages from the peer', () {
    late Node a;
    late PeerChannel fromPeer;
    late Future<void> running;
    final valid = 'e' * 64;

    setUp(() async {
      a = await node('a');
      final b = await node('b');
      final (ca, cb) = await channels(a, b);
      fromPeer = cb;
      running = session(a, ca, b.id).run();
      await until(() async => (await a.devices.knownIds()).length == 1);
    });

    Future<List<String>> known() => a.devices.knownIds();

    test('invalid IDs from a peer are ignored', () async {
      await fromPeer.send({
        't': 'devices',
        'ids': ['xyz', 5, valid],
      });
      await until(() async => (await known()).contains(valid));
      expect(await known(), hasLength(2));
    });

    test('an oversized list is ignored', () async {
      await fromPeer.send({
        't': 'devices',
        'ids': [
          for (var i = 0; i < 257; i++) i.toRadixString(16).padLeft(64, '0'),
        ],
      });
      await fromPeer.send({
        't': 'devices',
        'ids': [valid],
      });
      await until(() async => (await known()).contains(valid));
      expect(await known(), hasLength(2));
    });

    test('unknown message types are ignored', () async {
      await fromPeer.send({'t': 'future'});
      await fromPeer.send({
        't': 'devices',
        'ids': [valid],
      });
      await until(() async => (await known()).contains(valid));
    });

    test(
      'run ends when the connection closes, and marks the device seen',
      () async {
        await (a.db.update(a.db.syncCursors))
            .write(const SyncCursorsCompanion(lastSeen: Value(1)));
        await fromPeer.close();
        await running.timeout(wait);
        final row = await a.db.select(a.db.syncCursors).getSingle();
        expect(row.lastSeen, 4242);
      },
    );
  });

  test('a log is replicated once per connection', () async {
    final a = await node('a'), b = await node('b');
    final (sa, _, _, _) = await connect(a, b);
    await until(() async => (await a.devices.knownIds()).contains(b.id));
    await until(() => sa.replicateCalls == 2);
    await sa.announce();
    await sa.announce();
    expect(sa.replicateCalls, 2);
  });

  group('a connection that drops', () {
    test('run on a connection closed before it starts returns', () async {
      final a = await node('a'), b = await node('b');
      final (ca, cb) = await channels(a, b);
      await cb.close();
      await ca.close();
      await session(a, ca, b.id).run().timeout(wait);
      final row = await a.db.select(a.db.syncCursors).getSingle();
      expect(row.lastSeen, 4242);
    });

    test('announce after the connection closed completes', () async {
      final a = await node('a'), b = await node('b');
      final (ca, cb) = await channels(a, b);
      final s = session(a, ca, b.id);
      await cb.close();
      await ca.close();
      await s.announce();
    });

    test('a database error still propagates', () async {
      final a = await node('a'), b = await node('b');
      final (ca, _) = await channels(a, b);
      final s = session(a, ca, b.id);
      await a.db.customStatement(
        'CREATE TRIGGER no_cursor BEFORE INSERT ON sync_cursor '
        "BEGIN SELECT RAISE(ABORT, 'no cursor'); END",
      );
      await expectLater(s.run(), throwsA(isNot(isA<ChannelClosed>())));
    });
  });
}
