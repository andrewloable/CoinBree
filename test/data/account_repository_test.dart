import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/op.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rows.dart';

void main() {
  late AppDatabase db;
  late RowStore store;
  late AccountRepository repo;
  var txnN = 0;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    var t = 1000;
    store = RowStore(db, HlcClock(nowMs: () => t++));
    repo = AccountRepository(db, store);
  });
  tearDown(() => db.close());

  Future<String> txn(
    String account, {
    String kind = 'expense',
    int amount = 0,
    String? to,
    int? toAmount,
    bool deleted = false,
    String? id,
  }) async {
    final tid = id ?? 'tx${txnN++}';
    await store.writeLocal([
      LocalChange(
        table: 'txn',
        id: tid,
        deleted: deleted,
        row: txnRow(
          kind: kind,
          amount: amount,
          account: account,
          to: to,
          toAmount: toAmount,
        ),
      ),
    ]);
    return tid;
  }

  Future<List<AccountView>> all() => repo.watchAll().first;
  Future<int> balance(String id) async => (await repo.byId(id))!.balanceMinor;

  test('create stores the account', () async {
    await repo.create(name: 'Cash', type: AccountType.cash, currency: 'php');
    final a = (await all()).single;
    expect(
      (a.name, a.currency, a.balanceMinor, a.inTotal, a.archived),
      ('Cash', 'PHP', 0, true, false),
    );
    expect(a.type, AccountType.cash);
  });

  test('create rejects', () async {
    for (final (name, cur) in [
      ('', 'PHP'),
      ('   ', 'PHP'),
      ('x' * 101, 'PHP'),
      ('A', 'PH'),
      ('A', 'P1P'),
    ]) {
      await expectLater(
        repo.create(name: name, type: AccountType.cash, currency: cur),
        throwsArgumentError,
        reason: '$name $cur',
      );
    }
  });

  test('sort increases', () async {
    for (final n in ['A', 'B', 'C']) {
      await repo.create(name: n, type: AccountType.bank, currency: 'PHP');
    }
    final list = await all();
    expect(list.map((a) => (a.name, a.sort)), [('A', 0), ('B', 1), ('C', 2)]);
  });

  test('the opening balance is the balance of an empty account', () async {
    final a = await repo.create(
      name: 'A',
      type: AccountType.cash,
      currency: 'PHP',
      openingBalanceMinor: 100000,
    );
    final b = await repo.create(
      name: 'B',
      type: AccountType.card,
      currency: 'PHP',
      openingBalanceMinor: -5000,
    );
    expect((await balance(a), await balance(b)), (100000, -5000));
  });

  test('an expense lowers and an income raises the balance', () async {
    final a = await repo.create(
      name: 'A',
      type: AccountType.cash,
      currency: 'PHP',
      openingBalanceMinor: 100000,
    );
    await txn(a, amount: 25000);
    await txn(a, kind: 'income', amount: 5000);
    expect(await balance(a), 80000);
  });

  test('a transfer moves each account by its own amount', () async {
    final a = await repo.create(
      name: 'A',
      type: AccountType.cash,
      currency: 'PHP',
      openingBalanceMinor: 100000,
    );
    final b = await repo.create(
      name: 'B',
      type: AccountType.bank,
      currency: 'USD',
    );
    await txn(a, kind: 'transfer', amount: 56000, to: b, toAmount: 1000);
    expect((await balance(a), await balance(b)), (44000, 1000));
  });

  test('a deleted transaction does not count', () async {
    final a = await repo.create(
      name: 'A',
      type: AccountType.cash,
      currency: 'PHP',
      openingBalanceMinor: 100000,
    );
    final e = await txn(a, amount: 25000);
    await txn(a, kind: 'income', amount: 5000);
    await txn(a, amount: 25000, deleted: true, id: e);
    expect(await balance(a), 105000);
  });

  test('an edited transaction counts with its new amount', () async {
    final a = await repo.create(
      name: 'A',
      type: AccountType.cash,
      currency: 'PHP',
      openingBalanceMinor: 100000,
    );
    final e = await txn(a, amount: 25000);
    await txn(a, kind: 'income', amount: 5000);
    await txn(a, amount: 30000, id: e);
    expect(await balance(a), 75000);
  });

  test('update changes only the given fields', () async {
    final a = await repo.create(
      name: 'A',
      type: AccountType.cash,
      currency: 'PHP',
      openingBalanceMinor: 7,
      note: 'n',
    );
    await repo.update(a, name: 'B', inTotal: false);
    final v = (await repo.byId(a))!;
    expect(
      (
        v.name,
        v.type,
        v.currency,
        v.openingBalanceMinor,
        v.inTotal,
        v.note,
        v.sort,
        v.archived,
      ),
      ('B', AccountType.cash, 'PHP', 7, false, 'n', 0, false),
    );
  });

  test('update can change every field', () async {
    final a = await repo.create(
      name: 'A',
      type: AccountType.cash,
      currency: 'PHP',
    );
    await repo.update(
      a,
      name: 'B',
      type: AccountType.savings,
      currency: 'usd',
      openingBalanceMinor: 9,
      inTotal: false,
      note: 'x',
      sort: 5,
      archived: true,
    );
    final v = (await repo.byId(a))!;
    expect(
      (
        v.name,
        v.type,
        v.currency,
        v.openingBalanceMinor,
        v.inTotal,
        v.note,
        v.sort,
        v.archived,
      ),
      ('B', AccountType.savings, 'USD', 9, false, 'x', 5, true),
    );
  });

  test('update of a missing account is an error', () async {
    await expectLater(repo.update('nope', name: 'X'), throwsArgumentError);
  });

  test('the currency of an account with transactions cannot change', () async {
    final a = await repo.create(
      name: 'A',
      type: AccountType.cash,
      currency: 'PHP',
    );
    final b = await repo.create(
      name: 'B',
      type: AccountType.cash,
      currency: 'PHP',
    );
    await txn(a, amount: 1);
    await expectLater(
      repo.update(a, currency: 'USD'),
      throwsA(isA<AccountInUse>()),
    );
    await repo.update(b, currency: 'USD');
    expect((await repo.byId(b))!.currency, 'USD');
  });

  test('an account with transactions cannot be deleted', () async {
    final a = await repo.create(
      name: 'A',
      type: AccountType.cash,
      currency: 'PHP',
    );
    final t = await txn(a, amount: 1);
    await expectLater(repo.delete(a), throwsA(isA<AccountInUse>()));
    expect((await all()).single.id, a);
    await txn(a, amount: 1, deleted: true, id: t);
    await repo.delete(a);
    expect(await all(), isEmpty);
  });

  test('a deleted account disappears', () async {
    final a = await repo.create(
      name: 'A',
      type: AccountType.cash,
      currency: 'PHP',
    );
    await repo.delete(a);
    expect(await all(), isEmpty);
    expect(await repo.byId(a), isNull);
  });

  test(
    'a deleted account that still has transactions is shown as archived',
    () async {
      final a = await repo.create(
        name: 'A',
        type: AccountType.cash,
        currency: 'PHP',
        openingBalanceMinor: 10,
      );
      await txn(a, amount: 3);
      final stored = (await store.read('account', a))!;
      await store.applyOps([
        Op(
          table: 'account',
          id: a,
          hlc: stored.hlc + 1,
          by: 'other',
          row: stored.row,
          deleted: true,
        ),
      ]);
      final v = (await all()).single;
      expect((v.id, v.shownArchived, v.balanceMinor), (a, true, 7));
    },
  );

  test('archived accounts come last', () async {
    final first = await repo.create(
      name: 'A',
      type: AccountType.cash,
      currency: 'PHP',
    );
    await repo.create(name: 'B', type: AccountType.cash, currency: 'PHP');
    await repo.create(name: 'C', type: AccountType.cash, currency: 'PHP');
    await repo.setArchived(first, true);
    final list = await all();
    expect(list.map((a) => a.name), ['B', 'C', 'A']);
    expect(list.last.shownArchived, isTrue);
  });

  group('totals', () {
    late String p250;
    setUp(() async {
      await repo.create(
        name: 'P1',
        type: AccountType.cash,
        currency: 'PHP',
        openingBalanceMinor: 100,
      );
      p250 = await repo.create(
        name: 'P2',
        type: AccountType.bank,
        currency: 'PHP',
        openingBalanceMinor: 250,
      );
      await repo.create(
        name: 'U',
        type: AccountType.bank,
        currency: 'USD',
        openingBalanceMinor: 7,
      );
    });
    List<(String, int)> pairs(List<CurrencyTotal> t) => [
      for (final x in t) (x.currency, x.totalMinor),
    ];

    test('totals are per currency', () async {
      expect(pairs(await repo.watchTotals().first), [('PHP', 350), ('USD', 7)]);
    });

    test('an account left out of the total is not counted', () async {
      await repo.update(p250, inTotal: false);
      expect(pairs(await repo.watchTotals().first), [('PHP', 100), ('USD', 7)]);
    });

    test('a currency with only left-out accounts does not appear', () async {
      final u = (await all()).firstWhere((a) => a.currency == 'USD');
      await repo.update(u.id, inTotal: false);
      expect(pairs(await repo.watchTotals().first), [('PHP', 350)]);
    });

    test('archived accounts still count in the total when included', () async {
      await repo.setArchived(p250, true);
      expect(pairs(await repo.watchTotals().first), [('PHP', 350), ('USD', 7)]);
    });
  });

  test('watchAll emits again when a transaction is added', () async {
    final a = await repo.create(
      name: 'A',
      type: AccountType.cash,
      currency: 'PHP',
      openingBalanceMinor: 10,
    );
    final seen = <int>[];
    final sub = repo.watchAll().listen((l) => seen.add(l.single.balanceMinor));
    await pumpEventQueue();
    await txn(a, amount: 4);
    await pumpEventQueue();
    await sub.cancel();
    expect(seen, [10, 6]);
  });

  test('an unknown stored type reads as other', () async {
    final a = await repo.create(
      name: 'A',
      type: AccountType.cash,
      currency: 'PHP',
    );
    final s = (await store.read('account', a))!;
    await store.writeLocal([
      LocalChange(table: 'account', id: a, row: {...s.row, 'type': 'crypto'}),
    ]);
    expect((await repo.byId(a))!.type, AccountType.other);
  });
}
