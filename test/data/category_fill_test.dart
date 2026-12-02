import 'package:coinbree/data/account_repository.dart';
import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/category_fill.dart';
import 'package:coinbree/data/category_repository.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/data/txn_repository.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late RowStore store;
  late CategoryRepository categories;
  late TxnRepository txns;
  late CategoryFill fill;
  late String cash;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    var t = 1000;
    store = RowStore(db, HlcClock(nowMs: () => t++));
    final accounts = AccountRepository(db, store);
    categories = CategoryRepository(db, store);
    var now = 1795852800000;
    txns = TxnRepository(db, store, accounts, nowMs: () => now++);
    fill = CategoryFill(db, txns);
    await categories.seedStarter();
    cash = await accounts.create(
      name: 'Cash',
      type: AccountType.cash,
      currency: 'PHP',
    );
  });
  tearDown(() => db.close());

  var day = 0;
  Future<String> use(String name, {String? category, TxnKind? kind}) =>
      txns.addEntry(
        kind: kind ?? TxnKind.expense,
        amountMinor: 100,
        accountId: cash,
        name: name,
        categoryId: category,
        date: '2026-11-${(++day % 28 + 1).toString().padLeft(2, '0')}',
      );

  Future<String?> categoryOf(String id) async =>
      (await txns.byId(id))!.categoryId;

  test('proposes the usual category per name, most rows first', () async {
    for (var i = 0; i < 3; i++) {
      await use('KCC', category: 'starter-groceries');
    }
    await use('KCC');
    await use('KCC');
    await use('Lunch', category: 'starter-food');
    await use('Lunch');
    await use('Taxi');
    final p = await fill.proposals();
    expect(
      [for (final x in p) (x.name, x.categoryId, x.categoryName, x.ids.length)],
      [
        ('KCC', 'starter-groceries', 'Groceries', 2),
        ('Lunch', 'starter-food', 'Food', 1),
      ],
    );
  });

  test('a deleted category is not proposed', () async {
    final gone = await categories.create(name: 'Gone');
    await use('Lotto', category: gone);
    await use('Lotto');
    await categories.delete(gone);
    expect(await fill.proposals(), isEmpty);
  });

  test('transfers, deleted rows and unnamed rows are left out', () async {
    await use('', category: 'starter-food');
    await use('');
    await use('KCC', category: 'starter-groceries');
    final gone = await use('KCC');
    await txns.delete(gone);
    expect(await fill.proposals(), isEmpty);
  });

  test('income names are filled too', () async {
    await use('Pay', kind: TxnKind.income, category: 'starter-income');
    await use('Pay', kind: TxnKind.income);
    expect((await fill.proposals()).single.categoryId, 'starter-income');
  });

  test('apply fills only the blank rows', () async {
    final set = await use('KCC', category: 'starter-groceries');
    final a = await use('KCC');
    final b = await use('KCC');
    final taxi = await use('Taxi');
    final changed = await fill.apply(await fill.proposals());
    expect(changed, 2);
    expect(await categoryOf(a), 'starter-groceries');
    expect(await categoryOf(b), 'starter-groceries');
    expect(await categoryOf(set), 'starter-groceries');
    expect(await categoryOf(taxi), isNull);
    expect(await fill.proposals(), isEmpty);
  });

  test('a row changed since the preview is skipped', () async {
    await use('KCC', category: 'starter-groceries');
    final a = await use('KCC');
    final b = await use('KCC');
    final gone = await use('KCC');
    final p = await fill.proposals();
    await txns.update(a, categoryId: 'starter-food');
    await txns.delete(gone);
    expect(await fill.apply(p), 1);
    expect(await categoryOf(a), 'starter-food');
    expect(await categoryOf(b), 'starter-groceries');
    expect((await txns.byId(gone))!.deleted, isTrue);
  });

  test('a row whose category was deleted is proposed and filled', () async {
    final gone = await categories.create(name: 'Gone');
    await use('KCC', category: 'starter-groceries');
    await use('KCC', category: 'starter-groceries');
    final orphan = await use('KCC', category: gone);
    await categories.delete(gone);
    final p = await fill.proposals();
    expect(p.single.ids, [orphan]);
    expect(await fill.apply(p), 1);
    expect(await categoryOf(orphan), 'starter-groceries');
  });

  test('fillAll fills every proposal', () async {
    await use('KCC', category: 'starter-groceries');
    final a = await use('KCC');
    await use('Lunch', category: 'starter-food');
    final b = await use('Lunch');
    expect(await fill.fillAll(), 2);
    expect(await categoryOf(a), 'starter-groceries');
    expect(await categoryOf(b), 'starter-food');
    expect(await fill.proposals(), isEmpty);
  });

  test('nothing to apply changes nothing', () async {
    expect(await fill.apply(const []), 0);
  });
}
