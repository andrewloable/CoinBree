import 'dart:typed_data';

import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/security/log_cipher.dart';
import 'package:coinbree/security/sodium_loader.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/op.dart';
import 'package:coinbree/sync/snapshot.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rows.dart';

void main() {
  late LogCipher cipher;
  final dbs = <AppDatabase>[];

  setUpAll(() async {
    cipher = LogCipher(await loadSodium(), Uint8List(32));
  });
  tearDownAll(() => cipher.dispose());
  tearDown(() async {
    for (final d in dbs) {
      await d.close();
    }
    dbs.clear();
  });

  RowStore newStore({String? deviceId}) {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    dbs.add(db);
    return RowStore(db, HlcClock(nowMs: () => 1000))..deviceId = deviceId;
  }

  List<Op> opened(List<Uint8List> entries) => [
    for (final e in entries) ...decodeEntry(cipher.open(e)!).ops,
  ];

  String dump(List<Op> ops) =>
      [for (final o in ops) '${o.table}/${o.id}/${o.hlc}/${o.by}/${o.content}']
          .join('\n');

  Op op(
    String table,
    String id,
    Map<String, Object?> row, {
    int hlc = 5,
    String by = 'devA',
    bool deleted = false,
  }) => Op(table: table, id: id, hlc: hlc, by: by, row: row, deleted: deleted);

  Future<RowStore> filled() async {
    final s = newStore(deviceId: 'me');
    await s.applyOps([
      for (var i = 0; i < 3; i++) op('account', 'a$i', accountRow()),
      for (var i = 0; i < 10; i++)
        op('category', 'c$i', categoryRow(), hlc: 0, by: ''),
      for (var i = 0; i < 5; i++)
        op('txn', 't$i', txnRow(), by: 'devB', deleted: i == 4),
    ]);
    return s;
  }

  test('an empty database gives no entries', () async {
    expect(await buildSnapshot(newStore(), cipher), isEmpty);
  });

  test('every row is in the snapshot, deleted ones too', () async {
    final s = await filled();
    final ops = opened(await buildSnapshot(s, cipher));
    expect(ops, hasLength(18));
    expect(dump(ops), dump(await s.allOps()));
    expect(ops.where((o) => o.deleted), hasLength(1));
  });

  test('rows are split 500 to an entry', () async {
    final s = newStore();
    await s.applyOps([
      for (var i = 0; i < 1201; i++) op('txn', 't$i', txnRow()),
    ]);
    final entries = await buildSnapshot(s, cipher);
    expect(
      [for (final e in entries) decodeEntry(cipher.open(e)!).ops.length],
      [500, 500, 201],
    );
    expect({for (final o in opened(entries)) o.id}, hasLength(1201));
  });

  test('a snapshot applied to an empty database reproduces the data', () async {
    final s = await filled();
    final other = newStore();
    await other.applyOps(opened(await buildSnapshot(s, cipher)));
    expect(dump(await other.allOps()), dump(await s.allOps()));
  });

  test(
    'a snapshot applied to a database that has the rows changes nothing',
    () async {
      final s = await filled();
      final before = dump(await s.allOps());
      final r = await s.applyOps(opened(await buildSnapshot(s, cipher)));
      expect(r.applied, 0);
      expect(dump(await s.allOps()), before);
    },
  );

  test('a snapshot from another device keeps the original authors', () async {
    final s = await filled();
    final other = newStore(deviceId: 'two');
    await other.applyOps(opened(await buildSnapshot(s, cipher)));
    final authors = {for (final o in await other.allOps()) o.by};
    expect(authors, {'devA', 'devB', ''});
  });

  group('writeSnapshotIfNeeded', () {
    late RowStore s;
    late List<List<Uint8List>> calls;
    setUp(() async {
      s = await filled();
      calls = [];
    });

    Future<int> run(int ownLogLength, {RowStore? store, bool fail = false}) {
      final st = store ?? s;
      return writeSnapshotIfNeeded(
        db: st.db,
        store: st,
        cipher: cipher,
        ownLogLength: ownLogLength,
        append: (entries) async {
          if (fail) throw StateError('offline');
          calls.add(entries);
        },
      );
    }

    test('appends when the log is empty', () async {
      expect(await run(0), 1);
      expect(calls, hasLength(1));
      expect(opened(calls.single), hasLength(18));
    });

    test('does nothing when the log has entries', () async {
      expect(await run(5), 0);
      expect(calls, isEmpty);
    });

    test('does nothing for an empty database', () async {
      expect(await run(0, store: newStore(deviceId: 'me')), 0);
      expect(calls, isEmpty);
    });

    test('outbox rows covered by the snapshot are removed', () async {
      for (final id in ['x', 'y']) {
        await s.writeLocal([LocalChange(table: 'txn', id: id, row: txnRow())]);
      }
      expect(await s.outboxCount(), 2);
      await run(0);
      expect(await s.outboxCount(), 0);
    });

    test('a failed append leaves the outbox alone', () async {
      for (final id in ['x', 'y']) {
        await s.writeLocal([LocalChange(table: 'txn', id: id, row: txnRow())]);
      }
      await expectLater(run(0, fail: true), throwsStateError);
      expect(await s.outboxCount(), 2);
    });
  });
}
