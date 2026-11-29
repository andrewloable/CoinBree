import 'package:drift/drift.dart';

import '../sync/op.dart';
import 'app_database.dart';
import 'ids.dart';
import 'row_store.dart';
import 'starter_categories.dart';

final _colour = RegExp(r'^#[0-9A-Fa-f]{6}$');

/// Optional labels for transactions. Deleting one leaves its transactions
/// in place, shown as "No category". Names are not unique.
final class CategoryRepository {
  CategoryRepository(this.db, this.store);

  final AppDatabase db;
  final RowStore store;

  /// The starter rows carry hlc 0 and an empty by, so any real edit beats
  /// them and two fresh devices agree. The only write here that skips
  /// writeLocal, because it must not take a new hlc.
  Future<void> seedStarter() => store.applyOps([
    for (final (i, c) in starterCategories.indexed)
      Op(
        table: 'category',
        id: c.id,
        hlc: 0,
        by: '',
        row: {'name': c.name, 'colour': c.colour, 'archived': 0, 'sort': i},
      ),
  ]);

  static String _name(String name) {
    final n = name.trim();
    if (n.isEmpty || n.length > 60) {
      throw ArgumentError('a category name is 1 to 60 characters');
    }
    return n;
  }

  static String _col(String colour) {
    if (!_colour.hasMatch(colour)) {
      throw ArgumentError('a colour is # and six hex digits');
    }
    return colour;
  }

  Future<String> create({
    required String name,
    String colour = '#7D8491',
  }) async {
    final row = {
      'name': _name(name),
      'colour': _col(colour),
      'archived': 0,
      'sort': await _nextSort(),
    };
    final id = newId();
    await store.writeLocal([LocalChange(table: 'category', id: id, row: row)]);
    return id;
  }

  Future<int> _nextSort() async {
    final r = await db
        .customSelect('SELECT max(sort) AS m FROM category')
        .getSingle();
    final m = r.data['m'];
    return m is int ? m + 1 : 0;
  }

  Future<void> update(
    String id, {
    String? name,
    String? colour,
    int? sort,
    bool? archived,
    bool? deleted,
  }) async {
    final stored = await store.read('category', id);
    if (stored == null) throw ArgumentError('no category $id');
    final row = {
      ...stored.row,
      if (name != null) 'name': _name(name),
      if (colour != null) 'colour': _col(colour),
      'sort': ?sort,
      if (archived != null) 'archived': archived ? 1 : 0,
    };
    await store.writeLocal([
      LocalChange(
        table: 'category',
        id: id,
        row: row,
        deleted: deleted ?? stored.deleted,
      ),
    ]);
  }

  Future<void> setArchived(String id, bool archived) =>
      update(id, archived: archived);

  /// Always allowed.
  Future<void> delete(String id) => update(id, deleted: true);

  Stream<List<CategoryRow>> watchAll() =>
      (db.select(db.categories)
            ..where((c) => c.deleted.equals(false))
            ..orderBy([
              (c) => OrderingTerm(expression: c.archived),
              (c) => OrderingTerm(expression: c.sort),
              (c) => OrderingTerm(expression: c.name),
            ]))
          .watch();

  Future<CategoryRow?> byId(String id) => (db.select(
    db.categories,
  )..where((c) => c.id.equals(id) & c.deleted.equals(false))).getSingleOrNull();
}
