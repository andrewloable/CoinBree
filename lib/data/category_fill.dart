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

  /// The live income and expense transactions with this name and no live
  /// category.
  final List<String> ids;
}

// Live, named income and expense rows with no category, or one that is
// deleted or missing: they show no category.
const _blank = '''
blank AS (
  SELECT t.id, t.name FROM txn t
  LEFT JOIN category cur ON cur.id = t.category_id
  WHERE t.deleted = 0 AND t.kind IN ('expense', 'income') AND t.name <> ''
    AND (cur.id IS NULL OR cur.deleted = 1)
)''';

const _sql =
    '''
WITH $usualCategoryCte, $_blank
SELECT b.name AS name, u.category_id AS category_id, c.name AS category_name,
  group_concat(b.id, ',') AS ids, count(*) AS n
FROM blank b
JOIN usual u ON u.name = b.name
JOIN category c ON c.id = u.category_id
GROUP BY b.name, u.category_id, c.name
ORDER BY n DESC, b.name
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
  /// without a live category; returns how many were filled. A category set
  /// since the preview is never replaced.
  Future<int> apply(List<FillProposal> proposals) async {
    final blank = {
      for (final r
          in await db.customSelect('WITH $_blank SELECT id FROM blank').get())
        r.data['id'] as String,
    };
    final fill = {
      for (final p in proposals)
        for (final id in p.ids)
          if (blank.contains(id)) id: p.categoryId,
    };
    await txns.setCategories(fill);
    return fill.length;
  }

  /// Fills every blank transaction whose name has a usual category, with
  /// no preview: run at each app start.
  Future<int> fillAll() async => apply(await proposals());
}
