import 'account_repository.dart';
import 'app_database.dart';
import 'rates.dart';
import 'row_store.dart';

final class CurrencyView {
  const CurrencyView({
    required this.code,
    required this.isMain,
    required this.rate,
    required this.inUse,
  });

  final String code;
  final bool isMain;

  /// 1 for the main currency; null when none is typed in.
  final Rate? rate;

  /// An account that is not deleted has this currency.
  final bool inUse;
}

final class CombinedTotal {
  const CombinedTotal(this.mainCurrency, this.totalMinor, this.withoutRate);

  final String mainCurrency;

  /// In minor units of the main currency.
  final int totalMinor;

  /// The per-currency totals that have no rate and are left out.
  final List<CurrencyTotal> withoutRate;
}

final _one = Rate(BigInt.one, 0);

/// The main currency, the typed-in rates and the one combined total. Rates
/// are synced rows; amounts are never changed by them.
final class CurrencyRepository {
  CurrencyRepository(this.db, this.store, this.accounts);

  final AppDatabase db;
  final RowStore store;
  final AccountRepository accounts;

  /// The row marked main with the greatest (hlc, hlc_by); with none marked,
  /// the oldest account's currency (account IDs are UUIDv7, so the smallest
  /// is the oldest, the same on every device). Null with no account.
  Future<String?> mainCurrency() async {
    final oldest = await db
        .customSelect(
          'SELECT currency FROM account WHERE deleted = 0 ORDER BY id LIMIT 1',
        )
        .getSingleOrNull();
    if (oldest == null) return null;
    final marked = await db
        .customSelect(
          'SELECT code FROM currency WHERE main = 1 AND deleted = 0 '
          'ORDER BY hlc DESC, hlc_by DESC LIMIT 1',
        )
        .getSingleOrNull();
    return marked?.read<String>('code') ?? oldest.read<String>('currency');
  }

  Future<List<CurrencyRow>> _rows() =>
      (db.select(db.currencies)..where((c) => c.deleted.equals(false))).get();

  /// Typed-in rates by code, the main currency's included as 1.
  Future<(String?, Map<String, Rate>)> _rates() async {
    final main = await mainCurrency();
    final rates = <String, Rate>{
      for (final r in await _rows())
        if (r.code != main) r.code: ?parseRate(r.rate),
      ?main: _one,
    };
    return (main, rates);
  }

  /// Re-runs [body] whenever a currency, account or transaction changes.
  Stream<T> _watch<T>(Future<T> Function() body) => db
      .customSelect('SELECT 1', readsFrom: {db.currencies, db.accounts, db.txn})
      .watch()
      .asyncMap((_) => body());

  /// Every currency in use by an account, plus every currency row; the main
  /// one first, then by code.
  Stream<List<CurrencyView>> watchAll() => _watch(() async {
    final (main, rates) = await _rates();
    final used = {
      for (final r
          in await db
              .customSelect(
                'SELECT DISTINCT currency FROM account WHERE deleted = 0',
              )
              .get())
        r.read<String>('currency'),
    };
    final codes = {...used, for (final r in await _rows()) r.code}.toList()
      ..sort((a, b) => a == main ? -1 : (b == main ? 1 : a.compareTo(b)));
    return [
      for (final c in codes)
        CurrencyView(
          code: c,
          isMain: c == main,
          rate: rates[c],
          inUse: used.contains(c),
        ),
    ];
  });

  Future<void> setRate(String code, String text) async {
    final rate = parseRate(text);
    if (rate == null) throw ArgumentError.value(text, 'text', 'not a rate');
    if (code == await mainCurrency()) {
      throw ArgumentError.value(code, 'code', 'the main currency is 1');
    }
    await store.writeLocal([
      LocalChange(
        table: 'currency',
        id: code,
        row: {'rate': rate.text, 'main': 0},
      ),
    ]);
  }

  Future<void> clearRate(String code) async {
    final stored = await store.read('currency', code);
    await store.writeLocal([
      LocalChange(
        table: 'currency',
        id: code,
        row: {'rate': '', 'main': stored?.row['main'] ?? 0},
      ),
    ]);
  }

  /// One user action: [code] becomes main and every rate is cleared, since
  /// rates only mean something relative to the old main currency.
  Future<void> setMain(String code) async => store.writeLocal([
    LocalChange(
      table: 'currency',
      id: code,
      row: const {'rate': '', 'main': 1},
    ),
    for (final r in await _rows())
      if (r.code != code)
        LocalChange(
          table: 'currency',
          id: r.code,
          row: const {'rate': '', 'main': 0},
        ),
  ]);

  /// Null with no account. Each per-currency total is converted at its
  /// rate; the ones with no rate are listed apart.
  Stream<CombinedTotal?> watchCombinedTotal() => _watch(() async {
    final (main, rates) = await _rates();
    if (main == null) return null;
    var total = 0;
    final without = <CurrencyTotal>[];
    for (final t in await accounts.watchTotals().first) {
      final rate = rates[t.currency];
      if (rate == null) {
        without.add(t);
      } else {
        total += t.currency == main
            ? t.totalMinor
            : convertMinor(
                t.totalMinor,
                from: t.currency,
                rate: rate,
                main: main,
              );
      }
    }
    return CombinedTotal(main, total, without);
  });
}
