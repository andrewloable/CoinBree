import 'package:drift/drift.dart';

import 'app_database.dart';

enum ReportPeriod { thisMonth, lastMonth, last3Months, thisYear, last12Months }

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Inclusive YYYY-MM-DD bounds of [p] around [today] (YYYY-MM-DD).
({String from, String to}) periodRange(ReportPeriod p, String today) {
  final t = DateTime.utc(
    int.parse(today.substring(0, 4)),
    int.parse(today.substring(5, 7)),
  );
  // Day 0 of the next month is the last day of this one.
  DateTime monthStart(int back) => DateTime.utc(t.year, t.month - back);
  final endOfMonth = DateTime.utc(t.year, t.month + 1, 0);
  final (from, to) = switch (p) {
    ReportPeriod.thisMonth => (monthStart(0), endOfMonth),
    ReportPeriod.lastMonth => (monthStart(1), DateTime.utc(t.year, t.month, 0)),
    ReportPeriod.last3Months => (monthStart(2), endOfMonth),
    ReportPeriod.thisYear => (
      DateTime.utc(t.year),
      DateTime.utc(t.year, 12, 31),
    ),
    ReportPeriod.last12Months => (monthStart(11), endOfMonth),
  };
  return (from: _ymd(from), to: _ymd(to));
}

final class CategorySlice {
  const CategorySlice(this.categoryId, this.name, this.colour, this.totalMinor);

  /// Null for the No category slice.
  final String? categoryId;
  final String name;
  final String colour;
  final int totalMinor;
}

final class NameTotal {
  const NameTotal(this.name, this.totalMinor, this.count);
  final String name;
  final int totalMinor;
  final int count;
}

final class MonthBar {
  const MonthBar(this.yearMonth, this.incomeMinor, this.spendingMinor);
  final String yearMonth;
  final int incomeMinor;
  final int spendingMinor;
}

/// Income and spending of the months of [year] (YYYY) among [bars].
({int income, int spending}) yearTotals(List<MonthBar> bars, String year) {
  var income = 0, spending = 0;
  for (final b in bars.where((b) => b.yearMonth.startsWith('$year-'))) {
    income += b.incomeMinor;
    spending += b.spendingMinor;
  }
  return (income: income, spending: spending);
}

/// The three fixed views of Insights. Every one is asked for one currency
/// and counts only live rows whose account has that currency, so amounts of
/// different currencies are never added together; transfers are left out.
final class Reports {
  Reports(this.db);

  final AppDatabase db;

  static const _from =
      'FROM txn t JOIN account a ON a.id = t.account_id AND a.currency = ? ';
  static const _rows = '${_from}WHERE t.deleted = 0 ';

  List<Variable<Object>> _vars(String currency, String from, String to) => [
    Variable.withString(currency),
    Variable.withString(from),
    Variable.withString(to),
  ];

  Future<List<QueryRow>> _select(String sql, List<Variable<Object>> vars) =>
      db.customSelect(sql, variables: vars).get();

  /// Runs [body] now and again whenever a transaction, account or category
  /// changes: a screen that stays open keeps current figures.
  Stream<T> watch<T>(Future<T> Function() body) => db
      .customSelect('SELECT 1', readsFrom: {db.txn, db.accounts, db.categories})
      .watch()
      .asyncMap((_) => body());

  Future<List<String>> currencies() async => [
    for (final r in await _select(
      'SELECT DISTINCT currency FROM account WHERE deleted = 0 '
      'ORDER BY currency',
      const [],
    ))
      r.read<String>('currency'),
  ];

  Future<List<CategorySlice>> spendingByCategory(
    String currency,
    ReportPeriod period,
    String today,
  ) async {
    final p = periodRange(period, today);
    // A null, deleted or missing category is one No category slice.
    final rows = await _select(
      'SELECT CASE WHEN c.deleted = 0 THEN c.id END AS cid, '
      'max(CASE WHEN c.deleted = 0 THEN c.name END) AS name, '
      'max(CASE WHEN c.deleted = 0 THEN c.colour END) AS colour, '
      'sum(t.amount_minor) AS total '
      '${_from}LEFT JOIN category c ON c.id = t.category_id '
      "WHERE t.deleted = 0 AND t.kind = 'expense' AND t.date BETWEEN ? AND ? "
      'GROUP BY cid',
      _vars(currency, p.from, p.to),
    );
    final out = [
      for (final r in rows)
        if (r.read<int>('total') != 0)
          CategorySlice(
            r.read<String?>('cid'),
            r.read<String?>('name') ?? 'No category',
            r.read<String?>('colour') ?? '#9E9E9E',
            r.read<int>('total'),
          ),
    ];
    out.sort(
      (a, b) => a.totalMinor != b.totalMinor
          ? b.totalMinor.compareTo(a.totalMinor)
          : a.name.compareTo(b.name),
    );
    return out;
  }

  Future<List<NameTotal>> spendingByName(
    String currency,
    ReportPeriod period,
    String today, {
    int top = 20,
  }) async {
    final p = periodRange(period, today);
    final rows = await _select(
      'SELECT t.name AS name, sum(t.amount_minor) AS total, count(*) AS n '
      '$_rows'
      "AND t.kind = 'expense' AND t.date BETWEEN ? AND ? "
      'GROUP BY t.name ORDER BY total DESC, t.name',
      _vars(currency, p.from, p.to),
    );
    final all = [
      for (final r in rows)
        NameTotal(
          r.read<String>('name').isEmpty ? 'No name' : r.read<String>('name'),
          r.read<int>('total'),
          r.read<int>('n'),
        ),
    ];
    if (all.length <= top) return all;
    final rest = all.skip(top);
    return [
      ...all.take(top),
      NameTotal(
        'Everything else',
        rest.fold(0, (s, n) => s + n.totalMinor),
        rest.fold(0, (s, n) => s + n.count),
      ),
    ];
  }

  /// Exactly 12 bars, oldest first, ending with the month of [today].
  Future<List<MonthBar>> incomeAgainstSpending(
    String currency,
    String today,
  ) async {
    final p = periodRange(ReportPeriod.last12Months, today);
    final rows = await _select(
      'SELECT substr(t.date, 1, 7) AS ym, '
      "sum(CASE WHEN t.kind = 'income' THEN t.amount_minor ELSE 0 END) AS inc, "
      "sum(CASE WHEN t.kind = 'expense' THEN t.amount_minor ELSE 0 END) AS sp "
      '$_rows'
      "AND t.kind IN ('income', 'expense') AND t.date BETWEEN ? AND ? "
      'GROUP BY ym',
      _vars(currency, p.from, p.to),
    );
    final byMonth = {
      for (final r in rows)
        r.read<String>('ym'): (r.read<int>('inc'), r.read<int>('sp')),
    };
    final first = DateTime.parse(p.from);
    return [
      for (var i = 0; i < 12; i++)
        () {
          final ym = _ymd(DateTime.utc(first.year, first.month + i))
              .substring(0, 7);
          final v = byMonth[ym] ?? (0, 0);
          return MonthBar(ym, v.$1, v.$2);
        }(),
    ];
  }

  Future<int> spendingTotal(
    String currency,
    ReportPeriod period,
    String today,
  ) async {
    final p = periodRange(period, today);
    final r = await db
        .customSelect(
          'SELECT coalesce(sum(t.amount_minor), 0) AS total '
          '$_rows'
          "AND t.kind = 'expense' AND t.date BETWEEN ? AND ?",
          variables: _vars(currency, p.from, p.to),
        )
        .getSingle();
    return r.read<int>('total');
  }
}
