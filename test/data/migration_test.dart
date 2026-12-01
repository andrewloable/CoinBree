import 'package:coinbree/data/app_database.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../generated_migrations/schema.dart';
import '../generated_migrations/schema_v1.dart' as v1;

/// One row in every table of schema version 1.
const _v1Rows = [
  "INSERT INTO account VALUES ('a1', 'Cash', 'cash', 'PHP', 500, 1, 0, "
      "'note', 0, 11, 'dev-a', 0)",
  "INSERT INTO category VALUES ('c1', 'Food', '#0E9C9A', 0, 0, 12, 'dev-a', 1)",
  "INSERT INTO txn VALUES ('t1', 'transfer', 2500, 'Move', 'a1', 'a2', 50, "
      "NULL, '2026-11-28', 1795852800000, 13, 'dev-b', 0)",
  "INSERT INTO device VALUES ('d1', 'Phone', 'android', 14, 'dev-a', 0)",
  "INSERT INTO sync_cursor VALUES ('d1', 7, 1795852800000)",
  "INSERT INTO outbox (ops) VALUES ('[]')",
  "INSERT INTO setting VALUES ('theme', 'dark')",
];

const _tables = [
  'account',
  'category',
  'txn',
  'device',
  'sync_cursor',
  'outbox',
  'setting',
];

Future<Map<String, List<Map<String, Object?>>>> _dump(
  Future<List<Map<String, Object?>>> Function(String sql) select,
) async => {
  for (final t in _tables) t: await select('SELECT * FROM $t ORDER BY 1'),
};

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;
  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  test('a version 1 database upgrades without losing a row', () async {
    final schema = await verifier.schemaAt(1);
    final old = v1.DatabaseAtV1(schema.newConnection());
    for (final sql in _v1Rows) {
      await old.customStatement(sql);
    }
    Future<List<Map<String, Object?>>> selectOld(String sql) async => [
      for (final r in await old.customSelect(sql).get()) r.data,
    ];
    final before = await _dump(selectOld);
    await old.close();

    final db = AppDatabase.forTesting(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 2);
    Future<List<Map<String, Object?>>> selectNew(String sql) async => [
      for (final r in await db.customSelect(sql).get()) r.data,
    ];
    expect(await _dump(selectNew), before);
    for (final rows in before.values) {
      expect(rows, hasLength(1));
    }
    expect(await db.select(db.currencies).get(), isEmpty);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.data.values.single, 2);
  });

  test(
    'a fresh database is created at version 2 with the currency table',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      expect(db.schemaVersion, 2);
      expect(await db.select(db.currencies).get(), isEmpty);
      final version = await db.customSelect('PRAGMA user_version').getSingle();
      expect(version.data.values.single, 2);
    },
  );
}
