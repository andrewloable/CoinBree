import 'dart:math';

import '../startup.dart';
import 'account_repository.dart';
import 'txn_repository.dart';

/// Every word a demo name may use. Nothing here is anyone's name.
const demoWords = {
  'Wallet', 'Everyday', 'Travel', 'fund', 'Groceries', 'Lunch', 'Coffee', //
  'Bus', 'fare', 'Taxi', 'Rent', 'Electricity', 'Water', 'Internet',
  'Salary', 'Top-up', 'Savings',
};

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Invented data for store screenshots, only on a database with no account
/// unless [evenWithAccounts] (the UI tour seeds beside its first-run account):
/// three accounts, the starter categories and about 120 transactions over
/// the 90 days before [today] (YYYY-MM-DD), the same every time (Random(42)).
Future<void> seedDemoData(
  AppServices services, {
  required String today,
  bool evenWithAccounts = false,
}) async {
  if (!evenWithAccounts &&
      (await services.accounts.watchAll().first).isNotEmpty) {
    return;
  }
  final r = Random(42);
  final end = DateTime.utc(
    int.parse(today.substring(0, 4)),
    int.parse(today.substring(5, 7)),
    int.parse(today.substring(8, 10)),
  );
  String daysAgo(int n) => _iso(end.subtract(Duration(days: n)));
  int pick(int from, int to, int step) =>
      from + r.nextInt((to - from) ~/ step + 1) * step;

  await services.categories.seedStarter();
  final a = services.accounts;
  final wallet = await a.create(
    name: 'Wallet',
    type: AccountType.cash,
    currency: 'USD',
    openingBalanceMinor: 50000,
  );
  final bank = await a.create(
    name: 'Everyday',
    type: AccountType.bank,
    currency: 'USD',
    openingBalanceMinor: 300000,
  );
  final travel = await a.create(
    name: 'Travel fund',
    type: AccountType.savings,
    currency: 'EUR',
    openingBalanceMinor: 100000,
  );

  final t = services.txns;
  Future<void> entry(
    TxnKind kind,
    int amount,
    String account,
    String name,
    String category,
    int ago,
  ) => t.addEntry(
    kind: kind,
    amountMinor: amount,
    accountId: account,
    name: name,
    categoryId: category,
    date: daysAgo(ago),
  );

  for (final month in [0, 30, 60]) {
    await entry(
      TxnKind.income,
      450000,
      bank,
      'Salary',
      'starter-income',
      85 - month,
    );
    await entry(
      TxnKind.expense,
      120000,
      bank,
      'Rent',
      'starter-housing',
      84 - month,
    );
    await entry(
      TxnKind.expense,
      9000,
      bank,
      'Electricity',
      'starter-bills',
      80 - month,
    );
    await t.addTransfer(
      amountMinor: 20000,
      fromAccountId: bank,
      toAccountId: wallet,
      name: 'Top-up',
      date: daysAgo(83 - month),
    );
  }
  await entry(TxnKind.expense, 4500, bank, 'Internet', 'starter-bills', 40);
  await entry(TxnKind.expense, 2500, bank, 'Water', 'starter-bills', 38);
  // One transfer between currencies: 500.00 USD as 460.00 EUR.
  await t.addTransfer(
    amountMinor: 50000,
    fromAccountId: bank,
    toAccountId: travel,
    toAmountMinor: 46000,
    name: 'Savings',
    date: daysAgo(45),
  );

  const daily = [
    ('Groceries', 'starter-groceries', 2500, 12000, 500),
    ('Lunch', 'starter-food', 800, 1800, 100),
    ('Coffee', 'starter-food', 300, 600, 50),
    ('Bus fare', 'starter-transport', 200, 400, 100),
    ('Taxi', 'starter-transport', 600, 1500, 100),
  ];
  for (var i = 0; i < 104; i++) {
    final (name, category, from, to, step) = daily[r.nextInt(daily.length)];
    await entry(
      TxnKind.expense,
      pick(from, to, step),
      name == 'Groceries' ? bank : wallet,
      name,
      category,
      r.nextInt(90),
    );
  }
}
