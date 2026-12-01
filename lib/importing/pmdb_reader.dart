import 'package:sqlite3/sqlite3.dart';

// Plain records of the PocketMoney tables, read once so that everything
// after the reader is pure code. Every ID is opaque text.

final class PmCurrency {
  const PmCurrency({
    required this.id,
    this.lastModificationDate,
    this.code,
    this.changeRate,
  });
  final String id;
  final String? lastModificationDate;
  final String? code;

  /// As typed, in main-currency units per one unit; text even when the file
  /// stores a number.
  final String? changeRate;
}

final class PmAccount {
  const PmAccount({
    required this.id,
    this.sqlId,
    this.lastModificationDate,
    this.name,
    this.type,
    this.currency,
    this.includedInTotal,
    this.hidden,
    this.number,
    this.index,
  });
  final String id;
  final int? sqlId;
  final String? lastModificationDate;
  final String? name;
  final String? type;
  final String? currency;
  final int? includedInTotal;
  final int? hidden;
  final String? number;
  final int? index;
}

final class PmCategory {
  const PmCategory({
    required this.id,
    this.sqlId,
    this.lastModificationDate,
    this.name,
    this.parent,
    this.color,
    this.index,
  });
  final String id;
  final int? sqlId;
  final String? lastModificationDate;
  final String? name;
  final String? parent;
  final String? color;
  final int? index;
}

final class PmTransaction {
  const PmTransaction({
    required this.id,
    this.sqlId,
    this.lastModificationDate,
    this.account,
    this.date,
    this.name,
    this.index,
    this.useSumOfSplits,
    this.amount,
  });
  final String id;
  final int? sqlId;
  final String? lastModificationDate;
  final String? account;
  final String? date;
  final String? name;
  final int? index;
  final int? useSumOfSplits;
  final String? amount;
}

final class PmSplit {
  const PmSplit({
    required this.id,
    this.sqlId,
    this.lastModificationDate,
    this.transaction,
    this.index,
    this.amount,
    this.category,
    this.linkedSplit,
  });
  final String id;
  final int? sqlId;
  final String? lastModificationDate;
  final String? transaction;
  final int? index;
  final String? amount;
  final String? category;
  final String? linkedSplit;
}

final class PmDeleted {
  const PmDeleted({required this.id, this.date});
  final String id;
  final String? date;
}

final class PmdbData {
  const PmdbData({
    required this.currencies,
    required this.accounts,
    required this.categories,
    required this.transactions,
    required this.splits,
    required this.deleted,
    required this.rowsWithoutId,
  });
  final List<PmCurrency> currencies;
  final List<PmAccount> accounts;
  final List<PmCategory> categories;
  final List<PmTransaction> transactions;
  final List<PmSplit> splits;
  final List<PmDeleted> deleted;

  /// Rows whose ID was null or empty, left out.
  final int rowsWithoutId;
}

/// The file is not a library this version can read.
final class PmdbFormatError implements Exception {
  const PmdbFormatError(this.missing);

  /// What is missing: a table, a table.column, or "a SQLite database".
  final String missing;

  @override
  String toString() =>
      'Not a PocketMoney library this version can read (missing $missing)';
}

/// The tables and the columns read from each.
const _columns = <String, List<String>>{
  'ICCurrency': ['ID', 'lastModificationDate', 'code', 'changeRate'],
  'ICAccount': [
    'sqlID', 'ID', 'lastModificationDate', 'name', 'type', 'currency', //
    'includedInTotal', 'hidden', 'number', 'index',
  ],
  'ICCategory': [
    'sqlID', 'ID', 'lastModificationDate', 'name', 'parent', 'color', //
    'index',
  ],
  'ICTransaction': [
    'sqlID', 'ID', 'lastModificationDate', 'account', 'date', 'name', //
    'index', 'useSumOfSplits', 'amount',
  ],
  'ICTransactionSplit': [
    'sqlID', 'ID', 'lastModificationDate', 'transaction', 'index', //
    'amount', 'category', 'linkedSplit',
  ],
  'LADeletedID': ['ID', 'date'],
};

