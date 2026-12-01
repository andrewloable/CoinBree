import 'app_database.dart';

/// An operation's row: the column names as keys, without id, hlc, hlc_by and
/// deleted (which travel beside it), booleans as 0 or 1.

int _b(bool v) => v ? 1 : 0;

Map<String, Object?> accountToRow(AccountRow r) => {
  'name': r.name,
  'type': r.type,
  'currency': r.currency,
  'opening_balance_minor': r.openingBalanceMinor,
  'in_total': _b(r.inTotal),
  'archived': _b(r.archived),
  'note': r.note,
  'sort': r.sort,
};

Map<String, Object?> categoryToRow(CategoryRow r) => {
  'name': r.name,
  'colour': r.colour,
  'archived': _b(r.archived),
  'sort': r.sort,
};

Map<String, Object?> txnToRow(TxnRow r) => {
  'kind': r.kind,
  'amount_minor': r.amountMinor,
  'name': r.name,
  'account_id': r.accountId,
  'to_account_id': r.toAccountId,
  'to_amount_minor': r.toAmountMinor,
  'category_id': r.categoryId,
  'date': r.date,
  'created_at': r.createdAt,
};

Map<String, Object?> currencyToRow(CurrencyRow r) => {
  'rate': r.rate,
  'main': _b(r.main),
};

Map<String, Object?> deviceToRow(DeviceRow r) => {
  'name': r.name,
  'platform': r.platform,
};

enum _Col { text, int, bool, textOrNull, intOrNull }

/// The synced tables and their row columns.
const rowColumns = <String, Map<String, _Col>>{
  'account': {
    'name': _Col.text,
    'type': _Col.text,
    'currency': _Col.text,
    'opening_balance_minor': _Col.int,
    'in_total': _Col.bool,
    'archived': _Col.bool,
    'note': _Col.text,
    'sort': _Col.int,
  },
  'category': {
    'name': _Col.text,
    'colour': _Col.text,
    'archived': _Col.bool,
    'sort': _Col.int,
  },
  'txn': {
    'kind': _Col.text,
    'amount_minor': _Col.int,
    'name': _Col.text,
    'account_id': _Col.text,
    'to_account_id': _Col.textOrNull,
    'to_amount_minor': _Col.intOrNull,
    'category_id': _Col.textOrNull,
    'date': _Col.text,
    'created_at': _Col.int,
  },
  'device': {'name': _Col.text, 'platform': _Col.text},
  'currency': {'rate': _Col.text, 'main': _Col.bool},
};

/// The column that holds a synced table's identity: an operation's id.
String keyColumn(String table) => table == 'currency' ? 'code' : 'id';

final _currencyCode = RegExp(r'^[A-Z]{3}$');
final _storedRate = RegExp(r'^(\d+(\.\d{1,10})?)?$');

/// A currency's identity is its three-letter code.
bool isValidId(String table, String id) =>
    table != 'currency' || _currencyCode.hasMatch(id);

final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');

bool _typed(_Col c, Object? v) => switch (c) {
  _Col.text => v is String && v.length <= 200,
  _Col.int => v is int,
  _Col.bool => v == 0 || v == 1,
  _Col.textOrNull => v == null || (v is String && v.length <= 200),
  _Col.intOrNull => v == null || v is int,
};

/// True only for a row with exactly [table]'s keys and well-typed values.
bool isValidRow(String table, Map<String, Object?> row) {
  final cols = rowColumns[table];
  if (cols == null || row.length != cols.length) return false;
  for (final e in cols.entries) {
    if (!row.containsKey(e.key) || !_typed(e.value, row[e.key])) return false;
  }
  if (table == 'currency') return _storedRate.hasMatch(row['rate'] as String);
  if (table != 'txn') return true;
  final kind = row['kind'];
  final amount = row['amount_minor'] as int;
  final to = row['to_account_id'];
  final toAmount = row['to_amount_minor'] as int?;
  if (amount < 0 || !_date.hasMatch(row['date'] as String)) return false;
  return switch (kind) {
    'transfer' => to != null && toAmount != null && toAmount >= 0,
    'expense' || 'income' => to == null && toAmount == null,
    _ => false,
  };
}
