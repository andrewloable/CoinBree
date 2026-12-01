import 'package:coinbree/data/app_database.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<List<String>> names(String type) async => [
    for (final r
        in await db
            .customSelect(
              'SELECT name FROM sqlite_master WHERE type = ?',
              variables: [Variable.withString(type)],
            )
            .get())
      r.read<String>('name'),
  ];

  Future<List<String>> columns(String table) async => [
    for (final r in await db.customSelect('PRAGMA table_info($table)').get())
      r.read<String>('name'),
  ];

  test('the seven tables exist with their exact names', () async {
    expect(
      await names('table'),
      containsAll([
        'account',
        'category',
        'txn',
        'device',
        'sync_cursor',
        'outbox',
        'setting',
      ]),
    );
  });

  test('the txn indexes exist', () async {
    expect(
      await names('index'),
      containsAll(['txn_date', 'txn_account', 'txn_name']),
    );
  });

  test('columns have their exact names', () async {
    const sync = ['hlc', 'hlc_by', 'deleted'];
    expect(await columns('txn'), [
      'id', 'kind', 'amount_minor', 'name', 'account_id', 'to_account_id',
      'to_amount_minor', 'category_id', 'date', 'created_at', ...sync, //
    ]);
    expect(await columns('account'), [
      'id', 'name', 'type', 'currency', 'opening_balance_minor', 'in_total',
      'archived', 'note', 'sort', ...sync, //
    ]);
    expect(await columns('category'), [
      'id', 'name', 'colour', 'archived', 'sort', ...sync, //
    ]);
    expect(await columns('device'), ['id', 'name', 'platform', ...sync]);
    expect(await columns('sync_cursor'), ['device_id', 'applied', 'last_seen']);
    expect(await columns('outbox'), ['seq', 'ops']);
    expect(await columns('setting'), ['key', 'value']);
  });

  test('a txn row round trips', () async {
    const row = TxnRow(
      id: 't1',
      kind: 'expense',
      amountMinor: 25000,
      name: 'Groceries',
      accountId: 'a1',
      date: '2026-11-28',
      createdAt: 1764316800000,
      hlc: 1764316800000123,
      hlcBy: 'dev',
      deleted: false,
    );
    await db.into(db.txn).insert(row);
    final back = await db.select(db.txn).getSingle();
    expect(back, row);
    expect(back.hlc, 1764316800000123);
    expect(back.toAccountId, isNull);
    expect(back.toAmountMinor, isNull);
    expect(back.categoryId, isNull);
  });

  test('an outbox row gets an increasing seq', () async {
    final a = await db.into(db.outbox).insert(OutboxCompanion.insert(ops: 'a'));
    final b = await db.into(db.outbox).insert(OutboxCompanion.insert(ops: 'b'));
    expect((a, b), (1, 2));
  });

  test('the schema version is 2', () => expect(db.schemaVersion, 2));
}
