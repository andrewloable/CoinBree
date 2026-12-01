import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/category_repository.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/data/txn_queries.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/importing/importer.dart';
import 'package:coinbree/security/log_cipher.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/security/sodium_loader.dart';
import 'package:coinbree/sync/key_derivation.dart';
import 'package:coinbree/sync/op.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/standard_pmdb.dart';
import '../support/test_node.dart';

void main() {
  late FakeSwarmHub hub;
  late List<TestNode> nodes;
  late Directory tmp;
  final key = SyncKey.generate(Random(42));

  setUp(() {
    hub = FakeSwarmHub();
    nodes = [];
    tmp = Directory.systemTemp.createTempSync('coinbree-scenario-');
  });
  tearDown(() async {
    for (final n in nodes) {
      await n.engine.stop();
    }
    for (final n in nodes) {
      await n.port.dispose();
      await n.db.close();
    }
    tmp.deleteSync(recursive: true);
  });

  TestNode node(String name) {
    final n = TestNode(hub, name: name);
    nodes.add(n);
    return n;
  }

  Future<TestNode> online(String name, {SyncKey? k}) async {
    final n = node(name);
    await n.engine.link(k ?? key);
    return n;
  }

  AccountRepository accounts(TestNode n) => AccountRepository(n.db, n.store);
  TxnRepository txns(TestNode n) => TxnRepository(n.db, n.store, accounts(n));
  Importer importer(TestNode n) => Importer(n.db, n.store);

  Future<String> versions(TestNode n) async => [
    for (final o in await n.store.allOps())
      '${o.table}/${o.id}/${o.hlc}/${o.by}',
  ].join('\n');

  test('a snapshot read by a device that has the rows moves no hlc', () async {
    final a = await online('A'), b = await online('B');
    for (var i = 0; i < 5; i++) {
      await a.addTxn('t$i');
    }
    await settle([a, b]);
    final before = await versions(b);
    await a.engine.stop();
    final fresh = TestNode(hub, name: 'A', db: a.db, secrets: a.secrets);
    nodes.add(fresh);
    await fresh.engine.start();
    await settle([fresh, b]);
    final after = await versions(b);
    // The fresh device row is new; every other row keeps its version.
    final added = after
        .split('\n')
        .toSet()
        .difference(before.split('\n').toSet());
    expect(added.every((l) => l.startsWith('device/')), isTrue);
    expect(
      before.split('\n').toSet().difference(after.split('\n').toSet()),
      isEmpty,
    );
  });

  test('a change saved just before a kill still arrives', () async {
    final a = await online('A'), b = await online('B');
    await settle([a, b]);
    // Saved, but the pump never ran: the outbox row is all there is.
    await a.store.writeLocal([
      LocalChange(
        table: 'txn',
        id: 'late',
        row: {
          'kind': 'expense',
          'amount_minor': 100,
          'name': 'Late',
          'account_id': 'acc-1',
          'to_account_id': null,
          'to_amount_minor': null,
          'category_id': null,
          'date': '2026-11-28',
          'created_at': 1,
        },
      ),
    ]);
    expect(await a.store.outboxCount(), 1);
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
    await settle([again, b]);
    expect(await b.store.read('txn', 'late'), isNotNull);
    expect(again.engine.ownLog!.length, length + 1);
  });

  test('two devices edited offline converge', () async {
    final a = await online('A'), b = await online('B');
    final acc = await accounts(a)
        .create(name: 'Cash', type: AccountType.cash, currency: 'PHP');
    final x = await txns(a).addEntry(
      kind: TxnKind.expense,
      amountMinor: 100,
      accountId: acc,
      name: 'X',
      date: '2026-11-28',
    );
    await a.engine.flush();
    await settle([a, b]);
    await a.engine.stop();
    await b.engine.stop();
    await txns(a).update(x, name: 'From A');
    await txns(a).addEntry(
      kind: TxnKind.expense,
      amountMinor: 1,
      accountId: acc,
      name: 'Y',
      date: '2026-11-28',
    );
    await txns(b).update(x, name: 'From B');
    await txns(b).addEntry(
      kind: TxnKind.expense,
      amountMinor: 2,
      accountId: acc,
      name: 'Z',
      date: '2026-11-28',
    );
    final ha = (await a.store.read('txn', x))!.hlc;
    final hb = (await b.store.read('txn', x))!.hlc;
    await a.engine.start();
    await b.engine.start();
    await settle([a, b]);
    expect(
      (await a.store.read('txn', x))!.row['name'],
      ha > hb ? 'From A' : 'From B',
    );
  });

  test(
    'the same transaction deleted on one and edited on the other converges',
    () async {
      final a = await online('A'), b = await online('B');
      final acc = await accounts(a)
          .create(name: 'Cash', type: AccountType.cash, currency: 'PHP');
      final x = await txns(a).addEntry(
        kind: TxnKind.expense,
        amountMinor: 100,
        accountId: acc,
        date: '2026-11-28',
      );
      await a.engine.flush();
      await settle([a, b]);
      await a.engine.stop();
      await b.engine.stop();
      await txns(a).delete(x);
      await txns(b).update(x, name: 'Edited');
      await a.engine.start();
      await b.engine.start();
      await settle([a, b]);
    },
  );

  test('a category deleted on one device while the other uses it', () async {
    final a = await online('A'), b = await online('B');
    final acc = await accounts(a)
        .create(name: 'Cash', type: AccountType.cash, currency: 'PHP');
    final k = await CategoryRepository(a.db, a.store).create(name: 'Fun');
    await a.engine.flush();
    await settle([a, b]);
    await a.engine.stop();
    await b.engine.stop();
    await CategoryRepository(a.db, a.store).delete(k);
    final t = await txns(b).addEntry(
      kind: TxnKind.expense,
      amountMinor: 5,
      accountId: acc,
      categoryId: k,
      date: '2026-11-28',
    );
    await a.engine.start();
    await b.engine.start();
    await settle([a, b]);
    for (final n in [a, b]) {
      final items = await TxnQueries(n.db)
          .watchPage(const TxnFilter(), limit: 50)
          .first;
      expect(items.singleWhere((i) => i.row.id == t).categoryName, isNull);
    }
  });

  test('an account deleted on one device while the other adds a transaction to '
      'it', () async {
    final a = await online('A'), b = await online('B');
    final acc = await accounts(a)
        .create(name: 'Spare', type: AccountType.cash, currency: 'PHP');
    await a.engine.flush();
    await settle([a, b]);
    await a.engine.stop();
    await b.engine.stop();
    await accounts(a).delete(acc);
    await txns(b).addEntry(
      kind: TxnKind.income,
      amountMinor: 700,
      accountId: acc,
      date: '2026-11-28',
    );
    await a.engine.start();
    await b.engine.start();
    await settle([a, b]);
    for (final n in [a, b]) {
      final view = (await accounts(
        n,
      ).watchAll().first).singleWhere((v) => v.id == acc);
      expect((view.shownArchived, view.balanceMinor), (true, 700));
    }
  });

  test('an import on one device arrives complete on the other', () async {
    final a = await online('A'), b = await online('B');
    final path = '${tmp.path}/library.pmdb';
    Std(path);
    await importer(a).run(path);
    await a.engine.flush();
    await settle([a, b]);
    Map<String, int> balances(List<AccountView> l) => {
      for (final v in l) v.id: v.balanceMinor,
    };
    expect(
      balances(await accounts(b).watchAll().first),
      balances(await accounts(a).watchAll().first),
    );
  });

  test(
    'the same file imported separately on two devices gives no duplicates',
    () async {
      final a = await online('A'), b = await online('B');
      await settle([a, b]);
      final path = '${tmp.path}/library.pmdb';
      Std(path);
      final single = TestNode(hub, name: 'S');
      nodes.add(single);
      await importer(single).run(path);
      await a.engine.stop();
      await b.engine.stop();
      await importer(a).run(path);
      await importer(b).run(path);
      await a.engine.start();
      await b.engine.start();
      await settle([a, b]);
      expect(await a.txnCount(), await single.txnCount());
    },
  );

  test(
    'two devices with different categories import the same file and agree',
    () async {
      final a = node('A'), b = node('B');
      await CategoryRepository(a.db, a.store).seedStarter();
      final path = '${tmp.path}/library.pmdb';
      Std(path);
      await importer(a).run(path);
      await importer(b).run(path);
      await a.engine.link(key);
      await b.engine.link(key);
      await settle([a, b]);
    },
  );

  test('a new device receives the full history', () async {
    final a = node('A');
    final acc = await accounts(a)
        .create(name: 'Cash', type: AccountType.cash, currency: 'PHP');
    for (var i = 0; i < 1200; i++) {
      await txns(a).addEntry(
        kind: TxnKind.expense,
        amountMinor: 1,
        accountId: acc,
        date: '2026-11-28',
      );
    }
    await a.engine.link(key);
    final b = await online('B');
    await settle([a, b]);
    expect(await b.txnCount(), 1200);
  });

  test('three devices converge', () async {
    final a = await online('A'), b = await online('B');
    await a.addTxn('a1');
    await settle([a, b]);
    await a.engine.stop();
    final c = await online('C');
    await c.addTxn('c1');
    await settle([b, c]);
    await b.engine.stop();
    await a.engine.start();
    await a.addTxn('a2');
    await settle([a, c]);
    await b.engine.start();
    await b.addTxn('b1');
    await settle([a, b, c]);
    expect(await a.txnCount(), 4);
  });

  test(
    'a device on the old key reads nothing written after a key change',
    () async {
      final a = await online('A'), b = await online('B');
      await settle([a, b]);
      await a.engine.createNewKey();
      await a.addTxn('new');
      final c = await online('C', k: (await a.keys.read())!);
      await settle([a, c]);
      expect(await c.store.read('txn', 'new'), isNotNull);
      expect(await b.store.read('txn', 'new'), isNull);
    },
  );

  /// Every operation in [n]'s own log, decrypted, as JSON text.
  Future<String> logText(TestNode n) async {
    final cipher = LogCipher(await loadSodium(), deriveDataKey(key.bytes));
    final log = n.engine.ownLog!;
    final out = StringBuffer();
    for (var i = 0; i < log.length; i++) {
      final plain = cipher.open(await log.get(i))!;
      out.writeln(utf8.decode(plain));
      expect(decodeEntry(plain).ops, isNotEmpty);
    }
    cipher.dispose();
    return out.toString();
  }

  test('settings and the lock never travel', () async {
    final a = await online('A'), b = await online('B');
    final settings = SettingsStore(a.db);
    await settings.setTheme(AppTheme.dark);
    await settings.setLastAccountId('acc-1');
    await settings.set('lock_enabled', 'true');
    await settings.set('lock_timeout', '60');
    await a.addTxn('t1');
    await settle([a, b]);
    // B keeps only its own device ID; none of A's settings arrived.
    expect(
      [for (final r in await b.db.select(b.db.settings).get()) r.key],
      ['own_device_id'],
    );
    final text = await logText(a);
    expect(text.contains('lock_'), isFalse);
    expect(text.contains('theme'), isFalse);
  });

  test('local password hashes never travel', () async {
    final a = await online('A'), b = await online('B');
    await a.secrets.write(passwordHashName, 'hash-marker-0123456789');
    await a.addTxn('t1');
    await settle([a, b]);
    expect((await logText(a)).contains('hash-marker'), isFalse);
  });
}
