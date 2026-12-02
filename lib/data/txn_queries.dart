import 'package:drift/drift.dart';

import 'app_database.dart';

/// What the Transactions screen asks for. Dates are YYYY-MM-DD, inclusive.
final class TxnFilter {
  const TxnFilter({
    this.search = '',
    this.accountId,
    this.categoryId,
    this.noCategory = false,
    this.fromDate,
    this.toDate,
  });

  final String search;
  final String? accountId;
  final String? categoryId;

  /// Rows with no live category. Takes precedence over [categoryId].
  final bool noCategory;
  final String? fromDate;
  final String? toDate;

  (String, String?, String?, bool, String?, String?) get _key =>
      (search, accountId, categoryId, noCategory, fromDate, toDate);

  @override
  bool operator ==(Object other) => other is TxnFilter && other._key == _key;

  @override
  int get hashCode => _key.hashCode;
}

final class TxnItem {
  const TxnItem({
    required this.row,
    required this.accountName,
    required this.currency,
    this.toAccountName,
    this.toCurrency,
    this.categoryName,
    this.categoryColour,
  });

  final TxnRow row;
  final String accountName;

  /// The currency of account_id.
  final String currency;
  final String? toAccountName;
  final String? toCurrency;

  /// Null when there is no category or it is deleted.
  final String? categoryName;
  final String? categoryColour;
}

final class MonthSummary {
  const MonthSummary(this.currency, this.incomeMinor, this.spendingMinor);
  final String currency;
  final int incomeMinor;
  final int spendingMinor;

  /// What is left: income minus spending; below zero when overspent.
  int get netMinor => incomeMinor - spendingMinor;
}

/// Read only. Deleted rows are never listed, and nothing adds amounts of
/// different currencies.
final class TxnQueries {
  TxnQueries(this.db);

  final AppDatabase db;

  Set<ResultSetImplementation<dynamic, dynamic>> get _reads => {
    db.txn,
    db.accounts,
    db.categories,
  };

  (String, List<Variable<Object>>) _where(TxnFilter f) {
    final parts = ['t.deleted = 0'];
    final vars = <Variable<Object>>[];
    if (f.search.isNotEmpty) {
      // instr, not LIKE, so % and _ in the text are ordinary characters.
      parts.add('instr(lower(t.name), lower(?)) > 0');
      vars.add(Variable.withString(f.search));
    }
    if (f.accountId != null) {
      parts.add('(t.account_id = ? OR t.to_account_id = ?)');
      vars.addAll([
        Variable.withString(f.accountId!),
        Variable.withString(f.accountId!),
      ]);
    }
    if (f.noCategory) {
      parts.add('(t.category_id IS NULL OR c.id IS NULL OR c.deleted = 1)');
    } else if (f.categoryId != null) {
      parts.add('t.category_id = ?');
      vars.add(Variable.withString(f.categoryId!));
    }
    if (f.fromDate != null) {
      parts.add('t.date >= ?');
      vars.add(Variable.withString(f.fromDate!));
    }
    if (f.toDate != null) {
      parts.add('t.date <= ?');
      vars.add(Variable.withString(f.toDate!));
    }
    return (parts.join(' AND '), vars);
  }

  static const _from = '''
FROM txn t
LEFT JOIN account a ON a.id = t.account_id
LEFT JOIN account ta ON ta.id = t.to_account_id
LEFT JOIN category c ON c.id = t.category_id
''';

  TxnItem _item(QueryRow r) {
    final d = r.data;
    return TxnItem(
      row: db.txn.map(d),
      accountName: d['account_name'] as String? ?? '',
      currency: d['account_currency'] as String? ?? '',
      toAccountName: d['to_account_name'] as String?,
      toCurrency: d['to_currency'] as String?,
      categoryName: d['category_name'] as String?,
      categoryColour: d['category_colour'] as String?,
    );
  }

  /// Newest first: date, then created_at, then id, all descending.
  Stream<List<TxnItem>> watchPage(TxnFilter filter, {required int limit}) {
    final (where, vars) = _where(filter);
    return db
        .customSelect(
          'SELECT t.*, a.name AS account_name, a.currency AS account_currency, '
          'ta.name AS to_account_name, ta.currency AS to_currency, '
          'CASE WHEN c.deleted = 0 THEN c.name END AS category_name, '
          'CASE WHEN c.deleted = 0 THEN c.colour END AS category_colour '
          '$_from WHERE $where '
          'ORDER BY t.date DESC, t.created_at DESC, t.id DESC LIMIT ?',
          variables: [...vars, Variable.withInt(limit)],
          readsFrom: _reads,
        )
        .map(_item)
        .watch();
  }

  Future<int> count(TxnFilter filter) async {
    final (where, vars) = _where(filter);
    final r = await db
        .customSelect(
          'SELECT count(*) AS n $_from WHERE $where',
          variables: vars,
          readsFrom: _reads,
        )
        .getSingle();
    return r.data['n'] as int;
  }

  Stream<List<TxnItem>> watchLatest(int n) =>
      watchPage(const TxnFilter(), limit: n);

  /// Income and spending in [yearMonth] (YYYY-MM), per currency of the
  /// account. Transfers count as neither.
  Stream<List<MonthSummary>> watchMonth(String yearMonth) => db
      .customSelect(
        'SELECT a.currency AS currency, '
        "sum(CASE WHEN t.kind = 'income' THEN t.amount_minor ELSE 0 END) AS income, "
        "sum(CASE WHEN t.kind = 'expense' THEN t.amount_minor ELSE 0 END) AS spending "
        'FROM txn t JOIN account a ON a.id = t.account_id '
        "WHERE t.deleted = 0 AND t.kind IN ('income', 'expense') "
        'AND substr(t.date, 1, 7) = ? '
        'GROUP BY a.currency ORDER BY a.currency',
        variables: [Variable.withString(yearMonth)],
        readsFrom: _reads,
      )
      .map(
        (r) => MonthSummary(
          r.data['currency'] as String,
          r.data['income'] as int,
          r.data['spending'] as int,
        ),
      )
      .watch();
}
