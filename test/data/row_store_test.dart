import 'dart:convert';

import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/op.dart';
import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rows.dart';

Op txnOp(
  String id,
  int hlc, {
  String by = '',
  Map<String, Object?>? row,
  bool deleted = false,
}) => Op(
  table: 'txn',
  id: id,
  hlc: hlc,
  by: by,
  row: row ?? txnRow(),
  deleted: deleted,
);

void main() {
  late AppDatabase db;
  late HlcClock clock;
  late RowStore store;
  var now = 1000;

  RowStore newStore(AppDatabase d, {String? deviceId}) =>
      RowStore(d, clock)..deviceId = deviceId;

  Future<List<List<Op>>> outbox(AppDatabase d) async => [
    for (final r in await (d.select(
      d.outbox,
    )..orderBy([(o) => OrderingTerm(expression: o.seq)])).get())
      [for (final j in jsonDecode(r.ops) as List<dynamic>) Op.fromJson(j)!],
  ];

  List<Op> newTxns(int n, {int hlc = 5}) => [
    for (var i = 0; i < n; i++) txnOp('n$i', hlc),
  ];

  setUp(() {
    now = 1000;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    clock = HlcClock(nowMs: () => now);
    store = newStore(db);
  });
  tearDown(() => db.close());

  test('an operation for a new row inserts it', () async {
    final op = txnOp('t1', 10, by: 'a');
    final r = await store.applyOps([op]);
    expect(r.applied, 1);
    final back = (await store.read('txn', 't1'))!;
    expect(
      (back.table, back.id, back.hlc, back.by, back.deleted),
      ('txn', 't1', 10, 'a', false),
    );
    expect(back.row, op.row);
  });

  test('a higher hlc replaces the whole row', () async {
    await store.applyOps([txnOp('t1', 10)]);
    final newer = txnRow(name: 'Rent', amount: 99);
    await store.applyOps([txnOp('t1', 11, row: newer)]);
    expect((await store.read('txn', 't1'))!.row, newer);
  });

  test('a lower hlc is ignored', () async {
    await store.applyOps([txnOp('t1', 10)]);
    final r = await store.applyOps([txnOp('t1', 9, row: txnRow(name: 'Old'))]);
    expect(r.ignored, 1);
    expect((await store.read('txn', 't1'))!.row['name'], 'Groceries');
  });

  test('the same operation twice changes nothing', () async {
    await store.applyOps([txnOp('t1', 10)]);
    expect((await store.applyOps([txnOp('t1', 10)])).ignored, 1);
  });

  test('equal hlc: the higher by wins', () async {
    await store.applyOps([txnOp('t1', 10, by: 'a')]);
    expect(
      (await store.applyOps([
        txnOp(
          't1',
          10,
          by: 'b',
          row: txnRow(name: 'B'),
        ),
      ])).applied,
      1,
    );
    expect(
      (await store.applyOps([
        txnOp(
          't1',
          10,
          by: 'a',
          row: txnRow(name: 'C'),
        ),
      ])).ignored,
      1,
    );
    expect((await store.read('txn', 't1'))!.row['name'], 'B');
  });

  test('equal hlc and by: the higher content wins, in either order', () async {
    final a = txnOp('t1', 5, row: txnRow(name: 'A'));
    final b = txnOp('t1', 5, row: txnRow(name: 'B'));
    final other = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(other.close);
    final store2 = newStore(other);
    await store.applyOps([a]);
    await store.applyOps([b]);
    await store2.applyOps([b]);
    await store2.applyOps([a]);
    final x = (await store.read('txn', 't1'))!;
    final y = (await store2.read('txn', 't1'))!;
    expect(x.content, y.content);
    expect(x.row['name'], 'B');
  });

  test('a deletion is stored and can be replaced by a later change', () async {
    await store.applyOps([txnOp('t1', 10, deleted: true)]);
    expect((await store.read('txn', 't1'))!.deleted, isTrue);
    await store.applyOps([txnOp('t1', 11)]);
    expect((await store.read('txn', 't1'))!.deleted, isFalse);
  });

  test('an invalid operation is counted and skipped, the rest apply', () async {
    final r = await store.applyOps([
      txnOp('t1', 1),
      txnOp('t2', 1, row: txnRow(amount: -1)),
      txnOp('t3', 1),
    ]);
    expect((r.applied, r.ignored, r.invalid), (2, 0, 1));
  });

  test('applyOps is one transaction', () async {
    await db.customStatement(
      "CREATE TRIGGER boom BEFORE INSERT ON txn WHEN NEW.id = 'boom' "
      "BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    await expectLater(
      store.applyOps([txnOp('t1', 1), txnOp('t2', 1), txnOp('boom', 1)]),
      throwsA(anything),
    );
    expect(await store.read('txn', 't1'), isNull);
    expect(await store.read('txn', 't2'), isNull);
  });

  test('writeLocal stamps hlc and author', () async {
    final s = newStore(db, deviceId: 'dev1');
    final ops = await s.writeLocal([
      LocalChange(table: 'txn', id: 't1', row: txnRow()),
    ]);
    expect((ops.single.hlc, ops.single.by), (1000000, 'dev1'));
    final back = (await s.read('txn', 't1'))!;
    expect((back.hlc, back.by), (1000000, 'dev1'));
  });

  test('writeLocal always wins over what is stored', () async {
    const future = 9000000000000000000;
    await store.applyOps([
      txnOp(
        't1',
        future,
        by: 'z',
        row: txnRow(name: 'Far'),
      ),
    ]);
    // A new start: a fresh clock that only init() can raise.
    final s = RowStore(db, HlcClock(nowMs: () => now));
    await s.init();
    await s.writeLocal([
      LocalChange(
        table: 'txn',
        id: 't1',
        row: txnRow(name: 'Mine'),
      ),
    ]);
    expect((await s.read('txn', 't1'))!.row['name'], 'Mine');
  });

  test('writeLocal with an invalid row throws and writes nothing', () async {
    await expectLater(
      store.writeLocal([
        LocalChange(table: 'txn', id: 't1', row: txnRow()),
        LocalChange(table: 'txn', id: 't2', row: txnRow(amount: -1)),
      ]),
      throwsArgumentError,
    );
    expect(await store.read('txn', 't1'), isNull);
  });

  test('init raises the clock to the highest stored hlc', () async {
    await store.applyOps([
      txnOp('t1', 7000000000),
      Op(
        table: 'account',
        id: 'a1',
        hlc: 8000000000,
        by: '',
        row: accountRow(),
      ),
    ]);
    final c = HlcClock(nowMs: () => 0);
    await RowStore(db, c).init();
    expect(c.last, 8000000000);
  });

  test('applyOps raises the clock', () async {
    await store.applyOps([txnOp('t1', 5000000000000000000)]);
    expect(clock.last, greaterThanOrEqualTo(5000000000000000000));
  });

  test('a currency operation is stored and read back', () async {
    const op = Op(
      table: 'currency',
      id: 'USD',
      hlc: 9,
      by: 'dev-a',
      row: {'rate': '56.25', 'main': 0},
    );
    expect((await store.applyOps([op])).applied, 1);
    final back = (await store.read('currency', 'USD'))!;
    expect((back.hlc, back.by, back.content), (9, 'dev-a', op.content));
    final row = (await db.select(db.currencies).getSingle());
    expect((row.code, row.rate, row.main), ('USD', '56.25', false));
  });

  test('a currency ID that is not three letters is invalid', () async {
    for (final id in ['usd', 'US', 'DOLLAR']) {
      final r = await store.applyOps([
        Op(table: 'currency', id: id, hlc: 9, by: 'a', row: currencyRow()),
      ]);
      expect(r.invalid, 1, reason: id);
    }
    expect(await db.select(db.currencies).get(), isEmpty);
    await expectLater(
      store.writeLocal([
        LocalChange(table: 'currency', id: 'usd', row: currencyRow()),
      ]),
      throwsArgumentError,
    );
  });

  test('every table can be written and read', () async {
    final ops = [
      Op(table: 'account', id: 'a', hlc: 1, by: '', row: accountRow()),
      Op(table: 'category', id: 'c', hlc: 1, by: '', row: categoryRow()),
      Op(table: 'device', id: 'd', hlc: 1, by: '', row: deviceRow()),
    ];
    await store.applyOps(ops);
    for (final o in ops) {
      expect((await store.read(o.table, o.id))!.row, o.row);
    }
    expect(await store.read('budget', 'x'), isNull);
  });

  test('a dry run reports the same counts and writes nothing', () async {
    await store.applyOps([txnOp('t1', 10)]);
    final ops = [
      txnOp('t1', 11, row: txnRow(name: 'newer')),
      txnOp('t1', 9),
      txnOp('t2', 5),
      txnOp('t2', 6, row: txnRow(name: 'second')),
      txnOp('t2', 6, row: txnRow(name: 'second')),
      txnOp('t3', 1, row: txnRow(amount: -1)),
    ];
    final before = clock.last;
    final dry = await store.applyOps(ops, dryRun: true);
    expect(clock.last, before);
    expect((await store.read('txn', 't1'))!.row['name'], 'Groceries');
    expect(await store.read('txn', 't2'), isNull);
    final real = await store.applyOps(ops);
    expect(
      (dry.applied, dry.ignored, dry.invalid),
      (real.applied, real.ignored, real.invalid),
    );
    expect((real.applied, real.ignored, real.invalid), (3, 2, 1));
  });

  group('outbox', () {
    test('an unlinked device writes no outbox row', () async {
      final ops = await store.writeLocal([
        LocalChange(table: 'txn', id: 't1', row: txnRow()),
      ]);
      expect(await outbox(db), isEmpty);
      expect(ops.single.by, '');
    });

    test(
      'a linked device writes the row and the outbox row together',
      () async {
        final s = newStore(db, deviceId: 'dev1');
        final ops = await s.writeLocal([
          LocalChange(table: 'txn', id: 't1', row: txnRow()),
        ]);
        final rows = await outbox(db);
        expect(rows, hasLength(1));
        expect(rows.single.map((o) => o.content), ops.map((o) => o.content));
        expect(rows.single.single.by, 'dev1');
        expect(await s.outboxCount(), 1);
      },
    );

    test('one user action is one outbox row', () async {
      final s = newStore(db, deviceId: 'dev1');
      await s.writeLocal([
        for (final id in ['a', 'b', 'c'])
          LocalChange(table: 'txn', id: id, row: txnRow()),
      ]);
      final rows = await outbox(db);
      expect(rows, hasLength(1));
      expect(rows.single, hasLength(3));
    });

    test('a rejected local write adds no outbox row', () async {
      final s = newStore(db, deviceId: 'dev1');
      await expectLater(
        s.writeLocal([
          LocalChange(table: 'txn', id: 't1', row: txnRow(amount: -1)),
        ]),
        throwsArgumentError,
      );
      expect(await outbox(db), isEmpty);
    });

    test('the row and the outbox row are one transaction', () async {
      final s = newStore(db, deviceId: 'dev1');
      await db.customStatement(
        'CREATE TRIGGER no_outbox BEFORE INSERT ON outbox '
        "BEGIN SELECT RAISE(ABORT, 'no outbox'); END",
      );
      await expectLater(
        s.writeLocal([LocalChange(table: 'txn', id: 't1', row: txnRow())]),
        throwsA(anything),
      );
      expect(await s.read('txn', 't1'), isNull);
    });

    test('remote operations are not published', () async {
      final s = newStore(db, deviceId: 'dev1');
      await s.applyOps([txnOp('t1', 10, by: 'other')]);
      expect(await outbox(db), isEmpty);
    });

    test('published operations are batched by 500', () async {
      final s = newStore(db, deviceId: 'dev1');
      await s.applyOps(newTxns(1201), publish: true);
      expect([for (final r in await outbox(db)) r.length], [500, 500, 201]);
    });

    test('only applied operations are published', () async {
      final s = newStore(db, deviceId: 'dev1');
      await s.applyOps([txnOp('t1', 10)]);
      await s.applyOps([
        txnOp('t1', 9),
        txnOp('t2', 1, row: txnRow(amount: -1)),
        txnOp('t3', 1),
      ], publish: true);
      final rows = await outbox(db);
      expect(rows, hasLength(1));
      expect(rows.single.single.id, 't3');
    });

    test(
      'publish on an unlinked device writes nothing to the outbox',
      () async {
        await store.applyOps(newTxns(3), publish: true);
        expect(await outbox(db), isEmpty);
      },
    );

    test('a dry run publishes nothing', () async {
      final s = newStore(db, deviceId: 'dev1');
      await s.applyOps(newTxns(3), publish: true, dryRun: true);
      expect(await outbox(db), isEmpty);
    });
  });

  group('allOps', () {
    final rows = [
      Op(table: 'txn', id: 't2', hlc: 30, by: 'b', row: txnRow()),
      Op(
        table: 'txn',
        id: 't1',
        hlc: 0,
        by: '',
        row: txnRow(name: 'Zero'),
      ),
      Op(
        table: 'category',
        id: 'c1',
        hlc: 20,
        by: 'a',
        row: categoryRow(),
        deleted: true,
      ),
      Op(table: 'device', id: 'd1', hlc: 40, by: 'd', row: deviceRow()),
      Op(table: 'currency', id: 'USD', hlc: 45, by: 'c', row: currencyRow()),
      Op(table: 'account', id: 'a1', hlc: 10, by: 'a', row: accountRow()),
    ];

    test('lists every row with its stored version', () async {
      await store.applyOps(rows);
      final all = await store.allOps();
      expect(
        [for (final o in all) '${o.table}/${o.id}'],
        [
          'account/a1',
          'category/c1',
          'currency/USD',
          'device/d1',
          'txn/t1',
          'txn/t2',
        ],
      );
      final byKey = {for (final o in rows) '${o.table}/${o.id}': o};
      for (final o in all) {
        final want = byKey['${o.table}/${o.id}']!;
        expect(
          (o.hlc, o.by, o.deleted, o.content),
          (want.hlc, want.by, want.deleted, want.content),
        );
      }
    });

    test('round trips', () async {
      await store.applyOps(rows);
      final db2 = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db2.close);
      final s2 = newStore(db2);
      await s2.applyOps(await store.allOps());
      String dump(List<Op> ops) =>
          [for (final o in ops) '${o.table}${o.id}${o.hlc}${o.by}${o.content}']
              .join('|');
      expect(dump(await s2.allOps()), dump(await store.allOps()));
      final before = dump(await store.allOps());
      final again = await store.applyOps(await store.allOps());
      expect(again.applied, 0);
      expect(dump(await store.allOps()), before);
    });
  });

  group('applyRemote', () {
    Future<int?> cursor(String device) async => (await (db.select(
      db.syncCursors,
    )..where((c) => c.deviceId.equals(device))).getSingleOrNull())?.applied;

    test('stores rows and cursor together', () async {
      final s = newStore(db, deviceId: 'me');
      final r = await s.applyRemote(
        deviceId: 'peer',
        applied: 3,
        ops: [txnOp('t1', 10, by: 'peer')],
      );
      expect(r.applied, 1);
      expect(await s.read('txn', 't1'), isNotNull);
      expect(await cursor('peer'), 3);
      expect(await s.outboxCount(), 0);
    });

    test('keeps last_seen and moves the cursor', () async {
      await db
          .into(db.syncCursors)
          .insert(SyncCursorRow(deviceId: 'peer', applied: 1, lastSeen: 77));
      await store.applyRemote(deviceId: 'peer', applied: 4, ops: []);
      final row = await (db.select(
        db.syncCursors,
      )..where((c) => c.deviceId.equals('peer'))).getSingle();
      expect((row.applied, row.lastSeen), (4, 77));
    });

    test('a failure stores neither', () async {
      await db.customStatement(
        "CREATE TRIGGER boom BEFORE INSERT ON txn WHEN NEW.id = 'boom' "
        "BEGIN SELECT RAISE(ABORT, 'boom'); END",
      );
      await expectLater(
        store.applyRemote(
          deviceId: 'peer',
          applied: 2,
          ops: [txnOp('t1', 1), txnOp('boom', 1)],
        ),
        throwsA(anything),
      );
      expect(await store.read('txn', 't1'), isNull);
      expect(await cursor('peer'), isNull);
    });
  });

  test(
    'onPublished fires after a linked write, not after an unlinked one',
    () async {
      var calls = 0;
      store.onPublished = () => calls++;
      await store.writeLocal([
        LocalChange(table: 'txn', id: 'u', row: txnRow()),
      ]);
      expect(calls, 0);
      store.deviceId = 'dev1';
      await store.writeLocal([
        LocalChange(table: 'txn', id: 'l', row: txnRow()),
      ]);
      expect(calls, 1);
      await store.applyOps([txnOp('p', 1)], publish: true);
      expect(calls, 2);
      await store.applyOps([txnOp('r', 1)]);
      expect(calls, 2, reason: 'remote operations are not published');
    },
  );
}
