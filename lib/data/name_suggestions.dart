import 'package:drift/drift.dart';

import 'app_database.dart';
import 'txn_repository.dart';

final class NameSuggestion {
  const NameSuggestion({
    required this.name,
    required this.kind,
    this.accountId,
    this.categoryId,
  });

  final String name;
  final TxnKind kind;

  /// Null when the remembered account is deleted or archived.
  final String? accountId;

  /// Null when there was none, or it is deleted.
  final String? categoryId;
}

// Each name's latest live income or expense row, and how often the name was
// used in the 90 days up to today. A query, not a table: nothing is stored.
const _sql = '''
WITH ranked AS (
  SELECT name, kind, account_id, category_id, date,
    row_number() OVER (
      PARTITION BY name ORDER BY date DESC, created_at DESC, id DESC) AS rn,
    sum(CASE WHEN date BETWEEN ?1 AND ?2 THEN 1 ELSE 0 END)
      OVER (PARTITION BY name) AS uses
  FROM txn
  WHERE deleted = 0 AND kind IN ('expense', 'income') AND name <> ''
)
SELECT r.name AS name, r.kind AS kind,
  CASE WHEN a.deleted = 0 AND a.archived = 0 THEN r.account_id END AS account_id,
  CASE WHEN c.deleted = 0 THEN r.category_id END AS category_id
FROM ranked r
LEFT JOIN account a ON a.id = r.account_id
LEFT JOIN category c ON c.id = r.category_id
WHERE r.rn = 1 AND (?3 = '' OR instr(lower(r.name), lower(?3)) > 0)
ORDER BY
  CASE WHEN substr(lower(r.name), 1, length(?3)) = lower(?3) THEN 0 ELSE 1 END,
  r.uses DESC, r.date DESC, r.name
LIMIT ?4
''';

/// The usual names, and what each one remembers from its last use.
final class NameSuggestions {
  NameSuggestions(this.db);

  final AppDatabase db;

  Future<List<NameSuggestion>> top({
    String filter = '',
    int limit = 12,
    required String today,
  }) async {
    // UTC, so a daylight-saving change cannot shift the day.
    final from = DateTime.parse('${today}T00:00:00Z')
        .subtract(const Duration(days: 89));
    final fromText = from.toIso8601String().substring(0, 10);
    final rows = await db
        .customSelect(
          _sql,
          variables: [
            Variable.withString(fromText),
            Variable.withString(today),
            Variable.withString(filter),
            Variable.withInt(limit),
          ],
        )
        .get();
    return [
      for (final r in rows)
        NameSuggestion(
          name: r.data['name'] as String,
          kind: TxnKind.values.byName(r.data['kind'] as String),
          accountId: r.data['account_id'] as String?,
          categoryId: r.data['category_id'] as String?,
        ),
    ];
  }
}
