import 'dart:convert';
import 'dart:io';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/rates.dart';
import 'package:coinbree/data/currency_repository.dart';
import 'package:coinbree/data/category_repository.dart';
import 'package:coinbree/data/row_codec.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/importing/importer.dart';
import 'package:coinbree/importing/pmdb_reader.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/op.dart';
import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/pmdb_fixture.dart';
import '../support/standard_pmdb.dart';

/// One CoinBree database with its services.
class Db {
  Db() : db = AppDatabase.forTesting(NativeDatabase.memory()) {
    store = RowStore(
      db,
      HlcClock(nowMs: () => DateTime.now().millisecondsSinceEpoch),
    );
    importer = Importer(db, store);
    accounts = AccountRepository(db, store);
    txns = TxnRepository(db, store, accounts);
  }
  final AppDatabase db;
  late final RowStore store;
  late final Importer importer;
  late final AccountRepository accounts;
  late final TxnRepository txns;

  Future<List<Map<String, Object?>>> dump() async => [
    for (final t in rowColumns.keys)
      for (final r
          in await db
              .customSelect('SELECT * FROM $t ORDER BY ${keyColumn(t)}')
              .get())
        {'table': t, ...r.data},
  ];

  Future<List<Op>> allOps() async => [
    for (final t in rowColumns.keys)
      for (final r
          in await db.customSelect('SELECT ${keyColumn(t)} AS k FROM $t').get())
        (await store.read(t, r.read<String>('k')))!,
  ];

  Future<TxnRow?> txn(String id) =>
      (db.select(db.txn)..where((t) => t.id.equals(id))).getSingleOrNull();
}

