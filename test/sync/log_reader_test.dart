import 'dart:convert';
import 'dart:typed_data';

import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/security/log_cipher.dart';
import 'package:coinbree/security/sodium_loader.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/log_reader.dart';
import 'package:coinbree/sync/op.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_log.dart';
import '../support/rows.dart';

void main() {
  late AppDatabase db;
  late RowStore store;
  late HlcClock clock;
  late LogCipher cipher;
  late LogCipher other;
  const nowMs = 1795852800000;

  setUpAll(() async {
    final sodium = await loadSodium();
    cipher = LogCipher(sodium, Uint8List.fromList(List.filled(32, 1)));
    other = LogCipher(sodium, Uint8List.fromList(List.filled(32, 2)));
  });
  tearDownAll(() {
    cipher.dispose();
    other.dispose();
  });

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    clock = HlcClock(nowMs: () => nowMs);
    store = RowStore(db, clock);
  });
  tearDown(() => db.close());

  LogReader reader({int window = logReadWindow, int timeoutMs = 2000}) =>
      LogReader(
        db: db,
        store: store,
        cipher: cipher,
        clock: clock,
        window: window,
        readTimeout: Duration(milliseconds: timeoutMs),
      );

  Op txn(String id, {int hlc = 5, String name = 'Groceries'}) => Op(
    table: 'txn',
    id: id,
    hlc: hlc,
    by: 'peer',
    row: txnRow(name: name),
  );

  Uint8List entry(List<Op> ops, {LogCipher? c}) =>
      (c ?? cipher).seal(encodeEntry(ops));

  MemoryLog logOf(int n) => MemoryLog([
    for (var i = 0; i < n; i++) entry([txn('t$i')]),
  ]);

  Future<int> rows() async => (await db.select(db.txn).get()).length;

  Future<int?> cursor(String device) async => (await (db.select(
    db.syncCursors,
  )..where((c) => c.deviceId.equals(device))).getSingleOrNull())?.applied;

  test('reads and applies a whole log', () async {
    final o = await reader().catchUp('peer', logOf(10));
    expect(await rows(), 10);
    expect(await cursor('peer'), 10);
    expect((o.applied, o.length), (10, 10));
  });

  test('a second call reads nothing', () async {
    final log = logOf(10);
    await reader().catchUp('peer', log);
    log.requested.clear();
    await reader().catchUp('peer', log);
    expect(log.requested, isEmpty);
  });

  test('continues from the cursor', () async {
    final log = logOf(10);
    await reader().catchUp('peer', log);
    log.requested.clear();
    for (var i = 10; i < 15; i++) {
      log.entries.add(entry([txn('t$i')]));
    }
    await reader().catchUp('peer', log);
    expect(log.requested, [10, 11, 12, 13, 14]);
    expect(await rows(), 15);
  });

  test('reads in parallel windows', () async {
    final log = logOf(200);
    await reader(window: 16).catchUp('peer', log);
    expect(log.maxInFlight, 16);
    expect(await cursor('peer'), 200);
  });

  test('entries are applied in order', () async {
    final log = MemoryLog([
      entry([txn('t1', hlc: 5, name: 'first')]),
      entry([txn('t1', hlc: 6, name: 'second')]),
    ]);
    final seen = <int>[];
    await reader(window: 1)
        .catchUp('peer', log, onProgress: (a, l) => seen.add(a));
    expect(seen, [1, 2]);
    expect((await store.read('txn', 't1'))!.row['name'], 'second');
  });

  test('progress is reported', () async {
    final seen = <(int, int)>[];
    await reader(window: 4)
        .catchUp('peer', logOf(10), onProgress: (a, l) => seen.add((a, l)));
    expect(seen, [(4, 10), (8, 10), (10, 10)]);
  });

  test('an entry that does not decrypt is skipped and counted', () async {
    final log = logOf(6);
    log.entries[3] = entry([txn('t3')], c: other);
    final o = await reader().catchUp('peer', log);
    expect(await rows(), 5);
    expect(o.undecryptable, 1);
    expect(await cursor('peer'), 6);
    expect(await SettingsStore(db).get('sync_undecryptable'), '1');
  });

  test('garbage that decrypts but is not an entry is skipped', () async {
    final log = MemoryLog([cipher.seal(utf8.encode('not json'))]);
    final o = await reader().catchUp('peer', log);
    expect(await cursor('peer'), 1);
    expect(await rows(), 0);
    expect(o.undecryptable, 0);
  });

  test('an entry that is not available stops the log there', () async {
    final log = logOf(10)..unavailable.add(4);
    final o = await reader(timeoutMs: 50).catchUp('peer', log);
    expect(await cursor('peer'), 4);
    expect(o.unavailable, isTrue);
    expect(await rows(), 4);

    // A later call continues once the entry is available.
    log.unavailable.clear();
    final again = await reader(timeoutMs: 50).catchUp('peer', log);
    expect(await cursor('peer'), 10);
    expect(again.unavailable, isFalse);
  });

  test('a newer entry version stops the log and asks for an update', () async {
    final log = logOf(5);
    log.entries[2] = cipher.seal(utf8.encode('{"v":3,"ops":[]}'));
    final o = await reader().catchUp('peer', log);
    expect(await cursor('peer'), 2);
    expect(o.updateNeeded, isTrue);
    expect(await rows(), 2);
  });

  test('a version 2 entry is applied', () async {
    const cur = Op(
      table: 'currency',
      id: 'USD',
      hlc: 7,
      by: 'peer',
      row: {'rate': '56.25', 'main': 0},
    );
    final o = await reader().catchUp(
      'peer',
      MemoryLog([
        entry([txn('t1'), cur]),
      ]),
    );
    expect(o.updateNeeded, isFalse);
    expect(await cursor('peer'), 1);
    expect(await store.read('currency', 'USD'), isNotNull);
    expect(await rows(), 1);
  });

  test('an operation from a clock far ahead is applied and flagged', () async {
    final ahead = (nowMs + const Duration(days: 2).inMilliseconds) * 1000;
    final o = await reader().catchUp(
      'peer',
      MemoryLog([
        entry([txn('t1', hlc: ahead)]),
      ]),
    );
    expect(await store.read('txn', 't1'), isNotNull);
    expect(o.clockWarning, isTrue);
  });

  test('rows and cursor are one transaction', () async {
    final log = MemoryLog([
      for (var i = 0; i < 8; i++) entry([txn(i == 6 ? 'boom' : 't$i')]),
    ]);
    await db.customStatement(
      "CREATE TRIGGER boom BEFORE INSERT ON txn WHEN NEW.id = 'boom' "
      "BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    await expectLater(
      reader(window: 4).catchUp('peer', log),
      throwsA(anything),
    );
    expect(await cursor('peer'), 4);
    expect(await rows(), 4);
  });

  test('remote operations are not put in the outbox', () async {
    store.deviceId = 'me';
    await reader().catchUp('peer', logOf(3));
    expect(await store.outboxCount(), 0);
  });

  test('the cursor of one device does not affect another', () async {
    await reader().catchUp('a', logOf(3));
    final b = MemoryLog([
      for (var i = 0; i < 5; i++) entry([txn('b$i')]),
    ]);
    await reader().catchUp('b', b);
    expect((await cursor('a'), await cursor('b')), (3, 5));
  });
}
