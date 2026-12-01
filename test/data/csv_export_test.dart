import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/category_repository.dart';
import 'package:coinbree/data/csv_export.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/security/secret_store.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/op.dart';
import 'package:coinbree/sync/sync_key.dart';
import 'package:drift/native.dart';
import 'package:flutter_pear_test/flutter_pear_test.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rows.dart';
import '../support/test_node.dart';

const header =
    'date,kind,name,amount,currency,account,to_account,to_amount,'
    'to_currency,category';

/// The file's text without the byte order mark, split into lines.
List<String> linesOf(Uint8List bytes) {
  expect(bytes.sublist(0, 3), [0xef, 0xbb, 0xbf]);
  final text = utf8.decode(bytes.sublist(3));
  expect(text, endsWith('\r\n'));
  return text.substring(0, text.length - 2).split('\r\n');
}

void main() {
  late AppDatabase db;
  late RowStore store;
  late AccountRepository accounts;
  late CategoryRepository categories;
  late TxnRepository txns;
  late String cash, dollars;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    var now = 1795852800000;
    store = RowStore(db, HlcClock(nowMs: () => now++));
    await store.init();
    accounts = AccountRepository(db, store);
    categories = CategoryRepository(db, store);
    txns = TxnRepository(db, store, accounts);
    cash = await accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
    );
    dollars = await accounts.create(
      name: 'Dollars',
      type: AccountType.bank,
      currency: 'USD',
    );
  });
  tearDown(() => db.close());

  Future<List<String>> rows() async => linesOf(await buildTransactionsCsv(db));

  Future<String> expense(
    String name, {
    int amount = 25000,
    String? account,
    String? category,
    String date = '2026-11-28',
    TxnKind kind = TxnKind.expense,
  }) => txns.addEntry(
    kind: kind,
    amountMinor: amount,
    accountId: account ?? cash,
    name: name,
    categoryId: category,
    date: date,
  );

  test('the file starts with a byte order mark and the header row', () async {
    final bytes = await buildTransactionsCsv(db);
    expect(bytes.sublist(0, 3), [0xef, 0xbb, 0xbf]);
    expect(utf8.decode(bytes.sublist(3)), '$header\r\n');
  });

  test('an expense row', () async {
    final food = await categories.create(name: 'Food');
    await expense('Groceries', category: food);
    expect(await rows(), [
      header,
      '2026-11-28,expense,Groceries,250.00,PHP,Cash,,,,Food',
    ]);
  });

  test('an income row', () async {
    await expense('Salary', amount: 100000, kind: TxnKind.income);
    expect((await rows())[1], '2026-11-28,income,Salary,1000.00,PHP,Cash,,,,');
  });

  test('a transfer row has both sides', () async {
    await txns.addTransfer(
      amountMinor: 56000,
      fromAccountId: cash,
      toAccountId: dollars,
      toAmountMinor: 1000,
      date: '2026-11-28',
    );
    expect(
      (await rows())[1],
      '2026-11-28,transfer,,560.00,PHP,Cash,Dollars,10.00,USD,',
    );
  });

  test("amounts follow the currency's decimals", () async {
    final yen = await accounts.create(
      name: 'Yen',
      type: AccountType.cash,
      currency: 'JPY',
    );
    final dinar = await accounts.create(
      name: 'Dinar',
      type: AccountType.cash,
      currency: 'KWD',
    );
    await expense('A', amount: 1234, account: yen, date: '2026-11-28');
    await expense('B', amount: 1500, account: dinar, date: '2026-11-27');
    final r = await rows();
    expect(r[1], '2026-11-28,expense,A,1234,JPY,Yen,,,,');
    expect(r[2], '2026-11-27,expense,B,1.500,KWD,Dinar,,,,');
  });

  test('no category and a deleted category are both empty', () async {
    final gone = await categories.create(name: 'Gone');
    await expense('With gone', category: gone, date: '2026-11-28');
    await expense('Without', date: '2026-11-27');
    await categories.delete(gone);
    final r = await rows();
    expect(r[1], endsWith(',Cash,,,,'));
    expect(r[2], endsWith(',Cash,,,,'));
    expect(r.join(), isNot(contains('Gone')));
  });

  test('deleted transactions are left out', () async {
    final id = await expense('Removed');
    await expense('Kept');
    await txns.delete(id);
    final r = await rows();
    expect(r.length, 2);
    expect(r[1], contains('Kept'));
  });

  test('rows are newest first', () async {
    Op row(String id, String name, String date, int created) => Op(
      table: 'txn',
      id: id,
      hlc: 50,
      by: 'dev-a',
      row: {
        ...txnRow(name: name, account: cash),
        'date': date,
        'created_at': created,
      },
    );
    await store.applyOps([
      row('t-1', 'Middle', '2026-11-27', 5),
      row('t-2', 'Newest', '2026-11-28', 5),
      row('t-3', 'Oldest', '2026-11-26', 9),
      row('t-4', 'Newest later', '2026-11-28', 6),
      row('t-5', 'Same time, higher id', '2026-11-28', 5),
    ]);
    final names = [for (final l in (await rows()).skip(1)) l.split(',')[2]];
    expect(names, ['Newest later', '"Same time', 'Newest', 'Middle', 'Oldest']);
  });

  test('csvField', () {
    expect(csvField('plain'), 'plain');
    expect(csvField('a,b'), '"a,b"');
    const quoted = '"say ""hi"""';
    expect(csvField('say "hi"'), quoted);
    expect(quoted.length, 12);
    expect(csvField('two\nlines'), '"two\nlines"');
    expect(csvField('cr\rhere'), '"cr\rhere"');
    expect(csvField(''), '');
  });

  test('safeCell', () {
    expect(safeCell('=SUM(A1)'), "'=SUM(A1)");
    expect(safeCell('+1'), "'+1");
    expect(safeCell('-1'), "'-1");
    expect(safeCell('@x'), "'@x");
    expect(safeCell('\tx'), "'\tx");
    expect(safeCell('\rx'), "'\rx");
    expect(safeCell('Lunch'), 'Lunch');
    expect(safeCell(''), '');
  });

  test('a name that looks like a formula is neutralised in the file', () async {
    await expense('=HYPERLINK("http://x")');
    expect((await rows())[1], contains(',"\'=HYPERLINK('));
  });

  test('a currency from outside is neutralised too', () async {
    await store.applyOps([
      Op(
        table: 'account',
        id: 'odd',
        hlc: 50,
        by: 'dev-a',
        row: {
          ...accountRow(name: 'Odd'),
          'currency': '=1+1',
        },
      ),
    ]);
    await expense('On odd', account: 'odd', date: '2026-11-28');
    await txns.addTransfer(
      amountMinor: 100,
      fromAccountId: cash,
      toAccountId: 'odd',
      toAmountMinor: 100,
      date: '2026-11-27',
    );
    final r = await rows();
    expect(r[1].split(',')[4], "'=1+1");
    expect(r[2].split(',')[8], "'=1+1");
  });

  test('non-ASCII names survive', () async {
    await expense('Café ₱');
    expect((await rows())[1].split(',')[2], 'Café ₱');
  });

  test('2,500 transactions export completely', () async {
    final ops = [
      for (var i = 0; i < 2500; i++)
        Op(
          table: 'txn',
          id: 'bulk-${i.toString().padLeft(4, '0')}',
          hlc: 10 + i,
          by: 'dev-a',
          row: txnRow(name: 'Bulk $i', account: cash),
        ),
    ];
    await store.applyOps(ops);
    final r = await rows();
    expect(r.length, 2501);
    expect(r.toSet().length, 2501, reason: 'no row twice');
  });

  test('the file holds no secret', () async {
    final hub = FakeSwarmHub();
    final n = TestNode(hub, name: 'A');
    addTearDown(() async {
      await n.engine.stop();
      await n.port.dispose();
      await n.db.close();
    });
    await n.engine.link(SyncKey.generate(Random(4)));
    await n.addTxn('txn-1');
    n.secrets.values[dbKeyName] = 'db-key-value-1234';
    n.secrets.values[passwordHashName] = r'$argon2id$secret-hash';
    final settings = SettingsStore(n.db);
    await settings.set('lock_enabled', 'true');
    await settings.set('lock_timeout', '300');
    final file = utf8.decode(await buildTransactionsCsv(n.db));
    expect(file.split('\r\n').length, greaterThan(2));
    for (final secret in [
      n.secrets.values[syncKeyName]!,
      'db-key-value-1234',
      r'$argon2id$secret-hash',
      'sync_key',
      'db_key',
      'local_password_hash',
      'lock_',
    ]) {
      expect(file, isNot(contains(secret)), reason: secret);
    }
  });
}
