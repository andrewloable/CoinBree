import 'package:coinbree/data/app_database.dart';
import 'package:coinbree/data/category_repository.dart';
import 'package:coinbree/data/row_store.dart';
import 'package:coinbree/sync/hlc.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/rows.dart';

const starterNames = [
  'Food', 'Groceries', 'Transport', 'Bills', 'Housing', 'Health',
  'Shopping', 'Leisure', 'Income', 'Other', //
];

class Device {
  Device() : db = AppDatabase.forTesting(NativeDatabase.memory()) {
    var t = 1000;
    store = RowStore(db, HlcClock(nowMs: () => t++));
    repo = CategoryRepository(db, store);
  }
  final AppDatabase db;
  late final RowStore store;
  late final CategoryRepository repo;

  Future<List<CategoryRow>> rows() => db.select(db.categories).get();
}

void main() {
  late Device d;
  setUp(() => d = Device());
  tearDown(() => d.db.close());

  test('seedStarter creates the ten categories in order', () async {
    await d.repo.seedStarter();
    final list = await d.repo.watchAll().first;
    expect(list.map((c) => c.name), starterNames);
    expect(list.map((c) => c.id), [
      for (final n in starterNames) 'starter-${n.toLowerCase()}',
    ]);
    expect(list.every((c) => c.hlc == 0 && c.hlcBy == ''), isTrue);
    expect(list.map((c) => c.sort), List.generate(10, (i) => i));
  });

  test('seeding twice changes nothing', () async {
    await d.repo.seedStarter();
    await d.repo.seedStarter();
    final rows = await d.rows();
    expect(rows, hasLength(10));
    expect(rows.every((c) => c.hlc == 0), isTrue);
  });

  test('two fresh devices share one starter list', () async {
    final e = Device();
    addTearDown(e.db.close);
    await d.repo.seedStarter();
    await e.repo.seedStarter();
    final ops = [
      for (final c in await d.rows()) (await d.store.read('category', c.id))!,
    ];
    await e.store.applyOps(ops);
    expect(await e.rows(), hasLength(10));
  });

  test('renaming a starter category survives a later seed', () async {
    await d.repo.seedStarter();
    await d.repo.update('starter-food', name: 'Meals');
    await d.repo.seedStarter();
    expect((await d.repo.byId('starter-food'))!.name, 'Meals');
  });

  test(
    'a rename on one device beats the other device\'s untouched starter row',
    () async {
      final e = Device();
      addTearDown(e.db.close);
      await d.repo.seedStarter();
      await e.repo.seedStarter();
      await d.repo.update('starter-food', name: 'Meals');
      final fromD = (await d.store.read('category', 'starter-food'))!;
      final fromE = (await e.store.read('category', 'starter-food'))!;
      await e.store.applyOps([fromD]);
      await d.store.applyOps([fromE]);
      expect((await d.repo.byId('starter-food'))!.name, 'Meals');
      expect((await e.repo.byId('starter-food'))!.name, 'Meals');
    },
  );

  test('create stores a category', () async {
    await d.repo.seedStarter();
    await d.repo.create(name: ' Pets ');
    final list = await d.repo.watchAll().first;
    expect(
      (list.last.name, list.last.colour, list.last.sort),
      ('Pets', '#7D8491', 10),
    );
  });

  test('create rejects', () async {
    for (final (name, colour) in [
      ('', '#000000'),
      ('x' * 61, '#000000'),
      ('A', 'red'),
      ('A', '#12345'),
    ]) {
      await expectLater(
        d.repo.create(name: name, colour: colour),
        throwsArgumentError,
      );
    }
  });

  test('update changes only the given fields', () async {
    final id = await d.repo.create(name: 'A', colour: '#111111');
    await d.repo.update(id, colour: '#222222');
    final c = (await d.repo.byId(id))!;
    expect((c.name, c.colour, c.sort, c.archived), ('A', '#222222', 0, false));
    await d.repo.update(id, name: 'B', sort: 4);
    final c2 = (await d.repo.byId(id))!;
    expect((c2.name, c2.colour, c2.sort), ('B', '#222222', 4));
    await expectLater(d.repo.update('nope', name: 'X'), throwsArgumentError);
    await expectLater(d.repo.update(id, colour: 'blue'), throwsArgumentError);
  });

  test('delete hides the category', () async {
    final id = await d.repo.create(name: 'A');
    await d.repo.delete(id);
    expect(await d.repo.watchAll().first, isEmpty);
    expect(await d.repo.byId(id), isNull);
    expect((await d.rows()).single.deleted, isTrue);
  });

  test('a category in use can be deleted', () async {
    final id = await d.repo.create(name: 'A');
    final row = {...txnRow(), 'category_id': id};
    await d.store.writeLocal([LocalChange(table: 'txn', id: 't1', row: row)]);
    await d.repo.delete(id);
    expect((await d.store.read('txn', 't1'))!.row, row);
  });

  test('archived categories come last', () async {
    final a = await d.repo.create(name: 'A');
    await d.repo.create(name: 'B');
    await d.repo.setArchived(a, true);
    expect((await d.repo.watchAll().first).map((c) => c.name), ['B', 'A']);
  });
}