void main() {
  late Directory tmp;
  late String path;
  late Db d;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('coinbree-import-');
    path = '${tmp.path}/library.pmdb';
    d = Db();
  });
  tearDown(() async {
    await d.db.close();
    tmp.deleteSync(recursive: true);
  });

  group('rates', () {
    Future<List<(String, String, bool)>> currencyRows(Db x) async => [
      for (final r in await (x.db.select(
        x.db.currencies,
      )..orderBy([(c) => OrderingTerm(expression: c.code)])).get())
        (r.code, r.rate, r.main),
    ];

    test(
      'the standard fixture imports its rates and the total uses them',
      () async {
        Std(path);
        final s = await d.importer.run(path);
        expect((s.currenciesWithRate, s.ratesSkipped), (1, 0));
        expect(await currencyRows(d), [
          ('PHP', '', true),
          ('USD', '56.25', false),
        ]);
        final repo = CurrencyRepository(d.db, d.store, d.accounts);
        final totals = {
          for (final t in await d.accounts.watchTotals().first)
            t.currency: t.totalMinor,
        };
        final t = (await repo.watchCombinedTotal().first)!;
        expect(t.mainCurrency, 'PHP');
        expect(t.withoutRate, isEmpty);
        expect(
          t.totalMinor,
          totals['PHP']! +
              convertMinor(
                totals['USD']!,
                from: 'USD',
                rate: parseRate('56.25')!,
                main: 'PHP',
              ),
        );
      },
    );

    test('a rate changed in CoinBree survives a re-import', () async {
      Std(path);
      await d.importer.run(path);
      await CurrencyRepository(d.db, d.store, d.accounts).setRate('USD', '60');
      final again = await d.importer.run(path);
      expect(again.willChange, 0);
      expect((await currencyRows(d))[1], ('USD', '60', false));
    });

    test(
      'two devices importing the same file agree on rates and main',
      () async {
        Std(path);
        final other = Db();
        addTearDown(other.db.close);
        await d.importer.run(path);
        await other.importer.run(path);
        expect(await currencyRows(other), await currencyRows(d));
        expect(
          await CurrencyRepository(
            other.db,
            other.store,
            other.accounts,
          ).mainCurrency(),
          'PHP',
        );
      },
    );
  });

  test('the standard fixture imports as the mapping says', () async {
    Std(path);
    final s = await d.importer.run(path);
    final accounts = await d.db.select(d.db.accounts).get();
    expect(accounts.map((a) => (a.name, a.currency)), [
      ('Wallet', 'PHP'),
      ('Bank', 'PHP'),
      ('Dollars', 'USD'),
    ]);
    final cats = await d.db.select(d.db.categories).get();
    expect(cats.map((c) => c.name).toSet(), {
      'Food',
      'Food: Lunch',
      'Groceries',
    });
    Future<(String, int, String, String?, String?)> t(String id) async {
      final r = (await d.txn(id))!;
      return (r.kind, r.amountMinor, r.accountId, r.categoryId, r.toAccountId);
    }

    expect(await t('t1'), ('expense', 25000, 'wallet', 'groc', null));
    expect(await t('t2'), ('income', 123450, 'wallet', null, null));
    expect(await t('t3'), ('expense', 1999, 'wallet', null, null));
    expect(await t('t4'), ('expense', 0, 'wallet', 'food', null));
    expect(await t('t5'), ('expense', 10000, 'wallet', 'food', null));
    expect(await t('s5b'), ('expense', 5000, 'wallet', 'lunch', null));
    expect(await t('tA'), ('transfer', 10000, 'wallet', null, 'bank'));
    final tc = (await d.txn('tC'))!;
    expect(
      (tc.kind, tc.amountMinor, tc.toAccountId, tc.toAmountMinor),
      ('transfer', 56000, 'dollars', 1000),
    );
    expect(await t('tE'), ('expense', 3000, 'wallet', null, null));
    expect(await d.txn('tB'), isNull);
    expect(await d.txn('tD'), isNull);
    expect((await d.db.select(d.db.txn).get()).length, 9);
    expect(
      (
        s.accounts,
        s.transfers,
        s.multiSplit,
        s.skippedOrphanSplits,
        s.brokenTransfers,
      ),
      (3, 2, 1, 1, 1),
    );
    expect((s.categoriesNew, s.categoriesMatched), (3, 0));
  });

  test('balances equal the sum of the PocketMoney amounts', () async {
    Std(path);
    await d.importer.run(path);
    final b = {
      for (final a in await d.accounts.watchAll().first) a.name: a.balanceMinor,
    };
    expect(b, {
      'Wallet':
          -25000 + 123450 - 1999 + 0 - 10000 - 5000 - 10000 - 56000 - 3000,
      'Bank': 10000,
      'Dollars': 1000,
    });
  });

  test('amount conversion', () async {
    final f = PmdbFixture(path);
    f.addCurrency(id: 'c', code: 'PHP');
    f.addAccount(id: 'a', currency: 'c');
    for (final (i, amount) in [
      '-250',
      '1234.5',
      '0',
      '-0.05',
      '19.99',
    ].indexed) {
      f.addTransaction(id: 't$i', sqlId: i, account: 'a');
      f.addSplit(id: 's$i', sqlId: i, transaction: 't$i', amount: amount);
    }
    f.close();
    await d.importer.run(path);
    final rows = [for (var i = 0; i < 5; i++) (await d.txn('t$i'))!];
    expect(rows.map((r) => (r.amountMinor, r.kind)), [
      (25000, 'expense'),
      (123450, 'income'),
      (0, 'expense'),
      (5, 'expense'),
      (1999, 'income'),
    ]);
  });

  test('too many decimals', () async {
    final f = PmdbFixture(path);
    f.addCurrency(id: 'c', code: 'PHP');
    f.addAccount(id: 'a', currency: 'c');
    f.addTransaction(id: 't', account: 'a');
    f.addSplit(transaction: 't', amount: '1.005');
    f.close();
    final s = await d.importer.run(path);
    expect(((await d.txn('t'))!.amountMinor, s.rounded), (101, 1));
  });

  test('a category whose name already exists is reused', () async {
    await CategoryRepository(d.db, d.store).seedStarter();
    Std(path);
    final s = await d.importer.run(path);
    expect((await d.txn('t1'))!.categoryId, 'starter-groceries');
    final cats = await d.db.select(d.db.categories).get();
    expect(cats.where((c) => c.name == 'Groceries'), hasLength(1));
    expect(
      s.categoriesMatched,
      greaterThanOrEqualTo(2),
      reason: 'Food and Groceries',
    );
  });

  test('wrong file', () async {
    sqlite3.open(path)
      ..execute('CREATE TABLE notes (t TEXT)')
      ..close();
    await expectLater(d.importer.run(path), throwsA(isA<PmdbFormatError>()));
    expect(await d.dump(), isEmpty);
  });

  test('import twice', () async {
    Std(path);
    await d.importer.run(path);
    final before = await d.dump();
    final s = await d.importer.run(path);
    expect(s.willChange, 0);
    expect(await d.dump(), before);
  });

  test('preview writes nothing and predicts the run', () async {
    Std(path);
    final p = await d.importer.preview(path);
    expect(await d.dump(), isEmpty);
    await d.importer.run(path);
    expect(p.willChange, (await d.dump()).length);
    expect((await d.importer.preview(path)).willChange, 0);
  });

  test('import after an edit', () async {
    Std(path);
    await d.importer.run(path);
    await d.txns.update('t1', amountMinor: 77);
    await d.importer.run(path);
    expect((await d.txn('t1'))!.amountMinor, 77);
  });

  test('import a newer copy', () async {
    Std(path);
    await d.importer.run(path);
    final newer = '${tmp.path}/newer.pmdb';
    Std(
      newer,
      without: {'t3'},
      extra: (f) {
        f.addTransaction(
          id: 'tNew',
          sqlId: 500,
          account: 'wallet',
          date: '2026-11-25',
        );
        f.addSplit(id: 'sNew', sqlId: 5000, transaction: 'tNew', amount: '-42');
        f.execute(
          "UPDATE ICTransactionSplit SET amount = '-300', lastModificationDate = '2026-11-15 09:00:00' WHERE ID = 's1'",
        );
        f.addDeleted('t3', date: '2026-11-16 09:00:00');
      },
    );
    final s = await d.importer.run(newer);
    expect((await d.txn('tNew'))!.amountMinor, 4200);
    expect((await d.txn('t1'))!.amountMinor, 30000);
    expect((await d.txn('t3'))!.deleted, isTrue);
    expect(s.deletions, 1);
  });

  test('a deletion older than a CoinBree edit does not delete', () async {
    Std(path);
    await d.importer.run(path);
    await d.txns.update('t3', name: 'kept');
    final newer = '${tmp.path}/newer.pmdb';
    Std(
      newer,
      without: {'t3'},
      extra: (f) => f.addDeleted('t3', date: '2026-11-16 09:00:00'),
    );
    await d.importer.run(newer);
    final r = (await d.txn('t3'))!;
    expect((r.deleted, r.name), (false, 'kept'));
  });

  test('an account deleted in PocketMoney that still has transactions is shown as archived', () async {
    void card(PmdbFixture f) {
      f.addAccount(id: 'card', sqlId: 9, name: 'Card', currency: 'cPHP');
      f.addTransaction(id: 't9', sqlId: 900, account: 'card');
      f.addSplit(id: 's9', sqlId: 9000, transaction: 't9', amount: '-5');
    }

    Std(path, extra: card);
    await d.importer.run(path);
    final newer = '${tmp.path}/newer.pmdb';
    Std(
      newer,
      extra: (f) {
        card(f);
        f.execute("DELETE FROM ICAccount WHERE ID = 'card'");
        f.addDeleted('card', date: '2026-11-16 09:00:00');
      },
    );
    await d.importer.run(newer);
    final row = await (d.db.select(
      d.db.accounts,
    )..where((a) => a.id.equals('card'))).getSingle();
    expect(row.deleted, isTrue);
    expect((await d.accounts.byId('card'))!.shownArchived, isTrue);
    expect((await d.txn('t9'))!.deleted, isFalse);
  });

  test('a failure changes nothing', () async {
    Std(path);
    await d.db.customStatement(
      "CREATE TRIGGER boom BEFORE INSERT ON txn WHEN NEW.id = 'tE' BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    await expectLater(d.importer.run(path), throwsA(anything));
    expect(await d.dump(), isEmpty);
  });

  test('the summary\'s date range', () async {
    Std(path);
    final s = await d.importer.preview(path);
    expect((s.firstDate, s.lastDate), ('2026-11-01', '2026-11-20'));
  });

  test('an empty library has no date range', () async {
    PmdbFixture(path).close();
    final s = await d.importer.preview(path);
    expect((s.firstDate, s.lastDate, s.willChange), (null, null, 0));
  });

  test('importing on two devices gives one set of rows', () async {
    Std(path);
    final e = Db();
    addTearDown(e.db.close);
    await d.importer.run(path);
    await e.importer.run(path);
    final count = (await d.dump()).length;
    final fromD = await d.allOps();
    final fromE = await e.allOps();
    await e.store.applyOps(fromD);
    await d.store.applyOps(fromE);
    expect(await d.dump(), await e.dump());
    expect((await d.dump()).length, count);
  });

  test('two devices with different categories still agree', () async {
    Std(path);
    final e = Db();
    addTearDown(e.db.close);
    await CategoryRepository(d.db, d.store).seedStarter();
    await d.importer.run(path);
    await e.importer.run(path);
    final fromD = await d.allOps();
    final fromE = await e.allOps();
    await e.store.applyOps(fromD);
    await d.store.applyOps(fromE);
    expect(await d.dump(), await e.dump());
  });

  void sixHundred() {
    final f = PmdbFixture(path);
    f.addCurrency(id: 'c', code: 'PHP');
    f.addAccount(id: 'a', currency: 'c');
    for (var i = 0; i < 600; i++) {
      f.addTransaction(id: 't$i', sqlId: i, account: 'a');
      f.addSplit(id: 's$i', sqlId: i, transaction: 't$i', amount: '-1');
    }
    f.close();
  }

  Future<List<int>> outboxSizes() async => [
    for (final r in await d.db.select(d.db.outbox).get())
      (jsonDecode(r.ops) as List<dynamic>).length,
  ];

  test('an import on a linked device is published in batches', () async {
    sixHundred();
    d.store.deviceId = 'dev1';
    final s = await d.importer.run(path);
    final sizes = await outboxSizes();
    expect(sizes.fold<int>(0, (a, b) => a + b), s.willChange);
    expect(sizes.every((n) => n <= 500), isTrue);
    expect(sizes.length, greaterThan(1));
  });

  test('an import on an unlinked device publishes nothing', () async {
    sixHundred();
    await d.importer.run(path);
    expect(await outboxSizes(), isEmpty);
  });
}
