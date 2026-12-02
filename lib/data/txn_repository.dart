import '../sync/op.dart';
import 'account_repository.dart';
import 'app_database.dart';
import 'ids.dart';
import 'money.dart';
import 'row_store.dart';

enum TxnKind { expense, income, transfer }

final _date = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

bool _realDate(String s) {
  final m = _date.firstMatch(s);
  if (m == null) return false;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  final dt = DateTime.utc(y, mo, d);
  return dt.year == y && dt.month == mo && dt.day == d;
}

/// Expenses, incomes and transfers. Amounts are always positive; kind gives
/// the direction. A deletion keeps the row so it can reach other devices.
final class TxnRepository {
  TxnRepository(this.db, this.store, this.accounts, {int Function()? nowMs})
    : _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch);

  final AppDatabase db;
  final RowStore store;
  final AccountRepository accounts;
  final int Function() _nowMs;

  Future<String> _currencyOf(String accountId) async {
    final a = await store.read('account', accountId);
    if (a == null || a.deleted) throw ArgumentError('no account $accountId');
    return a.row['currency'] as String;
  }

  /// Checks every rule and returns the whole row. [toAmountMinor] is the
  /// value the caller gave, or null to derive it.
  Future<Map<String, Object?>> _row({
    required TxnKind kind,
    required int amountMinor,
    required String name,
    required String accountId,
    required String? toAccountId,
    required int? toAmountMinor,
    required int? storedToAmount,
    required String? categoryId,
    required String date,
    required int createdAt,
  }) async {
    void check(bool ok, String what) {
      if (!ok) throw ArgumentError(what);
    }

    bool amountOk(int a) => a >= 0 && a <= maxAmountMinor;
    check(amountOk(amountMinor), 'the amount is 0 to $maxAmountMinor');
    final n = name.trim();
    check(n.length <= 200, 'the name is at most 200 characters');
    check(_realDate(date), 'the date is a real YYYY-MM-DD date');
    final from = await _currencyOf(accountId);
    if (categoryId != null) {
      final c = await store.read('category', categoryId);
      check(c != null && !c.deleted, 'no category $categoryId');
    }
    int? toAmount;
    if (kind == TxnKind.transfer) {
      check(toAccountId != null, 'a transfer needs a second account');
      check(toAccountId != accountId, 'a transfer needs two accounts');
      final to = await _currencyOf(toAccountId!);
      if (to == from) {
        check(
          toAmountMinor == null || toAmountMinor == amountMinor,
          'one currency: both amounts are equal',
        );
        toAmount = amountMinor;
      } else {
        toAmount = toAmountMinor ?? storedToAmount;
        check(toAmount != null, 'two currencies: both amounts are needed');
        check(amountOk(toAmount!), 'the amount is 0 to $maxAmountMinor');
      }
    }
    final transfer = kind == TxnKind.transfer;
    return {
      'kind': kind.name,
      'amount_minor': amountMinor,
      'name': n,
      'account_id': accountId,
      'to_account_id': transfer ? toAccountId : null,
      'to_amount_minor': toAmount,
      'category_id': transfer ? null : categoryId,
      'date': date,
      'created_at': createdAt,
    };
  }

  Future<String> _add(Map<String, Object?> row) async {
    final id = newId();
    await store.writeLocal([LocalChange(table: 'txn', id: id, row: row)]);
    return id;
  }

  Future<String> addEntry({
    required TxnKind kind,
    required int amountMinor,
    required String accountId,
    String name = '',
    String? categoryId,
    required String date,
  }) async {
    if (kind == TxnKind.transfer) {
      throw ArgumentError('use addTransfer for a transfer');
    }
    return _add(
      await _row(
        kind: kind,
        amountMinor: amountMinor,
        name: name,
        accountId: accountId,
        toAccountId: null,
        toAmountMinor: null,
        storedToAmount: null,
        categoryId: categoryId,
        date: date,
        createdAt: _nowMs(),
      ),
    );
  }

  Future<String> addTransfer({
    required int amountMinor,
    required String fromAccountId,
    required String toAccountId,
    int? toAmountMinor,
    String name = '',
    required String date,
  }) async => _add(
    await _row(
      kind: TxnKind.transfer,
      amountMinor: amountMinor,
      name: name,
      accountId: fromAccountId,
      toAccountId: toAccountId,
      toAmountMinor: toAmountMinor,
      storedToAmount: null,
      categoryId: null,
      date: date,
      createdAt: _nowMs(),
    ),
  );

  Future<Op> _stored(String id) async =>
      await store.read('txn', id) ?? (throw StateError('no transaction $id'));

  /// Rewrites the whole row with the given fields changed. created_at never
  /// changes; leaving transfer clears the two to_ columns.
  Future<void> update(
    String id, {
    TxnKind? kind,
    int? amountMinor,
    String? name,
    String? accountId,
    String? toAccountId,
    int? toAmountMinor,
    String? categoryId,
    bool clearCategory = false,
    String? date,
  }) async {
    final stored = await _stored(id);
    final s = stored.row;
    final k = kind ?? TxnKind.values.firstWhere((v) => v.name == s['kind']);
    final row = await _row(
      kind: k,
      amountMinor: amountMinor ?? s['amount_minor'] as int,
      name: name ?? s['name'] as String,
      accountId: accountId ?? s['account_id'] as String,
      toAccountId: toAccountId ?? s['to_account_id'] as String?,
      toAmountMinor: toAmountMinor,
      storedToAmount: s['to_amount_minor'] as int?,
      categoryId: clearCategory
          ? null
          : categoryId ?? s['category_id'] as String?,
      date: date ?? s['date'] as String,
      createdAt: s['created_at'] as int,
    );
    await store.writeLocal([
      LocalChange(table: 'txn', id: id, row: row, deleted: stored.deleted),
    ]);
  }

  /// Sets the category of every transaction in [categoryById] in one local
  /// write, so the changes sync together. Nothing else in the rows changes.
  Future<void> setCategories(Map<String, String> categoryById) async {
    if (categoryById.isEmpty) return;
    final changes = <LocalChange>[];
    for (final MapEntry(key: id, value: category) in categoryById.entries) {
      final stored = await _stored(id);
      changes.add(
        LocalChange(
          table: 'txn',
          id: id,
          row: {...stored.row, 'category_id': category},
          deleted: stored.deleted,
        ),
      );
    }
    await store.writeLocal(changes);
  }

  Future<void> _mark(String id, bool deleted) async {
    final row = (await _stored(id)).row;
    await store.writeLocal([
      LocalChange(table: 'txn', id: id, row: row, deleted: deleted),
    ]);
  }

  Future<void> delete(String id) => _mark(id, true);

  Future<void> restore(String id) => _mark(id, false);

  /// Includes deleted rows.
  Future<TxnRow?> byId(String id) =>
      (db.select(db.txn)..where((t) => t.id.equals(id))).getSingleOrNull();
}
