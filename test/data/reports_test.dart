import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/category_repository.dart';
import 'package:coinbree/data/reports.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const today = '2026-11-28';

void main() {
  group('periodRange', () {
    (String, String) r(ReportPeriod p, [String t = today]) {
      final x = periodRange(p, t);
      return (x.from, x.to);
    }

    test('each period on 2026-11-28', () {
      expect(r(ReportPeriod.thisMonth), ('2026-11-01', '2026-11-30'));
      expect(r(ReportPeriod.lastMonth), ('2026-10-01', '2026-10-31'));
      expect(r(ReportPeriod.last3Months), ('2026-09-01', '2026-11-30'));
      expect(r(ReportPeriod.thisYear), ('2026-01-01', '2026-12-31'));
      expect(r(ReportPeriod.last12Months), ('2025-12-01', '2026-11-30'));
    });

    test('across a year and in a leap February', () {
      expect(r(ReportPeriod.lastMonth, '2026-01-15'), (
        '2025-12-01',
        '2025-12-31',
      ));
      expect(r(ReportPeriod.thisMonth, '2028-02-10'), (
        '2028-02-01',
        '2028-02-29',
      ));
    });
  });

  late AppDatabase db;
  late AccountRepository accounts;
  late CategoryRepository categories;
  late TxnRepository txns;
  late Reports reports;
  late String php, php2, usd;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final store = RowStore(db, HlcClock(nowMs: () => 1795852800000));
    await store.init();
    accounts = AccountRepository(db, store);
    categories = CategoryRepository(db, store);
    txns = TxnRepository(db, store, accounts);
    reports = Reports(db);
    php = await accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
    );
    php2 = await accounts.create(
      name: 'Bank',
      type: AccountType.bank,
      currency: 'PHP',
    );
    usd = await accounts.create(
      name: 'Dollars',
      type: AccountType.bank,
      currency: 'USD',
    );
  });
  tearDown(() => db.close());

  Future<String> spend(
    int amount, {
    String name = 'Lunch',
    String? category,
    String date = today,
    String? account,
    TxnKind kind = TxnKind.expense,
  }) => txns.addEntry(
    kind: kind,
    amountMinor: amount,
    accountId: account ?? php,
    name: name,
    categoryId: category,
    date: date,
  );

  Future<int> total([
    String currency = 'PHP',
    ReportPeriod p = ReportPeriod.thisMonth,
  ]) => reports.spendingTotal(currency, p, today);

  Future<List<CategorySlice>> slices([
    String currency = 'PHP',
    ReportPeriod p = ReportPeriod.thisMonth,
  ]) => reports.spendingByCategory(currency, p, today);

  test('the slices add up to the spending total', () async {
    final food = await categories.create(name: 'Food');
    final fare = await categories.create(name: 'Fare');
    final rent = await categories.create(name: 'Rent');
    final amounts = <(int, String?)>[
      (2500, food),
      (1200, food),
      (800, fare),
      (50000, rent),
      (999, null),
      (1, null),
    ];
    for (final (a, c) in amounts) {
      await spend(a, category: c, account: a.isEven ? php : php2);
    }
    final sum = amounts.fold<int>(0, (s, e) => s + e.$1);
    final got = await slices();
    expect(got.fold<int>(0, (s, e) => s + e.totalMinor), sum);
    expect(await total(), sum);
    expect(got.length, 4);
  });

  test('no category is its own slice', () async {
    final gone = await categories.create(name: 'Gone');
    await spend(300, category: gone);
    await spend(200);
    await categories.delete(gone);
    final got = await slices();
    expect(
      [for (final s in got) (s.categoryId, s.name, s.colour, s.totalMinor)],
      [(null, 'No category', '#9E9E9E', 500)],
    );
  });

  test('only expenses count', () async {
    final food = await categories.create(name: 'Food');
    await spend(1000, category: food);
    await spend(5000, kind: TxnKind.income, category: food);
    await txns.addTransfer(
      amountMinor: 7000,
      fromAccountId: php,
      toAccountId: php2,
      date: today,
    );
    expect([for (final s in await slices()) s.totalMinor], [1000]);
    expect(await total(), 1000);
    expect(
      [
        for (final n in await reports.spendingByName(
          'PHP',
          ReportPeriod.thisMonth,
          today,
        ))
          n.totalMinor,
      ],
      [1000],
    );
  });

  test('only the asked currency counts', () async {
    await spend(1000);
    await spend(77, account: usd, name: 'Coffee');
    expect(await total('PHP'), 1000);
    expect(await total('USD'), 77);
    final names = await reports.spendingByName(
      'USD',
      ReportPeriod.thisMonth,
      today,
    );
    expect([for (final n in names) n.name], ['Coffee']);
  });

  test('only the period counts', () async {
    await spend(1, date: '2026-10-31');
    await spend(10, date: '2026-11-01');
    await spend(100, date: '2026-11-30');
    await spend(1000, date: '2026-12-01');
    expect(await total(), 110);
  });

  test('deleted transactions are left out', () async {
    final id = await spend(1000);
    await spend(5);
    await txns.delete(id);
    expect(await total(), 5);
    expect([for (final s in await slices()) s.totalMinor], [5]);
  });

  test('slices are ordered by total, largest first', () async {
    final a = await categories.create(name: 'A');
    final b = await categories.create(name: 'B');
    final c = await categories.create(name: 'C');
    await spend(100, category: a);
    await spend(300, category: b);
    await spend(200, category: c);
    expect([for (final s in await slices()) s.name], ['B', 'C', 'A']);
    // Equal totals go by name; a slice of zero is left out.
    final d = await categories.create(name: 'D');
    final z = await categories.create(name: 'Zero');
    await spend(100, category: d);
    await spend(0, category: z);
    expect([for (final s in await slices()) s.name], ['B', 'C', 'A', 'D']);
  });

  test('spending by name groups exact names and counts them', () async {
    await spend(100, name: 'Lunch');
    await spend(150, name: 'Lunch');
    await spend(70, name: 'lunch');
    final got = await reports.spendingByName(
      'PHP',
      ReportPeriod.thisMonth,
      today,
    );
    expect(
      [for (final n in got) (n.name, n.totalMinor, n.count)],
      [('Lunch', 250, 2), ('lunch', 70, 1)],
    );
  });

  test('the top 20 and Everything else', () async {
    var rest = 0;
    for (var i = 1; i <= 25; i++) {
      await spend(i * 100, name: 'Name $i');
      if (i <= 5) rest += i * 100;
    }
    final got = await reports.spendingByName(
      'PHP',
      ReportPeriod.thisMonth,
      today,
    );
    expect(got.length, 21);
    expect(got.first.name, 'Name 25');
    expect(
      (got.last.name, got.last.totalMinor, got.last.count),
      ('Everything else', rest, 5),
    );
    expect(got.fold<int>(0, (s, n) => s + n.totalMinor), await total());
  });

  test('20 names or fewer have no Everything else row', () async {
    for (var i = 1; i <= 20; i++) {
      await spend(i, name: 'Name $i');
    }
    final got = await reports.spendingByName(
      'PHP',
      ReportPeriod.thisMonth,
      today,
    );
    expect(got.length, 20);
    expect(got.any((n) => n.name == 'Everything else'), isFalse);
  });

  test('an empty name is shown as No name', () async {
    await spend(100, name: '');
    final got = await reports.spendingByName(
      'PHP',
      ReportPeriod.thisMonth,
      today,
    );
    expect(got.single.name, 'No name');
  });

  group('income against spending', () {
    test('12 bars ending with this month', () async {
      final bars = await reports.incomeAgainstSpending('PHP', today);
      expect(bars.length, 12);
      expect(
        (bars.first.yearMonth, bars.last.yearMonth),
        ('2025-12', '2026-11'),
      );
    });

    test('each bar matches its month', () async {
      await spend(100, date: '2026-11-03');
      await spend(50, date: '2026-11-28');
      await spend(900, kind: TxnKind.income, date: '2026-11-15');
      await spend(30, date: '2026-01-31');
      await spend(4000, kind: TxnKind.income, date: '2025-12-01');
      await spend(1, date: '2025-11-30');
      final bars = {
        for (final b in await reports.incomeAgainstSpending('PHP', today))
          b.yearMonth: (b.incomeMinor, b.spendingMinor),
      };
      expect(bars['2026-11'], (900, 150));
      expect(bars['2026-01'], (0, 30));
      expect(bars['2025-12'], (4000, 0));
      expect(bars['2026-06'], (0, 0));
      expect(bars.containsKey('2025-11'), isFalse);
    });

    test('transfers are in neither bar', () async {
      await txns.addTransfer(
        amountMinor: 7000,
        fromAccountId: php,
        toAccountId: php2,
        date: today,
      );
      final last = (await reports.incomeAgainstSpending('PHP', today)).last;
      expect((last.incomeMinor, last.spendingMinor), (0, 0));
    });

    test('the bars are per currency', () async {
      await spend(100);
      await spend(7, account: usd);
      final php = (await reports.incomeAgainstSpending('PHP', today)).last;
      final dollars = (await reports.incomeAgainstSpending('USD', today)).last;
      expect((php.spendingMinor, dollars.spendingMinor), (100, 7));
    });
  });

  test(
    'watch asks again when a transaction, account or category changes',
    () async {
      final seen = <int>[];
      final sub = reports.watch(() => total()).listen(seen.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      await spend(250);
      await pumpEventQueue();
      await categories.create(name: 'New');
      await pumpEventQueue();
      expect(seen.first, 0);
      expect(seen.last, 250);
      expect(seen.length, greaterThanOrEqualTo(3));
    },
  );

  test('currencies lists the currencies in use', () async {
    expect(await reports.currencies(), ['PHP', 'USD']);
  });

  test('yearTotals adds the months of one calendar year', () {
    const bars = [
      MonthBar('2025-12', 100, 50),
      MonthBar('2026-01', 300, 100),
      MonthBar('2026-02', 0, 250),
    ];
    expect(yearTotals(bars, '2026'), (income: 300, spending: 350));
    expect(yearTotals(bars, '2025'), (income: 100, spending: 50));
    expect(yearTotals(const [], '2026'), (income: 0, spending: 0));
  });
}
