import 'dart:async';

import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/security/sodium_loader.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/p2p_port.dart';
import 'package:coinbree/sync/sync_engine.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:coinbree/sync/sync_key_store.dart';
import 'package:coinbree/sync/sync_status.dart';
import 'package:drift/native.dart';
import 'package:flutter_pear/flutter_pear.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';

import 'memory_secret_store.dart';
import 'rows.dart';
import 'rpc_p2p_port.dart';

/// A port that records which peers it refused.
final class CountingPort implements P2pPort {
  CountingPort(this.inner);
  final RpcP2pPort inner;
  final refused = <String>[];

  /// Every join: the topic as hex, announce, acceptUnannounced.
  final joins = <(String, bool, bool)>[];

  @override
  Future<PearKey> publicKey() => inner.publicKey();

  @override
  Future<PearSwarm> join(
    PearKey topic, {
    bool announce = true,
    bool acceptUnannounced = true,
  }) {
    joins.add((topic.hex, announce, acceptUnannounced));
    return inner.join(
      topic,
      announce: announce,
      acceptUnannounced: acceptUnannounced,
    );
  }

  @override
  Future<void> refusePeer(PearKey remotePublicKey) {
    refused.add(remotePublicKey.hex);
    return inner.refusePeer(remotePublicKey);
  }

  @override
  Future<PearCore> openLog({String? name, PearKey? key}) =>
      inner.openLog(name: name, key: key);

  @override
  Future<void> dispose() => inner.dispose();
}

/// One device for tests: its own database, secret store, port and engine.
/// The database, secret store and port can be handed to a new TestNode to
/// model a restart.
final class TestNode {
  TestNode(
    this.hub, {
    this.name = 'Device',
    AppDatabase? db,
    MemorySecretStore? secrets,
    CountingPort? port,
    int Function()? nowMs,
  }) : db = db ?? AppDatabase.forTesting(NativeDatabase.memory()),
       secrets = secrets ?? MemorySecretStore(),
       port = port ?? CountingPort(RpcP2pPort(FakeBareWorklet(hub: hub))) {
    final now = nowMs ?? () => DateTime.now().millisecondsSinceEpoch;
    clock = HlcClock(nowMs: now);
    store = RowStore(this.db, clock);
    keys = SyncKeyStore(this.secrets);
    engine = SyncEngine(
      db: this.db,
      store: store,
      clock: clock,
      keys: keys,
      portFactory: () async {
        factoryCalls++;
        return this.port;
      },
      sodium: loadSodium,
      deviceName: name,
      platform: 'android',
      nowMs: now,
      retry: const Duration(milliseconds: 100),
      helloTimeout: const Duration(milliseconds: 100),
      readTimeout: const Duration(seconds: 1),
      disposePort: false,
    );
  }

  final FakeSwarmHub hub;
  final String name;
  final AppDatabase db;
  final MemorySecretStore secrets;
  final CountingPort port;
  late final HlcClock clock;
  late final RowStore store;
  late final SyncKeyStore keys;
  late final SyncEngine engine;
  var factoryCalls = 0;

  Future<void> useKey(SyncKey key) => keys.replace(key);

  /// Saves a transaction the way the app does: a local write, then a flush.
  Future<void> addTxn(String id, {String name = 'Groceries'}) async {
    await store.writeLocal([
      LocalChange(
        table: 'txn',
        id: id,
        row: txnRow(name: name),
      ),
    ]);
    await engine.flush();
  }

  /// Every synced row, ordered by table and ID.
  Future<String> dump() async => [
    for (final o in await store.allOps())
      '${o.table}/${o.id}/${o.hlc}/${o.by}/${o.content}',
  ].join('\n');

  Future<int> txnCount() async => (await db.select(db.txn).get()).length;

  SyncState get state => engine.status.value.state;
}

/// Waits until every node is in sync and all hold the same rows.
Future<void> settle(List<TestNode> nodes) async {
  final w = Stopwatch()..start();
  while (true) {
    if (nodes.every((n) => n.state == SyncState.inSync)) {
      final dumps = {for (final n in nodes) await n.dump()};
      if (dumps.length == 1) return;
    }
    if (w.elapsed > const Duration(seconds: 5)) {
      throw TimeoutException(
        'not settled: ${[for (final n in nodes) n.state]}',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// Polls [ok] every 20 ms for at most 5 seconds.
Future<void> until(FutureOr<bool> Function() ok) async {
  final w = Stopwatch()..start();
  while (!await ok()) {
    if (w.elapsed > const Duration(seconds: 5)) {
      throw TimeoutException('condition not met');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
