import 'package:drift/drift.dart';

import 'app_database.dart';
import 'ids.dart';
import 'row_store.dart';

enum AccountType { cash, bank, savings, card, asset, other }

/// The account has transactions, so it cannot be deleted or change currency.
final class AccountInUse implements Exception {
  const AccountInUse();
}

final class AccountView {
  const AccountView({
    required this.id,
    required this.name,
    required this.type,
    required this.currency,
    required this.openingBalanceMinor,
    required this.inTotal,
    required this.archived,
    required this.note,
    required this.sort,
    required this.balanceMinor,
    required this.shownArchived,
  });

  final String id;
  final String name;
  final AccountType type;
  final String currency;
  final int openingBalanceMinor;
  final bool inTotal;
  final bool archived;
  final String note;
  final int sort;
  final int balanceMinor;

  /// Archived, or deleted on another device while it still has transactions.
  final bool shownArchived;
}

final class CurrencyTotal {
  const CurrencyTotal(this.currency, this.totalMinor);
  final String currency;
  final int totalMinor;
}

final _currency = RegExp(r'^[A-Z]{3}$');

// The balance is always calculated, never stored: opening balance, plus
// incomes, minus expenses and transfers out (amount_minor), plus transfers
// in (to_amount_minor), over rows that are not deleted.
const _accountsSql = '''
SELECT a.*, a.opening_balance_minor + COALESCE((
    SELECT sum(
      CASE WHEN t.account_id = a.id THEN
        CASE t.kind WHEN 'income' THEN t.amount_minor ELSE -t.amount_minor END
      ELSE 0 END
      + CASE WHEN t.kind = 'transfer' AND t.to_account_id = a.id
          THEN t.to_amount_minor ELSE 0 END)
    FROM txn t
    WHERE t.deleted = 0 AND (t.account_id = a.id OR t.to_account_id = a.id)
  ), 0) AS balance,
  EXISTS (
    SELECT 1 FROM txn t
    WHERE t.deleted = 0 AND (t.account_id = a.id OR t.to_account_id = a.id)
  ) AS used
FROM account a
''';

final class AccountRepository {
  AccountRepository(this.db, this.store);

  final AppDatabase db;
  final RowStore store;

  static String _name(String name) {
    final n = name.trim();
    if (n.isEmpty || n.length > 100) {
      throw ArgumentError('an account name is 1 to 100 characters');
    }
    return n;
  }

  static String _cur(String currency) {
    final c = currency.toUpperCase();
    if (!_currency.hasMatch(c)) {
      throw ArgumentError('a currency is three letters');
    }
    return c;
  }

  Future<String> create({
    required String name,
    required AccountType type,
    required String currency,
    int openingBalanceMinor = 0,
    bool inTotal = true,
    String note = '',
  }) async {
    final row = {
      'name': _name(name),
      'type': type.name,
      'currency': _cur(currency),
      'opening_balance_minor': openingBalanceMinor,
      'in_total': inTotal ? 1 : 0,
      'archived': 0,
      'note': note,
      'sort': await _nextSort(),
    };
    final id = newId();
    await store.writeLocal([LocalChange(table: 'account', id: id, row: row)]);
    return id;
  }

  Future<int> _nextSort() async {
    final r = await db
        .customSelect('SELECT max(sort) AS m FROM account')
        .getSingle();
    final m = r.data['m'];
    return m is int ? m + 1 : 0;
  }

  Future<void> update(
    String id, {
    String? name,
    AccountType? type,
    String? currency,
    int? openingBalanceMinor,
    bool? inTotal,
    String? note,
    int? sort,
    bool? archived,
  }) async {
    final stored = await store.read('account', id);
    if (stored == null) throw ArgumentError('no account $id');
    final row = {...stored.row};
    if (currency != null) {
      final c = _cur(currency);
      if (c != row['currency'] && await hasTransactions(id)) {
        throw const AccountInUse();
      }
      row['currency'] = c;
    }
    if (name != null) row['name'] = _name(name);
    if (type != null) row['type'] = type.name;
    if (openingBalanceMinor != null) {
      row['opening_balance_minor'] = openingBalanceMinor;
    }
    if (inTotal != null) row['in_total'] = inTotal ? 1 : 0;
    if (note != null) row['note'] = note;
    if (sort != null) row['sort'] = sort;
    if (archived != null) row['archived'] = archived ? 1 : 0;
    await store.writeLocal([
      LocalChange(table: 'account', id: id, row: row, deleted: stored.deleted),
    ]);
  }

  Future<void> setArchived(String id, bool archived) =>
      update(id, archived: archived);

  Future<bool> hasTransactions(String id) async {
    final r = await db
        .customSelect(
          'SELECT EXISTS (SELECT 1 FROM txn WHERE deleted = 0 '
          'AND (account_id = ?1 OR to_account_id = ?1)) AS used',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    return r.data['used'] == 1;
  }

  /// Only an account without transactions can be deleted; others are
  /// archived instead.
  Future<void> delete(String id) async {
    if (await hasTransactions(id)) throw const AccountInUse();
    final stored = await store.read('account', id);
    if (stored == null) return;
    await store.writeLocal([
      LocalChange(table: 'account', id: id, row: stored.row, deleted: true),
    ]);
  }

  static AccountView _view(QueryRow r) {
    final d = r.data;
    final archived = d['archived'] == 1;
    return AccountView(
      id: d['id'] as String,
      name: d['name'] as String,
      type: AccountType.values.firstWhere(
        (t) => t.name == d['type'],
        orElse: () => AccountType.other,
      ),
      currency: d['currency'] as String,
      openingBalanceMinor: d['opening_balance_minor'] as int,
      inTotal: d['in_total'] == 1,
      archived: archived,
      note: d['note'] as String,
      sort: d['sort'] as int,
      balanceMinor: d['balance'] as int,
      shownArchived: archived || d['deleted'] == 1,
    );
  }

  Selectable<AccountView> _select({String? id}) => db
      .customSelect(
        'SELECT * FROM ($_accountsSql) '
        'WHERE (deleted = 0 OR used = 1)${id == null ? '' : ' AND id = ?'} '
        'ORDER BY (archived = 1 OR deleted = 1), sort, name',
        variables: [if (id != null) Variable.withString(id)],
        readsFrom: {db.accounts, db.txn},
      )
      .map(_view);

  /// Every account that is not deleted, plus deleted ones that still have
  /// transactions (shown as archived). Not archived first, then sort, name.
  Stream<List<AccountView>> watchAll() => _select().watch();

  Future<AccountView?> byId(String id) => _select(id: id).getSingleOrNull();

  /// One total per currency over the accounts included in the total.
  /// Amounts of different currencies are never added together.
  Stream<List<CurrencyTotal>> watchTotals() => watchAll().map((accounts) {
    final sums = <String, int>{};
    for (final a in accounts.where((a) => a.inTotal)) {
      sums[a.currency] = (sums[a.currency] ?? 0) + a.balanceMinor;
    }
    final codes = sums.keys.toList()..sort();
    return [for (final c in codes) CurrencyTotal(c, sums[c]!)];
  });
}
