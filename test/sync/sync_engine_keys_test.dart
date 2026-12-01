import 'dart:math';

import 'package:coinbree/data/category_repository.dart';
import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/sync/device_registry.dart';
import 'package:coinbree/sync/key_derivation.dart';
import 'package:coinbree/sync/sync_engine.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:coinbree/sync/sync_status.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_node.dart';

void main() {
  late FakeSwarmHub hub;
  late List<TestNode> nodes;
  final key1 = SyncKey.generate(Random(11));
  final key2 = SyncKey.generate(Random(22));

  setUp(() {
    hub = FakeSwarmHub();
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
  });

  TestNode node(String name) {
    final n = TestNode(hub, name: name);
    nodes.add(n);
    return n;
  }

  Future<TestNode> linked(String name, SyncKey key) async {
    final n = node(name);
    expect(await n.engine.link(key), LinkResult.linked);
    return n;
  }

  Future<int> live(TestNode n, String table) async => (await n.store.allOps())
      .where((o) => o.table == table && !o.deleted)
      .length;

  test('the first Add a device creates a key and starts', () async {
    final a = node('A');
    final k = await a.engine.keyForAddingDevice();
    expect(await a.keys.read(), k);
    expect(a.factoryCalls, 1);
    expect(a.state, isNot(SyncState.notLinked));
  });

  test('Add a device on a linked device returns the same key', () async {
    final a = await linked('A', key1);
    expect(await a.engine.keyForAddingDevice(), key1);
    expect(a.factoryCalls, 1);
  });

  test('a new device linked with the key receives everything', () async {
    final a = node('A');
    for (var i = 0; i < 3; i++) {
      await a.addTxn('a$i');
    }
    final k = await a.engine.keyForAddingDevice();
    final b = await linked('B', k);
    await settle([a, b]);
    expect(await b.txnCount(), 3);
  });

  test('linking with the key it already has changes nothing', () async {
    final a = await linked('A', key1);
    final id = a.engine.deviceId;
    expect(await a.engine.link(key1), LinkResult.alreadyLinked);
    expect(a.engine.deviceId, id);
  });

  test('a device with its own entries keeps them when it joins', () async {
    final a = node('A'), b = node('B');
    for (var i = 0; i < 5; i++) {
      await a.addTxn('a$i');
      await b.addTxn('b$i');
    }
    await a.engine.link(key1);
    await b.engine.link(key1);
    await settle([a, b]);
    expect((await a.txnCount(), await b.txnCount()), (10, 10));
  });

  test('two fresh devices end with one starter list', () async {
    final a = node('A'), b = node('B');
    await CategoryRepository(a.db, a.store).seedStarter();
    await CategoryRepository(b.db, b.store).seedStarter();
    await a.engine.link(key1);
    await b.engine.link(key1);
    await settle([a, b]);
    expect(await live(a, 'category'), 10);
    expect(await live(b, 'category'), 10);
  });

  test('moving to another set asks first', () async {
    final b = await linked('B', key1);
    final id = b.engine.deviceId;
    expect(await b.engine.link(key2), LinkResult.needsConfirmation);
    expect(await b.keys.read(), key1);
    expect(b.engine.deviceId, id);
  });

  test('a confirmed move keeps the entries and leaves the old set', () async {
    final a = await linked('A', key1), b = await linked('B', key1);
    final c = await linked('C', key2);
    await b.addTxn('b1');
    await settle([a, b]);
    final oldId = b.engine.deviceId;
    expect(await b.engine.link(key2, confirmMove: true), LinkResult.linked);
    expect(b.engine.deviceId, isNot(oldId));
    await settle([b, c]);
    expect(await c.store.read('txn', 'b1'), isNotNull);
    await a.addTxn('fromA');
    await b.addTxn('fromB');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(await b.store.read('txn', 'fromA'), isNull);
    expect(await a.store.read('txn', 'fromB'), isNull);
  });

  test('a new key cuts off a device that still has the old one', () async {
    final a = await linked('A', key1), b = await linked('B', key1);
    await settle([a, b]);
    await a.engine.createNewKey();
    await a.addTxn('secret');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(await b.store.read('txn', 'secret'), isNull);
    expect(b.state, isNot(SyncState.inSync));
  });

  test('after a new key the other device is linked again and has everything '
      'once, and old device rows are retired', () async {
    final a = await linked('A', key1), b = await linked('B', key1);
    for (var i = 0; i < 4; i++) {
      await a.addTxn('a$i');
      await b.addTxn('b$i');
    }
    await settle([a, b]);
    final oldIds = {a.engine.deviceId!, b.engine.deviceId!};
    final before = {
      for (final t in ['account', 'category', 'txn']) t: await live(a, t),
    };
    await a.engine.createNewKey();
    final newKey = (await a.keys.read())!;
    expect(await b.engine.link(newKey, confirmMove: true), LinkResult.linked);
    await settle([a, b]);
    for (final t in before.keys) {
      expect(await live(a, t), before[t], reason: t);
      expect(await live(b, t), before[t], reason: t);
    }
    for (final id in oldIds) {
      expect((await a.store.read('device', id))!.deleted, isTrue);
    }
    final list = await DeviceRegistry(
      a.db,
      a.store,
    ).watch(selfId: a.engine.deviceId).first;
    expect(
      [for (final d in list) d.id],
      [a.engine.deviceId, b.engine.deviceId],
    );
  });

  test('createNewKey on an unlinked device throws', () async {
    await expectLater(node('A').engine.createNewKey(), throwsStateError);
  });

  test('key operations run one at a time', () async {
    final a = await linked('A', key1);
    await Future.wait([
      a.engine.link(key2, confirmMove: true),
      a.engine.link(SyncKey.generate(Random(33)), confirmMove: true),
    ]);
    final stored = (await a.keys.read())!;
    final own = a.engine.ownLog!;
    final expected = await a.port.openLog(name: deriveLogName(stored.bytes));
    expect(own.key, expected.key);
    expect(a.engine.deviceId, own.key.hex);
    expect(a.state, isNot(SyncState.notLinked));
  });

  test('a key change stores the new device ID', () async {
    final a = await linked('A', key1);
    final old = a.engine.deviceId;
    await a.engine.createNewKey();
    final stored = await SettingsStore(a.db).get(ownDeviceIdSetting);
    expect(stored, a.engine.deviceId);
    expect(stored, isNot(old));
    expect(a.store.deviceId, stored);
  });
}
