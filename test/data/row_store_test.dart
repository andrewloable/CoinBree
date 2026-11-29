import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/op.dart';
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

  RowStore newStore(AppDatabase d, {String author = ''}) =>
      RowStore(d, clock, author: () => author);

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
    final s = newStore(db, author: 'dev1');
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
}
