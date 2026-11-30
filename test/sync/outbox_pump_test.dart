import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/security/log_cipher.dart';
import 'package:coinbree/security/sodium_loader.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/op.dart';
import 'package:coinbree/sync/outbox_pump.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rows.dart';

void main() {
  late AppDatabase db;
  late RowStore store;
  late LogCipher cipher;
  late List<Uint8List> entries;
  var now = 1000;

  setUp(() async {
    now = 1000;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = RowStore(db, HlcClock(nowMs: () => now++))..deviceId = 'dev1';
    cipher = LogCipher(await loadSodium(), Uint8List(32));
    entries = [];
  });
  tearDown(() async {
    cipher.dispose();
    await db.close();
  });

  OutboxPump pump([Future<void> Function(Uint8List)? append]) => OutboxPump(
    db: db,
    cipher: cipher,
    append: append ?? (e) async => entries.add(e),
  );

  Future<void> write(String id, {String name = 'Groceries'}) =>
      store.writeLocal([
        LocalChange(
          table: 'txn',
          id: id,
          row: txnRow(name: name),
        ),
      ]);

  List<Op> opened(Uint8List e) => decodeEntry(cipher.open(e)!).ops;

  test('flush appends one entry per outbox row, in order', () async {
    for (final id in ['a', 'b', 'c']) {
      await write(id);
    }
    expect(await pump().flush(), 3);
    expect([for (final e in entries) opened(e).single.id], ['a', 'b', 'c']);
    expect(await store.outboxCount(), 0);
  });

  test('an entry is encrypted', () async {
    await write('a', name: 'coinbree-secret-name');
    await pump().flush();
    final text = latin1.decode(entries.single);
    expect(text.contains('coinbree-secret-name'), isFalse);
  });

  test('nothing to do returns 0', () async {
    expect(await pump().flush(), 0);
    expect(entries, isEmpty);
  });

  test('a failed append keeps the row and the ones behind it', () async {
    for (final id in ['a', 'b', 'c']) {
      await write(id);
    }
    var calls = 0;
    final p = pump((e) async {
      if (++calls == 2) throw StateError('offline');
      entries.add(e);
    });
    await expectLater(p.flush(), throwsStateError);
    expect([for (final e in entries) opened(e).single.id], ['a']);
    expect(await store.outboxCount(), 2);

    // The next flush continues from the kept row.
    entries.clear();
    expect(await pump().flush(), 2);
    expect([for (final e in entries) opened(e).single.id], ['b', 'c']);
  });

  test('a kill between append and delete repeats the entry', () async {
    await write('a');
    await write('b');
    var first = true;
    final p = pump((e) async {
      entries.add(e);
      if (first) {
        first = false;
        throw StateError('killed');
      }
    });
    await expectLater(p.flush(), throwsStateError);
    expect(await store.outboxCount(), 2);
    await pump().flush();
    expect(await store.outboxCount(), 0);

    final db2 = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db2.close);
    final store2 = RowStore(db2, HlcClock(nowMs: () => 0));
    for (final e in entries) {
      await store2.applyOps(opened(e));
    }
    String dump(List<Op> ops) =>
        [for (final o in ops) '${o.id}${o.hlc}${o.by}${o.content}'].join('|');
    expect(dump(await store2.allOps()), dump(await store.allOps()));
  });

  test('a row written during a flush is appended too', () async {
    await write('a');
    var wrote = false;
    final p = pump((e) async {
      entries.add(e);
      if (!wrote) {
        wrote = true;
        await write('b');
      }
    });
    expect(await p.flush(), 2);
    expect([for (final e in entries) opened(e).single.id], ['a', 'b']);
    expect(await store.outboxCount(), 0);
  });

  test('two flush calls at once do not append a row twice', () async {
    for (final id in ['a', 'b', 'c']) {
      await write(id);
    }
    final gate = Completer<void>();
    final p = pump((e) async {
      await gate.future;
      entries.add(e);
    });
    final one = p.flush();
    final two = p.flush();
    gate.complete();
    await Future.wait([one, two]);
    expect([for (final e in entries) opened(e).single.id], ['a', 'b', 'c']);
  });

  test('a damaged outbox row is dropped and does not block', () async {
    await db.into(db.outbox).insert(OutboxCompanion.insert(ops: 'not json'));
    await write('a');
    expect(await pump().flush(), 1);
    expect(opened(entries.single).single.id, 'a');
    expect(await store.outboxCount(), 0);
  });
}
