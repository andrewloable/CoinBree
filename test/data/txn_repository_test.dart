import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/category_repository.dart';
import 'package:coinbree/data/money.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late RowStore store;
  late AccountRepository accounts;
  late CategoryRepository categories;
  late TxnRepository txns;
  late String cash, bank, dollars;
  const created = 1795852800000;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    var t = 1000;
    store = RowStore(db, HlcClock(nowMs: () => t++));
    accounts = AccountRepository(db, store);
    categories = CategoryRepository(db, store);
    txns = TxnRepository(db, store, accounts, nowMs: () => created);
    await categories.seedStarter();
    cash = await accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
      openingBalanceMinor: 100000,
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

  Future<int> txnCount() async =>
      (await db.customSelect('SELECT count(*) AS n FROM txn').getSingle())
              .data['n']
          as int;

  test('an expense is stored', () async {
    final id = await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 25000,
      accountId: cash,
      name: 'Groceries',
      categoryId: 'starter-groceries',
      date: '2026-11-28', //
    );
    final r = (await txns.byId(id))!;
    expect(
      (
        r.kind,
        r.amountMinor,
        r.name,
        r.accountId,
        r.toAccountId,
        r.toAmountMinor,
        r.categoryId,
        r.date,
        r.createdAt,
        r.deleted,
      ),
      (
        'expense',
        25000,
        'Groceries',
        cash,
        null,
        null,
        'starter-groceries',
        '2026-11-28',
        created,
        false,
      ),
    );
  });

  test('an income with no category and no name is stored', () async {
    final id = await txns.addEntry(
      kind: TxnKind.income,
      amountMinor: 5,
      accountId: cash,
      date: '2026-11-28',
    );
    final r = (await txns.byId(id))!;
    expect((r.kind, r.categoryId, r.name), ('income', null, ''));
  });

  test('the name is trimmed', () async {
    final id = await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 5,
      accountId: cash,
      name: ' Lunch ',
      date: '2026-11-28',
    );
    expect((await txns.byId(id))!.name, 'Lunch');
  });

  test('a transfer in one currency stores equal amounts', () async {
    final id = await txns.addTransfer(
      amountMinor: 10000,
      fromAccountId: cash,
      toAccountId: bank,
      date: '2026-11-28',
    );
    final r = (await txns.byId(id))!;
    expect(
      (r.kind, r.toAccountId, r.toAmountMinor, r.categoryId),
      ('transfer', bank, 10000, null),
    );
  });

  test(
    'a transfer in one currency rejects a different second amount',
    () async {
      await expectLater(
        txns.addTransfer(
          amountMinor: 10000,
          fromAccountId: cash,
          toAccountId: bank,
          toAmountMinor: 9000,
          date: '2026-11-28',
        ),
        throwsArgumentError,
      );
    },
  );

  test('a transfer between currencies needs both amounts', () async {
    await expectLater(
      txns.addTransfer(
        amountMinor: 56000,
        fromAccountId: cash,
        toAccountId: dollars,
        date: '2026-11-28',
      ),
      throwsArgumentError,
    );
    final id = await txns.addTransfer(
      amountMinor: 56000,
      fromAccountId: cash,
      toAccountId: dollars,
      toAmountMinor: 1000,
      date: '2026-11-28',
    );
    final r = (await txns.byId(id))!;
    expect((r.amountMinor, r.toAmountMinor), (56000, 1000));
  });

  test('a transfer to the same account is rejected', () async {
    await expectLater(
      txns.addTransfer(
        amountMinor: 1,
        fromAccountId: cash,
        toAccountId: cash,
        date: '2026-11-28',
      ),
      throwsArgumentError,
    );
  });

  test('addEntry rejects kind transfer', () async {
    await expectLater(
      txns.addEntry(
        kind: TxnKind.transfer,
        amountMinor: 1,
        accountId: cash,
        date: '2026-11-28',
      ),
      throwsArgumentError,
    );
  });

  test('bad input is rejected', () async {
    final deletedAccount = await accounts.create(
      name: 'Gone',
      type: AccountType.cash,
      currency: 'PHP',
    );
    await accounts.delete(deletedAccount);
    final deletedCategory = await categories.create(name: 'Gone');
    await categories.delete(deletedCategory);
    final cases = <Future<String> Function()>[
      () => txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: -1,
        accountId: cash,
        date: '2026-11-28',
      ),
      () => txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: maxAmountMinor + 1,
        accountId: cash,
        date: '2026-11-28',
      ),
      () => txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 1,
        accountId: cash,
        date: '2026-13-01',
      ),
      () => txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 1,
        accountId: cash,
        date: '2026-02-30',
      ),
      () => txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 1,
        accountId: cash,
        date: '28/11/2026',
      ),
      () => txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 1,
        accountId: 'nope',
        date: '2026-11-28',
      ),
      () => txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 1,
        accountId: deletedAccount,
        date: '2026-11-28',
      ),
      () => txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 1,
        accountId: cash,
        categoryId: 'nope',
        date: '2026-11-28',
      ),
      () => txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 1,
        accountId: cash,
        categoryId: deletedCategory,
        date: '2026-11-28',
      ),
      () => txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 1,
        accountId: cash,
        name: 'x' * 201,
        date: '2026-11-28',
      ),
      () => txns.addTransfer(
        amountMinor: 1,
        fromAccountId: cash,
        toAccountId: 'nope',
        date: '2026-11-28',
      ),
    ];
    for (final (i, c) in cases.indexed) {
      await expectLater(c(), throwsArgumentError, reason: 'case $i');
    }
    expect(await txnCount(), 0);
  });

  test('an amount of zero is allowed', () async {
    final id = await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 0,
      accountId: cash,
      date: '2026-11-28',
    );
    expect((await txns.byId(id))!.amountMinor, 0);
  });

  test('update changes only the given fields and keeps created_at', () async {
    final id = await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 5,
      accountId: cash,
      name: 'A',
      categoryId: 'starter-food',
      date: '2026-11-28',
    );
    final later = TxnRepository(
      db,
      store,
      accounts,
      nowMs: () => created + 999,
    );
    await later.update(id, amountMinor: 7, date: '2026-11-29');
    final r = (await txns.byId(id))!;
    expect(
      (
        r.kind,
        r.amountMinor,
        r.name,
        r.accountId,
        r.categoryId,
        r.date,
        r.createdAt,
      ),
      ('expense', 7, 'A', cash, 'starter-food', '2026-11-29', created),
    );
    await txns.update(
      id,
      kind: TxnKind.income,
      name: 'B',
      accountId: bank,
      categoryId: 'starter-income',
    );
    final r2 = (await txns.byId(id))!;
    expect(
      (r2.kind, r2.name, r2.accountId, r2.categoryId),
      ('income', 'B', bank, 'starter-income'),
    );
  });

  test('update can clear the category', () async {
    final id = await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 5,
      accountId: cash,
      categoryId: 'starter-food',
      date: '2026-11-28',
    );
    await txns.update(id, clearCategory: true);
    expect((await txns.byId(id))!.categoryId, isNull);
  });

  test('update from transfer to expense clears the transfer columns', () async {
    final id = await txns.addTransfer(
      amountMinor: 5,
      fromAccountId: cash,
      toAccountId: bank,
      date: '2026-11-28',
    );
    await txns.update(id, kind: TxnKind.expense);
    final r = (await txns.byId(id))!;
    expect((r.kind, r.toAccountId, r.toAmountMinor), ('expense', null, null));
  });

  test('update to a transfer needs a second account', () async {
    final id = await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 5,
      accountId: cash,
      date: '2026-11-28',
    );
    await expectLater(
      txns.update(id, kind: TxnKind.transfer),
      throwsArgumentError,
    );
    await txns.update(id, kind: TxnKind.transfer, toAccountId: bank);
    final r = (await txns.byId(id))!;
    expect(
      (r.kind, r.toAccountId, r.toAmountMinor, r.categoryId),
      ('transfer', bank, 5, null),
    );
  });

  test('update of a transfer keeps the amounts in step', () async {
    final same = await txns.addTransfer(
      amountMinor: 5,
      fromAccountId: cash,
      toAccountId: bank,
      date: '2026-11-28',
    );
    await txns.update(same, amountMinor: 8);
    expect((await txns.byId(same))!.toAmountMinor, 8);
    final cross = await txns.addTransfer(
      amountMinor: 5,
      fromAccountId: cash,
      toAccountId: dollars,
      toAmountMinor: 1,
      date: '2026-11-28',
    );
    await txns.update(cross, amountMinor: 8);
    expect((await txns.byId(cross))!.toAmountMinor, 1);
    await txns.update(cross, toAmountMinor: 2);
    expect((await txns.byId(cross))!.toAmountMinor, 2);
  });

  test('update writes a higher hlc', () async {
    final id = await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 5,
      accountId: cash,
      date: '2026-11-28',
    );
    final before = (await txns.byId(id))!.hlc;
    await txns.update(id, amountMinor: 6);
    expect((await txns.byId(id))!.hlc, greaterThan(before));
  });

  test('delete marks the row and restore brings it back', () async {
    final id = await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 5,
      accountId: cash,
      name: 'A',
      date: '2026-11-28',
    );
    final orig = (await txns.byId(id))!;
    await txns.delete(id);
    final d = (await txns.byId(id))!;
    expect(d.deleted, isTrue);
    expect(d.copyWith(deleted: false, hlc: orig.hlc), orig);
    await txns.restore(id);
    final r = (await txns.byId(id))!;
    expect(r.copyWith(hlc: orig.hlc), orig);
  });

  test(
    'update, delete and restore of an unknown ID throw StateError',
    () async {
      await expectLater(txns.update('nope', amountMinor: 1), throwsStateError);
      await expectLater(txns.delete('nope'), throwsStateError);
      await expectLater(txns.restore('nope'), throwsStateError);
    },
  );

  test('balances follow', () async {
    final seen = <int>[];
    final sub = accounts.watchAll().listen(
      (l) => seen.add(l.firstWhere((a) => a.id == cash).balanceMinor),
    );
    await pumpEventQueue();
    final id = await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 25000,
      accountId: cash,
      date: '2026-11-28',
    );
    await pumpEventQueue();
    await txns.update(id, amountMinor: 30000);
    await pumpEventQueue();
    await txns.delete(id);
    await pumpEventQueue();
    await txns.restore(id);
    await pumpEventQueue();
    await sub.cancel();
    expect(seen, [100000, 75000, 70000, 100000, 70000]);
  });

  test('created_at defaults to the real clock', () async {
    final before = DateTime.now().millisecondsSinceEpoch;
    final id = await TxnRepository(db, store, accounts).addEntry(
      kind: TxnKind.expense,
      amountMinor: 1,
      accountId: cash,
      date: '2026-11-28',
    );
    final at = (await txns.byId(id))!.createdAt;
    expect(at, inInclusiveRange(before, DateTime.now().millisecondsSinceEpoch));
  });
}
