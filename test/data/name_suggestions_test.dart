import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/category_repository.dart';
import 'package:coinbree/data/name_suggestions.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const today = '2026-11-28';

void main() {
  late AppDatabase db;
  late AccountRepository accounts;
  late CategoryRepository categories;
  late TxnRepository txns;
  late NameSuggestions s;
  late String cash, bank;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    var t = 1000;
    final store = RowStore(db, HlcClock(nowMs: () => t++));
    accounts = AccountRepository(db, store);
    categories = CategoryRepository(db, store);
    var now = 1795852800000;
    txns = TxnRepository(db, store, accounts, nowMs: () => now++);
    s = NameSuggestions(db);
    await categories.seedStarter();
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
  });
  tearDown(() => db.close());

  Future<String> use(
    String name, {
    String date = today,
    TxnKind kind = TxnKind.expense,
    String? account,
    String? category,
  }) => txns.addEntry(
    kind: kind,
    amountMinor: 1,
    accountId: account ?? cash,
    name: name,
    categoryId: category,
    date: date,
  );

  Future<List<String>> names({String filter = '', int limit = 12}) async => [
    for (final x in await s.top(filter: filter, limit: limit, today: today))
      x.name,
  ];

  test('no transactions gives no suggestions', () async {
    expect(await names(), isEmpty);
  });

  test('a name used more often in the last 90 days comes first', () async {
    await use('Fuel', date: '2026-11-27');
    for (var i = 0; i < 3; i++) {
      await use('Lunch', date: '2026-11-0${i + 1}');
    }
    expect(await names(), ['Lunch', 'Fuel']);
  });

  test('uses older than 90 days do not count toward frequency', () async {
    for (var i = 0; i < 10; i++) {
      await use('Rent', date: '2026-01-15');
    }
    await use('Lunch', date: '2026-11-10');
    expect(await names(), ['Lunch', 'Rent']);
  });

  test('the window is 90 days including today', () async {
    // Two uses 89 days back count, so A beats C's single recent use.
    await use('A', date: '2026-08-31');
    await use('A', date: '2026-08-31');
    // Two uses 90 days back do not count, so B loses to C.
    await use('B', date: '2026-08-30');
    await use('B', date: '2026-08-30');
    await use('C', date: '2026-11-01');
    expect(await names(), ['A', 'C', 'B']);
  });

  test('equal counts are ordered by the latest use', () async {
    await use('A', date: '2026-11-27');
    await use('B', date: '2026-11-28');
    expect(await names(), ['B', 'A']);
  });

  test('equal counts and dates are ordered by name', () async {
    await use('B');
    await use('A');
    expect(await names(), ['A', 'B']);
  });

  test('a name remembers its latest kind, account and category', () async {
    await use('Salary', date: '2026-11-01', account: cash);
    await use(
      'Salary',
      date: '2026-11-15',
      kind: TxnKind.income,
      account: bank,
      category: 'starter-income',
    );
    final x = (await s.top(today: today)).single;
    expect(
      (x.kind, x.accountId, x.categoryId),
      (TxnKind.income, bank, 'starter-income'),
    );
  });

  test('a name never categorised has none', () async {
    await use('Tip', date: '2026-11-01');
    await use('Tip');
    expect((await s.top(today: today)).single.categoryId, isNull);
  });

  test('the usual category wins over a latest use without one', () async {
    await use('Tip', category: 'starter-food', date: '2026-11-01');
    await use('Tip');
    expect((await s.top(today: today)).single.categoryId, 'starter-food');
  });

  test('the usual category wins over the latest', () async {
    for (final d in ['2026-11-01', '2026-11-02', '2026-11-03']) {
      await use('KCC', category: 'starter-groceries', date: d);
    }
    await use('KCC', category: 'starter-food', date: '2026-11-20');
    await use('KCC', date: '2026-11-25');
    expect((await s.top(today: today)).single.categoryId, 'starter-groceries');
  });

  test('a tie goes to the latest', () async {
    await use('Snack', category: 'starter-food', date: '2026-11-01');
    await use('Snack', category: 'starter-groceries', date: '2026-11-02');
    expect((await s.top(today: today)).single.categoryId, 'starter-groceries');
  });

  test('a deleted category is never the usual one', () async {
    final gone = await categories.create(name: 'Gone');
    await use('Lotto', category: gone, date: '2026-11-01');
    await use('Lotto', category: gone, date: '2026-11-02');
    await use('Lotto', category: 'starter-other', date: '2026-11-03');
    await categories.delete(gone);
    expect((await s.top(today: today)).single.categoryId, 'starter-other');
  });

  test('transfers are not suggested', () async {
    await txns.addTransfer(
      amountMinor: 1,
      fromAccountId: cash,
      toAccountId: bank,
      name: 'To savings',
      date: today,
    );
    expect(await names(), isEmpty);
  });

  test('empty names are not suggested', () async {
    await use('');
    expect(await names(), isEmpty);
  });

  test('deleted transactions are ignored', () async {
    await txns.delete(await use('Oops'));
    expect(await names(), isEmpty);
    await use('Bus', date: '2026-11-01', account: cash);
    await txns.delete(await use('Bus', date: '2026-11-20', account: bank));
    expect((await s.top(today: today)).single.accountId, cash);
  });

  test(
    'a remembered account that is archived or deleted is not offered',
    () async {
      final old = await accounts.create(
        name: 'Old',
        type: AccountType.cash,
        currency: 'PHP',
      );
      await use('Snack', account: old);
      await accounts.setArchived(old, true);
      expect((await s.top(today: today)).single.accountId, isNull);
      await accounts.setArchived(old, false);
      expect((await s.top(today: today)).single.accountId, old);
    },
  );

  test('a remembered category that is deleted is not offered', () async {
    final c = await categories.create(name: 'Temp');
    await use('Thing', category: c);
    await categories.delete(c);
    final x = (await s.top(today: today)).single;
    expect((x.name, x.categoryId), ('Thing', null));
  });

  test('the filter ignores case and keeps prefix matches first', () async {
    for (var i = 0; i < 3; i++) {
      await use('Big grocery run');
    }
    await use('Groceries');
    await use('Fuel');
    expect(await names(filter: 'gro'), ['Groceries', 'Big grocery run']);
  });

  test('the filter treats % as an ordinary character', () async {
    await use('50% off');
    await use('500 off');
    expect(await names(filter: '50%'), ['50% off']);
  });

  test('limit caps the list', () async {
    for (var i = 0; i < 20; i++) {
      await use('Name $i');
    }
    expect(await names(), hasLength(12));
    expect(await names(limit: 3), hasLength(3));
  });

  test('names differing only in case are separate', () async {
    await use('lunch');
    await use('Lunch');
    expect((await names())..sort(), ['Lunch', 'lunch']);
  });
}