/// Reads a PocketMoney library, opened read-only. Checks every table and
/// column first and throws [PmdbFormatError] before reading any row.
PmdbData readPmdb(String path) {
  final Database db;
  try {
    db = sqlite3.open(path, mode: OpenMode.readOnly);
  } on SqliteException {
    throw const PmdbFormatError('a SQLite database');
  }
  try {
    for (final MapEntry(key: table, value: cols) in _columns.entries) {
      final ResultSet info;
      try {
        info = db.select('PRAGMA table_info("$table")');
      } on SqliteException {
        throw const PmdbFormatError('a SQLite database');
      }
      if (info.isEmpty) throw PmdbFormatError(table);
      final have = {for (final r in info) r['name'] as String};
      for (final c in cols) {
        if (!have.contains(c)) throw PmdbFormatError('$table.$c');
      }
    }
    var withoutId = 0;
    List<T> read<T>(
      String table,
      String order,
      T Function(Row r, String id) f,
    ) {
      final cols = _columns[table]!.map((c) => '"$c"').join(', ');
      final out = <T>[];
      for (final r in db.select('SELECT $cols FROM "$table" ORDER BY $order')) {
        final id = r['ID'] as String?;
        if (id == null || id.isEmpty) {
          withoutId++;
        } else {
          out.add(f(r, id));
        }
      }
      return out;
    }

    return PmdbData(
      currencies: read(
        'ICCurrency',
        'rowid',
        (r, id) => PmCurrency(
          id: id,
          lastModificationDate: r['lastModificationDate'] as String?,
          code: r['code'] as String?,
          changeRate: switch (r['changeRate']) {
            final String s => s,
            final num n => '$n',
            _ => null,
          },
        ),
      ),
      accounts: read(
        'ICAccount',
        'sqlID',
        (r, id) => PmAccount(
          id: id,
          sqlId: r['sqlID'] as int?,
          lastModificationDate: r['lastModificationDate'] as String?,
          name: r['name'] as String?,
          type: r['type'] as String?,
          currency: r['currency'] as String?,
          includedInTotal: r['includedInTotal'] as int?,
          hidden: r['hidden'] as int?,
          number: r['number'] as String?,
          index: r['index'] as int?,
        ),
      ),
      categories: read(
        'ICCategory',
        'sqlID',
        (r, id) => PmCategory(
          id: id,
          sqlId: r['sqlID'] as int?,
          lastModificationDate: r['lastModificationDate'] as String?,
          name: r['name'] as String?,
          parent: r['parent'] as String?,
          color: r['color'] as String?,
          index: r['index'] as int?,
        ),
      ),
      transactions: read(
        'ICTransaction',
        'sqlID',
        (r, id) => PmTransaction(
          id: id,
          sqlId: r['sqlID'] as int?,
          lastModificationDate: r['lastModificationDate'] as String?,
          account: r['account'] as String?,
          date: r['date'] as String?,
          name: r['name'] as String?,
          index: r['index'] as int?,
          useSumOfSplits: r['useSumOfSplits'] as int?,
          amount: r['amount'] as String?,
        ),
      ),
      splits: read(
        'ICTransactionSplit',
        'sqlID',
        (r, id) => PmSplit(
          id: id,
          sqlId: r['sqlID'] as int?,
          lastModificationDate: r['lastModificationDate'] as String?,
          transaction: r['transaction'] as String?,
          index: r['index'] as int?,
          amount: r['amount'] as String?,
          category: r['category'] as String?,
          linkedSplit: r['linkedSplit'] as String?,
        ),
      ),
      deleted: read(
        'LADeletedID',
        'rowid',
        (r, id) => PmDeleted(id: id, date: r['date'] as String?),
      ),
      rowsWithoutId: withoutId,
    );
  } finally {
    db.close();
  }
}
