import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/category_repository.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/txn_queries.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late TxnRepository txns;
  late CategoryRepository categories;
  late TxnQueries q;
  late String cash, bank, dollars;
  var now = 0;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    var t = 1000;
    final store = RowStore(db, HlcClock(nowMs: () => t++));
    final accounts = AccountRepository(db, store);
    categories = CategoryRepository(db, store);
    now = 1795852800000;
    txns = TxnRepository(db, store, accounts, nowMs: () => now++);
    q = TxnQueries(db);
    cash = await accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
    );
    bank = await accounts.create(
      name: 'Bank',
      type: AccountType.bank,
      currency: 'PHP',
    );
    dollars = await accounts.create(
      name: 'Dollars',
      type: AccountType.bank,
      currency: 'USD',
    );
  });
  tearDown(() => db.close());

  Future<String> exp(
    String date, {
    String name = '',
    int amount = 1,
    String? account,
    String? category,
    TxnKind kind = TxnKind.expense,
  }) => txns.addEntry(
    kind: kind,
    amountMinor: amount,
    accountId: account ?? cash,
    name: name,
    categoryId: category,
    date: date,
  );

  Future<List<TxnItem>> page(TxnFilter f, {int limit = 100}) =>
      q.watchPage(f, limit: limit).first;
  Future<List<String>> names(TxnFilter f) async => [
    for (final i in await page(f)) i.row.name,
  ];

  test('newest first', () async {
    await exp('2026-11-26', name: '26');
    await exp('2026-11-28', name: '28');
    await exp('2026-11-27', name: '27');
    expect(await names(const TxnFilter()), ['28', '27', '26']);
  });

  test('within a day, the later created_at comes first', () async {
    await exp('2026-11-28', name: 'first');
    await exp('2026-11-28', name: 'second');
    expect(await names(const TxnFilter()), ['second', 'first']);
  });

  test('deleted rows are not listed', () async {
    final id = await exp('2026-11-28', name: 'gone');
    await exp('2026-11-28', name: 'kept');
    await txns.delete(id);
    expect(await names(const TxnFilter()), ['kept']);
  });

  test('limit caps the list and count gives the total', () async {
    for (var i = 0; i < 30; i++) {
      await exp('2026-11-28');
    }
    expect(await page(const TxnFilter(), limit: 20), hasLength(20));
    expect(await q.count(const TxnFilter()), 30);
  });

  test('search ignores case', () async {
    for (final n in ['Groceries', 'groceries run', 'Fuel']) {
      await exp('2026-11-28', name: n);
    }
    expect((await names(const TxnFilter(search: 'GROC')))..sort(), [
      'Groceries',
      'groceries run',
    ]);
  });

  test('search treats % and _ as ordinary characters', () async {
    for (final n in ['50% off', '500 off', 'a_b', 'axb']) {
      await exp('2026-11-28', name: n);
    }
    expect(await names(const TxnFilter(search: '50%')), ['50% off']);
    expect(await names(const TxnFilter(search: 'a_b')), ['a_b']);
  });

  test('filter by account includes transfers into it', () async {
    await txns.addTransfer(
      amountMinor: 1,
      fromAccountId: cash,
      toAccountId: bank,
      name: 'move',
      date: '2026-11-28',
    );
    await exp('2026-11-28', name: 'cash only');
    expect(await names(TxnFilter(accountId: bank)), ['move']);
  });

  test('filter by category', () async {
    final food = await categories.create(name: 'Food');
    await exp('2026-11-28', name: 'a', category: food);
    await exp('2026-11-28', name: 'b');
    expect(await names(TxnFilter(categoryId: food)), ['a']);
  });

  test('filter by no category', () async {
    final live = await categories.create(name: 'Live');
    final gone = await categories.create(name: 'Gone');
    await exp('2026-11-28', name: 'none');
    await exp('2026-11-28', name: 'deleted cat', category: gone);
    await exp('2026-11-28', name: 'live cat', category: live);
    await categories.delete(gone);
    expect(
      (await names(TxnFilter(noCategory: true, categoryId: live)))..sort(),
      ['deleted cat', 'none'],
    );
  });

  test('filter by date range is inclusive', () async {
    for (final d in ['2026-11-26', '2026-11-27', '2026-11-28']) {
      await exp(d, name: d);
    }
    expect(
      await names(
        const TxnFilter(fromDate: '2026-11-27', toDate: '2026-11-28'),
      ),
      ['2026-11-28', '2026-11-27'],
    );
  });

  test('filters combine', () async {
    await exp('2026-11-28', name: 'lunch', account: cash);
    await exp('2026-11-28', name: 'lunch', account: bank);
    await exp('2026-11-28', name: 'dinner', account: bank);
    final items = await page(TxnFilter(accountId: bank, search: 'lun'));
    expect(items.single.row.accountId, bank);
  });

  test('an item carries its account and category', () async {
    final food = await categories.create(name: 'Food', colour: '#123456');
    await exp('2026-11-28', name: 'x', category: food);
    final i = (await page(const TxnFilter())).single;
    expect(
      (
        i.accountName,
        i.currency,
        i.categoryName,
        i.categoryColour,
        i.toAccountName,
        i.toCurrency,
      ),
      ('Cash', 'PHP', 'Food', '#123456', null, null),
    );
  });

  test('a deleted category shows as none', () async {
    final food = await categories.create(name: 'Food');
    await exp('2026-11-28', category: food);
    await categories.delete(food);
    final i = (await page(const TxnFilter())).single;
    expect(
      (i.categoryName, i.categoryColour, i.row.categoryId),
      (null, null, food),
    );
  });

  test('a transfer item carries both accounts and currencies', () async {
    await txns.addTransfer(
      amountMinor: 56000,
      fromAccountId: cash,
      toAccountId: dollars,
      toAmountMinor: 1000,
      date: '2026-11-28',
    );
    final i = (await page(const TxnFilter())).single;
    expect(
      (i.accountName, i.currency, i.toAccountName, i.toCurrency),
      ('Cash', 'PHP', 'Dollars', 'USD'),
    );
  });

  List<(String, int, int)> sums(List<MonthSummary> s) => [
    for (final m in s) (m.currency, m.incomeMinor, m.spendingMinor),
  ];

  Future<void> november() async {
    await exp('2026-11-01', kind: TxnKind.income, amount: 50000);
    await exp('2026-11-15', amount: 20000);
    await exp('2026-11-30', amount: 5000, account: bank);
    await exp('2026-11-10', amount: 300, account: dollars);
  }

  test('the month summary is per currency', () async {
    await november();
    expect(sums(await q.watchMonth('2026-11').first), [
      ('PHP', 50000, 25000),
      ('USD', 0, 300),
    ]);
  });

  test('transfers are in neither income nor spending', () async {
    await november();
    await txns.addTransfer(
      amountMinor: 10000,
      fromAccountId: cash,
      toAccountId: bank,
      date: '2026-11-20',
    );
    expect(sums(await q.watchMonth('2026-11').first), [
      ('PHP', 50000, 25000),
      ('USD', 0, 300),
    ]);
  });

  test('other months are left out', () async {
    await november();
    await exp('2026-10-31', amount: 7);
    await exp('2026-12-01', amount: 7);
    expect(sums(await q.watchMonth('2026-11').first), [
      ('PHP', 50000, 25000),
      ('USD', 0, 300),
    ]);
  });

  test('deleted transactions are left out of the summary', () async {
    await november();
    await txns.delete(await exp('2026-11-02', amount: 999));
    expect(sums(await q.watchMonth('2026-11').first), [
      ('PHP', 50000, 25000),
      ('USD', 0, 300),
    ]);
  });

  test('watchPage emits again after a change', () async {
    final seen = <int>[];
    final sub = q.watchLatest(5).listen((l) => seen.add(l.length));
    await pumpEventQueue();
    await exp('2026-11-28');
    await pumpEventQueue();
    await sub.cancel();
    expect(seen, [0, 1]);
  });

  test('TxnFilter has value equality', () {
    expect(
      const TxnFilter(search: 'a', accountId: 'b'),
      const TxnFilter(search: 'a', accountId: 'b'),
    );
    expect(
      const TxnFilter(search: 'a').hashCode,
      const TxnFilter(search: 'a').hashCode,
    );
    expect(const TxnFilter(search: 'a'), isNot(const TxnFilter(search: 'b')));
  });

  test('a month summary knows what is left', () {
    expect(const MonthSummary('PHP', 500, 200).netMinor, 300);
    expect(const MonthSummary('PHP', 200, 500).netMinor, -300);
    expect(const MonthSummary('PHP', 0, 0).netMinor, 0);
  });
}
