import 'dart:io';

import 'package:coinbree/importing/pmdb_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/pmdb_fixture.dart';

void main() {
  late Directory tmp;
  late String path;
  late PmdbFixture f;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('coinbree-pmdb-');
    path = '${tmp.path}/library.pmdb';
    f = PmdbFixture(path);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Matcher missing(String what) =>
      throwsA(isA<PmdbFormatError>().having((e) => e.missing, 'missing', what));

  test('reads every table', () {
    final cur = f.addCurrency(code: 'USD');
    final acc = f.addAccount(
      currency: cur,
      name: 'Bank',
      type: 'ICAccountType.CheckingAccount',
      includedInTotal: 0,
      hidden: 1,
      number: '123',
      index: 4,
    );
    final cat = f.addCategory(name: 'Lunch', parent: 'parent-x', index: 2);
    final txn = f.addTransaction(
      account: acc,
      date: '2026-10-05',
      name: 'Pizza',
      index: 1,
      useSumOfSplits: 1,
      amount: null,
    );
    final spl = f.addSplit(
      transaction: txn,
      amount: '-12.5',
      category: cat,
      linkedSplit: 'other',
      index: 3,
    );
    f.addDeleted('gone-1', date: '2026-09-01 08:00:00');
    f.close();
    final d = readPmdb(path);
    expect(
      (
        d.currencies.single.id,
        d.currencies.single.code,
        d.currencies.single.lastModificationDate,
      ),
      (cur, 'USD', PmdbFixture.stamp),
    );
    final a = d.accounts.single;
    expect(
      (
        a.id,
        a.name,
        a.type,
        a.currency,
        a.includedInTotal,
        a.hidden,
        a.number,
        a.index,
      ),
      (acc, 'Bank', 'ICAccountType.CheckingAccount', cur, 0, 1, '123', 4),
    );
    final c = d.categories.single;
    expect(
      (c.id, c.name, c.parent, c.color, c.index),
      (cat, 'Lunch', 'parent-x', '0.250000 0.500000 1.000000 1.000000', 2),
    );
    final t = d.transactions.single;
    expect(
      (t.id, t.account, t.date, t.name, t.index, t.useSumOfSplits, t.amount),
      (txn, acc, '2026-10-05', 'Pizza', 1, 1, null),
    );
    final s = d.splits.single;
    expect(
      (s.id, s.transaction, s.index, s.amount, s.category, s.linkedSplit),
      (spl, txn, 3, '-12.5', cat, 'other'),
    );
    expect(
      (d.deleted.single.id, d.deleted.single.date),
      ('gone-1', '2026-09-01 08:00:00'),
    );
    expect(d.rowsWithoutId, 0);
  });

  test('null columns come back as null', () {
    final cur = f.addCurrency(modified: null);
    final acc = f.addAccount(currency: cur);
    final txn = f.addTransaction(account: acc, amount: null);
    f.addSplit(transaction: txn);
    f.close();
    final d = readPmdb(path);
    expect(
      (
        d.splits.single.category,
        d.splits.single.linkedSplit,
        d.splits.single.amount,
      ),
      (null, null, null),
    );
    expect(d.transactions.single.amount, isNull);
    expect(d.currencies.single.lastModificationDate, isNull);
  });

  test('rows come back in sqlID order', () {
    final cur = f.addCurrency();
    f.addAccount(currency: cur, sqlId: 30, name: 'C');
    f.addAccount(currency: cur, sqlId: 10, name: 'A');
    f.addAccount(currency: cur, sqlId: 20, name: 'B');
    f.close();
    expect(readPmdb(path).accounts.map((a) => a.name), ['A', 'B', 'C']);
  });

  test('a row with no ID is left out and counted', () {
    final cur = f.addCurrency();
    f.addAccount(currency: cur, id: '');
    f.addAccount(currency: cur, name: 'Kept');
    f.execute("INSERT INTO ICCategory (ID, name) VALUES (NULL, 'x')");
    f.close();
    final d = readPmdb(path);
    expect(d.accounts.map((a) => a.name), ['Kept']);
    expect(d.categories, isEmpty);
    expect(d.rowsWithoutId, 2);
  });

  test('a missing table is reported', () {
    f.dropTable('ICTransactionSplit');
    f.close();
    expect(() => readPmdb(path), missing('ICTransactionSplit'));
  });

  test('changeRate is read, as text when stored as a number', () {
    f.addCurrency(code: 'USD', changeRate: '56.25');
    f.addCurrency(code: 'EUR', changeRate: 61.5);
    f.addCurrency(code: 'JPY', changeRate: null);
    f.close();
    expect(
      [for (final c in readPmdb(path).currencies) c.changeRate],
      ['56.25', '61.5', null],
    );
  });

  test('a file without the changeRate column is reported', () {
    f.dropColumn('ICCurrency', 'changeRate');
    f.close();
    expect(() => readPmdb(path), missing('ICCurrency.changeRate'));
  });

  test('a missing column is reported', () {
    f.dropColumn('ICAccount', 'includedInTotal');
    f.close();
    expect(() => readPmdb(path), missing('ICAccount.includedInTotal'));
  });

  test('a SQLite file of another kind is reported', () {
    f.close();
    final other = '${tmp.path}/other.db';
    final db = sqlite3.open(other)..execute('CREATE TABLE notes (t TEXT)');
    db.close();
    expect(() => readPmdb(other), throwsA(isA<PmdbFormatError>()));
  });

  test('a file that is not a database is reported', () {
    f.close();
    final junk = '${tmp.path}/junk.pmdb';
    File(junk).writeAsStringSync('x' * 200);
    expect(() => readPmdb(junk), missing('a SQLite database'));
  });

  test('the file is not changed', () {
    final cur = f.addCurrency();
    f.addAccount(currency: cur);
    f.close();
    final before = File(path).readAsBytesSync();
    readPmdb(path);
    expect(File(path).readAsBytesSync(), before);
    expect(File('$path-journal').existsSync(), isFalse);
    expect(File('$path-wal').existsSync(), isFalse);
  });

  test('extra tables and columns are ignored', () {
    f.execute('CREATE TABLE ICBudget (ID TEXT)');
    f.execute('ALTER TABLE ICAccount ADD COLUMN colour TEXT');
    final cur = f.addCurrency();
    f.execute(
      "INSERT INTO ICAccount (ID, name, currency) VALUES ('a', 'Extra', '$cur')",
    );
    f.close();
    expect(readPmdb(path).accounts.single.name, 'Extra');
  });

  test('the error message names what is missing', () {
    f.dropColumn('ICAccount', 'includedInTotal');
    f.close();
    try {
      readPmdb(path);
      fail('no error');
    } on PmdbFormatError catch (e) {
      expect(
        e.toString(),
        'Not a PocketMoney library this version can read (missing ICAccount.includedInTotal)',
      );
    }
  });

  test('a file that cannot be opened is reported', () {
    f.close();
    expect(
      () => readPmdb('${tmp.path}/nowhere/none.pmdb'),
      missing('a SQLite database'),
    );
  });
}
