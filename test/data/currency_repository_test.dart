import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/currency_repository.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:coinbree/sync/op.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late RowStore store;
  late AccountRepository accounts;
  late TxnRepository txns;
  late CurrencyRepository currencies;
  var now = 0;

  setUp(() async {
    now = 1795852800000;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = RowStore(db, HlcClock(nowMs: () => now++));
    await store.init();
    accounts = AccountRepository(db, store);
    txns = TxnRepository(db, store, accounts);
    currencies = CurrencyRepository(db, store, accounts);
  });
  tearDown(() => db.close());

  Future<String> account(
    String currency, {
    int opening = 0,
    bool inTotal = true,
    String? name,
  }) async {
    // Account IDs are UUIDv7 on the real clock, ordered by the millisecond:
    // a short real wait makes "oldest" unambiguous.
    await Future<void>.delayed(const Duration(milliseconds: 3));
    return accounts.create(
      name: name ?? currency,
      type: AccountType.cash,
      currency: currency,
      openingBalanceMinor: opening,
      inTotal: inTotal,
    );
  }

  Future<CombinedTotal?> total() => currencies.watchCombinedTotal().first;

  Future<String?> storedRate(String code) async => (await (db.select(
    db.currencies,
  )..where((c) => c.code.equals(code))).getSingleOrNull())?.rate;

  Op mark(String code, int hlc, String by) => Op(
    table: 'currency',
    id: code,
    hlc: hlc,
    by: by,
    row: const {'rate': '', 'main': 1},
  );

  test('with no account there is no main currency and no total', () async {
    expect(await currencies.mainCurrency(), isNull);
    expect(await total(), isNull);
  });

  test("the main currency defaults to the oldest account's", () async {
    await account('PHP');
    await account('USD');
    expect(await currencies.mainCurrency(), 'PHP');
  });

  test('the main currency has rate 1 and cannot be given another', () async {
    await account('PHP');
    expect(() => currencies.setRate('PHP', '2'), throwsArgumentError);
    final views = await currencies.watchAll().first;
    expect(views.single.rate!.text, '1');
    expect(views.single.isMain, isTrue);
  });

  test('a typed rate is stored in canonical form', () async {
    await account('PHP');
    await currencies.setRate('USD', '56.50');
    expect(await storedRate('USD'), '56.5');
  });

  test('a bad rate is refused and nothing is stored', () async {
    await account('PHP');
    for (final bad in ['0', 'abc']) {
      await expectLater(currencies.setRate('USD', bad), throwsArgumentError);
    }
    expect(await db.select(db.currencies).get(), isEmpty);
  });

  test('the combined total converts each currency', () async {
    await account('PHP', opening: 100000);
    await account('USD', opening: 1000);
    await currencies.setRate('USD', '56.5');
    final t = (await total())!;
    expect((t.mainCurrency, t.totalMinor), ('PHP', 156500));
    expect(t.withoutRate, isEmpty);
  });

  test('changing a rate changes the total and no stored amount', () async {
    final php = await account('PHP', opening: 100000);
    await account('USD', opening: 1000);
    await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 0,
      accountId: php,
      date: '2026-11-28',
    );
    await currencies.setRate('USD', '56.5');
    Future<List<Object?>> dump() async => [
      for (final t in ['txn', 'account']) ...[
        for (final r in await db.customSelect('SELECT * FROM $t').get()) r.data,
      ],
    ];
    final before = await dump();
    await currencies.setRate('USD', '60');
    expect((await total())!.totalMinor, 160000);
    expect(await dump(), before);
  });

  test('a currency with no rate is listed separately', () async {
    await account('PHP', opening: 100000);
    await account('USD', opening: 1000);
    await currencies.setRate('USD', '56.5');
    await account('EUR', opening: 2500);
    final t = (await total())!;
    expect(t.totalMinor, 156500);
    expect(
      [for (final w in t.withoutRate) (w.currency, w.totalMinor)],
      [('EUR', 2500)],
    );
  });

  test('accounts left out of the total stay out', () async {
    await account('PHP', opening: 100000);
    await account('USD', opening: 1000, inTotal: false);
    await currencies.setRate('USD', '56.5');
    final t = (await total())!;
    expect(t.totalMinor, 100000);
    expect(t.withoutRate, isEmpty);
  });

  test('clearRate removes a rate', () async {
    await account('PHP', opening: 100000);
    await account('USD', opening: 1000);
    await currencies.setRate('USD', '56.5');
    await currencies.clearRate('USD');
    expect(await storedRate('USD'), '');
    final t = (await total())!;
    expect(t.totalMinor, 100000);
    expect(t.withoutRate.single.currency, 'USD');
  });

  test('setMain makes the row main and clears every rate', () async {
    await account('PHP', opening: 100000);
    await account('USD', opening: 1000);
    await account('EUR', opening: 500);
    await currencies.setRate('USD', '56.5');
    await currencies.setRate('EUR', '61');
    await currencies.setMain('USD');
    expect(await currencies.mainCurrency(), 'USD');
    expect(await storedRate('PHP'), isNull, reason: 'PHP never had a row');
    expect(await storedRate('EUR'), '');
    expect(await storedRate('USD'), '');
    final t = (await total())!;
    expect((t.mainCurrency, t.totalMinor), ('USD', 1000));
    expect([for (final w in t.withoutRate) w.currency], ['EUR', 'PHP']);
  });

  test('setMain is one user action', () async {
    await account('PHP');
    await account('USD');
    await currencies.setRate('USD', '56.5');
    store.deviceId = 'dev-a';
    final before = (await db.select(db.outbox).get()).length;
    await currencies.setMain('USD');
    expect((await db.select(db.outbox).get()).length, before + 1);
  });

  test('two rows marked main: the later change counts', () async {
    await account('EUR');
    await store.applyOps([mark('PHP', 10, 'dev-a'), mark('USD', 20, 'dev-a')]);
    expect(await currencies.mainCurrency(), 'USD');
    final views = await currencies.watchAll().first;
    expect(
      [for (final v in views) (v.code, v.isMain)],
      [('USD', true), ('EUR', false), ('PHP', false)],
    );
  });

  test('equal hlc: the higher author decides', () async {
    await account('EUR');
    await store.applyOps([mark('PHP', 10, 'dev-b'), mark('USD', 10, 'dev-a')]);
    expect(await currencies.mainCurrency(), 'PHP');
  });

  test('watchAll lists currencies in use and currencies with a row', () async {
    await account('PHP');
    await account('USD');
    await currencies.setRate('EUR', '61');
    final views = await currencies.watchAll().first;
    expect(
      [for (final v in views) (v.code, v.isMain, v.rate?.text, v.inUse)],
      [
        ('PHP', true, '1', true),
        ('EUR', false, '61', false),
        ('USD', false, null, true),
      ],
    );
  });

  test('the total updates when a transaction is added', () async {
    final php = await account('PHP', opening: 100000);
    final seen = <int>[];
    final sub = currencies.watchCombinedTotal().listen(
      (t) => seen.add(t!.totalMinor),
    );
    addTearDown(sub.cancel);
    await pumpEventQueue();
    await txns.addEntry(
      kind: TxnKind.expense,
      amountMinor: 2500,
      accountId: php,
      date: '2026-11-28',
    );
    await pumpEventQueue();
    expect(seen.first, 100000);
    expect(seen.last, 97500);
  });

  test('different decimals convert correctly', () async {
    await account('PHP', opening: 100000);
    await account('JPY', opening: 1234);
    await currencies.setRate('JPY', '0.38');
    // 1234 yen at 0.38 is 468.92 pesos.
    expect((await total())!.totalMinor, 100000 + 46892);
  });
}
