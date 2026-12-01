import 'dart:convert';

import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/balance_correction.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/op.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

const today = '2026-12-01';

void main() {
  late AppDatabase db;
  late RowStore store;
  late AccountRepository accounts;
  late TxnRepository txns;
  late BalanceCorrection correction;
  late String cash;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    var now = 1795852800000;
    store = RowStore(db, HlcClock(nowMs: () => now++));
    await store.init();
    accounts = AccountRepository(db, store);
    txns = TxnRepository(db, store, accounts);
    correction = BalanceCorrection(accounts, txns, today: () => today);
    cash = await accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
      openingBalanceMinor: 100000,
    );
  });
  tearDown(() => db.close());

  Future<int> balance(String id) async =>
      (await accounts.byId(id))!.balanceMinor;

  Future<List<TxnRow>> rows() => db.select(db.txn).get();

  Future<(String, int, String, String?, String)> made(String id) async {
    final r = (await txns.byId(id))!;
    return (r.kind, r.amountMinor, r.name, r.categoryId, r.date);
  }

  test('actual lower than recorded', () async {
    final id = await correction.correct(cash, 95000);
    expect(await made(id!), (
      'expense',
      5000,
      'Balance adjustment',
      null,
      today,
    ));
    expect((await rows()).length, 1);
    expect(await balance(cash), 95000);
  });

  test('actual higher than recorded', () async {
    final id = await correction.correct(cash, 120050);
    expect((await made(id!)).$1, 'income');
    expect((await made(id)).$2, 20050);
    expect(await balance(cash), 120050);
  });

  test('equal', () async {
    expect(await correction.correct(cash, 100000), isNull);
    expect(await rows(), isEmpty);
  });

  test('a negative actual on a card account', () async {
    final card = await accounts.create(
      name: 'Card',
      type: AccountType.card,
      currency: 'PHP',
      openingBalanceMinor: -2000,
    );
    final id = await correction.correct(card, -5000);
    expect((await made(id!)).$1, 'expense');
    expect((await made(id)).$2, 3000);
    expect(await balance(card), -5000);
  });

  test('after transactions', () async {
    await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 25000,
      accountId: cash,
      date: today,
    );
    await txns.addEntry(
      kind: TxnKind.income,
      amountMinor: 1000,
      accountId: cash,
      date: today,
    );
    final id = await correction.correct(cash, 70000);
    expect(((await made(id!)).$1, (await made(id)).$2), ('expense', 6000));
    expect(await balance(cash), 70000);
  });

  test('transfers count', () async {
    final bank = await accounts.create(
      name: 'Bank',
      type: AccountType.bank,
      currency: 'PHP',
    );
    await txns.addTransfer(
      amountMinor: 10000,
      fromAccountId: cash,
      toAccountId: bank,
      date: today,
    );
    expect(await correction.correct(cash, 90000), isNull);
    expect((await rows()).length, 1);
  });

  test('an unknown or deleted account throws', () async {
    await expectLater(correction.correct('nope', 1), throwsStateError);
    final old = await accounts.create(
      name: 'Old',
      type: AccountType.cash,
      currency: 'PHP',
    );
    await accounts.delete(old);
    await expectLater(correction.correct(old, 1), throwsStateError);
  });

  test(
    'an account deleted elsewhere while it has transactions throws',
    () async {
      await txns.addEntry(
        kind: TxnKind.expense,
        amountMinor: 1,
        accountId: cash,
        date: today,
      );
      final stored = (await store.read('account', cash))!;
      await store.applyOps([
        Op(
          table: 'account',
          id: cash,
          hlc: stored.hlc + 1000,
          by: 'zz',
          row: stored.row,
          deleted: true,
        ),
      ]);
      await expectLater(correction.correct(cash, 1), throwsStateError);
    },
  );

  test('an archived account can be corrected', () async {
    await accounts.update(cash, archived: true);
    expect(await correction.correct(cash, 90000), isNotNull);
  });

  test('the adjustment syncs like any transaction', () async {
    store.deviceId = 'dev-a';
    final id = await correction.correct(cash, 95000);
    final out = [
      for (final r in await db.select(db.outbox).get())
        for (final o in jsonDecode(r.ops) as List) (o as Map)['id'],
    ];
    expect(out, contains(id));
  });
}
