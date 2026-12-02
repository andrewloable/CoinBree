import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/category_repository.dart';
import 'package:coinbree/data/entry_draft.dart';
import 'package:coinbree/data/name_suggestions.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/settings_store.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const today = '2026-11-28';

void main() {
  late AppDatabase db;
  late AccountRepository accounts;
  late TxnRepository txns;
  late SettingsStore settings;
  late List<AccountView> list;
  late String cash, bank, dollars, old;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    var t = 1000;
    final store = RowStore(db, HlcClock(nowMs: () => t++));
    accounts = AccountRepository(db, store);
    await CategoryRepository(db, store).seedStarter();
    txns = TxnRepository(db, store, accounts, nowMs: () => 1795852800000);
    settings = SettingsStore(db);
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
    old = await accounts.create(
      name: 'Old',
      type: AccountType.cash,
      currency: 'PHP',
    );
    await accounts.setArchived(old, true);
    list = await accounts.watchAll().first;
  });
  tearDown(() => db.close());

  EntryDraft fresh({String? last}) =>
      EntryDraft.fresh(today: today, lastAccountId: last, accounts: list);

  Future<List<TxnRow>> rows() => db.select(db.txn).get();

  test('a fresh draft starts on expense, today, with no category and an empty amount', () {
    final d = fresh();
    expect(
      (d.kind, d.date, d.categoryId, d.amountText, d.name, d.editingId),
      (TxnKind.expense, today, null, '', '', null),
    );
  });

  test('a fresh draft uses the last account', () {
    expect(fresh(last: bank).accountId, bank);
  });

  test('a fresh draft ignores an archived or unknown last account', () {
    expect(fresh(last: old).accountId, cash);
    expect(fresh(last: 'unknown').accountId, cash);
  });

  test('a fresh draft with no accounts has none', () {
    expect(
      EntryDraft.fresh(today: today, accounts: const []).accountId,
      isNull,
    );
  });

  test('applying a suggestion fills name, kind, category and account', () {
    final d = fresh()..amountText = '5';
    d.applySuggestion(
      NameSuggestion(
        name: 'Salary',
        kind: TxnKind.income,
        accountId: bank,
        categoryId: 'starter-income',
      ),
    );
    expect(
      (d.name, d.kind, d.accountId, d.categoryId, d.amountText, d.date),
      ('Salary', TxnKind.income, bank, 'starter-income', '5', today),
    );
  });

  test('applying a suggestion never fills the amount', () {
    final d = fresh()..amountText = '12';
    d.applySuggestion(
      const NameSuggestion(name: 'Lunch', kind: TxnKind.expense),
    );
    expect(d.amountText, '12');
  });

  test('a suggestion with no category clears the category', () {
    final d = fresh()..categoryId = 'starter-food';
    d.applySuggestion(
      const NameSuggestion(name: 'Lunch', kind: TxnKind.expense),
    );
    expect(d.categoryId, isNull);
  });

  test('a suggestion with no account keeps the current account', () {
    final d = fresh(last: bank);
    d.applySuggestion(
      const NameSuggestion(name: 'Lunch', kind: TxnKind.expense),
    );
    expect(d.accountId, bank);
  });

  test('applying a suggestion saves nothing', () async {
    fresh().applySuggestion(
      NameSuggestion(name: 'Lunch', kind: TxnKind.expense, accountId: cash),
    );
    expect(await rows(), isEmpty);
  });

  test('problems', () {
    final none = EntryDraft.fresh(today: today, accounts: const [])
      ..amountText = '5';
    expect(none.problem(list), 'Choose an account');
    final d = fresh();
    expect(d.problem(list), 'Enter an amount');
    d.amountText = '1.234';
    expect(d.problem(list), 'Enter an amount');
    d.amountText = '0';
    expect(d.problem(list), 'Enter an amount');
  });

  test('zero is allowed when editing an entry that is already zero', () async {
    final id = await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 0,
      accountId: cash,
      date: today,
    );
    final d = EntryDraft.edit((await txns.byId(id))!, accounts: list);
    expect(d.problem(list), isNull);
  });

  test('a draft with an account and an amount has no problem', () {
    expect((fresh()..amountText = '250').problem(list), isNull);
  });

  test('save stores an expense and remembers the account', () async {
    final d = fresh()
      ..amountText = '250'
      ..name = 'Groceries'
      ..categoryId = 'starter-groceries';
    final id = await d.save(txns, settings, list);
    final r = (await rows()).single;
    expect(
      (r.id, r.amountMinor, r.name, r.accountId, r.categoryId, r.kind),
      (id, 25000, 'Groceries', cash, 'starter-groceries', 'expense'),
    );
    expect(await settings.lastAccountId(), cash);
  });

  test('save with no category stores none', () async {
    await (fresh()..amountText = '1').save(txns, settings, list);
    expect((await rows()).single.categoryId, isNull);
  });

  test('save throws while there is a problem', () async {
    await expectLater(fresh().save(txns, settings, list), throwsStateError);
    expect(await rows(), isEmpty);
  });

  test('a transfer needs a second, different account', () {
    final d = fresh()
      ..kind = TxnKind.transfer
      ..amountText = '100';
    expect(d.problem(list), 'Choose the account it goes to');
    d.toAccountId = cash;
    expect(d.problem(list), 'Choose two different accounts');
  });

  test('a transfer in one currency needs one amount', () async {
    final d = fresh()
      ..kind = TxnKind.transfer
      ..amountText = '100'
      ..toAccountId = bank;
    expect(d.needsSecondAmount(list), isFalse);
    await d.save(txns, settings, list);
    final r = (await rows()).single;
    expect(
      (r.kind, r.amountMinor, r.toAmountMinor, r.toAccountId),
      ('transfer', 10000, 10000, bank),
    );
  });

  test('a transfer between currencies needs both amounts', () async {
    final d = fresh()
      ..kind = TxnKind.transfer
      ..amountText = '560'
      ..toAccountId = dollars;
    expect(d.needsSecondAmount(list), isTrue);
    expect(d.problem(list), 'Enter the amount that arrived');
    d.toAmountText = '0';
    expect(d.problem(list), 'Enter the amount that arrived');
    d.toAmountText = '10';
    await d.save(txns, settings, list);
    final r = (await rows()).single;
    expect((r.amountMinor, r.toAmountMinor), (56000, 1000));
  });

  test('editing fills every field', () async {
    final id = await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 25000,
      accountId: cash,
      name: 'Food',
      categoryId: 'starter-food',
      date: '2026-11-20',
    );
    final d = EntryDraft.edit((await txns.byId(id))!, accounts: list);
    expect(
      (
        d.kind,
        d.amountText,
        d.name,
        d.accountId,
        d.categoryId,
        d.date,
        d.editingId,
        d.toAmountText,
      ),
      (
        TxnKind.expense,
        '250.00',
        'Food',
        cash,
        'starter-food',
        '2026-11-20',
        id,
        '',
      ),
    );
  });

  test('editing a transfer fills both amounts', () async {
    final id = await txns.addTransfer(
      amountMinor: 56000,
      fromAccountId: cash,
      toAccountId: dollars,
      toAmountMinor: 1000,
      date: today,
    );
    final d = EntryDraft.edit((await txns.byId(id))!, accounts: list);
    expect(
      (d.kind, d.amountText, d.toAccountId, d.toAmountText),
      (TxnKind.transfer, '560.00', dollars, '10.00'),
    );
    d.toAmountText = '12';
    await d.save(txns, settings, list);
    expect((await txns.byId(id))!.toAmountMinor, 1200);
  });

  test('saving an edit updates the same row', () async {
    final id = await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 25000,
      accountId: cash,
      categoryId: 'starter-food',
      date: today,
    );
    final d = EntryDraft.edit((await txns.byId(id))!, accounts: list)
      ..amountText = '300'
      ..categoryId = null;
    expect(await d.save(txns, settings, list), id);
    final r = (await rows()).single;
    expect((r.id, r.amountMinor, r.categoryId), (id, 30000, null));
  });

  test('editing an entry into a transfer', () async {
    final id = await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 100,
      accountId: cash,
      date: today,
    );
    final d = EntryDraft.edit((await txns.byId(id))!, accounts: list)
      ..kind = TxnKind.transfer
      ..toAccountId = bank;
    await d.save(txns, settings, list);
    final r = (await rows()).single;
    expect((r.kind, r.toAccountId, r.toAmountMinor), ('transfer', bank, 100));
  });

  test('changing a field notifies listeners', () {
    final d = fresh();
    var n = 0;
    d.addListener(() => n++);
    d
      ..kind = TxnKind.income
      ..amountText = '1'
      ..toAmountText = '1'
      ..name = 'x'
      ..accountId = bank
      ..toAccountId = cash
      ..categoryId = 'starter-food'
      ..date = '2026-11-01';
    expect(n, 8);
  });

  group('typing a known name fills its usual category', () {
    const kcc = NameSuggestion(
      name: 'KCC',
      kind: TxnKind.expense,
      categoryId: 'starter-groceries',
    );

    test('a typed name that matches fills the category', () {
      final d = fresh()..nameTyped('kcc', const [kcc]);
      expect(d.name, 'kcc');
      expect(d.categoryId, 'starter-groceries');
    });

    test('a category the person chose is kept', () {
      final d = fresh()
        ..chooseCategory('starter-food')
        ..nameTyped('KCC', const [kcc]);
      expect(d.categoryId, 'starter-food');
    });

    test('choosing No category is a choice too', () {
      final d = fresh()
        ..chooseCategory(null)
        ..nameTyped('KCC', const [kcc]);
      expect(d.categoryId, isNull);
    });

    test('a name that only starts the same changes nothing', () {
      final d = fresh()..nameTyped('KCCX', const [kcc]);
      expect(d.categoryId, isNull);
    });

    test('editing a transaction does not change its category', () async {
      final id = await txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 100,
        accountId: cash,
        name: 'Lunch',
        date: today,
      );
      final d = EntryDraft.edit((await txns.byId(id))!, accounts: list)
        ..nameTyped('KCC', const [kcc]);
      expect(d.categoryId, isNull);
    });

    test('a transfer gets no category', () {
      final d = fresh()
        ..kind = TxnKind.transfer
        ..nameTyped('KCC', const [kcc]);
      expect(d.categoryId, isNull);
    });
  });
}
