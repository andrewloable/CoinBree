import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/backup_file.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/op.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:drift/native.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rows.dart';
import '../support/test_node.dart';

Op op(
  String table,
  String id,
  Map<String, Object?> row, {
  int hlc = 7,
  String by = 'dev-a',
  bool deleted = false,
}) => Op(table: table, id: id, hlc: hlc, by: by, row: row, deleted: deleted);

Uint8List text(String s) => Uint8List.fromList(utf8.encode(s));

Map<String, Object?> jsonOf(Uint8List bytes) =>
    jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;

void expectSameOps(List<Op> a, List<Op> b) {
  expect(a.length, b.length);
  for (var i = 0; i < a.length; i++) {
    expect(
      (a[i].table, a[i].id, a[i].hlc, a[i].by, a[i].deleted, a[i].content),
      (b[i].table, b[i].id, b[i].hlc, b[i].by, b[i].deleted, b[i].content),
    );
  }
}

void main() {
  final created = DateTime.utc(2026, 12, 1, 9, 30);

  test('round trip', () {
    final ops = [
      op('account', 'acc-1', accountRow()),
      op('category', 'cat-1', categoryRow(), deleted: true),
      op('txn', 'txn-1', txnRow(), hlc: 0, by: ''),
    ];
    final back = decodeBackup(encodeBackup(ops, created: created));
    expectSameOps(back.ops, ops);
    expect(back.skipped, 0);
    expect(back.created, created);
  });

  test('device rows are left out', () {
    final ops = [
      op('device', 'dev-a', deviceRow()),
      op('account', 'acc-1', accountRow()),
    ];
    final json = jsonOf(encodeBackup(ops, created: created));
    expect(
      [for (final o in json['ops']! as List) (o as Map)['table']],
      ['account'],
    );
  });

  test('the header is as specified', () {
    final local = DateTime(2026, 12, 1, 17, 30);
    final json = jsonOf(encodeBackup([], created: local));
    expect(json['coinbree_backup'], 1);
    expect(json['created'], local.toUtc().toIso8601String());
    expect(json['created']! as String, endsWith('Z'));
    expect(json['ops'], isA<List<Object?>>());
  });

  group('from a database', () {
    late AppDatabase db;
    late RowStore store;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      store = RowStore(db, HlcClock(nowMs: () => 1000));
      await store.init();
    });
    tearDown(() => db.close());

    test('buildBackup holds every account, category and transaction', () async {
      final ops = [
        op('account', 'acc-1', accountRow(), hlc: 11, by: 'dev-a'),
        op('account', 'acc-2', accountRow(name: 'Old'), deleted: true),
        op('category', 'cat-1', categoryRow(), hlc: 12, by: 'dev-b'),
        op('txn', 'txn-1', txnRow(), hlc: 13, by: 'dev-c'),
        op('txn', 'txn-2', txnRow(name: 'Gone'), hlc: 14, deleted: true),
        op('device', 'dev-a', deviceRow()),
      ];
      await store.applyOps(ops);
      final back = decodeBackup(await buildBackup(store, now: created));
      final byId = {for (final o in back.ops) o.id: o};
      expect(byId.keys.toSet(), {'acc-1', 'acc-2', 'cat-1', 'txn-1', 'txn-2'});
      for (final o in ops.where((o) => o.table != 'device')) {
        final b = byId[o.id]!;
        expect(
          (b.table, b.hlc, b.by, b.deleted, b.content),
          (o.table, o.hlc, o.by, o.deleted, o.content),
        );
      }
    });

    test('an empty database gives a valid empty backup', () async {
      final bytes = await buildBackup(store, now: created);
      final back = decodeBackup(bytes);
      expect(back.ops, isEmpty);
      expect(back.skipped, 0);
      expect(jsonOf(bytes)['coinbree_backup'], 1);
    });
  });

  test('a backup holds no secret', () async {
    final hub = FakeSwarmHub();
    final n = TestNode(hub, name: 'A');
    addTearDown(() async {
      await n.engine.stop();
      await n.port.dispose();
      await n.db.close();
    });
    await n.engine.link(SyncKey.generate(Random(3)));
    await n.addTxn('txn-1');
    n.secrets.values[dbKeyName] = 'db-key-value-1234';
    n.secrets.values[passwordHashName] = r'$argon2id$secret-hash';
    final settings = SettingsStore(n.db);
    await settings.set('lock_enabled', 'true');
    await settings.set('lock_timeout', '300');
    await settings.set('theme', 'dark');
    final file = utf8.decode(await buildBackup(n.store, now: created));
    expect(file, contains('txn-1'));
    final syncKey = n.secrets.values[syncKeyName]!;
    for (final secret in [
      syncKey,
      'db-key-value-1234',
      r'$argon2id$secret-hash',
      'sync_key',
      'db_key',
      'local_password_hash',
      'lock_',
      'dark',
    ]) {
      expect(file, isNot(contains(secret)), reason: secret);
    }
  });

  group('not a backup', () {
    for (final (label, bytes) in [
      ('bytes ff fe', Uint8List.fromList([0xff, 0xfe])),
      ('[]', text('[]')),
      ('{}', text('{}')),
      ('no ops', text('{"coinbree_backup": 1}')),
      ('a string version', text('{"coinbree_backup": "1", "ops": []}')),
    ]) {
      test(label, () {
        expect(
          () => decodeBackup(bytes),
          throwsA(
            isA<BackupFormatError>().having(
              (e) => e.problem,
              'problem',
              BackupProblem.notABackup,
            ),
          ),
        );
      });
    }
  });

  test('a backup with a currency row is version 2 and round trips', () {
    final ops = [
      op('account', 'acc-1', accountRow()),
      op('currency', 'USD', currencyRow()),
    ];
    final bytes = encodeBackup(ops, created: created);
    expect(jsonOf(bytes)['coinbree_backup'], 2);
    final back = decodeBackup(bytes);
    expectSameOps(back.ops, ops);
    expect(back.skipped, 0);
  });

  test('a backup without a currency row is still version 1', () {
    final bytes = encodeBackup([
      op('account', 'acc-1', accountRow()),
    ], created: created);
    expect(jsonOf(bytes)['coinbree_backup'], 1);
  });

  test('a version 3 backup is newer', () {
    expect(
      () => decodeBackup(text('{"coinbree_backup": 3, "ops": []}')),
      throwsA(
        isA<BackupFormatError>().having(
          (e) => e.problem,
          'problem',
          BackupProblem.newerVersion,
        ),
      ),
    );
  });

  test('a newer backup version', () {
    expect(
      () => decodeBackup(text('{"coinbree_backup": 4, "ops": []}')),
      throwsA(
        isA<BackupFormatError>().having(
          (e) => e.problem,
          'problem',
          BackupProblem.newerVersion,
        ),
      ),
    );
  });

  test('bad operations are counted and the rest kept', () {
    final good = op('account', 'acc-1', accountRow());
    final file = jsonEncode({
      'coinbree_backup': 1,
      'created': created.toIso8601String(),
      'ops': [
        good.toJson(),
        {
          ...op('txn', 'txn-1', txnRow()).toJson(),
          'row': {...txnRow(), 'amount_minor': 1.5},
        },
        op('device', 'dev-a', deviceRow()).toJson(),
        op('txn', 'txn-2', txnRow(kind: 'gift')).toJson(),
      ],
    });
    final back = decodeBackup(text(file));
    expect(back.skipped, 3);
    expectSameOps(back.ops, [good]);
  });

  test('a missing or unreadable created time is null', () {
    expect(
      decodeBackup(text('{"coinbree_backup": 1, "ops": []}')).created,
      isNull,
    );
    expect(
      decodeBackup(text('{"coinbree_backup": 1, "created": "soon", "ops": []}'))
          .created,
      isNull,
    );
  });
}
