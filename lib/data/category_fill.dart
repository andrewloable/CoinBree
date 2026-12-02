import 'app_database.dart';
import 'name_suggestions.dart' show usualCategoryCte;
import 'txn_repository.dart';

/// Blank transactions of one name, and the category they would get.
final class FillProposal {
  const FillProposal({
    required this.name,
    required this.categoryId,
    required this.categoryName,
    required this.ids,
  });

  final String name;
  final String categoryId;
  final String categoryName;

  /// The live income and expense transactions with this name and no
  /// category.
  final List<String> ids;
}

const _sql =
    '''
WITH $usualCategoryCte
SELECT t.name AS name, u.category_id AS category_id, c.name AS category_name,
  group_concat(t.id, ',') AS ids, count(*) AS n
FROM txn t
JOIN usual u ON u.name = t.name
JOIN category c ON c.id = u.category_id
WHERE t.deleted = 0 AND t.kind IN ('expense', 'income') AND t.name <> ''
  AND t.category_id IS NULL
GROUP BY t.name, u.category_id, c.name
ORDER BY n DESC, t.name
''';

/// Fills blank categories from names: each name's usual category (as the
/// suggestions use) for its transactions that have none. Nothing changes
/// until [apply].
final class CategoryFill {
  CategoryFill(this.db, this.txns);

  final AppDatabase db;
  final TxnRepository txns;

  /// One proposal per name that has blank transactions and a usual
  /// category, most transactions first.
  Future<List<FillProposal>> proposals() async => [
    for (final r in await db.customSelect(_sql).get())
      FillProposal(
        name: r.data['name'] as String,
        categoryId: r.data['category_id'] as String,
        categoryName: r.data['category_name'] as String,
        ids: (r.data['ids'] as String).split(','),
      ),
  ];

  /// Fills the transactions of [proposals] that are still live and still
  /// without a category; returns how many were filled. A category set since
  /// the preview is never replaced.
  Future<int> apply(List<FillProposal> proposals) async {
    final fill = <String, String>{};
    for (final p in proposals) {
      for (final id in p.ids) {
        final row = await txns.byId(id);
        if (row == null || row.deleted || row.categoryId != null) continue;
        fill[id] = p.categoryId;
      }
    }
    await txns.setCategories(fill);
    return fill.length;
  }
}
