import 'package:sqlite3/sqlite3.dart';

/// Builds a PocketMoney-shaped SQLite file from invented data. Real
/// PocketMoney libraries are personal data and are never used in tests.
final class PmdbFixture {
  PmdbFixture(String path) : _db = sqlite3.open(path) {
    _db.execute('''
      CREATE TABLE ICCurrency (ID TEXT, lastModificationDate TEXT, code TEXT, changeRate);
      CREATE TABLE ICAccount (sqlID INTEGER PRIMARY KEY, ID TEXT,
        lastModificationDate TEXT, name TEXT, type TEXT, currency TEXT,
        includedInTotal INTEGER, hidden INTEGER, number TEXT, "index" INTEGER);
      CREATE TABLE ICCategory (sqlID INTEGER PRIMARY KEY, ID TEXT,
        lastModificationDate TEXT, name TEXT, parent TEXT, color TEXT,
        "index" INTEGER);
      CREATE TABLE ICTransaction (sqlID INTEGER PRIMARY KEY, ID TEXT,
        lastModificationDate TEXT, account TEXT, date TEXT, name TEXT,
        "index" INTEGER, useSumOfSplits INTEGER, amount TEXT);
      CREATE TABLE ICTransactionSplit (sqlID INTEGER PRIMARY KEY, ID TEXT,
        lastModificationDate TEXT, "transaction" TEXT, "index" INTEGER,
        amount TEXT, category TEXT, linkedSplit TEXT);
      CREATE TABLE LADeletedID (ID TEXT, date TEXT);
    ''');
  }

  final Database _db;
  var _n = 0;
  String _id(String prefix) => '$prefix-${++_n}';

  static const stamp = '2026-11-01 10:00:00';

  /// [changeRate] may be text, a number, or null.
  String addCurrency({
    String? id,
    String code = 'PHP',
    String? modified = stamp,
    Object? changeRate = '1',
  }) {
    final i = id ?? _id('cur');
    _db.execute('INSERT INTO ICCurrency VALUES (?, ?, ?, ?)', [
      i,
      modified,
      code,
      changeRate,
    ]);
    return i;
  }

  String addAccount({
    String? id,
    int? sqlId,
    String? modified = stamp,
    String name = 'Wallet',
    String type = 'ICAccountType.CashAccount',
    required String currency,
    int? includedInTotal = 1,
    int? hidden = 0,
    String? number,
    int? index = 0,
  }) {
    final i = id ?? _id('acc');
    _db.execute('INSERT INTO ICAccount VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)', [
      sqlId,
      i,
      modified,
      name,
      type,
      currency,
      includedInTotal,
      hidden,
      number,
      index,
    ]);
    return i;
  }

  String addCategory({
    String? id,
    int? sqlId,
    String? modified = stamp,
    String name = 'Food',
    String? parent = 'top',
    String? color = '0.250000 0.500000 1.000000 1.000000',
    int? index = 0,
  }) {
    final i = id ?? _id('cat');
    _db.execute('INSERT INTO ICCategory VALUES (?, ?, ?, ?, ?, ?, ?)', [
      sqlId,
      i,
      modified,
      name,
      parent,
      color,
      index,
    ]);
    return i;
  }

  String addTransaction({
    String? id,
    int? sqlId,
    String? modified = stamp,
    required String account,
    String date = '2026-11-01',
    String? name = 'Groceries',
    int? index = 0,
    // The usual case: the amount lives in the splits.
    int? useSumOfSplits = 1,
    String? amount,
  }) {
    final i = id ?? _id('txn');
    _db.execute(
      'INSERT INTO ICTransaction VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [sqlId, i, modified, account, date, name, index, useSumOfSplits, amount],
    );
    return i;
  }

  String addSplit({
    String? id,
    int? sqlId,
    String? modified = stamp,
    required String transaction,
    int? index = 0,
    String? amount,
    String? category,
    String? linkedSplit,
  }) {
    final i = id ?? _id('spl');
    _db.execute(
      'INSERT INTO ICTransactionSplit VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [sqlId, i, modified, transaction, index, amount, category, linkedSplit],
    );
    return i;
  }

  void addDeleted(String id, {String? date = stamp}) =>
      _db.execute('INSERT INTO LADeletedID VALUES (?, ?)', [id, date]);

  void dropTable(String table) => _db.execute('DROP TABLE "$table"');

  void dropColumn(String table, String column) =>
      _db.execute('ALTER TABLE "$table" DROP COLUMN "$column"');

  /// Runs any statement, for tests that need an unusual shape.
  void execute(String sql) => _db.execute(sql);

  void close() => _db.close();
}
